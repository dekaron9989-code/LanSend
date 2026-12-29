use std::collections::{HashMap, HashSet};
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

use axum::body::Body;
use axum::extract::{ConnectInfo, Extension, Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use futures_util::StreamExt;
use hyper_util::rt::{TokioExecutor, TokioIo};
use rustls::ServerConfig;
use serde::Deserialize;
use tokio::net::TcpListener;
use tokio::sync::oneshot;

use crate::model::*;
use crate::state::{AppState, Session, SessionFile};
use crate::util;

/// The verified DER certificate of the TLS client, attached to each request.
#[derive(Clone, Debug)]
pub struct PeerCert(pub Option<Vec<u8>>);

fn cert_fingerprint(cert: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    hex::encode_upper(Sha256::digest(cert))
}

fn verified_fingerprint(peer: &PeerCert, claimed: &str) -> Option<String> {
    let cert = peer.0.as_deref()?;
    let actual = cert_fingerprint(cert);
    if actual.eq_ignore_ascii_case(claimed.trim()) {
        Some(actual)
    } else {
        None
    }
}

pub fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/api/localsend/v2/info", get(info_handler))
        .route("/api/localsend/v2/register", post(register_handler))
        .route("/api/localsend/v2/prepare-upload", post(prepare_upload))
        .route("/api/localsend/v2/upload", post(upload))
        .route("/api/localsend/v2/cancel", post(cancel))
        .route("/api/linsend/message", post(recv_message))
        .route("/api/linsend/ping", get(|| async { "linsend-ok" }))
        .layer(axum::extract::DefaultBodyLimit::disable())
        .with_state(state)
}

pub async fn serve(state: Arc<AppState>, listener: TcpListener, tls: Arc<ServerConfig>) {
    crate::debug_log("api::serve enter");
    let app = router(state);
    loop {
        let (stream, peer) = match listener.accept().await {
            Ok(v) => v,
            Err(_) => {
                tokio::time::sleep(Duration::from_millis(30)).await;
                continue;
            }
        };
        let acceptor = tokio_rustls::TlsAcceptor::from(tls.clone());
        let app = app.clone();
        tokio::spawn(async move {
            let tls_stream = match acceptor.accept(stream).await {
                Ok(s) => s,
                Err(e) => {
                    crate::debug_log(&format!("tls accept failed {}: {e}", peer.ip()));
                    return;
                }
            };
            let peer_cert = tls_stream
                .get_ref()
                .1
                .peer_certificates()
                .and_then(|certs| certs.first().map(|cert| cert.to_vec()));
            let io = TokioIo::new(tls_stream);
            let service = hyper::service::service_fn(move |mut req: hyper::Request<hyper::body::Incoming>| {
                let app = app.clone();
                let peer_cert = peer_cert.clone();
                req.extensions_mut().insert(ConnectInfo(peer));
                req.extensions_mut().insert(PeerCert(peer_cert));
                async move {
                    use tower::ServiceExt;
                    let body = req.map(Body::new);
                    app.oneshot(body).await
                }
            });
            let _ = hyper_util::server::conn::auto::Builder::new(TokioExecutor::new())
                .serve_connection(io, service)
                .await;
        });
    }
}

async fn info_handler(State(st): State<Arc<AppState>>) -> Json<Info> {
    let mut info = st.info_snapshot().await;
    info.announce = None;
    Json(info)
}

async fn register_handler(
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    State(st): State<Arc<AppState>>,
    Extension(peer): Extension<PeerCert>,
    Json(mut info): Json<Info>,
) -> Response {
    if info.fingerprint.is_empty() {
        return StatusCode::BAD_REQUEST.into_response();
    }
    let Some(actual_fp) = verified_fingerprint(&peer, &info.fingerprint) else {
        return StatusCode::FORBIDDEN.into_response();
    };
    // The certificate fingerprint, never the self-reported value, is the identity.
    info.fingerprint = actual_fp;
    let me = st.info_snapshot().await;
    if info.fingerprint != me.fingerprint {
        st.upsert_device(&info, &addr.ip().to_string(), false).await;
    }
    // LocalSend 1.19 起的客户端会把 /register 的应答体反序列化成 RegisterResponseDtoV2，
    // 空 body 会被判成「解析失败」→ 对端把本机当成不可达 → 扫描 0 台、手动连接报错。
    Json(serde_json::json!({
        "alias": me.alias,
        "version": me.version,
        "deviceModel": me.device_model,
        "deviceType": me.device_type,
        "fingerprint": me.fingerprint,
        "download": me.download,
    }))
    .into_response()
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    let mut diff = a.len() ^ b.len();
    let n = a.len().max(b.len());
    for i in 0..n {
        diff |= (*a.get(i).unwrap_or(&0) ^ *b.get(i).unwrap_or(&0)) as usize;
    }
    diff == 0
}

