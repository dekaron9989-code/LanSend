use std::path::Path;
use std::pin::Pin;
use std::sync::{Arc, OnceLock};
use std::task::{Context, Poll};
use std::time::{Duration, Instant};

use anyhow::{anyhow, Result};
use bytes::Bytes;
use futures_util::Stream;
use reqwest::Client;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::client::WebPkiServerVerifier;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use rustls::{CertificateError, DigitallySignedStruct, Error as TlsError, OtherError, RootCertStore, SignatureScheme};

use crate::model::*;

/// DER certificate + PKCS#8 key used as the client identity for mTLS.
static IDENTITY_DER: OnceLock<(Vec<u8>, Vec<u8>)> = OnceLock::new();

pub fn set_identity(cert_der: Vec<u8>, key_der: Vec<u8>) {
    let _ = IDENTITY_DER.set((cert_der, key_der));
}

struct RejectedCert(String);

impl std::fmt::Display for RejectedCert {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::fmt::Debug for RejectedCert {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for RejectedCert {}

fn reject(reason: String) -> TlsError {
    TlsError::InvalidCertificate(CertificateError::Other(OtherError(Arc::new(RejectedCert(reason)))))
}

/// Verifies the peer's self-signed certificate and, when known, pins its SHA-256
/// fingerprint. Hostname verification is intentionally replaced by the pin.
struct PinnedServerCertVerifier {
    inner: Arc<dyn ServerCertVerifier>,
    expected_fingerprint: Option<String>,
}

impl PinnedServerCertVerifier {
    fn try_new(own_cert_der: &[u8], expected_fingerprint: Option<&str>) -> Result<Self> {
        let mut roots = RootCertStore::empty();
        roots.add(CertificateDer::from(own_cert_der.to_vec()))?;
        Ok(Self {
            inner: WebPkiServerVerifier::builder(Arc::new(roots)).build()?,
            expected_fingerprint: expected_fingerprint.map(str::to_ascii_uppercase),
        })
    }
}

impl std::fmt::Debug for PinnedServerCertVerifier {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("PinnedServerCertVerifier").finish()
    }
}

impl ServerCertVerifier for PinnedServerCertVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> std::result::Result<ServerCertVerified, TlsError> {
        crate::tls::validate_self_signed(end_entity.as_ref())
            .map_err(|e| reject(format!("server certificate is not valid: {e}")))?;
        if let Some(expected) = &self.expected_fingerprint {
            use sha2::{Digest, Sha256};
            let actual = hex::encode_upper(Sha256::digest(end_entity.as_ref()));
            if &actual != expected {
                return Err(reject(format!(
                    "server certificate fingerprint mismatch: expected {expected}, got {actual}"
                )));
            }
        }
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, TlsError> {
        self.inner.verify_tls12_signature(message, cert, dss)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, TlsError> {
        self.inner.verify_tls13_signature(message, cert, dss)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.inner.supported_verify_schemes()
    }
}

fn build_client(expected_fingerprint: Option<&str>, connect_timeout: Duration, total_timeout: Option<Duration>) -> Client {
    let (cert_der, key_der) = IDENTITY_DER
        .get()
        .expect("client TLS identity must be loaded before network requests");
    let verifier = PinnedServerCertVerifier::try_new(cert_der, expected_fingerprint)
        .expect("build pinned certificate verifier");
    let mut tls_config = rustls::ClientConfig::builder()
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(verifier))
        .with_client_auth_cert(
            vec![CertificateDer::from(cert_der.clone())],
            PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key_der.clone())),
        )
        .expect("build client TLS config");
    tls_config.alpn_protocols = vec![b"http/1.1".to_vec()];
    let mut builder = Client::builder()
        .use_preconfigured_tls(tls_config)
        .connect_timeout(connect_timeout)
        .user_agent("LanSend/1.7");
    if let Some(timeout) = total_timeout {
        builder = builder.timeout(timeout);
    }
    builder.build().expect("build http client")
}

fn quick(dev: &Device) -> Client {
    build_client(Some(&dev.id), Duration::from_secs(3), Some(Duration::from_secs(5)))
}

