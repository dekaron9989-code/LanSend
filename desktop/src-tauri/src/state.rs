use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use serde::Serialize;
use tauri::{AppHandle, Emitter};
use tokio::sync::{oneshot, Mutex, RwLock};

use crate::model::*;
use crate::util;

pub struct SessionFile {
    pub name: String,
    pub size: u64,
    pub token: String,
    pub msg_id: String,
    pub target: PathBuf,
    /// 断点续传起点（已有 .part 的字节数）
    pub offset: u64,
    /// 发送端声明的 SHA-256（协议 2.x 标准字段 sha256），None 表示对端没算校验和
    pub sha256: Option<String>,
}

pub struct Session {
    pub device_id: String,
    pub device_alias: String,
    pub files: HashMap<String, SessionFile>,
    pub created_at: std::time::Instant,
}

/// 文件列表的整体百分比（给日志用）
fn state_for_log(files: &[MsgFile]) -> u64 {
    let total: u64 = files.iter().map(|f| f.size).sum();
    let done: u64 = files.iter().map(|f| f.transferred.min(f.size)).sum();
    if total > 0 {
        (done * 100 / total).min(100)
    } else {
        0
    }
}

pub struct ClipRuntime {
    pub last: String,
    pub mute_next: bool,
    pub history: Vec<ClipItem>,
}

/// Controls one outgoing file message without restarting its upload request.
/// Paused streams stay pending and are woken on resume; cancel aborts at the
/// next chunk boundary and is sticky for this attempt.
#[derive(Default)]
pub struct SendControl {
    paused: AtomicBool,
    cancelled: AtomicBool,
    waker: std::sync::Mutex<Option<std::task::Waker>>,
}

impl SendControl {
    pub fn is_paused(&self) -> bool {
        self.paused.load(Ordering::Acquire)
    }
    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Acquire)
    }
    pub fn set_paused(&self, paused: bool) {
        if self.cancelled.load(Ordering::Acquire) {
            return;
        }
        self.paused.store(paused, Ordering::Release);
        if !paused {
            self.wake();
        }
    }
    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::Release);
        self.paused.store(false, Ordering::Release);
        self.wake();
    }
    pub fn register_waker(&self, waker: &std::task::Waker) {
        if let Ok(mut slot) = self.waker.lock() {
            *slot = Some(waker.clone());
        }
    }
    fn wake(&self) {
        if let Ok(mut slot) = self.waker.lock() {
            if let Some(waker) = slot.take() {
                waker.wake();
            }
        }
    }
}

pub struct AppState {
    pub app: AppHandle,
    pub data_dir: PathBuf,
    pub settings: RwLock<Settings>,
    pub info: RwLock<Info>,
    pub devices: RwLock<HashMap<String, Device>>,
    pub messages: RwLock<HashMap<String, Vec<Message>>>,
    pub pending: Mutex<HashMap<String, oneshot::Sender<bool>>>,
    pub sessions: RwLock<HashMap<String, Session>>,
    pub clip: Mutex<ClipRuntime>,
    /// 消息落盘的节流标记：避免每次进度回调都写盘
    saving: AtomicBool,
    /// 写盘期间又有新修改：当前写完后必须补写，不能丢最后一条消息
    save_dirty: AtomicBool,
    /// 设备表落盘节流：同一批设备 15 秒内只写一次盘
    devices_saved: std::sync::Mutex<Option<(String, std::time::Instant)>>,
    /// 自引用弱指针，给延时写盘任务用
    me: std::sync::Weak<AppState>,
    /// 网段扫描的停止开关
    pub scan_stop: AtomicBool,
    /// 已被某个活跃会话预留的最终目标路径，防止并发同名会话共写
    pub reservations: Mutex<HashSet<PathBuf>>,
    /// 正在上传的 (sessionId, fileId)，同一令牌不允许并发写同一临时文件
    pub uploads: Mutex<HashSet<(String, String)>>,
    /// Running outgoing messages that can be paused/resumed or canceled.
    pub send_controls: Mutex<HashMap<String, Arc<SendControl>>>,
    /// In-memory auto-resume backoff budgets, keyed by outgoing message id.
    /// Deliberately not persisted: a restart re-evaluates fresh retryable tasks.
    pub resume_attempts: Mutex<HashMap<String, (u32, std::time::Instant)>>,
    /// 每个 IP 的 PIN 失败次数与最近失败时间
    pub pin_attempts: Mutex<HashMap<String, (u32, std::time::Instant)>>,
}