/// Check the receiver PIN with a small per-IP failure budget (5 failures / 5 minutes).
async fn check_pin(
    st: &Arc<AppState>,
    ip: &str,
    required: &str,
    supplied: Option<&str>,
) -> Result<(), StatusCode> {
    if required.is_empty() {
        return Ok(());
    }
    const MAX_FAILURES: u32 = 5;
    const LOCK_WINDOW: Duration = Duration::from_secs(5 * 60);
    let now = std::time::Instant::now();
    let mut attempts = st.pin_attempts.lock().await;
    if let Some((count, last)) = attempts.get(ip).copied() {
        if now.duration_since(last) > LOCK_WINDOW {
            attempts.remove(ip);
        } else if count >= MAX_FAILURES {
            return Err(StatusCode::TOO_MANY_REQUESTS);
        }
    }
    let ok = supplied
        .map(str::trim)
        .map(|value| constant_time_eq(value.as_bytes(), required.as_bytes()))
        .unwrap_or(false);
    if ok {
        attempts.remove(ip);
        Ok(())
    } else {
        let entry = attempts.entry(ip.to_string()).or_insert((0, now));
        entry.0 = entry.0.saturating_add(1);
        entry.1 = now;
        Err(StatusCode::UNAUTHORIZED)
    }
}