fn err_chain(e: &dyn std::error::Error) -> String {
    let mut parts = vec![e.to_string()];
    let mut cur = e.source();
    while let Some(s) = cur {
        parts.push(s.to_string());
        cur = s.source();
    }
    parts.join(" <- ")
}

/// Probe a peer: try HTTPS first (LocalSend default), then HTTP.
pub async fn probe(ip: &str, port: u16) -> Result<(Info, String)> {
    probe_with_pin(ip, port, None).await
}

/// Probe with an expected certificate fingerprint (from multicast/manual hint).
pub async fn probe_with_pin(ip: &str, port: u16, expected: Option<&str>) -> Result<(Info, String)> {
    let mut errs: Vec<String> = Vec::new();
    for proto in ["https", "http"] {
        let url = format!("{}://{}:{}/api/localsend/v2/info", proto, ip, port);
        let pin = if proto == "https" { expected } else { None };
        match build_client(pin, Duration::from_secs(3), Some(Duration::from_secs(5)))
            .get(&url)
            .send()
            .await
        {
            Ok(resp) if resp.status().is_success() => match resp.json::<Info>().await {
                Ok(info) => {
                    if proto == "https" {
                        if let Some(expected) = expected {
                            if !info.fingerprint.eq_ignore_ascii_case(expected) {
                                errs.push("设备信息里的指纹与 TLS 证书不一致".to_string());
                                continue;
                            }
                        }
                    }
                    return Ok((info, proto.to_string()));
                }
                Err(e) => errs.push(format!("解析设备信息失败: {}", err_chain(&e))),
            },
            Ok(resp) => errs.push(format!("{proto} 对方返回 {}", resp.status())),
            Err(e) => errs.push(format!("{proto} 连接失败: {}", err_chain(&e))),
        }
    }
    Err(anyhow!("无法连接 {}:{}（{}）", ip, port, errs.join("；")))
}

pub async fn register(dev: &Device, me: &Info) -> Result<()> {
    let url = format!("{}/api/localsend/v2/register", dev.base_url());
    let resp = quick(dev).post(&url).json(me).send().await?;
    if !resp.status().is_success() {
        return Err(anyhow!("register {}", resp.status()));
    }
    Ok(())
}

pub async fn prepare_upload(
    dev: &Device,
    req: &PrepareUploadRequest,
    pin: Option<&str>,
) -> Result<PrepareUploadResponse> {
    let pin = pin.map(str::trim).filter(|p| !p.is_empty());
    let url = match pin {
        Some(p) => format!(
            "{}/api/localsend/v2/prepare-upload?pin={}",
            dev.base_url(),
            urlencoding::encode(p)
        ),
        None => format!("{}/api/localsend/v2/prepare-upload", dev.base_url()),
    };
    // Waiting for a human to accept is expected to take minutes, not 5 seconds.
    let resp = build_client(Some(&dev.id), Duration::from_secs(4), Some(Duration::from_secs(300)))
        .post(&url)
        .json(req)
        .send()
        .await?;
    let status = resp.status();
    if status == reqwest::StatusCode::NO_CONTENT {
        // LocalSend 1.19 系对「接受 0 个文件」（聊天消息直接进聊天流、或全部拒收）
        // 回 204 且不带 body。之前无脑 `resp.json()`，空 body 解析失败 → 消息明明
        // 已经送到，发送端却标「失败」并诱导用户重试（于是对端出现重复消息）。
        return Ok(PrepareUploadResponse {
            session_id: None,
            files: std::collections::HashMap::new(),
            offsets: std::collections::HashMap::new(),
        });
    }
    if status.is_success() {
        let body = resp.bytes().await?;
        if body.is_empty() {
            return Ok(PrepareUploadResponse {
                session_id: None,
                files: std::collections::HashMap::new(),
                offsets: std::collections::HashMap::new(),
            });
        }
        // 对端可能把 sessionId 写成 null（聊天消息），所以这里按 Value 手工取，
        // 解析不了就直接当成「没有要上传的文件」。
        let v: serde_json::Value = serde_json::from_slice(&body)?;
        let session_id = v
            .get("sessionId")
            .and_then(|x| x.as_str())
            .map(|s| s.to_string());
        let files: std::collections::HashMap<String, String> = v
            .get("files")
            .and_then(|x| serde_json::from_value(x.clone()).ok())
            .unwrap_or_default();
        let offsets: std::collections::HashMap<String, u64> = v
            .get("offsets")
            .and_then(|x| serde_json::from_value(x.clone()).ok())
            .unwrap_or_default();
        Ok(PrepareUploadResponse {
            session_id,
            files,
            offsets,
        })
    } else if status == reqwest::StatusCode::UNAUTHORIZED {
        Err(anyhow!("需要 PIN 码：对方开启了接收保护"))
    } else if status == reqwest::StatusCode::TOO_MANY_REQUESTS {
        Err(anyhow!("PIN 尝试次数过多，请稍后再试"))
    } else if status == reqwest::StatusCode::FORBIDDEN {
        Err(anyhow!("对方拒绝接收"))
    } else if status == reqwest::StatusCode::CONFLICT {
        Err(anyhow!("对方忙碌中，请稍后再试"))
    } else if status == reqwest::StatusCode::INSUFFICIENT_STORAGE {
        Err(anyhow!("接收端磁盘空间不足，请释放空间后重试（已保留断点）"))
    } else if status == reqwest::StatusCode::PAYLOAD_TOO_LARGE {
        Err(anyhow!("对端拒绝：文件超出接收端限制"))
    } else {
        Err(anyhow!("请求被拒绝 ({})", status))
    }
}

