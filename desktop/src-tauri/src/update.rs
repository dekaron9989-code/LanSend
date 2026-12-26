use serde::Serialize;
use std::path::PathBuf;
use std::time::Duration;
use tauri::{AppHandle, Emitter};

const REPO: &str = "dekaron9989-code/LanSend";

/// 查版本用的 API 源（按优先级）
const API_SOURCES: [&str; 3] = [
    "https://api.github.com",
    "https://api.kkgithub.com",
    "https://gh-proxy.com/https://api.github.com",
];

/// 下载用的前缀镜像（空串代表直连）
const DL_MIRRORS: [&str; 4] = [
    "",
    "https://gh-proxy.com/",
    "https://ghfast.top/",
    "https://gh-proxy.net/",
];

#[derive(Serialize, Clone, Debug, Default)]
#[serde(rename_all = "camelCase")]
pub struct UpdateInfo {
    pub current: String,
    pub latest: String,
    pub has_update: bool,
    pub notes: String,
    pub asset_name: String,
    pub asset_url: String,
    pub size: u64,
    pub source: String,
    pub error: String,
}

fn client() -> reqwest::Client {
    reqwest::Client::builder()
        .user_agent("LanSend-Updater")
        .danger_accept_invalid_certs(true)
        .timeout(Duration::from_secs(12))
        .build()
        .unwrap_or_default()
}

fn ver_tuple(v: &str) -> (u64, u64, u64) {
    let clean = v.trim().trim_start_matches(['v', 'V']);
    let mut it = clean.split(['.', '-', '+']);
    let mut out = [0u64; 3];
    for slot in out.iter_mut() {
        *slot = it
            .next()
            .and_then(|s| s.trim().parse::<u64>().ok())
            .unwrap_or(0);
    }
    (out[0], out[1], out[2])
}

fn is_newer(latest: &str, current: &str) -> bool {
    ver_tuple(latest) > ver_tuple(current)
}

/// 查最新版本（不下载）。任何源都失败时返回 has_update=false + error。
pub async fn check(app: &AppHandle) -> UpdateInfo {
    let current = app.package_info().version.to_string();
    let mut info = UpdateInfo {
        current: current.clone(),
        ..Default::default()
    };
    // 本机排障用：LANSEND_UPDATE_FORCE="最新版本|资产URL|资产名"，跳过网络直接构造结果
    if let Ok(force) = std::env::var("LANSEND_UPDATE_FORCE") {
        let mut parts = force.split('|');
        let latest = parts.next().unwrap_or("").trim().to_string();
        let url = parts.next().unwrap_or("").trim().to_string();
        let name = parts.next().unwrap_or("LanSend-update.exe").trim().to_string();
        if !latest.is_empty() && !url.is_empty() {
            info.latest = latest.clone();
            info.asset_url = url;
            info.asset_name = name;
            info.source = "forced".into();
            info.has_update = is_newer(&info.latest, &current);
            info.notes = "（本机排障：强制构造的更新信息）".into();
            return info;
        }
    }
    let http = client();
    for src in API_SOURCES {
        let url = format!("{src}/repos/{REPO}/releases/latest");
        let resp = match http.get(&url).send().await {
            Ok(r) => r,
            Err(e) => {
                info.error = e.to_string();
                continue;
            }
        };
        if !resp.status().is_success() {
            info.error = format!("{} {}", src, resp.status());
            continue;
        }
        let json: serde_json::Value = match resp.json().await {
            Ok(v) => v,
            Err(e) => {
                info.error = e.to_string();
                continue;
            }
        };
        let tag = json
            .get("tag_name")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if tag.is_empty() {
            info.error = "返回里没有 tag_name".into();
            continue;
        }
        info.source = src.to_string();
        info.latest = tag.trim_start_matches(['v', 'V']).to_string();
        info.notes = json
            .get("body")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if let Some(list) = json.get("assets").and_then(|v| v.as_array()) {
            let pick = list
                .iter()
                .find(|a| {
                    a.get("name")
                        .and_then(|v| v.as_str())
                        .map(|n| n.contains("x64-setup.exe"))
                        .unwrap_or(false)
                })
                .or_else(|| {
                    list.iter().find(|a| {
                        a.get("name")
                            .and_then(|v| v.as_str())
                            .map(|n| n.ends_with(".exe"))
                            .unwrap_or(false)
                    })
                });
            if let Some(a) = pick {
                info.asset_name = a
                    .get("name")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                info.asset_url = a
                    .get("browser_download_url")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                info.size = a.get("size").and_then(|v| v.as_u64()).unwrap_or(0);
            }
        }
        info.has_update = is_newer(&info.latest, &current) && !info.asset_url.is_empty();
        info.error.clear();
        return info;
    }
    info
}