async fn prepare_upload(
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    State(st): State<Arc<AppState>>,
    Extension(peer): Extension<PeerCert>,
    Query(q): Query<HashMap<String, String>>,
    Json(req): Json<PrepareUploadRequest>,
) -> Response {
    let mut info = req.info.clone();
    // Authenticate before touching device state or asking the user anything.
    let Some(actual_fp) = verified_fingerprint(&peer, &info.fingerprint) else {
        return StatusCode::FORBIDDEN.into_response();
    };
    info.fingerprint = actual_fp;
    let settings = st.settings_snapshot().await;

    let need_pin = settings.pin.trim().to_string();
    if let Err(status) = check_pin(&st, &addr.ip().to_string(), &need_pin, q.get("pin").map(String::as_str)).await {
        crate::debug_log(&format!("prepare-upload: pin rejected from {} ({status})", addr.ip()));
        return (
            status,
            Json(serde_json::json!({
                "message": if status == StatusCode::TOO_MANY_REQUESTS { "Too many PIN attempts" } else { "PIN required" }
            })),
        )
            .into_response();
    }
    let dev = st
        .upsert_device(&info, &addr.ip().to_string(), false)
        .await;

    crate::debug_log(&format!(
        "prepare-upload from {} files={} auto_accept={}/{}",
        addr.ip(),
        req.files.len(),
        settings.auto_accept,
        settings.auto_accept_favorites
    ));

    if req.files.is_empty() || req.files.len() > 2000 {
        return StatusCode::BAD_REQUEST.into_response();
    }

    let session_id = uuid::Uuid::new_v4().to_string();

    // 对端发来的是「聊天消息」（单个文本文件 + preview）：直接进聊天流，不写成文件。
    // 应答必须带上**真实的 sessionId**：LocalSend 1.19 的客户端把应答反序列化成
    // `PrepareUploadResponseDtoV2 { session_id: String, ... }`，缺字段直接解码失败，
    // 会让发送方「消息已收到却显示发送失败」。files 留空表示没有文件需要再上传。
    if let Some(text) = message_preview_of(&req.files) {
        let mut m = Message::new_text(&dev.id, "in", "text", &text);
        m.state = "done".into();
        st.push_message(m).await;
        crate::debug_log(&format!(
            "prepare-upload: message from {} ({} bytes)",
            dev.alias,
            text.len()
        ));
        return (
            StatusCode::OK,
            Json(PrepareUploadResponse {
                session_id: Some(session_id.clone()),
                files: HashMap::new(),
                offsets: HashMap::new(),
            }),
        )
            .into_response();
    }
    let msg_id = format!("in-{}", session_id);
    let dir = PathBuf::from(&settings.download_dir).join(util::sanitize_file_name(&dev.alias));
    let _ = std::fs::create_dir_all(&dir);

    let mut msg = Message::new_text(&dev.id, "in", "file", "");
    msg.id = msg_id.clone();
    msg.state = "offered".into();

    let mut session_files: HashMap<String, SessionFile> = HashMap::new();
    let mut tokens: HashMap<String, String> = HashMap::new();
    let mut offsets: HashMap<String, u64> = HashMap::new();
    let mut total: u64 = 0;
    let mut resume_total: u64 = 0;

    {
        let mut reserved = st.reservations.lock().await;
        for (fid, f) in req.files.iter() {
            let rel = util::safe_rel(&f.file_name);
            let name = rel.to_string_lossy().replace('\\', "/");
            let sha256 = f
                .sha256
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(|s| s.to_ascii_lowercase());
            let found = find_partial(&dir, &name, f.size, sha256.as_deref(), &dev.id, &reserved);
            let (target, offset) = match found {
                Some((t, off)) => {
                    reserved.insert(t.clone());
                    (t, off)
                }
                None => {
                    let t = util::unique_unreserved_in(&dir, &rel, &reserved);
                    reserved.insert(t.clone());
                    (t, 0)
                }
            };
            let token = util::rand_hex(8);
            tokens.insert(fid.clone(), token.clone());
            if offset > 0 {
                offsets.insert(fid.clone(), offset);
                resume_total += offset;
            }
            total = total.saturating_add(f.size);
            msg.files.push(MsgFile {
                id: fid.clone(),
                name: name.clone(),
                size: f.size,
                path: target.to_string_lossy().to_string(),
                transferred: offset,
                status: "pending".into(),
            });
            session_files.insert(
                fid.clone(),
                SessionFile {
                    name,
                    size: f.size,
                    token,
                    msg_id: msg_id.clone(),
                    target,
                    offset,
                    sha256,
                },
            );
        }
    }

    let favorite = st.is_favorite(&dev.id).await;
    // 自动接收分两档：全部设备 / 仅收藏（信任）设备。收藏不再无条件放行，
    // 以免「只信任某些设备」也变成对全网的自动接收。
    let auto_ok = settings.auto_accept || (settings.auto_accept_favorites && favorite);
    let accepted = if auto_ok {
        true
    } else {
        notify(
            &st,
            "有人要给你发文件",
            &format!("{} · {} 个文件", dev.alias, msg.files.len()),
        );
        let (tx, rx) = oneshot::channel::<bool>();
        st.pending.lock().await.insert(session_id.clone(), tx);
        st.emit(
            "incoming",
            serde_json::json!({
                "requestId": session_id,
                "device": dev.clone(),
                "files": msg.files.clone(),
                "total": total,
                "resume": resume_total,
            }),
        );
        crate::debug_log(&format!("emit incoming session={session_id}"));
        let (answer, abandoned) = match tokio::time::timeout(Duration::from_secs(300), rx).await {
            Ok(Ok(v)) => (v, false),
            Ok(Err(e)) => {
                crate::debug_log(&format!("answer channel error: {e}"));
                (false, true)
            }
            Err(_) => {
                crate::debug_log("answer timeout 300s");
                (false, true)
            }
        };
        if abandoned {
            st.pending.lock().await.remove(&session_id);
            st.emit("incoming-closed", serde_json::json!({ "requestId": session_id }));
        }
        answer
    };

    if !accepted {
        let targets: Vec<PathBuf> = session_files.values().map(|f| f.target.clone()).collect();
        let mut reserved = st.reservations.lock().await;
        for target in targets {
            reserved.remove(&target);
        }
        let mut sys = Message::new_text(&dev.id, "in", "system", "已拒绝对方发来的文件");
        sys.state = "done".into();
        st.push_message(sys).await;
        return (
            StatusCode::FORBIDDEN,
            Json(serde_json::json!({ "message": "Declined" })),
        )
            .into_response();
    }

    msg.state = "receiving".into();
    crate::debug_log(&format!("prepare-upload accepted session={session_id}"));
    st.push_message(msg).await;
    st.sessions.write().await.insert(
        session_id.clone(),
        Session {
            device_id: dev.id.clone(),
            device_alias: dev.alias.clone(),
            files: session_files,
            created_at: std::time::Instant::now(),
        },
    );

    (
        StatusCode::OK,
        Json(PrepareUploadResponse {
            session_id: Some(session_id),
            files: tokens,
            offsets,
        }),
    )
        .into_response()
}

/// 判断这是不是一条「聊天消息」：单个文本文件、带 preview、且内容不超过 16KB。
/// 判定规则与官方 LocalSend 的 `isMessageRequestOf` / `extractMessagePreview` 对齐。
fn message_preview_of(files: &HashMap<String, FileDto>) -> Option<String> {
    if files.len() != 1 {
        return None;
    }
    let f = files.values().next()?;
    // 协议 2.2 传 MIME（text/plain），老版本传枚举名（text），两种都算文字。
    let is_text = f
        .file_type
        .as_deref()
        .map(crate::is_text_type)
        .unwrap_or(false);
    if !is_text || f.size > 16 * 1024 {
        return None;
    }
    f.preview.clone().filter(|p| !p.is_empty())
}

