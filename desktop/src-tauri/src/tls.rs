use std::path::Path;
use std::sync::Arc;

use anyhow::Result;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
use rustls::server::danger::{ClientCertVerified, ClientCertVerifier};
use rustls::server::WebPkiClientVerifier;
use rustls::{
    DigitallySignedStruct, DistinguishedName, Error as TlsError, RootCertStore, ServerConfig, SignatureScheme,
};
use sha2::{Digest, Sha256};
use std::fmt;

pub(crate) fn validate_self_signed(cert_der: &[u8]) -> Result<(), String> {
    use x509_parser::asn1_rs::FromDer;
    let (_, cert) = x509_parser::certificate::X509Certificate::from_der(cert_der)
        .map_err(|e| format!("证书解析失败: {e}"))?;
    if !cert.validity.is_valid() {
        return Err("证书不在有效期内".to_string());
    }
    cert.verify_signature(None)
        .map_err(|e| format!("证书签名无效: {e}"))?;
    Ok(())
}

/// LocalSend peers use self-signed certificates, so there is no CA to chain to.
/// We still validate the X.509 structure/time/signature and bind the DER SHA-256
/// to the claimed device fingerprint at the HTTP layer.
struct SelfSignedClientVerifier {
    inner: Arc<dyn ClientCertVerifier>,
}

impl SelfSignedClientVerifier {
    fn new(server_cert_der: &[u8]) -> Result<Self> {
        // The inner verifier is only used for TLS 1.2/1.3 signature checks.
        let mut roots = RootCertStore::empty();
        roots.add(CertificateDer::from(server_cert_der.to_vec()))?;
        let inner = WebPkiClientVerifier::builder(Arc::new(roots)).build()?;
        Ok(Self { inner })
    }
}

impl fmt::Debug for SelfSignedClientVerifier {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SelfSignedClientVerifier").finish()
    }
}

impl ClientCertVerifier for SelfSignedClientVerifier {
    fn offer_client_auth(&self) -> bool {
        true
    }

    fn client_auth_mandatory(&self) -> bool {
        true
    }

    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        // Peers use self-signed certificates with different CNs (LanSend vs
        // LocalSend). Sending our CN as an "acceptable CA" hint can make a
        // rustls client omit its certificate entirely; an empty hint list
        // lets every configured self-signed identity be presented and then
        // checked by validate_self_signed + the HTTP fingerprint binding.
        &[]
    }

    fn verify_client_cert(
        &self,
        cert: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _now: rustls::pki_types::UnixTime,
    ) -> Result<ClientCertVerified, TlsError> {
        validate_self_signed(cert.as_ref())
            .map_err(|_| TlsError::InvalidCertificate(rustls::CertificateError::ApplicationVerificationFailure))?;
        Ok(ClientCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, TlsError> {
        self.inner.verify_tls12_signature(message, cert, dss)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, TlsError> {
        self.inner.verify_tls13_signature(message, cert, dss)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.inner.supported_verify_schemes()
    }
}

/// 生成 RSA-2048 自签证书，这是 LocalSend 家族的「标准身份格式」。
///
/// 对端校验走 `x509-parser` + ring 的签名验证路径，只覆盖 RSA；rcgen 默认给的
/// 是 ECDSA P-256 证书，安卓端/闪电藤在 TLS 握手阶段就直接回
/// `fatal alert CertificateUnknown`（日志里就是 "tls accept failed ... CertificateUnknown"），
/// 表现为 TCP 能连、HTTPS 一定失败。所以这里显式生成 RSA-2048。
fn generate_rsa_identity() -> Result<(Vec<u8>, Vec<u8>)> {
    use rsa::pkcs8::EncodePrivateKey;

    let mut rng = rand::rngs::OsRng;
    let key = rsa::RsaPrivateKey::new(&mut rng, 2048)?;
    let key_der = key.to_pkcs8_der()?.as_bytes().to_vec();

    let key_pair = rcgen::KeyPair::try_from(key_der.as_slice())?;
    let mut params = rcgen::CertificateParams::default();
    params.not_before = rcgen::date_time_ymd(1975, 1, 1);
    params.not_after = rcgen::date_time_ymd(4096, 1, 1);
    params.distinguished_name = rcgen::DistinguishedName::new();
    params
        .distinguished_name
        .push(rcgen::DnType::CommonName, "LanSend User");
    let cert = params.self_signed(&key_pair)?;
    Ok((cert.der().to_vec(), key_der))
}

/// Load (or create) the self-signed certificate used by the LAN HTTPS server,
/// and return the SHA-256 fingerprint of the DER certificate.
pub fn ensure_cert(dir: &Path) -> Result<(Arc<ServerConfig>, String)> {
    use rsa::pkcs8::DecodePrivateKey;

    let cert_path = dir.join("cert.der");
    let key_path = dir.join("key.der");
    let existing = (cert_path.exists() && key_path.exists())
        .then(|| (std::fs::read(&cert_path), std::fs::read(&key_path)))
        .and_then(|(c, k)| Some((c.ok()?, k.ok()?)))
        // 1.4.3 及更早版本存的是 ECDSA 证书，对端会拒绝，检测到就轮换掉。
        .filter(|(_, key)| rsa::RsaPrivateKey::from_pkcs8_der(key).is_ok());

    let (cert_der, key_der) = match existing {
        Some(pair) => pair,
        None => {
            let (cert, key) = generate_rsa_identity()?;
            std::fs::write(&cert_path, &cert)?;
            std::fs::write(&key_path, &key)?;
            (cert, key)
        }
    };

    let fingerprint = hex::encode_upper(Sha256::digest(&cert_der));
    let verifier = SelfSignedClientVerifier::new(&cert_der)?;
    let certs = vec![CertificateDer::from(cert_der)];
    let key = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key_der));
    let config = ServerConfig::builder()
        .with_client_cert_verifier(Arc::new(verifier))
        .with_single_cert(certs, key)?;
    Ok((Arc::new(config), fingerprint))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generated_rsa_identity_passes_self_signed_validation() {
        let (cert, key) = generate_rsa_identity().expect("generate identity");
        validate_self_signed(&cert).expect("self-signed cert should validate");
        assert_eq!(cert_fingerprint_for_test(&cert).len(), 64);
        assert!(!key.is_empty());
    }

    fn cert_fingerprint_for_test(cert: &[u8]) -> String {
        hex::encode_upper(Sha256::digest(cert))
    }
}
