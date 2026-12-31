use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashMap;

pub const PROTOCOL_VERSION: &str = "2.2";
pub const DEVICE_TYPE: &str = "desktop";

/// LocalSend protocol v2 device info (also used as multicast announcement body).
#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct Info {
    pub alias: String,
    pub version: String,
    pub device_model: String,
    pub device_type: String,
    pub fingerprint: String,
    pub port: u16,
    pub protocol: String,
    pub download: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub announce: Option<bool>,
    /// 本机 6 位连接码（非 LocalSend 标准字段，对端不认识会直接忽略）
    #[serde(skip_serializing_if = "Option::is_none")]
    pub lscode: Option<String>,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct FileDto {
    pub id: String,
    pub file_name: String,
    pub size: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub file_type: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub sha256: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub preview: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub metadata: Option<Value>,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct PrepareUploadRequest {
    pub info: Info,
    pub files: HashMap<String, FileDto>,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct PrepareUploadResponse {
    /// 对端把这次请求当「聊天消息」收下时（accept 0 个文件），LocalSend 1.19 的 Dart 侧
    /// 会把 sessionId 序列化成 null，所以这里必须允许缺失。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub session_id: Option<String>,
    pub files: HashMap<String, String>,
    /// 断点续传：fileId -> 已有字节数（0 表示整传）。对端不认识这个字段会忽略，退回整传。
    #[serde(default, skip_serializing_if = "HashMap::is_empty")]
    pub offsets: HashMap<String, u64>,
}

/// A peer device as the UI sees it.
#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Device {
    pub id: String,
    pub alias: String,
    pub model: String,
    pub device_type: String,
    pub ip: String,
    pub port: u16,
    pub protocol: String,
    pub version: String,
    pub online: bool,
    pub last_seen: i64,
    pub manual: bool,
    /// 已收藏（信任）设备：收到文件不再询问
    pub favorite: bool,
    /// 对端广播的 6 位连接码
    pub code: String,
    /// 协议（http/https）已由实探确认，不再被广播里的值覆盖
    #[serde(default)]
    pub proto_pinned: bool,
}

impl Device {
    pub fn from_info(info: &Info, ip: &str) -> Self {
        Device {
            id: info.fingerprint.clone(),
            alias: if info.alias.is_empty() {
                ip.to_string()
            } else {
                info.alias.clone()
            },
            model: info.device_model.clone(),
            device_type: if info.device_type.is_empty() {
                "desktop".into()
            } else {
                info.device_type.clone()
            },
            ip: ip.to_string(),
            port: if info.port == 0 { 53317 } else { info.port },
            protocol: if info.protocol.is_empty() {
                "https".into()
            } else {
                info.protocol.clone()
            },
            version: info.version.clone(),
            online: true,
            last_seen: crate::util::now_ms(),
            manual: false,
            favorite: false,
            code: info.lscode.clone().unwrap_or_default(),
            proto_pinned: false,
        }
    }

    pub fn base_url(&self) -> String {
        let proto = if self.protocol.is_empty() || self.protocol == "https" {
            "https"
        } else {
            "http"
        };
        format!("{}://{}:{}", proto, self.ip, self.port)
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct MsgFile {
    pub id: String,
    pub name: String,
    pub size: u64,
    pub path: String,
    pub transferred: u64,
    pub status: String, // pending | sending | done | failed
}

/// A resumable incoming checkpoint retained by this app. `target` is the
/// original output path; the bytes on disk live in `<target>.part`.
#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct PartialTransfer {
    pub target: String,
    pub name: String,
    pub size: u64,
    pub received: u64,
    pub modified_ms: i64,
    pub active: bool,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct PartialCleanup {
    pub removed: usize,
    pub freed: u64,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct Message {
    pub id: String,
    pub device_id: String,
    pub dir: String,  // in | out
    pub kind: String, // text | file | clipboard | system
    pub text: String,
    pub files: Vec<MsgFile>,
    pub ts: i64,
    pub state: String, // sending | done | failed | offered
    /// 失败原因（前端拿来显示，并决定是否给「重试」）
    #[serde(default)]
    pub err: String,
}

impl Message {
    pub fn new_text(device_id: &str, dir: &str, kind: &str, text: &str) -> Self {
        Message {
            id: uuid::Uuid::new_v4().to_string(),
            device_id: device_id.to_string(),
            dir: dir.to_string(),
            kind: kind.to_string(),
            text: text.to_string(),
            files: vec![],
            ts: crate::util::now_ms(),
            state: "done".into(),
            err: String::new(),
        }
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    pub alias: String,
    pub port: u16,
    pub download_dir: String,
    pub clipboard_sync: bool,
    pub auto_accept: bool,
    /// 仅收藏（信任）的设备自动接收；与 auto_accept 互斥（前端保证互斥）
    pub auto_accept_favorites: bool,
    /// 接收 PIN 码：非空时对端必须在 prepare-upload 里带上正确 pin 才能发东西
    pub pin: String,
    pub fingerprint: String,
    /// 收藏（信任）设备的指纹列表
    pub favorites: Vec<String>,
    /// 本机 6 位连接码
    pub code: String,
    /// 窗口常驻最上层
    pub always_on_top: bool,
    /// 开机自启
    pub auto_start: bool,
    /// 文件校验：发送时算 SHA-256、接收时校验（协议 2.x 标准字段 sha256）
    #[serde(default = "default_true")]
    pub checksums: bool,
    /// 启动时静默检查新版本
    #[serde(default = "default_true")]
    pub check_update: bool,
}

pub fn default_true() -> bool {
    true
}

#[derive(Serialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct ClipItem {
    pub id: String,
    pub text: String,
    pub dir: String, // in | out | local
    pub from: String,
    pub ts: i64,
}

#[derive(Serialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct SelfView {
    pub alias: String,
    pub fingerprint: String,
    pub short_fingerprint: String,
    pub model: String,
    pub ip: String,
    pub ips: Vec<String>,
    pub port: u16,
    pub protocol: String,
    pub qr: String,
    pub download_dir: String,
    pub code: String,
}

/// 网段扫描进度（前端拿来显示「正在扫描 x/254」）
#[derive(Serialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct ScanProgress {
    pub prefix: String,
    pub scanned: u32,
    pub total: u32,
    pub found: u32,
    pub done: bool,
    pub hint: String,
}

#[derive(Serialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct DiagStep {
    pub name: String,
    pub ok: bool,
    pub detail: String,
}

#[derive(Serialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct Diagnosis {
    pub steps: Vec<DiagStep>,
    pub hint: String,
}

#[derive(Serialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    pub me: SelfView,
    pub settings: Settings,
    pub devices: Vec<Device>,
    pub messages: HashMap<String, Vec<Message>>,
    pub clipboard: Vec<ClipItem>,
    pub version: String,
}
