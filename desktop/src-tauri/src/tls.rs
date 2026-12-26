use std::path::Path;
use std::sync::Arc;

use anyhow::Result;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
use rustls::ServerConfig;
use sha2::{Digest, Sha256};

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

    let fingerprint = hex::encode(Sha256::digest(&cert_der));
    let certs = vec![CertificateDer::from(cert_der)];
    let key = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key_der));
    let config = ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(certs, key)?;
    Ok((Arc::new(config), fingerprint))
}

/// 把本地证书打成 PEM（证书 + PKCS#8 私钥），用作访问对端 HTTPS 时的「客户端证书」。
/// LocalSend 系（官方 LocalSend / 闪电藤 / 邻传手机版）开启「加密传输」后是双向 TLS：
/// 服务端会下发 CertificateRequest，客户端不带证书会被拒（TLS alert 116 certificate required），
/// 表现为 TCP 能连上、但 HTTP 请求直接失败。带上本机自签证书即可正常互通。
pub fn client_identity_pem(dir: &Path) -> Option<String> {
    let cert = std::fs::read(dir.join("cert.der")).ok()?;
    let key = std::fs::read(dir.join("key.der")).ok()?;
    Some(format!(
        "{}{}",
        pem_block("CERTIFICATE", &cert),
        pem_block("PRIVATE KEY", &key)
    ))
}

fn pem_block(label: &str, der: &[u8]) -> String {
    let b64 = base64(der);
    let mut out = String::with_capacity(b64.len() + 64);
    out.push_str(&format!("-----BEGIN {label}-----\n"));
    for chunk in b64.as_bytes().chunks(64) {
        out.push_str(std::str::from_utf8(chunk).unwrap_or_default());
        out.push('\n');
    }
    out.push_str(&format!("-----END {label}-----\n"));
    out
}

fn base64(data: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity((data.len() + 2) / 3 * 4);
    for chunk in data.chunks(3) {
        let b = [chunk[0], *chunk.get(1).unwrap_or(&0), *chunk.get(2).unwrap_or(&0)];
        let n = ((b[0] as u32) << 16) | ((b[1] as u32) << 8) | b[2] as u32;
        out.push(T[((n >> 18) & 63) as usize] as char);
        out.push(T[((n >> 12) & 63) as usize] as char);
        if chunk.len() > 1 {
            out.push(T[((n >> 6) & 63) as usize] as char);
        } else {
            out.push('=');
        }
        if chunk.len() > 2 {
            out.push(T[(n & 63) as usize] as char);
        } else {
            out.push('=');
        }
    }
    out
}
