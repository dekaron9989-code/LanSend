use std::path::Path;
use std::pin::Pin;
use std::sync::{Arc, OnceLock};
use std::task::{Context, Poll};
use std::time::{Duration, Instant};

use anyhow::{anyhow, Result};
use bytes::Bytes;
use futures_util::Stream;
use reqwest::{Client, Identity};

use crate::model::*;

/// 访问开启「加密传输」的对端时需要的客户端证书（双向 TLS）。
/// 未设置时所有请求走普通 HTTP / 只校验服务端。
static IDENTITY: OnceLock<Identity> = OnceLock::new();

pub fn set_identity(pem: String) {
    if let Ok(id) = Identity::from_pem(pem.as_bytes()) {
        let _ = IDENTITY.set(id);
    }
}

fn with_identity(b: reqwest::ClientBuilder) -> reqwest::ClientBuilder {
    match IDENTITY.get() {
        Some(id) => b.identity(id.clone()),
        None => b,
    }
}

pub fn http() -> Client {
    with_identity(
        Client::builder()
            .danger_accept_invalid_certs(true)
            .danger_accept_invalid_hostnames(true)
            .connect_timeout(Duration::from_secs(4))
            .timeout(Duration::from_secs(6 * 60 * 60))
            .user_agent("LanSend/1.5"),
    )
    .build()
    .expect("build http client")
}

fn quick() -> Client {
    with_identity(
        Client::builder()
            .danger_accept_invalid_certs(true)
            .danger_accept_invalid_hostnames(true)
            .connect_timeout(Duration::from_secs(3))
            .timeout(Duration::from_secs(5))
            .user_agent("LanSend/1.5"),
    )
    .build()
    .expect("build http client")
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
    let mut errs: Vec<String> = Vec::new();
    for proto in ["https", "http"] {
        let url = format!("{}://{}:{}/api/localsend/v2/info", proto, ip, port);
        match quick().get(&url).send().await {
            Ok(resp) if resp.status().is_success() => match resp.json::<Info>().await {
                Ok(info) => return Ok((info, proto.to_string())),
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
    let resp = quick().post(&url).json(me).send().await?;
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
    let resp = quick().post(&url).json(req).send().await?;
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
    } else if status == reqwest::StatusCode::FORBIDDEN {
        Err(anyhow!("对方拒绝接收"))
    } else if status == reqwest::StatusCode::CONFLICT {
        Err(anyhow!("对方忙碌中，请稍后再试"))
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
    let _ = quick().post(&url).send().await;
}

struct ProgressStream<S> {
    inner: S,
    total: u64,
    sent: u64,
    last_emit: Instant,
    cb: Arc<dyn Fn(u64, u64) + Send + Sync>,
}

impl<S: Stream<Item = Result<Bytes, std::io::Error>> + Unpin> Stream for ProgressStream<S> {
    type Item = Result<Bytes, std::io::Error>;

    fn poll_next(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        let this = self.get_mut();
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
    let reader = tokio_util::io::ReaderStream::new(file);
    let stream = ProgressStream {
        inner: reader,
        total: size,
        sent: offset,
        last_emit: Instant::now(),
        cb: on_progress.clone(),
    };
    let body = reqwest::Body::wrap_stream(stream);
    let mut req = http()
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
        // 409 是对端「收到字节但算出来的 SHA-256 不一致」（我们和官方 1.19 都这么回）
        if code.as_u16() == 409 || detail.contains("checksum") {
            return Err(anyhow!("文件校验失败：对端 SHA-256 与本地不一致"));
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
    match quick()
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
    let resp = quick().post(&url).json(&body).send().await?;
    if resp.status() == reqwest::StatusCode::UNAUTHORIZED {
        return Err(anyhow!("需要 PIN 码：对方开启了接收保护"));
    }
    if !resp.status().is_success() {
        return Err(anyhow!("消息发送失败 ({})", resp.status()));
    }
    Ok(())
}

pub async fn send_clipboard(dev: &Device, me: &Info, text: &str) -> Result<()> {
    let url = format!("{}/api/linsend/clipboard", dev.base_url());
    let body = serde_json::json!({ "info": me, "text": text, "ts": crate::util::now_ms() });
    let resp = quick().post(&url).json(&body).send().await?;
    if !resp.status().is_success() {
        return Err(anyhow!("剪贴板同步失败 ({})", resp.status()));
    }
    Ok(())
}
