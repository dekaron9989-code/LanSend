use serde::Serialize;
use sha2::{Digest, Sha256};
use std::path::PathBuf;
use std::time::Duration;
use tauri::{AppHandle, Emitter};

const REPO: &str = "dekaron9989-code/LanSend";
const API_BASE: &str = "https://api.github.com";
const UPDATE_DIR: &str = "LanSend-update";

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
    /// Lowercase hex SHA-256 published by GitHub for the selected asset.
    pub sha256: String,
    pub source: String,
    pub error: String,
}

fn client() -> reqwest::Client {
    reqwest::Client::builder()
        .user_agent("LanSend-Updater/1.7")
        .https_only(true)
        .connect_timeout(Duration::from_secs(8))
        .timeout(Duration::from_secs(30))
        .build()
        .expect("build update client")
}

fn ver_tuple(v: &str) -> (u64, u64, u64) {
    let clean = v.trim().trim_start_matches(['v', 'V']);
    let mut it = clean.split(['.', '-', '+']);
    let mut out = [0u64; 3];
    for slot in out.iter_mut() {
        *slot = it.next().and_then(|s| s.trim().parse::<u64>().ok()).unwrap_or(0);
    }
    (out[0], out[1], out[2])
}

fn is_newer(latest: &str, current: &str) -> bool {
    ver_tuple(latest) > ver_tuple(current)
}

fn allowed_download_host(host: &str) -> bool {
    matches!(
        host,
        "github.com" | "objects.githubusercontent.com" | "release-assets.githubusercontent.com"
    )
}

fn valid_asset_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 160
        && name.to_ascii_lowercase().ends_with(".exe")
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
        && !name.starts_with('.')
}

fn parse_sha256_digest(raw: &str) -> Option<String> {
    let hex = raw.trim().strip_prefix("sha256:")?;
    (hex.len() == 64 && hex.chars().all(|c| c.is_ascii_hexdigit())).then(|| hex.to_ascii_lowercase())
}

fn valid_sha256(raw: &str) -> bool {
    raw.len() == 64 && raw.chars().all(|c| c.is_ascii_hexdigit())
}