impl AppState {
    pub fn new(app: AppHandle, data_dir: PathBuf, settings: Settings, info: Info) -> Arc<Self> {
        Arc::new_cyclic(|weak| AppState {
            app,
            data_dir,
            settings: RwLock::new(settings),
            info: RwLock::new(info),
            devices: RwLock::new(HashMap::new()),
            messages: RwLock::new(HashMap::new()),
            pending: Mutex::new(HashMap::new()),
            sessions: RwLock::new(HashMap::new()),
            clip: Mutex::new(ClipRuntime {
                last: String::new(),
                mute_next: false,
                history: Vec::new(),
            }),
            saving: AtomicBool::new(false),
            save_dirty: AtomicBool::new(false),
            devices_saved: std::sync::Mutex::new(None),
            me: weak.clone(),
            scan_stop: AtomicBool::new(false),
            reservations: Mutex::new(HashSet::new()),
            uploads: Mutex::new(HashSet::new()),
            send_controls: Mutex::new(HashMap::new()),
            resume_attempts: Mutex::new(HashMap::new()),
            pin_attempts: Mutex::new(HashMap::new()),
        })
    }

    pub fn emit<T: Serialize>(&self, event: &str, payload: T) {
        if let Ok(value) = serde_json::to_value(payload) {
            let _ = self.app.emit(event, value);
        }
    }

    pub async fn emit_devices(&self) {
        let list = self.device_list().await;
        self.emit("devices", list);
    }

    pub async fn device_list(&self) -> Vec<Device> {
        let favorites = self.settings.read().await.favorites.clone();
        let map = self.devices.read().await;
        let mut list: Vec<Device> = map
            .values()
            .cloned()
            .map(|mut d| {
                d.favorite = favorites.contains(&d.id);
                d
            })
            .collect();
        list.sort_by(|a, b| {
            b.online
                .cmp(&a.online)
                .then_with(|| b.favorite.cmp(&a.favorite))
                .then_with(|| a.alias.to_lowercase().cmp(&b.alias.to_lowercase()))
        });
        list
    }

    pub async fn is_favorite(&self, fingerprint: &str) -> bool {
        self.settings.read().await.favorites.iter().any(|f| f == fingerprint)
    }

    pub async fn toggle_favorite(&self, fingerprint: &str) -> bool {
        let now_fav = {
            let mut s = self.settings.write().await;
            if let Some(pos) = s.favorites.iter().position(|f| f == fingerprint) {
                s.favorites.remove(pos);
                false
            } else {
                s.favorites.push(fingerprint.to_string());
                true
            }
        };
        self.save_settings().await;
        self.emit_devices().await;
        now_fav
    }

    pub async fn upsert_device(&self, info: &Info, ip: &str, manual: bool) -> Device {
        let mut fresh = Device::from_info(info, ip);
        fresh.manual = manual;
        let mut map = self.devices.write().await;
        let dev = if let Some(existing) = map.get_mut(&fresh.id) {
            existing.alias = fresh.alias.clone();
            existing.model = fresh.model.clone();
            existing.device_type = fresh.device_type.clone();
            existing.ip = fresh.ip.clone();
            existing.port = fresh.port;
            // 有些客户端（闪电藤等）广播里写 http，实际只开 HTTPS：
            // 一旦被实探纠正过就不再让广播把它改回去
            if !existing.proto_pinned {
                existing.protocol = fresh.protocol.clone();
            }
            existing.version = fresh.version.clone();
            existing.code = fresh.code.clone();
            existing.online = true;
            existing.last_seen = fresh.last_seen;
            existing.manual = existing.manual || manual;
            existing.clone()
        } else {
            map.insert(fresh.id.clone(), fresh.clone());
            fresh
        };
        drop(map);
        self.emit_devices().await;
        self.save_devices_now().await;
        dev
    }