/* --------------------------------------------------------------- 断点续传 */

/// .part 旁边写一份 sidecar 元信息，下次同文件（同名同大小）可接着续传。
fn part_meta_path(target: &std::path::Path) -> PathBuf {
    let mut s = target.as_os_str().to_os_string();
    s.push(".part.meta");
    PathBuf::from(s)
}

fn part_path(target: &std::path::Path) -> PathBuf {
    let mut s = target.as_os_str().to_os_string();
    s.push(".part");
    PathBuf::from(s)
}

fn write_part_meta(target: &std::path::Path, name: &str, size: u64, fingerprint: &str, sha256: Option<&str>) {
    let meta = serde_json::json!({
        "version": 2,
        "name": name,
        "size": size,
        "fingerprint": fingerprint,
        "sha256": sha256,
    });
    let _ = util::write_atomic(&part_meta_path(target), meta.to_string().as_bytes());
}

/// Find a resumable `.part` bound to the same verified sender, name, size and SHA-256.
fn find_partial(
    dir: &std::path::Path,
    name: &str,
    size: u64,
    sha256: Option<&str>,
    fingerprint: &str,
    reserved: &HashSet<PathBuf>,
) -> Option<(PathBuf, u64)> {
    // Without a checksum there is no safe way to tell two same-sized files apart.
    let sha256 = sha256?;
    let entries = std::fs::read_dir(dir).ok()?;
    for entry in entries.flatten() {
        let p = entry.path();
        let is_meta = p
            .file_name()
            .map(|n| n.to_string_lossy().ends_with(".part.meta"))
            .unwrap_or(false);
        if !is_meta {
            continue;
        }
        let Ok(text) = std::fs::read_to_string(&p) else { continue };
        let Ok(meta) = serde_json::from_str::<serde_json::Value>(&text) else { continue };
        if meta.get("name").and_then(|v| v.as_str()) != Some(name)
            || meta.get("size").and_then(|v| v.as_u64()) != Some(size)
            || meta.get("fingerprint").and_then(|v| v.as_str()) != Some(fingerprint)
            || !meta
                .get("sha256")
                .and_then(|v| v.as_str())
                .map(|v| v.eq_ignore_ascii_case(sha256))
                .unwrap_or(false)
        {
            continue;
        }
        let full = p.to_string_lossy();
        let Some(target_str) = full.strip_suffix(".part.meta") else { continue };
        let target = PathBuf::from(target_str);
        if reserved.contains(&target) {
            continue;
        }
        let part = PathBuf::from(format!("{target_str}.part"));
        let Ok(md) = std::fs::metadata(&part) else { continue };
        if md.len() > 0 && md.len() < size {
            return Some((target, md.len()));
        }
    }
    None
}