/// Query GitHub's official API and choose the newest stable release that has a
/// Windows x64 installer. Other platform-only releases are skipped safely.
pub async fn check(app: &AppHandle) -> UpdateInfo {
    let current = app.package_info().version.to_string();
    let mut info = UpdateInfo {
        current: current.clone(),
        ..Default::default()
    };
    let url = format!("{API_BASE}/repos/{REPO}/releases?per_page=30");
    let http = client();
    let resp = match http.get(&url).send().await {
        Ok(r) => r,
        Err(e) => {
            info.error = format!("检查更新失败：{e}");
            return info;
        }
    };
    if !resp.status().is_success() {
        info.error = format!("GitHub API 返回 {}", resp.status());
        return info;
    }
    let releases: serde_json::Value = match resp.json().await {
        Ok(v) => v,
        Err(e) => {
            info.error = format!("更新信息解析失败：{e}");
            return info;
        }
    };
    let mut best: Option<(String, String, String, String, u64, String)> = None;
    if let Some(list) = releases.as_array() {
        for release in list {
            if release.get("draft").and_then(|v| v.as_bool()).unwrap_or(false)
                || release.get("prerelease").and_then(|v| v.as_bool()).unwrap_or(false)
            {
                continue;
            }
            let tag = release.get("tag_name").and_then(|v| v.as_str()).unwrap_or("");
            let latest = tag.trim_start_matches(['v', 'V']);
            if latest.is_empty() || !is_newer(latest, &current) {
                continue;
            }
            let Some(assets) = release.get("assets").and_then(|v| v.as_array()) else { continue };
            let Some(asset) = assets.iter().find(|a| {
                a.get("name")
                    .and_then(|v| v.as_str())
                    .map(|n| n.to_ascii_lowercase().contains("x64-setup.exe"))
                    .unwrap_or(false)
            }) else {
                continue;
            };
            let Some(name) = asset.get("name").and_then(|v| v.as_str()) else { continue };
            let Some(asset_url) = asset.get("browser_download_url").and_then(|v| v.as_str()) else { continue };
            let Some(sha256) = asset.get("digest").and_then(|v| v.as_str()).and_then(parse_sha256_digest) else {
                continue;
            };
            if !valid_asset_name(name) || !asset_url.starts_with("https://github.com/") {
                continue;
            }
            let size = asset.get("size").and_then(|v| v.as_u64()).unwrap_or(0);
            let notes = release.get("body").and_then(|v| v.as_str()).unwrap_or("").to_string();
            let better = best
                .as_ref()
                .map(|(best_tag, ..)| ver_tuple(latest) > ver_tuple(best_tag))
                .unwrap_or(true);
            if better {
                best = Some((
                    latest.to_string(),
                    name.to_string(),
                    asset_url.to_string(),
                    sha256,
                    size,
                    notes,
                ));
            }
        }
    }
    info.source = API_BASE.to_string();
    match best {
        Some((latest, name, url, sha256, size, notes)) => {
            info.latest = latest;
            info.asset_name = name;
            info.asset_url = url;
            info.sha256 = sha256;
            info.size = size;
            info.notes = notes;
            info.has_update = true;
            info.error.clear();
        }
        None => {
            info.latest = current;
            info.has_update = false;
        }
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

fn update_dir() -> PathBuf {
    std::env::temp_dir().join(UPDATE_DIR)
}

fn validated_update_path(path: &str) -> Result<PathBuf, String> {
    let dir = update_dir();
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let canonical_dir = std::fs::canonicalize(&dir).map_err(|e| e.to_string())?;
    let candidate = std::fs::canonicalize(path).map_err(|_| "安装包不存在".to_string())?;
    if !candidate.starts_with(&canonical_dir) {
        return Err("拒绝访问更新目录之外的路径".to_string());
    }
    let name = candidate
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_default();
    if !valid_asset_name(&name) {
        return Err("更新包文件名不合法".to_string());
    }
    Ok(candidate)
}

/// Download the GitHub release asset over verified TLS, enforce the GitHub
/// SHA-256 digest, and return the path inside the dedicated update directory.
#[tauri::command]
pub async fn cmd_download_update(
    app: AppHandle,
    url: String,
    name: String,
    sha256: String,
) -> Result<String, String> {
    use futures_util::StreamExt;
    use tokio::io::AsyncWriteExt;

    let name = name.trim().to_string();
    if !valid_asset_name(&name) {
        return Err("更新包文件名不合法".to_string());
    }
    if !valid_sha256(&sha256) {
        return Err("更新包缺少有效的 SHA-256 摘要，已拒绝下载".to_string());
    }
    let parsed = reqwest::Url::parse(&url).map_err(|e| format!("更新地址无效：{e}"))?;
    if parsed.scheme() != "https" || !parsed.host_str().map(allowed_download_host).unwrap_or(false) {
        return Err("只允许从 GitHub 官方 HTTPS 域名下载更新".to_string());
    }
    let dir = update_dir();
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let target = dir.join(&name);
    let redirects = reqwest::redirect::Policy::custom(|attempt| {
        if attempt.url().scheme() == "https"
            && attempt.url().host_str().map(allowed_download_host).unwrap_or(false)
        {
            attempt.follow()
        } else {
            attempt.error("redirect host is not allowed")
        }
    });
    let http = reqwest::Client::builder()
        .user_agent("LanSend-Updater/1.7")
        .https_only(true)
        .redirect(redirects)
        .connect_timeout(Duration::from_secs(8))
        .timeout(Duration::from_secs(15 * 60))
        .build()
        .map_err(|e| e.to_string())?;
    let resp = http.get(&url).send().await.map_err(|e| format!("下载失败：{e}"))?;
    if !resp.status().is_success() {
        return Err(format!("下载失败：HTTP {}", resp.status()));
    }
    let total = resp.content_length().unwrap_or(0);
    let mut file = tokio::fs::File::create(&target).await.map_err(|e| e.to_string())?;
    let mut hasher = Sha256::new();
    let mut received: u64 = 0;
    let mut last_emit = std::time::Instant::now();
    let mut stream = resp.bytes_stream();
    let mut broken: Option<String> = None;
    while let Some(chunk) = stream.next().await {
        match chunk {
            Ok(bytes) => {
                file.write_all(&bytes).await.map_err(|e| e.to_string())?;
                hasher.update(&bytes);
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
                broken = Some(e.to_string());
                break;
            }
        }
    }
    let _ = file.flush().await;
    let _ = file.sync_all().await;
    drop(file);
    if let Some(err) = broken {
        let _ = tokio::fs::remove_file(&target).await;
        return Err(format!("下载中断：{err}"));
    }
    if total > 0 && received != total {
        let _ = tokio::fs::remove_file(&target).await;
        return Err(format!("下载不完整：收到 {received}/{total} 字节"));
    }
    let actual = hex::encode(hasher.finalize());
    if !actual.eq_ignore_ascii_case(sha256.trim()) {
        let _ = tokio::fs::remove_file(&target).await;
        return Err("更新包 SHA-256 校验失败，已删除".to_string());
    }
    let _ = app.emit(
        "update-progress",
        serde_json::json!({ "received": received, "total": total.max(received) }),
    );
    crate::debug_log(&format!("update downloaded {received} bytes -> {target:?}"));
    Ok(target.to_string_lossy().to_string())
}

/// Launch a verified installer from the dedicated update directory and exit.
#[tauri::command]
pub fn cmd_install_update(app: AppHandle, path: String) -> Result<(), String> {
    let candidate = validated_update_path(&path)?;
    let path = candidate.to_string_lossy().to_string();
    crate::debug_log(&format!("update install {path}"));
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        // `path` is canonical, inside %TEMP%\LanSend-update and limited to
        // ASCII [A-Za-z0-9._-], so quoting it in this delayed-start helper is safe.
        std::process::Command::new("cmd")
            .args([
                "/C",
                &format!("timeout /t 2 /nobreak >nul & start \"\" /wait \"{path}\" /S"),
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    #[cfg(not(windows))]
    {
        std::process::Command::new(&candidate)
            .arg("/S")
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(300));
        crate::flush_and_exit(&app);
    });
    Ok(())
}

#[tauri::command]
pub fn cmd_open_update_dir(path: String) -> Result<(), String> {
    let candidate = validated_update_path(&path)?;
    let dir = candidate.parent().map(|d| d.to_path_buf()).unwrap_or_else(update_dir);
    std::process::Command::new("explorer")
        .arg(dir)
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn versions_compare_numerically() {
        assert!(is_newer("1.10.0", "1.9.9"));
        assert!(!is_newer("1.7.0", "1.7.0"));
    }

    #[test]
    fn rejects_traversal_and_non_installers() {
        assert!(!valid_asset_name("..\\..\\Startup\\evil.exe"));
        assert!(!valid_asset_name("LanSend Setup.exe"));
        assert!(!valid_asset_name("payload.dll"));
        assert!(valid_asset_name("LanSend_1.8.0_x64-setup.exe"));
    }

    #[test]
    fn only_github_https_hosts_are_allowed() {
        assert!(allowed_download_host("github.com"));
        assert!(allowed_download_host("objects.githubusercontent.com"));
        assert!(!allowed_download_host("gh-proxy.com"));
        assert_eq!(parse_sha256_digest(&format!("sha256:{}", "a".repeat(64))), Some("a".repeat(64)));
        assert!(parse_sha256_digest("md5:abc").is_none());
    }
}