    /// 用实探结果纠正协议（http/https），并钉住避免被广播覆盖
    pub async fn pin_device_protocol(&self, id: &str, proto: &str) {
        let mut changed = false;
        {
            let mut map = self.devices.write().await;
            if let Some(d) = map.get_mut(id) {
                if d.protocol != proto || !d.proto_pinned {
                    d.protocol = proto.to_string();
                    d.proto_pinned = true;
                    changed = true;
                }
            }
        }
        if changed {
            self.emit_devices().await;
            self.save_devices_now().await;
        }
    }

    pub async fn touch_device(&self, id: &str) {
        let mut map = self.devices.write().await;
        if let Some(d) = map.get_mut(id) {
            d.last_seen = util::now_ms();
            d.online = true;
        }
    }

    pub async fn mark_offline(&self, stale_ms: i64) -> bool {
        let now = util::now_ms();
        let mut changed = false;
        let mut map = self.devices.write().await;
        for d in map.values_mut() {
            if d.online && now - d.last_seen > stale_ms {
                d.online = false;
                changed = true;
            }
        }
        drop(map);
        if changed {
            self.emit_devices().await;
        }
        changed
    }

    pub async fn push_message(&self, msg: Message) {
        {
            let mut all = self.messages.write().await;
            let list = all.entry(msg.device_id.clone()).or_default();
            if let Some(pos) = list.iter().position(|m| m.id == msg.id) {
                list[pos] = msg.clone();
            } else {
                list.push(msg.clone());
            }
        }
        self.sync_taskbar(&msg);
        self.emit("message", msg);
        self.schedule_save();
    }

    pub async fn update_message<F: FnOnce(&mut Message)>(&self, device_id: &str, msg_id: &str, f: F) {
        let updated = {
            let mut all = self.messages.write().await;
            if let Some(list) = all.get_mut(device_id) {
                if let Some(m) = list.iter_mut().find(|m| m.id == msg_id) {
                    f(m);
                    Some(m.clone())
                } else {
                    None
                }
            } else {
                None
            }
        };
        if let Some(msg) = updated {
            self.sync_taskbar(&msg);
            self.emit("message", msg);
            self.schedule_save();
        }
    }