pub async fn cancel_upload(dev: &Device, session_id: &str) {
    let url = format!(
        "{}/api/localsend/v2/cancel?sessionId={}",
        dev.base_url(),
        urlencoding::encode(session_id)
    );
    let _ = quick(dev).post(&url).send().await;
}

struct ProgressStream<S> {
    inner: S,
    total: u64,
    sent: u64,
    last_emit: Instant,
    cb: Arc<dyn Fn(u64, u64) + Send + Sync>,
    control: Arc<crate::state::SendControl>,
}

impl<S: Stream<Item = Result<Bytes, std::io::Error>> + Unpin> Stream for ProgressStream<S> {
    type Item = Result<Bytes, std::io::Error>;

    fn poll_next(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        let this = self.get_mut();
        if this.control.is_cancelled() {
            return Poll::Ready(Some(Err(std::io::Error::new(
                std::io::ErrorKind::Interrupted,
                "已取消",
            ))));
        }
        if this.control.is_paused() {
            this.control.register_waker(cx.waker());
            // Resume/cancel can race with waker registration; re-check after
            // publishing it so a wake is never lost.
            if this.control.is_paused() && !this.control.is_cancelled() {
                return Poll::Pending;
            }
            if this.control.is_cancelled() {
                return Poll::Ready(Some(Err(std::io::Error::new(
                    std::io::ErrorKind::Interrupted,
                    "已取消",
                ))));
            }
        }
        match Pin::new(&mut this.inner).poll_next(cx) {
            Poll::Ready(Some(Ok(chunk))) => {
                this.sent += chunk.len() as u64;
                if this.last_emit.elapsed().as_millis() >= 120 {
                    this.last_emit = Instant::now();
                    (this.cb)(this.sent, this.total);
                }
                Poll::Ready(Some(Ok(chunk)))
            }
            Poll::Ready(Some(Err(e))) => Poll::Ready(Some(Err(e))),
            Poll::Ready(None) => Poll::Ready(None),
            Poll::Pending => Poll::Pending,
        }
    }
}