fn notify(st: &Arc<AppState>, title: &str, body: &str) {
    use tauri_plugin_notification::NotificationExt;
    let _ = st
        .app
        .notification()
        .builder()
        .title(title)
        .body(body)
        .show();
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UploadQuery {
    session_id: String,
    file_id: String,
    token: String,
}

async fn upload(
    Extension(peer): Extension<PeerCert>,
    State(st): State<Arc<AppState>>,
    Query(q): Query<UploadQuery>,
    headers: axum::http::HeaderMap,
    body: Body,
) -> Response {
    let actual_fp = peer.0.as_deref().map(cert_fingerprint);
    {
        let sessions = st.sessions.read().await;
        let Some(session) = sessions.get(&q.session_id) else {
            return StatusCode::FORBIDDEN.into_response();
        };
        if actual_fp.as_deref() != Some(session.device_id.as_str()) {
            return StatusCode::FORBIDDEN.into_response();
        }
    }
    let key = (q.session_id.clone(), q.file_id.clone());
    if !st.uploads.lock().await.insert(key.clone()) {
        return (
            StatusCode::CONFLICT,
            Json(serde_json::json!({ "message": "upload already in progress" })),
        )
            .into_response();
    }
    let response = upload_inner(st.clone(), q, headers, body).await;
    st.uploads.lock().await.remove(&key);
    response
}

async fn release_file(
    st: &Arc<AppState>,
    session_id: &str,
    file_id: &str,
    target: &std::path::Path,
) -> bool {
    let empty = {
        let mut sessions = st.sessions.write().await;
        if let Some(session) = sessions.get_mut(session_id) {
            session.files.remove(file_id);
        }
        let empty = sessions
            .get(session_id)
            .map(|session| session.files.is_empty())
            .unwrap_or(false);
        if empty {
            sessions.remove(session_id);
        }
        empty
    };
    st.reservations.lock().await.remove(target);
    empty
}

async fn upload_inner(
    st: Arc<AppState>,
    q: UploadQuery,
    headers: axum::http::HeaderMap,
    body: Body,
) -> Response {
    let (device_id, msg_id, target, expect_size, file_name, file_offset, expect_sha) = {
        let sessions = st.sessions.read().await;
        let Some(session) = sessions.get(&q.session_id) else {
            return StatusCode::FORBIDDEN.into_response();
        };
        let Some(file) = session.files.get(&q.file_id) else {
            return StatusCode::FORBIDDEN.into_response();
        };
        if file.token != q.token {
            return StatusCode::FORBIDDEN.into_response();
        }
        (
            session.device_id.clone(),
            file.msg_id.clone(),
            file.target.clone(),
            file.size,
            file.name.clone(),
            file.offset,
            file.sha256.clone(),
        )
    };

    // A Range header is advisory only: it must exactly match the offset the
    // server measured from its own .part file. Never trust a client offset.
    if let Some(range) = headers.get(axum::http::header::RANGE) {
        let parsed = range
            .to_str()
            .ok()
            .and_then(|v| v.strip_prefix("bytes="))
            .and_then(|v| v.strip_suffix('-'))
            .and_then(|v| v.trim().parse::<u64>().ok());
        if parsed != Some(file_offset) {
            return (
                StatusCode::RANGE_NOT_SATISFIABLE,
                Json(serde_json::json!({ "message": "invalid resume offset" })),
            )
                .into_response();
        }
    }
    let offset = file_offset;

    if let Some(parent) = target.parent() {
        let _ = tokio::fs::create_dir_all(parent).await;
    }
    crate::debug_log(&format!(
        "upload start session={} file={} expect={} offset={} -> {}",
        q.session_id,
        q.file_id,
        expect_size,
        offset,
        target.display()
    ));
    let tmp = part_path(&target);
    let expect_rest = expect_size.saturating_sub(offset);

    let opened = if offset > 0 {
        match tokio::fs::metadata(&tmp).await {
            Ok(md) if md.len() == offset => {}
            _ => {
                return (
                    StatusCode::CONFLICT,
                    Json(serde_json::json!({ "message": "partial file changed, prepare again" })),
                )
                    .into_response()
            }
        }
        match tokio::fs::OpenOptions::new().write(true).open(&tmp).await {
            Ok(mut file) => {
                use tokio::io::AsyncSeekExt;
                if let Err(e) = file.seek(std::io::SeekFrom::Start(offset)).await {
                    return (
                        StatusCode::INTERNAL_SERVER_ERROR,
                        Json(serde_json::json!({ "message": e.to_string() })),
                    )
                        .into_response();
                }
                Ok(file)
            }
            Err(e) => Err(e),
        }
    } else {
        tokio::fs::File::create(&tmp).await
    };
    let mut file = match opened {
        Ok(f) => f,
        Err(e) => {
            return (
                StatusCode::INTERNAL_SERVER_ERROR,
                Json(serde_json::json!({ "message": e.to_string() })),
            )
                .into_response()
        }
    };
    write_part_meta(&target, &file_name, expect_size, &device_id, expect_sha.as_deref());

    use tokio::io::AsyncWriteExt;
    let mut stream = body.into_data_stream();
    let mut written: u64 = 0;
    let mut remaining = expect_rest;
    let mut overflow = false;
    let mut last_emit = std::time::Instant::now();
    let mut failed: Option<String> = None;
    let fid0 = q.file_id.clone();
    if offset > 0 || expect_size == 0 {
        let fid = fid0.clone();
        st.update_message(&device_id, &msg_id, |m| {
            if let Some(f) = m.files.iter_mut().find(|f| f.id == fid) {
                f.transferred = offset;
                f.status = "sending".into();
            }
        })
        .await;
    }

    while let Some(chunk) = stream.next().await {
        match chunk {
            Ok(bytes) => {
                if bytes.len() as u64 > remaining {
                    overflow = true;
                    failed = Some("file exceeds declared size".into());
                    break;
                }
                if let Err(e) = file.write_all(&bytes).await {
                    failed = Some(e.to_string());
                    break;
                }
                written += bytes.len() as u64;
                remaining -= bytes.len() as u64;
                if last_emit.elapsed().as_millis() >= 120 {
                    last_emit = std::time::Instant::now();
                    let fid = q.file_id.clone();
                    let done = written >= expect_rest && expect_rest > 0;
                    let total_now = offset + written;
                    st.update_message(&device_id, &msg_id, |m| {
                        if let Some(f) = m.files.iter_mut().find(|f| f.id == fid) {
                            f.transferred = total_now;
                            f.status = if done { "done".into() } else { "sending".into() };
                        }
                    })
                    .await;
                }
            }
            Err(e) => {
                failed = Some(e.to_string());
                break;
            }
        }
    }

    let _ = file.flush().await;
    let _ = file.sync_all().await;
    drop(file);

    if let Some(err) = failed {
        if overflow {
            let _ = tokio::fs::remove_file(&tmp).await;
            let _ = tokio::fs::remove_file(part_meta_path(&target)).await;
        }
        let fid = q.file_id.clone();
        st.update_message(&device_id, &msg_id, |m| {
            if let Some(f) = m.files.iter_mut().find(|f| f.id == fid) {
                f.status = "failed".into();
                f.transferred = offset + written;
            }
        })
        .await;
        return (
            if overflow { StatusCode::PAYLOAD_TOO_LARGE } else { StatusCode::INTERNAL_SERVER_ERROR },
            Json(serde_json::json!({ "message": err })),
        )
            .into_response();
    }

    let actual_len = tokio::fs::metadata(&tmp).await.map(|m| m.len()).unwrap_or(0);
    if written != expect_rest || actual_len != expect_size {
        if actual_len > expect_size {
            let _ = tokio::fs::remove_file(&tmp).await;
            let _ = tokio::fs::remove_file(part_meta_path(&target)).await;
        }
        let fid = q.file_id.clone();
        st.update_message(&device_id, &msg_id, |m| {
            if let Some(f) = m.files.iter_mut().find(|f| f.id == fid) {
                f.status = "failed".into();
                f.transferred = actual_len;
            }
        })
        .await;
        return (
            StatusCode::BAD_REQUEST,
            Json(serde_json::json!({ "message": "size mismatch" })),
        )
            .into_response();
    }

    if let Err(e) = tokio::fs::rename(&tmp, &target).await {
        let fid = q.file_id.clone();
        st.update_message(&device_id, &msg_id, |m| {
            if let Some(f) = m.files.iter_mut().find(|f| f.id == fid) {
                f.status = "failed".into();
            }
        })
        .await;
        return (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(serde_json::json!({ "message": format!("finalize failed: {e}") })),
        )
            .into_response();
    }
    let _ = tokio::fs::remove_file(part_meta_path(&target)).await;

    // Protocol v2.2: checksum mismatch is 422. 409 is reserved for a busy session.
    let verify_on = st.settings.read().await.checksums;
    if verify_on {
        if let Some(want) = expect_sha.clone().filter(|s| !s.trim().is_empty()) {
            let path = target.clone();
            let got = tokio::task::spawn_blocking(move || util::sha256_file(&path))
                .await
                .ok()
                .and_then(|r| r.ok());
            let ok = got
                .as_deref()
                .map(|g| g.eq_ignore_ascii_case(want.trim()))
                .unwrap_or(false);
            if !ok {
                let _ = tokio::fs::remove_file(&target).await;
                let fid = q.file_id.clone();
                let got_s = got.clone().unwrap_or_default();
                st.update_message(&device_id, &msg_id, |m| {
                    if let Some(f) = m.files.iter_mut().find(|f| f.id == fid) {
                        f.status = "failed".into();
                    }
                    m.state = "failed".into();
                    m.err = "文件校验失败（SHA-256 不一致，已删除）".into();
                })
                .await;
                release_file(&st, &q.session_id, &q.file_id, &target).await;
                crate::debug_log(&format!(
                    "checksum mismatch file={} want={} got={}",
                    q.file_id, want, got_s
                ));
                return (
                    StatusCode::UNPROCESSABLE_ENTITY,
                    Json(serde_json::json!({
                        "message": "checksum mismatch",
                        "expected": want,
                        "actual": got_s,
                    })),
                )
                    .into_response();
            }
            crate::debug_log(&format!("checksum ok file={}", q.file_id));
        }
    }

    let fid = q.file_id.clone();
    let total_written = offset + written;
    st.update_message(&device_id, &msg_id, |m| {
        if let Some(f) = m.files.iter_mut().find(|f| f.id == fid) {
            f.transferred = total_written;
            f.status = "done".into();
        }
        let all_done = m.files.iter().all(|f| f.status == "done");
        if all_done {
            m.state = "done".into();
            m.ts = util::now_ms();
        }
    })
    .await;

    let finished = release_file(&st, &q.session_id, &q.file_id, &target).await;
    if finished {
        st.emit("received", serde_json::json!({ "deviceId": device_id }));
    }

    StatusCode::OK.into_response()
}

async fn cancel(
    Extension(peer): Extension<PeerCert>,
    State(st): State<Arc<AppState>>,
    Query(q): Query<HashMap<String, String>>,
) -> StatusCode {
    if let Some(session_id) = q.get("sessionId") {
        let actual_fp = peer.0.as_deref().map(cert_fingerprint);
        let removed = {
            let mut sessions = st.sessions.write().await;
            let allowed = sessions
                .get(session_id)
                .map(|session| actual_fp.as_deref() == Some(session.device_id.as_str()))
                .unwrap_or(false);
            if allowed {
                sessions.remove(session_id)
            } else {
                None
            }
        };
        if let Some(session) = removed {
            let targets: Vec<PathBuf> = session.files.values().map(|file| file.target.clone()).collect();
            let mut reserved = st.reservations.lock().await;
            for target in targets {
                reserved.remove(&target);
            }
            drop(reserved);
            let msg_id = format!("in-{}", session_id);
            st.update_message(&session.device_id, &msg_id, |m| {
                m.state = "failed".into();
                for f in m.files.iter_mut() {
                    if f.status != "done" {
                        f.status = "failed".into();
                    }
                }
            })
            .await;
        }
        StatusCode::OK
    } else {
        StatusCode::BAD_REQUEST
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct IncomingMessage {
    #[serde(default)]
    info: Info,
    #[serde(default)]
    text: String,
    #[serde(default)]
    ts: i64,
}

async fn recv_message(
    ConnectInfo(addr): ConnectInfo<SocketAddr>,
    State(st): State<Arc<AppState>>,
    Extension(peer): Extension<PeerCert>,
    Query(q): Query<HashMap<String, String>>,
    Json(mut body): Json<IncomingMessage>,
) -> StatusCode {
    if body.text.is_empty() || body.text.len() > 64 * 1024 {
        return StatusCode::BAD_REQUEST;
    }
    let Some(actual_fp) = verified_fingerprint(&peer, &body.info.fingerprint) else {
        return StatusCode::FORBIDDEN;
    };
    body.info.fingerprint = actual_fp;
    // 聊天文字走的是自定义通道，也要受接收 PIN 保护
    let settings = st.settings_snapshot().await;
    let need_pin = settings.pin.trim().to_string();
    if let Err(status) = check_pin(&st, &addr.ip().to_string(), &need_pin, q.get("pin").map(String::as_str)).await {
        return status;
    }
    let me = st.info_snapshot().await;
    if body.info.fingerprint == me.fingerprint {
        return StatusCode::OK;
    }
    let dev = st
        .upsert_device(&body.info, &addr.ip().to_string(), false)
        .await;
    let mut msg = Message::new_text(&dev.id, "in", "text", &body.text);
    let now = util::now_ms();
    if body.ts > now - 5 * 60 * 1000 && body.ts < now + 5 * 60 * 1000 {
        msg.ts = body.ts;
    }
    st.push_message(msg).await;
    notify(&st, &format!("{} 发来消息", dev.alias), &body.text);
    st.emit("notify", serde_json::json!({ "kind": "message", "deviceId": dev.id, "text": body.text }));
    StatusCode::OK
}

/// Remove abandoned accepted sessions and release their path reservations.
pub async fn cleanup_expired_sessions(st: &Arc<AppState>, max_age: Duration) {
    let expired: Vec<(String, Session)> = {
        let mut sessions = st.sessions.write().await;
        let keys: Vec<String> = sessions
            .iter()
            .filter(|(_, session)| session.created_at.elapsed() > max_age)
            .map(|(id, _)| id.clone())
            .collect();
        keys.into_iter().filter_map(|id| sessions.remove(&id).map(|s| (id, s))).collect()
    };
    for (session_id, session) in expired {
        let targets: Vec<PathBuf> = session.files.values().map(|file| file.target.clone()).collect();
        {
            let mut reserved = st.reservations.lock().await;
            for target in targets {
                reserved.remove(&target);
            }
        }
        let msg_id = format!("in-{session_id}");
        st.update_message(&session.device_id, &msg_id, |m| {
            m.state = "failed".into();
            m.err = "传输会话已超时".into();
            for file in m.files.iter_mut() {
                if file.status != "done" {
                    file.status = "failed".into();
                }
            }
        })
        .await;
    }
}

/// Remove abandoned receive checkpoints after `max_age`. Only an owned pair
/// (`<target>.part.meta` + `<target>.part`) is eligible, and the target must
/// not currently be reserved by an accepted upload (including paused ones).
pub async fn cleanup_stale_partials(st: &Arc<AppState>, max_age: Duration) -> (usize, u64) {
    let dir = std::path::PathBuf::from(st.settings.read().await.download_dir.clone());
    let reserved = st.reservations.lock().await.clone();
    let now = std::time::SystemTime::now();
    tokio::task::spawn_blocking(move || cleanup_stale_partials_in(&dir, now, max_age, &reserved))
        .await
        .unwrap_or((0, 0))
}

pub(crate) fn cleanup_stale_partials_in(
    dir: &std::path::Path,
    now: std::time::SystemTime,
    max_age: Duration,
    reserved: &HashSet<PathBuf>,
) -> (usize, u64) {
    fn walk(
        dir: &std::path::Path,
        now: std::time::SystemTime,
        max_age: Duration,
        reserved: &HashSet<PathBuf>,
        depth: u8,
        removed: &mut usize,
        bytes: &mut u64,
    ) {
        if depth > 8 {
            return;
        }
        let Ok(entries) = std::fs::read_dir(dir) else { return };
        for entry in entries.flatten() {
            let path = entry.path();
            let Ok(kind) = entry.file_type() else { continue };
            if kind.is_dir() && !kind.is_symlink() {
                walk(&path, now, max_age, reserved, depth + 1, removed, bytes);
                continue;
            }
            if !kind.is_file() {
                continue;
            }
            let Some(meta_name) = path.file_name().and_then(|n| n.to_str()) else { continue };
            let Some(target_name) = meta_name.strip_suffix(".part.meta") else { continue };
            let target = path.with_file_name(target_name);
            if reserved.contains(&target) {
                continue;
            }
            let part = target.with_file_name(format!("{target_name}.part"));
            let stale = |p: &std::path::Path| {
                std::fs::metadata(p)
                    .and_then(|m| m.modified())
                    .ok()
                    .and_then(|modified| now.duration_since(modified).ok())
                    .map(|age| age >= max_age)
                    .unwrap_or(false)
            };
            // Never delete a sidecar whose data is still fresh. Both members
            // must be old so a crash between creating them is handled safely.
            if !stale(&path) {
                continue;
            }
            let Ok(part_meta) = std::fs::metadata(&part) else { continue };
            if !part_meta.is_file() || !stale(&part) {
                continue;
            }
            if std::fs::remove_file(&part).is_ok() {
                if std::fs::remove_file(&path).is_ok() {
                    *removed += 1;
                    *bytes += part_meta.len();
                }
            }
        }
    }
    let mut removed = 0usize;
    let mut bytes = 0u64;
    walk(dir, now, max_age, reserved, 0, &mut removed, &mut bytes);
    (removed, bytes)
}

#[cfg(test)]
mod partial_gc_tests {
    use super::*;
    use std::time::{Duration, SystemTime};

    fn age_file(path: &std::path::Path, age: Duration) {
        let f = std::fs::OpenOptions::new().write(true).open(path).unwrap();
        f.set_modified(SystemTime::now() - age).unwrap();
    }

    #[test]
    fn removes_only_old_unreserved_owned_pairs() {
        let root = std::env::temp_dir().join(format!("linsend-gc-{}", util::now_ms()));
        let nested = root.join("folder");
        std::fs::create_dir_all(&nested).unwrap();
        let active = root.join("active.bin");
        let abandoned = nested.join("abandoned.bin");
        let fresh = root.join("fresh.bin");
        let user_file = root.join("notes.part");
        for base in [&active, &abandoned, &fresh] {
            std::fs::write(format!("{}.part", base.to_string_lossy()), b"partial").unwrap();
            std::fs::write(format!("{}.part.meta", base.to_string_lossy()), b"{}").unwrap();
        }
        std::fs::write(&user_file, b"not ours").unwrap();
        let old = Duration::from_secs(8 * 24 * 3600);
        for suffix in [".part", ".part.meta"] {
            age_file(std::path::Path::new(&format!("{}{}", active.to_string_lossy(), suffix)), old);
            age_file(std::path::Path::new(&format!("{}{}", abandoned.to_string_lossy(), suffix)), old);
        }
        age_file(&user_file, old);
        let mut reserved = HashSet::new();
        reserved.insert(active.clone());
        let (count, bytes) = cleanup_stale_partials_in(&root, SystemTime::now(), Duration::from_secs(7 * 24 * 3600), &reserved);
        assert_eq!((count, bytes), (1, 7));
        assert!(PathBuf::from(format!("{}.part", abandoned.to_string_lossy())).exists() == false);
        assert!(PathBuf::from(format!("{}.part.meta", abandoned.to_string_lossy())).exists() == false);
        assert!(PathBuf::from(format!("{}.part", active.to_string_lossy())).exists());
        assert!(PathBuf::from(format!("{}.part", fresh.to_string_lossy())).exists());
        assert!(user_file.exists());
        let _ = std::fs::remove_dir_all(root);
    }
}