    /// 把一条文件消息的整体进度映射到任务栏进度条（Windows 任务栏 / 兼容平台的 Dock）。
    /// 只在有文件、且处于传输态时显示；结束（done/failed）立刻隐藏。
    pub fn sync_taskbar(&self, msg: &Message) {
        use tauri::window::{ProgressBarState, ProgressBarStatus};
        use tauri::Manager;
        if msg.files.is_empty() {
            return;
        }
        let Some(win) = self.app.get_webview_window("main") else {
            return;
        };
        let transfer: bool = matches!(msg.state.as_str(), "sending" | "receiving" | "offered");
        let state = if transfer {
            let total: u64 = msg.files.iter().map(|f| f.size).sum();
            let done: u64 = msg.files.iter().map(|f| f.transferred.min(f.size)).sum();
            let pct = if total > 0 { (done * 100 / total).min(100) } else { 0 };
            ProgressBarState {
                status: Some(ProgressBarStatus::Normal),
                progress: Some(pct),
            }
        } else {
            let status = if msg.state == "failed" {
                ProgressBarStatus::Error
            } else {
                ProgressBarStatus::None
            };
            ProgressBarState {
                status: Some(status),
                progress: None,
            }
        };
        let _ = win.set_progress_bar(state);
        if transfer {
            let pct = state_for_log(&msg.files);
            if pct % 10 == 0 {
                crate::debug_log(&format!("taskbar pct={pct} state={}", msg.state));
            }
        }
        // 失败态闪一下就收掉，别让红条一直挂着
        if msg.state == "failed" {
            let app = self.app.clone();
            tokio::spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(4000)).await;
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.set_progress_bar(ProgressBarState {
                        status: Some(ProgressBarStatus::None),
                        progress: None,
                    });
                }
            });
        }
    }

    /* --------------------------------------------------- 聊天记录落盘（P0） */

    /// 合并 600ms 内的多次写入，避免传送进度把磁盘写爆。
    fn schedule_save(&self) {
        self.save_dirty.store(true, Ordering::SeqCst);
        if self.saving.swap(true, Ordering::SeqCst) {
            return;
        }
        let Some(state) = self.me.upgrade() else { return };
        tokio::spawn(async move {
            loop {
                tokio::time::sleep(std::time::Duration::from_millis(600)).await;
                while state.save_dirty.swap(false, Ordering::SeqCst) {
                    state.save_history_now().await;
                }
                state.saving.store(false, Ordering::SeqCst);
                // A modification that arrived between the last swap and clearing
                // `saving` must not be lost. If we can reacquire the writer, keep going.
                if state.save_dirty.load(Ordering::SeqCst)
                    && !state.saving.swap(true, Ordering::SeqCst)
                {
                    continue;
                }
                break;
            }
        });
    }

    pub async fn save_history_now(&self) {
        // 只留最近 400 条/设备，文件不存在时重建
        let trimmed: HashMap<String, Vec<Message>> = {
            let all = self.messages.read().await;
            all.iter()
                .map(|(k, v)| {
                    let skip = v.len().saturating_sub(400);
                    (k.clone(), v.iter().skip(skip).cloned().collect())
                })
                .collect()
        };
        if let Ok(text) = serde_json::to_string(&trimmed) {
            let _ = util::write_atomic(&self.data_dir.join("messages.json"), text.as_bytes());
        }
    }

    pub async fn load_history(&self) {
        let path = self.data_dir.join("messages.json");
        let Ok(text) = std::fs::read_to_string(path) else {
            return;
        };
        if let Ok(map) = serde_json::from_str::<HashMap<String, Vec<Message>>>(&text) {
            let mut all = self.messages.write().await;
            for (k, list) in map {
                // 重启后不该再有「传输中」，统一收口成中断
                let fixed = list
                    .into_iter()
                    .map(|mut m| {
                        if m.state == "sending" || m.state == "receiving" || m.state == "offered" {
                            m.state = "failed".into();
                            if m.err.is_empty() {
                                m.err = "上次传输被中断".into();
                            }
                            for f in m.files.iter_mut() {
                                if f.status != "done" {
                                    f.status = "failed".into();
                                }
                            }
                        }
                        m
                    })
                    .collect();
                all.insert(k, fixed);
            }
        }
    }

    /* ------------------------------------------------- 已知设备落盘（1.5.5） */

    /// 把已知设备写进 `devices.json`：下次启动即使对方离线，列表里也还在。
    ///
    /// 广播每几秒来一次，如果每次都写盘会白磨 SSD：
    /// 设备身份（id/别名/IP/端口/协议/收藏…）没变时，最多 15 秒才补写一次，
    /// 用来把「上次在线时间」这类会一直变的字段顺带刷新。
    pub async fn save_devices_now(&self) {
        let list: Vec<Device> = {
            let map = self.devices.read().await;
            map.values().cloned().collect()
        };
        let mut sig_items: Vec<String> = list
            .iter()
            .map(|d| {
                format!(
                    "{}|{}|{}|{}|{}|{}|{}|{}|{}|{}|{}",
                    d.id,
                    d.alias,
                    d.model,
                    d.device_type,
                    d.ip,
                    d.port,
                    d.protocol,
                    d.version,
                    d.code,
                    d.manual,
                    d.favorite
                )
            })
            .collect();
        sig_items.sort();
        let sig = sig_items.join("\n");
        {
            let mut last = match self.devices_saved.lock() {
                Ok(g) => g,
                Err(p) => p.into_inner(),
            };
            if let Some((prev, at)) = last.as_ref() {
                if *prev == sig && at.elapsed() < std::time::Duration::from_secs(15) {
                    return;
                }
            }
            *last = Some((sig, std::time::Instant::now()));
        }
        if let Ok(text) = serde_json::to_string(&list) {
            let _ = util::write_atomic(&self.data_dir.join("devices.json"), text.as_bytes());
        }
    }

    /// 启动时读回来；统一先按离线处理，等广播/探测把它点亮。
    ///
    /// 从没有 `devices.json` 的老版本升上来时，退一步用聊天记录里的设备 id 生成占位设备：
    /// 至少历史会话还能点开、能看见「上次在线」，等对方广播/连上时按同一个 id 合并成真名。
    pub async fn load_devices(&self) {
        let path = self.data_dir.join("devices.json");
        if let Ok(text) = std::fs::read_to_string(&path) {
            if let Ok(list) = serde_json::from_str::<Vec<Device>>(&text) {
                if !list.is_empty() {
                    let mut map = self.devices.write().await;
                    for mut d in list {
                        d.online = false;
                        map.insert(d.id.clone(), d);
                    }
                    return;
                }
            }
        }

        let stubs: Vec<Device> = {
            let all = self.messages.read().await;
            all.iter()
                .filter(|(id, list)| !id.is_empty() && !list.is_empty())
                .map(|(id, list)| Device {
                    id: id.clone(),
                    alias: "上次连接的设备".to_string(),
                    model: String::new(),
                    device_type: "mobile".to_string(),
                    ip: String::new(),
                    port: 0,
                    protocol: "https".to_string(),
                    version: String::new(),
                    online: false,
                    last_seen: list.last().map(|m| m.ts).unwrap_or_else(util::now_ms),
                    manual: false,
                    favorite: false,
                    code: String::new(),
                    proto_pinned: false,
                })
                .collect()
        };
        if stubs.is_empty() {
            return;
        }
        {
            let mut map = self.devices.write().await;
            for d in stubs {
                map.insert(d.id.clone(), d);
            }
        }
        self.save_devices_now().await;
    }

    pub async fn messages_for(&self, device_id: &str) -> Vec<Message> {
        let all = self.messages.read().await;
        all.get(device_id).cloned().unwrap_or_default()
    }

    pub async fn info_snapshot(&self) -> Info {
        self.info.read().await.clone()
    }

    pub async fn settings_snapshot(&self) -> Settings {
        self.settings.read().await.clone()
    }

    pub async fn save_settings(&self) {
        let settings = self.settings.read().await.clone();
        let path = self.data_dir.join("settings.json");
        if let Ok(text) = serde_json::to_string_pretty(&settings) {
            let _ = util::write_atomic(&path, text.as_bytes());
        }
    }

    pub async fn clip_history(&self) -> Vec<ClipItem> {
        let clip = self.clip.lock().await;
        clip.history.clone()
    }

    pub async fn add_clip(&self, item: ClipItem) {
        {
            let mut clip = self.clip.lock().await;
            clip.history.retain(|c| c.text != item.text);
            clip.history.insert(0, item.clone());
            if clip.history.len() > 120 {
                clip.history.truncate(120);
            }
        }
        self.emit("clipboard", item);
    }

    pub async fn self_view(&self) -> SelfView {
        let info = self.info.read().await.clone();
        let settings = self.settings.read().await.clone();
        let ips = util::local_ips();
        let ip = ips
            .first()
            .cloned()
            .unwrap_or_else(|| "127.0.0.1".to_string());
        let short = info.fingerprint.chars().take(8).collect::<String>();
        let qr = format!(
            "linsend://connect?ip={}&port={}&fp={}&alias={}",
            ip,
            info.port,
            info.fingerprint,
            urlencoding::encode(&info.alias)
        );
        SelfView {
            alias: info.alias.clone(),
            fingerprint: info.fingerprint.clone(),
            short_fingerprint: short,
            model: info.device_model.clone(),
            ip,
            ips,
            port: info.port,
            protocol: info.protocol.clone(),
            qr,
            download_dir: settings.download_dir.clone(),
            code: settings.code.clone(),
        }
    }

    pub async fn snapshot(&self) -> Snapshot {
        Snapshot {
            me: self.self_view().await,
            settings: self.settings_snapshot().await,
            devices: self.device_list().await,
            messages: self.messages.read().await.clone(),
            clipboard: self.clip_history().await,
            version: env!("CARGO_PKG_VERSION").to_string(),
        }
    }
}