/// Upload one file of an accepted session. `on_progress(sent, total)` is throttled to ~8 fps.
/// `offset` > 0 表示断点续传：从该字节继续发（配合 Range 头）。
pub async fn upload_file(
    dev: &Device,
    session_id: &str,
    file_id: &str,
    token: &str,
    path: &Path,
    size: u64,
    offset: u64,
    control: Arc<crate::state::SendControl>,
    on_progress: Arc<dyn Fn(u64, u64) + Send + Sync>,
) -> Result<()> {
    let url = format!(
        "{}/api/localsend/v2/upload?sessionId={}&fileId={}&token={}",
        dev.base_url(),
        urlencoding::encode(session_id),
        urlencoding::encode(file_id),
        urlencoding::encode(token)
    );
    let offset = offset.min(size);
    let rest = size - offset;
    let mut file = tokio::fs::File::open(path).await?;
    if offset > 0 {
        use tokio::io::AsyncSeekExt;
        file.seek(std::io::SeekFrom::Start(offset)).await?;
    }
    use tokio::io::AsyncReadExt;
    let limited = file.take(rest);
    let reader = tokio_util::io::ReaderStream::new(limited);
    let stream = ProgressStream {
        inner: reader,
        total: size,
        sent: offset,
        last_emit: Instant::now(),
        cb: on_progress.clone(),
        control,
    };
    let body = reqwest::Body::wrap_stream(stream);
    let mut req = build_client(Some(&dev.id), Duration::from_secs(4), Some(Duration::from_secs(6 * 60 * 60)))
        .post(&url)
        .header("Content-Type", "application/octet-stream")
        .header("Content-Length", rest.to_string());
    if offset > 0 {
        req = req.header("Range", format!("bytes={offset}-"));
    }
    let resp = req.body(body).send().await?;
    if !resp.status().is_success() {
        let code = resp.status();
        let detail = resp.text().await.unwrap_or_default();
        // v2.2: 422 = checksum mismatch, 409 = another session is active.
        // Accept the legacy 409+checksum body for older peers.
        if code.as_u16() == 422 || (code.as_u16() == 409 && detail.contains("checksum")) {
            return Err(anyhow!("文件校验失败：对端 SHA-256 与本地不一致"));
        }
        if code.as_u16() == 409 {
            return Err(anyhow!("对方忙碌中，请稍后再试"));
        }
        if code == reqwest::StatusCode::INSUFFICIENT_STORAGE {
            return Err(anyhow!("接收端磁盘空间不足，请释放空间后重试（已保留断点）"));
        }
        if detail.trim().is_empty() {
            return Err(anyhow!("传输失败 ({code})"));
        }
        return Err(anyhow!("传输失败 ({code}) {}", detail.trim()));
    }
    on_progress(size, size);
    Ok(())
}

/// 探测对端是否实现了邻传的私有扩展（文字 / 剪贴板通道）。
/// 官方 LocalSend、闪电藤、虾传这类标准客户端没有这个端点，会 404，返回 false。
pub async fn has_ext(dev: &Device) -> bool {
    let url = format!("{}/api/linsend/ping", dev.base_url());
    match quick(dev)
        .get(&url)
        .timeout(Duration::from_millis(1500))
        .send()
        .await
    {
        Ok(r) => r.status().is_success(),
        Err(_) => false,
    }
}

pub async fn send_text(dev: &Device, me: &Info, text: &str, pin: Option<&str>) -> Result<()> {
    let pin = pin.map(str::trim).filter(|p| !p.is_empty());
    let url = match pin {
        Some(p) => format!(
            "{}/api/linsend/message?pin={}",
            dev.base_url(),
            urlencoding::encode(p)
        ),
        None => format!("{}/api/linsend/message", dev.base_url()),
    };
    let body = serde_json::json!({ "info": me, "text": text, "ts": crate::util::now_ms() });
    let resp = quick(dev).post(&url).json(&body).send().await?;
    if resp.status() == reqwest::StatusCode::UNAUTHORIZED {
        return Err(anyhow!("需要 PIN 码：对方开启了接收保护"));
    }
    if resp.status() == reqwest::StatusCode::TOO_MANY_REQUESTS {
        return Err(anyhow!("PIN 尝试次数过多，请稍后再试"));
    }
    if !resp.status().is_success() {
        return Err(anyhow!("消息发送失败 ({})", resp.status()));
    }
    Ok(())
}
