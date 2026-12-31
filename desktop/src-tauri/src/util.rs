use std::collections::HashSet;
use std::io::{Read, Write};
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// Free bytes available to the current user on the volume containing `path`.
/// `None` means the platform or path could not be queried; callers must not
/// turn that into a false "disk full" rejection.
#[cfg(windows)]
pub fn available_space(path: &Path) -> Option<u64> {
    use std::os::windows::ffi::OsStrExt;
    #[link(name = "kernel32")]
    extern "system" {
        fn GetDiskFreeSpaceExW(
            directory: *const u16,
            free_to_caller: *mut u64,
            total: *mut u64,
            total_free: *mut u64,
        ) -> i32;
    }
    let wide: Vec<u16> = path.as_os_str().encode_wide().chain(std::iter::once(0)).collect();
    let mut free = 0u64;
    let ok = unsafe { GetDiskFreeSpaceExW(wide.as_ptr(), &mut free, std::ptr::null_mut(), std::ptr::null_mut()) };
    (ok != 0).then_some(free)
}

#[cfg(not(windows))]
pub fn available_space(_path: &Path) -> Option<u64> {
    None
}

/// An oversized transfer must leave enough headroom for the filesystem's
/// metadata and the atomic finalisation path (a tiny reserve prevents a
/// transfer from consuming the last bytes needed by other apps).
pub fn disk_reserve_bytes() -> u64 {
    64 * 1024 * 1024
}

pub fn disk_shortfall(needed: u64, available: u64) -> Option<u64> {
    let wanted = needed.saturating_add(disk_reserve_bytes());
    (available < wanted).then(|| wanted.saturating_sub(available))
}

/// 本地时间的 HHMM，用来给临时导出的文本文件起名。
pub fn clock_hhmm() -> String {
    let secs = (now_ms() / 1000) as u32;
    // 东八区
    let local = (secs + 8 * 3600) % 86400;
    format!("{:02}{:02}", local / 3600, (local % 3600) / 60)
}

pub fn local_ips() -> Vec<String> {
    let mut out = Vec::new();
    if let Ok(list) = local_ip_address::list_afinet_netifas() {
        for (_, ip) in list {
            if let std::net::IpAddr::V4(v4) = ip {
                if !v4.is_loopback() && !v4.is_link_local() && !v4.is_unspecified() {
                    let s = v4.to_string();
                    if !out.contains(&s) {
                        out.push(s);
                    }
                }
            }
        }
    }
    out
}

pub fn primary_ip() -> String {
    local_ips()
        .into_iter()
        .next()
        .unwrap_or_else(|| "127.0.0.1".to_string())
}

pub fn human_size(n: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    let mut size = n as f64;
    let mut i = 0;
    while size >= 1024.0 && i < UNITS.len() - 1 {
        size /= 1024.0;
        i += 1;
    }
    if i == 0 {
        format!("{} {}", n, UNITS[0])
    } else {
        format!("{:.1} {}", size, UNITS[i])
    }
}

#[cfg(test)]
mod disk_space_tests {
    use super::*;

    #[test]
    fn reserve_is_inclusive_and_saturates() {
        let reserve = disk_reserve_bytes();
        assert_eq!(disk_shortfall(100, 100 + reserve), None);
        assert_eq!(disk_shortfall(100, 99 + reserve), Some(1));
        // This is the bytes missing to fit the resumed remainder plus headroom.
        assert_eq!(disk_shortfall(10_000, 1_000), Some(10_000 + reserve - 1_000));
        assert_eq!(disk_shortfall(u64::MAX, 0), Some(u64::MAX));
        assert_eq!(disk_shortfall(0, 0), Some(reserve));
    }

    #[cfg(windows)]
    #[test]
    fn queries_current_volume_and_ignores_missing_path() {
        let free = available_space(&std::env::temp_dir()).expect("system temp volume should be queryable");
        let missing = std::env::temp_dir().join("linsend-no-such-volume-for-space-query");
        assert_eq!(available_space(&missing), None);
        assert!(free > 0);
    }
}

pub fn rand_hex(bytes: usize) -> String {
    use rand::RngCore;
    let mut buf = vec![0u8; bytes];
    rand::thread_rng().fill_bytes(&mut buf);
    hex::encode(buf)
}

/// 6 位数字连接码（避开全 0/全 9）
pub fn rand_digits(n: usize) -> String {
    use rand::Rng;
    let mut rng = rand::thread_rng();
    (0..n).map(|_| char::from(b'0' + rng.gen_range(0..10))).collect()
}

pub fn sha256_file(path: &Path) -> std::io::Result<String> {
    let mut file = std::fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 256 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

pub fn device_model() -> String {
    let host = hostname::get()
        .ok()
        .and_then(|h| h.into_string().ok())
        .unwrap_or_else(|| "Windows PC".to_string());
    host
}

pub fn default_download_dir() -> String {
    let base = dirs::download_dir()
        .or_else(|| dirs::home_dir())
        .unwrap_or_else(|| Path::new(".").to_path_buf());
    base.join("LinSend").to_string_lossy().to_string()
}

/// Turn a protocol file name (may contain sub folders) into a safe relative path.
pub fn safe_rel(name: &str) -> std::path::PathBuf {
    let mut out = std::path::PathBuf::new();
    for seg in name.split(['/', '\\']) {
        let seg = seg.trim();
        if seg.is_empty() || seg == "." || seg == ".." {
            continue;
        }
        out.push(sanitize_file_name(seg));
    }
    if out.as_os_str().is_empty() {
        out.push("file");
    }
    out
}

/// Make a unique path for `rel` inside `dir`, appending " (1)" style suffixes to the file stem.
pub fn unique_in(dir: &Path, rel: &Path) -> std::path::PathBuf {
    let name = rel
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| "file".into());
    let parent = rel.parent().map(|p| p.to_path_buf()).unwrap_or_default();
    let full_dir = dir.join(&parent);
    let _ = std::fs::create_dir_all(&full_dir);

    let mut candidate = full_dir.join(&name);
    if !candidate.exists() {
        return candidate;
    }
    let stem = rel
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "file".into());
    let ext = rel
        .extension()
        .map(|s| format!(".{}", s.to_string_lossy()))
        .unwrap_or_default();
    for i in 1..10000 {
        candidate = full_dir.join(format!("{} ({}){}", stem, i, ext));
        if !candidate.exists() {
            return candidate;
        }
    }
    full_dir.join(format!("{}-{}{}", stem, rand_hex(4), ext))
}