#[tauri::command]
pub async fn cmd_check_update(app: AppHandle) -> UpdateInfo {
    crate::debug_log("check update start");
    let info = check(&app).await;
    crate::debug_log(&format!(
        "check update done current={} latest={} has={} err={}",
        info.current, info.latest, info.has_update, info.error
    ));
    info
}

/// 下载安装包，边下边发 "update-progress"。返回落地路径。
#[tauri::command]
pub async fn cmd_download_update(
    app: AppHandle,
    url: String,
    name: String,
) -> Result<String, String> {
    use futures_util::StreamExt;
    use tokio::io::AsyncWriteExt;

    let dir: PathBuf = std::env::temp_dir().join("LanSend-update");
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let safe = if name.trim().is_empty() {
        "LanSend-update.exe".to_string()
    } else {
        name.trim().to_string()
    };
    let target = dir.join(&safe);

    // 自测用：直接给本地路径就原样返回
    if !url.to_lowercase().starts_with("http") {
        let p = PathBuf::from(&url);
        if p.exists() {
            return Ok(p.to_string_lossy().to_string());
        }
    }

    let http = reqwest::Client::builder()
        .user_agent("LanSend-Updater")
        .danger_accept_invalid_certs(true)
        .connect_timeout(Duration::from_secs(8))
        .build()
        .map_err(|e| e.to_string())?;

    let mut last_err = String::from("没有可用的下载源");
    for m in DL_MIRRORS {
        let candidate = if m.is_empty() {
            url.clone()
        } else {
            format!("{m}{url}")
        };
        crate::debug_log(&format!("update download try {candidate}"));
        let resp = match http.get(&candidate).send().await {
            Ok(r) => r,
            Err(e) => {
                last_err = format!("{candidate}: {e}");
                continue;
            }
        };
        if !resp.status().is_success() {
            last_err = format!("{candidate}: {}", resp.status());
            continue;
        }
        let total = resp.content_length().unwrap_or(0);
        let mut file = match tokio::fs::File::create(&target).await {
            Ok(f) => f,
            Err(e) => return Err(e.to_string()),
        };
        let mut received: u64 = 0;
        let mut last_emit = std::time::Instant::now();
        let mut stream = resp.bytes_stream();
        let mut broken = false;
        while let Some(chunk) = stream.next().await {
            match chunk {
                Ok(bytes) => {
                    if let Err(e) = file.write_all(&bytes).await {
                        last_err = e.to_string();
                        broken = true;
                        break;
                    }
                    received += bytes.len() as u64;
                    if last_emit.elapsed().as_millis() >= 150 {
                        last_emit = std::time::Instant::now();
                        let _ = app.emit(
                            "update-progress",
                            serde_json::json!({ "received": received, "total": total }),
                        );
                    }
                }
                Err(e) => {
                    last_err = e.to_string();
                    broken = true;
                    break;
                }
            }
        }
        let _ = file.flush().await;
        drop(file);
        if broken {
            let _ = tokio::fs::remove_file(&target).await;
            continue;
        }
        let _ = app.emit(
            "update-progress",
            serde_json::json!({ "received": received, "total": total.max(received) }),
        );
        crate::debug_log(&format!("update downloaded {received} bytes -> {target:?}"));
        return Ok(target.to_string_lossy().to_string());
    }
    Err(last_err)
}

/// 静默拉起安装包并退出自己（NSIS 的 /S 参数）
#[tauri::command]
pub fn cmd_install_update(app: AppHandle, path: String) -> Result<(), String> {
    let p = PathBuf::from(&path);
    if !p.exists() {
        return Err(format!("安装包不存在：{path}"));
    }
    crate::debug_log(&format!("update install {path}"));
    // 先让自己退出，2 秒后再拉安装器：否则安装包会因为 LanSend.exe 还被占用而复制失败
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        std::process::Command::new("cmd")
            .args([
                "/C",
                &format!("timeout /t 2 /nobreak >nul & start \"\" \"{path}\" /S"),
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    #[cfg(not(windows))]
    {
        std::process::Command::new(&p)
            .arg("/S")
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(300));
        app.exit(0);
    });
    Ok(())
}

/// 打开安装包所在目录
#[tauri::command]
pub fn cmd_open_update_dir(path: String) -> Result<(), String> {
    let p = PathBuf::from(&path);
    let dir = p.parent().map(|d| d.to_path_buf()).unwrap_or(p);
    std::process::Command::new("explorer")
        .arg(dir)
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(())
}