/// Like [`unique_in`], but also avoids paths reserved by another in-flight session.
pub fn unique_unreserved_in(dir: &Path, rel: &Path, reserved: &HashSet<std::path::PathBuf>) -> std::path::PathBuf {
    let name = rel
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| "file".into());
    let parent = rel.parent().map(|p| p.to_path_buf()).unwrap_or_default();
    let full_dir = dir.join(&parent);
    let _ = std::fs::create_dir_all(&full_dir);

    let stem = rel
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "file".into());
    let ext = rel
        .extension()
        .map(|s| format!(".{}", s.to_string_lossy()))
        .unwrap_or_default();
    for i in 0..10000 {
        let candidate = if i == 0 {
            full_dir.join(&name)
        } else {
            full_dir.join(format!("{} ({}){}", stem, i, ext))
        };
        if !candidate.exists() && !reserved.contains(&candidate) {
            return candidate;
        }
    }
    loop {
        let candidate = full_dir.join(format!("{}-{}{}", stem, rand_hex(8), ext));
        if !candidate.exists() && !reserved.contains(&candidate) {
            return candidate;
        }
    }
}

/// Make a unique file name inside `dir`, appending " (1)" style suffixes.
pub fn unique_path(dir: &Path, name: &str) -> std::path::PathBuf {
    let mut candidate = dir.join(name);
    if !candidate.exists() {
        return candidate;
    }
    let path = Path::new(name);
    let stem = path
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "file".into());
    let ext = path
        .extension()
        .map(|s| format!(".{}", s.to_string_lossy()))
        .unwrap_or_default();
    for i in 1..10000 {
        candidate = dir.join(format!("{} ({}){}", stem, i, ext));
        if !candidate.exists() {
            return candidate;
        }
    }
    dir.join(format!("{}-{}{}", stem, rand_hex(4), ext))
}

pub fn sanitize_file_name(name: &str) -> String {
    let base = name
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or("file")
        .trim()
        .to_string();
    let mut cleaned: String = base
        .chars()
        .map(|c| match c {
            '<' | '>' | ':' | '"' | '|' | '?' | '*' | '\0' => '_',
            c => c,
        })
        .collect();
    // Windows silently strips trailing dots/spaces and reserves device names.
    while cleaned.ends_with('.') || cleaned.ends_with(' ') {
        cleaned.pop();
    }
    if cleaned.is_empty() || cleaned == "." || cleaned == ".." {
        "file".to_string()
    } else {
        let stem = cleaned.split('.').next().unwrap_or("").to_ascii_uppercase();
        let reserved = matches!(stem.as_str(), "CON" | "PRN" | "AUX" | "NUL")
            || (stem.len() == 4
                && (stem.starts_with("COM") || stem.starts_with("LPT"))
                && stem.as_bytes()[3].is_ascii_digit());
        if reserved {
            format!("_{cleaned}")
        } else {
            cleaned
        }
    }
}

/// Write a file without leaving a half-written destination after a crash.
pub fn write_atomic(path: &Path, data: &[u8]) -> std::io::Result<()> {
    let parent = path.parent().unwrap_or_else(|| Path::new("."));
    std::fs::create_dir_all(parent)?;
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_else(|| "file".to_string());
    let tmp = parent.join(format!(".{name}.tmp-{}", rand_hex(6)));
    {
        let mut file = std::fs::OpenOptions::new().write(true).create_new(true).open(&tmp)?;
        file.write_all(data)?;
        file.sync_all()?;
    }
    #[cfg(windows)]
    {
        use std::os::windows::ffi::OsStrExt;
        #[link(name = "kernel32")]
        extern "system" {
            fn MoveFileExW(existing: *const u16, new: *const u16, flags: u32) -> i32;
        }
        const MOVEFILE_REPLACE_EXISTING: u32 = 0x1;
        const MOVEFILE_WRITE_THROUGH: u32 = 0x8;
        let from: Vec<u16> = tmp.as_os_str().encode_wide().chain(std::iter::once(0)).collect();
        let to: Vec<u16> = path.as_os_str().encode_wide().chain(std::iter::once(0)).collect();
        let ok = unsafe {
            MoveFileExW(
                from.as_ptr(),
                to.as_ptr(),
                MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH,
            )
        };
        if ok == 0 {
            let err = std::io::Error::last_os_error();
            let _ = std::fs::remove_file(&tmp);
            return Err(err);
        }
        Ok(())
    }
    #[cfg(not(windows))]
    {
        if let Err(err) = std::fs::rename(&tmp, path) {
            let _ = std::fs::remove_file(&tmp);
            return Err(err);
        }
        Ok(())
    }
}
