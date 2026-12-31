#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod api;
mod client;
mod clipboard;
mod discovery;
mod model;
mod state;
mod tls;
mod update;
mod util;

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use tauri::{AppHandle, Manager, State};

use model::*;
use state::AppState;

/// 单实例：用命名互斥量判断是否已有同名实例在跑。
/// 已有实例时把它的窗口拉到前台，然后本进程直接退出（返回 false）。
#[cfg(windows)]
fn claim_single_instance() -> bool {
    use std::ffi::c_void;
    extern "system" {
        fn CreateMutexW(attrs: *const c_void, initial: i32, name: *const u16) -> isize;
        fn GetLastError() -> u32;
        fn FindWindowW(class: *const u16, title: *const u16) -> isize;
        fn ShowWindow(h: isize, cmd: i32) -> i32;
        fn SetForegroundWindow(h: isize) -> i32;
    }
    const ERROR_ALREADY_EXISTS: u32 = 183;
    let name: Vec<u16> = "Global\\LanSend-SingleInstance-Mutex\0".encode_utf16().collect();
    // 句柄故意不释放：进程活着就一直占着这个名字
    let handle = unsafe { CreateMutexW(std::ptr::null(), 0, name.as_ptr()) };
    if handle == 0 {
        return true; // 建不出来就别拦着人用
    }
    let last = unsafe { GetLastError() };
    if last != ERROR_ALREADY_EXISTS {
        return true;
    }
    // 已有实例：把它的窗口抬起来
    let title: Vec<u16> = "LanSend · 局域网传输\0".encode_utf16().collect();
    let hwnd = unsafe { FindWindowW(std::ptr::null(), title.as_ptr()) };
    if hwnd != 0 {
        unsafe {
            ShowWindow(hwnd, 9); // SW_RESTORE
            SetForegroundWindow(hwnd);
        }
    }
    false
}

#[cfg(not(windows))]
fn claim_single_instance() -> bool {
    true
}

fn main() {
    // 只允许开一个：重复双击先唤起已开的那个窗口，再退出本进程
    if !claim_single_instance() {
        return;
    }
    let _ = rustls::crypto::ring::default_provider().install_default();
    // 调试入口：linsend.exe --probe <ip:port> <数据目录>，把探测结果写到 %TEMP%\linsend-probe.txt
    let argv: Vec<String> = std::env::args().collect();
    if let Some(i) = argv.iter().position(|a| a == "--probe") {
        probe_to_file(&argv, i);
        return;
    }
    // 让 Windows 通知（toast）显示成「邻传 LinSend」而不是宿主进程名
    winshell::set_app_id("com.linsend.desktop");
    debug_log("main start");    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_notification::init())
        .setup(|app| {
            let handle = app.handle().clone();
            let (state, listener) = tauri::async_runtime::block_on(bootstrap(handle))?;
            debug_log("bootstrap done");
            // 为出站请求装载本机自签证书：双方都要求 mTLS，并固定对端证书指纹。
            load_client_identity(&state.data_dir);
            app.manage(state.clone());
            // 恢复「窗口置顶」的运行态
            let always_on_top = tauri::async_runtime::block_on(state.settings_snapshot()).always_on_top;
            let start_hidden = std::env::args().any(|arg| arg == "--hidden");
            if let Some(w) = app.get_webview_window("main") {
                let _ = w.set_always_on_top(always_on_top);
                if !start_hidden {
                    let _ = w.show();
                    let _ = w.set_focus();
                }
            }
            let bg = state.clone();
            tauri::async_runtime::spawn(async move {
                debug_log("service task start");
                let tls_config = match tls::ensure_cert(&state.data_dir) {
                    Ok((cfg, fp)) => {
                        debug_log(&format!("tls ok, fp={}", &fp[..12.min(fp.len())]));
                        cfg
                    }
                    Err(e) => {
                        debug_log(&format!("tls failed: {e}"));
                        return;
                    }
                };
                let listener = match tokio::net::TcpListener::from_std(listener) {
                    Ok(l) => l,
                    Err(e) => {
                        debug_log(&format!("listener adopt failed: {e}"));
                        return;
                    }
                };
                tokio::spawn(api::serve(state.clone(), listener, tls_config));
                debug_log("http server spawned");
                discovery::run(state.clone()).await;
                debug_log("discovery started");
                // 剪贴板同步已下线（v1.2）：不再轮询系统剪贴板，改为「复制文件 → Ctrl+V 发送」
            });
            setup_tray(app)?;
            tauri::async_runtime::spawn(network_watchdog(bg.clone()));
            tauri::async_runtime::spawn(auto_resume_supervisor(bg));
            Ok(())
        })
        .on_window_event(|window, event| {
            // The title-bar close button minimizes to the tray. Files keep
            // listening for incoming transfers; the explicit tray "quit"
            // action remains the only path that exits the process.
            if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                api.prevent_close();
                let _ = window.hide();
                // Hiding inside CloseRequested can race the native non-client
                // close activation and occasionally leave the HWND visible.
                // Re-assert hide on the next main-thread turn, including the
                // Win32 SW_HIDE call, after Tauri has finished preventing close.
                let win = window.clone();
                let hint_app = window.app_handle().clone();
                let queued = window.run_on_main_thread(move || {
                    let r = win.hide();
                    #[cfg(target_os = "windows")]
                    if let Ok(hwnd) = win.hwnd() {
                        winshell::force_hide(hwnd.0 as isize);
                    }
                    debug_log(&format!("window close requested -> minimized to tray (confirmed hide={r:?})"));
                    // Notify only after hiding is confirmed, so notification
                    // delivery can never delay or prevent hiding the window.
                    notify_tray_hint_once(&hint_app);
                });
                if let Err(e) = queued {
                    debug_log(&format!("window close deferred hide queue failed: {e}"));
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            cmd_snapshot,
            cmd_js_error,
            cmd_send_text,
            cmd_send_files,
            cmd_cancel_send,
            cmd_answer_request,
            cmd_connect,
            cmd_set_alias,
            cmd_set_download_dir,
            cmd_set_auto_accept,
            cmd_set_auto_accept_favorites,
            cmd_set_pin,
            cmd_copy_text,
            cmd_clear_chat,
            cmd_remove_device,
            cmd_delete_transfer_file,
            cmd_clear_transfer_history,
            cmd_open_path,
            cmd_reveal_path,
            cmd_refresh,
            cmd_list_partials,
            cmd_delete_partial,
            cmd_clear_partials,
            cmd_clip_history,
            cmd_reset_defaults,
            cmd_set_titlebar,
            cmd_window_action,
            cmd_clipboard_files,
            cmd_retry_send,
            cmd_scan,
            cmd_scan_stop,
            cmd_diagnose,
            cmd_connect_code,
            cmd_toggle_favorite,
            cmd_set_always_on_top,
            cmd_set_autostart,
            cmd_regenerate_code,
            cmd_set_checksums,
            cmd_set_check_update,
            update::cmd_check_update,
            update::cmd_download_update,
            update::cmd_install_update,
            update::cmd_open_update_dir,
        ])
        .run(tauri::generate_context!())
        .expect("error while running LanSend");
}

/* ------------------------------------------------------------------ 托盘 */

/// 仅用于本机排障：`LinSend.exe --probe 192.168.4.190:53317 "C:\...\Roaming\com.linsend.desktop\LinSend"`
/// 结果写到 %TEMP%\linsend-probe.txt，供命令行/CI 校验出站 HTTPS（双向 TLS）是否打通。
fn probe_to_file(argv: &[String], i: usize) {
    let target = argv.get(i + 1).cloned().unwrap_or_default();
    let dir = argv.get(i + 2).cloned().unwrap_or_default();
    let mut lines = vec![format!("target={target}"), format!("dir={dir}")];
    if !dir.is_empty() {
        let d = std::path::PathBuf::from(&dir);
        load_client_identity(&d);
        lines.push("identity=loaded".to_string());
    }
    let (host, port) = match target.rsplit_once(':') {
        Some((h, p)) => (h.to_string(), p.parse::<u16>().unwrap_or(discovery::DISCOVERY_PORT)),
        None => (target.clone(), discovery::DISCOVERY_PORT),
    };
    match tokio::runtime::Builder::new_current_thread().enable_all().build() {
        Ok(rt) => match rt.block_on(client::probe(&host, port)) {
            Ok((info, proto)) => lines.push(format!(
                "OK proto={} alias={} model={} fingerprint={} ext_ping=n/a",
                proto, info.alias, info.device_model, info.fingerprint
            )),
            Err(e) => lines.push(format!("ERR {e}")),
        },
        Err(e) => lines.push(format!("ERR runtime {e}")),
    }
    let out = std::env::temp_dir().join("linsend-probe.txt");
    let _ = std::fs::write(&out, lines.join("\n"));
}

fn load_client_identity(dir: &Path) {
    if tls::ensure_cert(dir).is_err() {
        return;
    }
    let cert = std::fs::read(dir.join("cert.der"));
    let key = std::fs::read(dir.join("key.der"));
    if let (Ok(cert), Ok(key)) = (cert, key) {
        client::set_identity(cert, key);
        debug_log("client identity loaded");
    }
}

fn setup_tray(app: &tauri::App) -> tauri::Result<()> {
    use tauri::menu::{Menu, MenuItem};
    use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};

    let show = MenuItem::with_id(app, "show", "显示主窗口", true, None::<&str>)?;
    let refresh = MenuItem::with_id(app, "refresh", "刷新附近设备", true, None::<&str>)?;
    let downloads = MenuItem::with_id(app, "downloads", "打开接收文件夹", true, None::<&str>)?;
    let quit = MenuItem::with_id(app, "quit", "退出 LanSend", true, None::<&str>)?;
    let menu = Menu::with_items(app, &[&show, &refresh, &downloads, &quit])?;

    let mut builder = TrayIconBuilder::with_id("linsend-tray")
        .tooltip("LanSend · 局域网互传")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| {
            debug_log(&format!("tray menu: {}", event.id.as_ref()));
            match event.id.as_ref() {
                "show" => show_main(app),
                "refresh" => {
                    if let Some(st) = app.try_state::<Arc<AppState>>() {
                        tauri::async_runtime::spawn(refresh_now(st.inner().clone()));
                    }
                }
                "downloads" => {
                    use tauri_plugin_opener::OpenerExt;
                    if let Some(st) = app.try_state::<Arc<AppState>>() {
                        let dir = tauri::async_runtime::block_on(st.settings.read()).download_dir.clone();
                        let _ = std::fs::create_dir_all(&dir);
                        let _ = app.opener().open_path(dir, None::<&str>);
                    }
                }
                "quit" => request_exit(app),
                _ => {}
            }
        })
        .on_tray_icon_event(|tray, event| {
            debug_log(&format!("tray event: {event:?}"));
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                show_main(tray.app_handle());
            }
        });
    if let Some(icon) = app.default_window_icon() {
        builder = builder.icon(icon.clone());
    }
    builder.build(app)?;
    Ok(())
}

/// Explain tray behaviour once per data directory after the first close.
/// Never let notification permission or delivery problems affect hiding.
fn notify_tray_hint_once(app: &AppHandle) {
    use tauri_plugin_notification::NotificationExt;
    let Some(state) = app.try_state::<Arc<AppState>>() else { return };
    let marker = state.data_dir.join(".tray-hint-shown-v1");
    if marker.exists() {
        return;
    }
    let shown = app
        .notification()
        .builder()
        .title("LanSend 仍在托盘运行")
        .body("已最小化到托盘，后台继续接收文件。点击托盘图标恢复窗口，右键托盘可退出。")
        .show();
    match shown {
        Ok(()) => {
            if let Err(e) = std::fs::write(&marker, b"1") {
                debug_log(&format!("tray hint marker write failed: {e}"));
            }
            debug_log("first tray hint shown");
        }
        Err(e) => debug_log(&format!("tray hint notification failed: {e}")),
    }
}

/// Flush debounced state before terminating, so the last messages/settings are
/// not lost when the user quits from the tray.
pub(crate) fn flush_and_exit(app: &AppHandle) {
    if let Some(state) = app.try_state::<Arc<AppState>>() {
        let st = state.inner().clone();
        tauri::async_runtime::block_on(async {
            st.save_settings().await;
            st.save_history_now().await;
            st.save_devices_now().await;
        });
    }
    app.exit(0);
}

static EXIT_STARTED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

fn begin_exit(flag: &std::sync::atomic::AtomicBool) -> bool {
    flag.compare_exchange(
        false,
        true,
        std::sync::atomic::Ordering::SeqCst,
        std::sync::atomic::Ordering::SeqCst,
    )
    .is_ok()
}

/// Non-blocking, idempotent exit used by the window close button and tray Quit.
/// State flushing runs off the event-loop thread with a bounded wait; a hard
/// process watchdog guarantees the app cannot remain hidden with no way to exit.
fn request_exit(app: &AppHandle) {
    if !begin_exit(&EXIT_STARTED) {
        debug_log("exit already in progress");
        return;
    }
    debug_log("exit requested");
    let handle = app.clone();
    std::thread::spawn(move || {
        tauri::async_runtime::block_on(async move {
            if let Some(state) = handle.try_state::<Arc<AppState>>() {
                let st = state.inner().clone();
                let saved = tokio::time::timeout(
                    std::time::Duration::from_secs(2),
                    async {
                        st.save_settings().await;
                        st.save_history_now().await;
                        st.save_devices_now().await;
                    },
                )
                .await;
                debug_log(if saved.is_ok() { "exit state saved" } else { "exit save timed out" });
            }
            debug_log("exit now");
            handle.exit(0);
            tokio::time::sleep(std::time::Duration::from_millis(500)).await;
            // If the runtime is stuck in a native teardown callback, do not leave
            // a hidden process behind. State was already flushed above.
            debug_log("exit watchdog fired");
            std::process::exit(0);
        });
    });
}

#[cfg(test)]
mod exit_tests {
    use super::*;

    #[test]
    fn exit_transition_only_starts_once() {
        let flag = std::sync::atomic::AtomicBool::new(false);
        assert!(begin_exit(&flag));
        assert!(!begin_exit(&flag));
        assert!(!begin_exit(&flag));
    }

    #[test]
    fn resume_backoff_is_bounded_and_grows() {
        let seconds: Vec<u64> = (0..10).map(|n| resume_backoff(n).as_secs()).collect();
        assert_eq!(seconds, vec![5, 10, 20, 40, 60, 60, 60, 60, 60, 60]);
    }

    #[test]
    fn only_transient_transport_errors_are_auto_resume_eligible() {
        for text in [
            "上次传输被中断",
            "对方忙碌中，请稍后再试",
            "网络连接中断，将自动续传",
            "error sending request for url (https://192.168.1.2:53317)",
        ] {
            assert!(retryable_transfer_error(text), "{text}");
        }
        for text in [
            "",
            "接收端磁盘空间不足，请释放空间后重试（已保留断点）",
            "需要 PIN 码：对方开启了接收保护",
            "文件校验失败：对端 SHA-256 与本地不一致",
            "对方拒绝接收",
            "超出接收端限制",
            "源文件已经不在了: a.bin",
            "传输失败 (401 Unauthorized)",
        ] {
            assert!(!retryable_transfer_error(text), "{text}");
        }
        assert_eq!(normalize_transfer_error("connection reset by peer"), "网络连接中断，将自动续传");
        assert!(!normalize_transfer_error("peer refused: policy").contains("自动续传"));
        assert!(normalize_transfer_error("需要 PIN").contains("PIN"));
    }
}

fn show_main(app: &AppHandle) {
    match app.get_webview_window("main") {
        Some(w) => {
            debug_log("show_main: window found");
            let r1 = w.show();
            let r2 = w.unminimize();
            let r3 = w.set_focus();
            debug_log(&format!("show_main: show={r1:?} unmin={r2:?} focus={r3:?}"));
        }
        None => debug_log("show_main: window NOT found"),
    }
}

/// 新的数据目录：`%APPDATA%\LanSend`。
///
/// 故意不用 `app_config_dir()`（= `%APPDATA%\com.linsend.desktop`）：Tauri 的 NSIS
/// 卸载/升级脚本会整目录删掉 `$APPDATA\<identifier>`，于是每次装新版本都会把聊天
/// 记录、设置和**证书指纹**一起删掉——指纹变了，手机端会把电脑当成另一台设备。
fn data_root(app: &AppHandle) -> PathBuf {
    app.path()
        .app_config_dir()
        .ok()
        .and_then(|p| p.parent().map(|x| x.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."))
        .join("LanSend")
}

/// 首次启动新版时，把老目录（`%APPDATA%\com.linsend.desktop\LinSend`）里的证书、
/// 设置与聊天记录搬过来，保证升级后身份和记录都不变。
fn migrate_old_data_dir(app: &AppHandle, new_dir: &Path) {
    let has_new = new_dir.join("cert.der").exists() || new_dir.join("settings.json").exists();
    if has_new {
        return;
    }
    let Ok(old_base) = app.path().app_config_dir() else {
        return;
    };
    let old_dir = old_base.join("LinSend");
    if !(old_dir.join("cert.der").exists() || old_dir.join("settings.json").exists()) {
        return;
    }
    let _ = std::fs::create_dir_all(new_dir);
    for name in ["cert.der", "key.der", "settings.json", "messages.json"] {
        let from = old_dir.join(name);
        if from.exists() {
            let _ = std::fs::copy(&from, new_dir.join(name));
        }
    }
    debug_log(&format!(
        "data dir migrated {} -> {}",
        old_dir.display(),
        new_dir.display()
    ));
}

async fn bootstrap(
    app: AppHandle,
) -> Result<(Arc<AppState>, std::net::TcpListener), Box<dyn std::error::Error>> {
    let data_dir = data_root(&app).join("LinSend");
    migrate_old_data_dir(&app, &data_dir);
    std::fs::create_dir_all(&data_dir)?;

    let mut settings = load_settings(&data_dir);
    // 本机身份必须等于自己的证书指纹：LocalSend 1.19+ 在双向 TLS 下会把请求里的
    // info.fingerprint 和客户端证书的 SHA-256 指纹比对，不一致直接 403
    // （"Fingerprint does not match the client certificate"）。
    // 早先这里是个随机 uuid，导致安卓端把桌面端发什么都当「拒绝接收」。
    if let Ok((_, fp)) = tls::ensure_cert(&data_dir) {
        let fp = fp.to_ascii_uppercase();
        if settings.fingerprint != fp {
            settings.fingerprint = fp;
        }
    } else if settings.fingerprint.trim().is_empty() {
        settings.fingerprint = uuid::Uuid::new_v4().to_string();
    }
    if settings.alias.trim().is_empty() {
        settings.alias = util::device_model();
    }
    if settings.download_dir.trim().is_empty() {
        settings.download_dir = util::default_download_dir();
    }
    if settings.port == 0 {
        settings.port = discovery::DISCOVERY_PORT;
    }
    if settings.code.trim().len() != 6 {
        settings.code = util::rand_digits(6);
    }
    let _ = std::fs::create_dir_all(&settings.download_dir);
    save_settings_file(&data_dir, &settings);

    // Bind the HTTPS listener; fall back to the next ports when 53317 is taken.
    // NOTE: bound as a std listener so it can be adopted by the runtime that will poll it.
    let mut listener = None;
    let mut bound_port = settings.port;
    for offset in 0..12u16 {
        let port = settings.port.saturating_add(offset);
        match std::net::TcpListener::bind(("0.0.0.0", port)) {
            Ok(l) => {
                let _ = l.set_nonblocking(true);
                listener = Some(l);
                bound_port = port;
                break;
            }
            Err(_) => continue,
        }
    }
    let listener = listener.ok_or("没有可用端口")?;

    let info = Info {
        alias: settings.alias.clone(),
        version: PROTOCOL_VERSION.to_string(),
        device_model: util::device_model(),
        device_type: DEVICE_TYPE.to_string(),
        fingerprint: settings.fingerprint.clone(),
        port: bound_port,
        protocol: "https".to_string(),
        download: false,
        announce: None,
        lscode: Some(settings.code.clone()),
    };

    let state = AppState::new(app.clone(), data_dir, settings, info);
    // 读回上次的聊天记录（P0 消息落盘）
    state.load_history().await;
    // 已知设备也读回来：对方离线时列表里仍然有它（显示为「离线」），
    // 不会因为本机重开软件就「看不到这台终端」。
    state.load_devices().await;
    Ok((state, listener))
}

fn load_settings(dir: &Path) -> Settings {
    let path = dir.join("settings.json");
    if let Ok(text) = std::fs::read_to_string(path) {
        if let Ok(mut s) = serde_json::from_str::<Settings>(&text) {
            if s.port == 0 {
                s.port = discovery::DISCOVERY_PORT;
            }
            if s.download_dir.is_empty() {
                s.download_dir = util::default_download_dir();
            }
            s.alias = if s.alias.trim().is_empty() {
                util::device_model()
            } else {
                s.alias
            };
            return s;
        }
    }
    Settings {
        alias: util::device_model(),
        port: discovery::DISCOVERY_PORT,
        download_dir: util::default_download_dir(),
        clipboard_sync: false,
        auto_accept: false,
        auto_accept_favorites: false,
        pin: String::new(),
        fingerprint: uuid::Uuid::new_v4().to_string(),
        favorites: Vec::new(),
        code: util::rand_digits(6),
        always_on_top: false,
        auto_start: false,
        checksums: true,
        check_update: true,
    }
}

fn save_settings_file(dir: &Path, settings: &Settings) {
    if let Ok(text) = serde_json::to_string_pretty(settings) {
        let _ = util::write_atomic(&dir.join("settings.json"), text.as_bytes());
    }
}

fn debug_log(msg: &str) {
    use std::io::Write;
    let path = std::env::temp_dir().join("linsend-debug.log");
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0);
        let _ = writeln!(f, "[{now}] {msg}");
    }
}

async fn get_device(state: &Arc<AppState>, id: &str) -> Result<Device, String> {    state
        .devices
        .read()
        .await
        .get(id)
        .cloned()
        .ok_or_else(|| "设备不存在或已下线".to_string())
}

fn pin_required(detail: &str) -> bool {
    detail.starts_with("需要 PIN 码")
}

fn pin_marker(msg_id: &str, detail: &str) -> String {
    format!("PIN_REQUIRED|{msg_id}|{detail}")
}

async fn existing_outgoing(st: &AppState, device_id: &str, msg_id: &str) -> Result<Option<Message>, String> {
    let messages = st.messages.read().await;
    let Some(list) = messages.get(device_id) else {
        return Err("待重试的消息已不存在".into());
    };
    let Some(found) = list.iter().find(|m| m.id == msg_id && m.dir == "out").cloned() else {
        return Err("待重试的消息已不存在".into());
    };
    Ok(Some(found))
}

// ---------------------------------------------------------------- commands

#[tauri::command]
async fn cmd_js_error(msg: String) {
    debug_log(&format!("js-error: {msg}"));
}

#[tauri::command]
async fn cmd_snapshot(state: State<'_, Arc<AppState>>) -> Result<Snapshot, String> {
    Ok(state.snapshot().await)
}

#[tauri::command]
async fn cmd_send_text(
    state: State<'_, Arc<AppState>>,
    device_id: String,
    text: String,
    pin: Option<String>,
    existing_message_id: Option<String>,
) -> Result<Message, String> {
    debug_log(&format!("cmd_send_text dev={device_id} len={}", text.chars().count()));
    let st = state.inner().clone();
    let text = text.trim().to_string();
    if text.is_empty() {
        return Err("内容为空".into());
    }
    let dev = get_device(&st, &device_id).await?;

    // 邻传对端在 announce 里会带 lscode；没有的话再打一次扩展探针。
    // 官方 LocalSend / 闪电藤 / 虾传都只有标准 v2 接口，没有 /api/linsend/*，
    // 这时把文字打包成 txt 走 prepare-upload 发过去，至少对方能收到内容。
    let existing = match existing_message_id.as_deref() {
        Some(mid) => existing_outgoing(&st, &dev.id, mid).await?,
        None => None,
    };
    let ext = !dev.code.is_empty() || client::has_ext(&dev).await;
    if !ext {
        debug_log(&format!("cmd_send_text: {device_id} 无扩展，改按文本文件发送"));
        return send_text_as_file(&st, &dev, &text, pin, existing).await;
    }

    let reused = existing.is_some();
    let mut msg = existing.unwrap_or_else(|| Message::new_text(&dev.id, "out", "text", &text));
    msg.state = "sending".into();
    msg.err.clear();
    msg.text = text.clone();
    if reused {
        st.update_message(&dev.id, &msg.id, |m| *m = msg.clone()).await;
    } else {
        st.push_message(msg.clone()).await;
    }

    let me = st.info_snapshot().await;
    match client::send_text(&dev, &me, &text, pin.as_deref()).await {
        Ok(_) => {
            msg.state = "done".into();
            st.update_message(&dev.id, &msg.id, |m| m.state = "done".into()).await;
            Ok(msg)
        }
        Err(e) => {
            let raw = e.to_string();
            let needs_pin = raw.contains("需要 PIN 码");
            let detail = if needs_pin {
                "需要 PIN 码：对方开启了接收保护".to_string()
            } else {
                friendly_text_err(&dev, &e)
            };
            st.update_message(&dev.id, &msg.id, |m| {
                m.state = "failed".into();
                m.err = detail.clone();
            })
            .await;
            if needs_pin {
                Err(pin_marker(&msg.id, &detail))
            } else {
                Err(detail)
            }
        }
    }
}

/// 把文字写成临时 txt，用标准 LocalSend 上传送出去（对端是闪电藤/虾传/LocalSend 时用）。
async fn send_text_as_file(
    st: &Arc<AppState>,
    dev: &Device,
    text: &str,
    pin: Option<String>,
    existing: Option<Message>,
) -> Result<Message, String> {
    let reused = existing.is_some();
    let mut msg = if let Some(m) = existing {
        m
    } else {
        let dir = std::env::temp_dir().join("linsend-text");
        std::fs::create_dir_all(&dir).map_err(|e| format!("临时目录不可写: {e}"))?;
        // 每条消息一个独立临时快照，避免同一分钟内的消息互相覆盖。
        let suffix = uuid::Uuid::new_v4().simple().to_string();
        let name = format!("文字-{}-{}.txt", util::clock_hhmm(), &suffix[..8]);
        let path = dir.join(&name);
        std::fs::write(&path, text.as_bytes()).map_err(|e| format!("临时文件写入失败: {e}"))?;
        let size = text.as_bytes().len() as u64;
        let mut m = Message::new_text(&dev.id, "out", "text", text);
        m.files.push(MsgFile {
            id: "1".into(),
            name,
            size,
            path: path.to_string_lossy().to_string(),
            transferred: 0,
            status: "pending".into(),
        });
        m
    };
    // 界面上仍然是「一条聊天消息」的气泡，但对端若是标准 LocalSend 系，只能靠
    // 「单个文本文件 + preview」的约定把文字送过去；files 留着是为了失败能重试。
    msg.state = "sending".into();
    msg.err.clear();
    msg.text = text.to_string();
    for f in msg.files.iter_mut() {
        f.status = "pending".into();
        f.transferred = 0;
    }
    if reused {
        st.update_message(&dev.id, &msg.id, |m| *m = msg.clone()).await;
    } else {
        st.push_message(msg.clone()).await;
    }

    let file = msg.files.first().ok_or_else(|| "文字临时文件记录丢失".to_string())?.clone();
    send_files_inner(
        st,
        dev,
        &msg.id,
        vec![(file.id, PathBuf::from(file.path), file.size, file.name)],
        Some(text.to_string()),
        pin,
    )
    .await?;
    msg.state = "done".into();
    if let Some(f) = msg.files.first_mut() {
        f.status = "done".into();
        f.transferred = f.size;
    }
    Ok(msg)
}

/// 把 reqwest 的英文报文错误翻译成用户能看懂的一句话。
fn friendly_text_err(dev: &Device, e: &anyhow::Error) -> String {
    let raw = e.to_string();
    if !dev.online || raw.contains("error sending request") || raw.contains("Connection refused") {
        "对方已离线或没开 53317 端口，等它上线后再发".to_string()
    } else if raw.contains("404") || raw.contains("405") {
        "对方不支持文字通道（不是 LanSend 客户端），可以改用发文件".to_string()
    } else if raw.contains("PIN 尝试次数过多") {
        "PIN 尝试次数过多，请稍后再试".to_string()
    } else {
        format!("文字没发出去：{raw}")
    }
}

fn collect_files(root: &Path, base: &Path, out: &mut Vec<(PathBuf, String, u64)>) {
    if root.is_file() {
        let rel = root
            .strip_prefix(base)
            .map(|p| p.to_string_lossy().replace('\\', "/"))
            .unwrap_or_else(|_| {
                root.file_name()
                    .map(|n| n.to_string_lossy().to_string())
                    .unwrap_or_else(|| "file".into())
            });
        let size = std::fs::metadata(root).map(|m| m.len()).unwrap_or(0);
        out.push((root.to_path_buf(), rel, size));
        return;
    }
    if let Ok(entries) = std::fs::read_dir(root) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() {
                collect_files(&path, base, out);
            } else {
                collect_files(&path, base, out);
            }
        }
    }
}

#[tauri::command]
async fn cmd_send_files(
    state: State<'_, Arc<AppState>>,
    device_id: String,
    paths: Vec<String>,
    pin: Option<String>,
    existing_message_id: Option<String>,
) -> Result<Message, String> {
    let st = state.inner().clone();
    let dev = get_device(&st, &device_id).await?;

    let mut collected: Vec<(PathBuf, String, u64)> = Vec::new();
    for p in &paths {
        let path = PathBuf::from(p);
        if !path.exists() {
            return Err(format!("文件不存在: {}", p));
        }
        let base = if path.is_dir() {
            path.parent().map(|x| x.to_path_buf()).unwrap_or(path.clone())
        } else {
            path.parent().map(|x| x.to_path_buf()).unwrap_or(path.clone())
        };
        collect_files(&path, &base, &mut collected);
    }
    if collected.is_empty() {
        return Err("没有可发送的文件".into());
    }

    let existing = match existing_message_id.as_deref() {
        Some(mid) => existing_outgoing(&st, &dev.id, mid).await?,
        None => None,
    };
    let reused = existing.is_some();
    let mut msg = existing.unwrap_or_else(|| Message::new_text(&dev.id, "out", "file", ""));
    msg.state = "sending".into();
    msg.err.clear();
    msg.files.clear();
    let mut entries: Vec<(String, PathBuf, u64, String)> = Vec::new();
    for (idx, (path, name, size)) in collected.into_iter().enumerate() {
        let fid = (idx + 1).to_string();
        msg.files.push(MsgFile {
            id: fid.clone(),
            name: name.clone(),
            size,
            path: path.to_string_lossy().to_string(),
            transferred: 0,
            status: "pending".into(),
        });
        entries.push((fid, path, size, name));
    }
    if reused {
        st.update_message(&dev.id, &msg.id, |m| *m = msg.clone()).await;
    } else {
        st.push_message(msg.clone()).await;
    }

    let res = send_files_inner(&st, &dev, &msg.id, entries, None, pin).await;
    if let Err(e) = res {
        return Err(e);
    }
    msg.state = "done".into();
    for f in msg.files.iter_mut() {
        f.status = "done".into();
        f.transferred = f.size;
    }
    Ok(msg)
}

/// 把 entries 里的文件按 3 并发发给对方（prepare-upload → upload，支持续传）。
/// Only transient transport failures (and a receiver restarting/being busy)
/// enter auto-resume. Refusals, PIN prompts, checksum errors, missing source
/// files and full disks remain explicit manual actions, so we never loop on a
/// request the user or the peer has already rejected.
fn retryable_transfer_error(detail: &str) -> bool {
    let text = detail.trim();
    if text.is_empty() {
        return false;
    }
    let lower = text.to_lowercase();
    if [
        "需要 pin", "拒绝接收", "校验失败", "超出接收端限制", "磁盘空间不足",
        "服务端没给出", "没返回会话", "源文件", "不存在",
    ]
    .iter()
    .any(|marker| lower.contains(marker))
    {
        return false;
    }
    if text == "上次传输被中断" || text.contains("对方忙碌中") {
        return true;
    }
    [
        "error sending request", "timed out", "timeout", "connection", "closed",
        "reset", "broken pipe", "unexpected eof", "failed to lookup", "dns error",
        "network", "socket", "channel closed", "no route to host", "forcibly closed",
        // Retained historical/normalised errors are shown in Chinese.
        "网络连接中断", "连接中断", "连接断开", "传输被中断",
    ]
    .iter()
    .any(|marker| lower.contains(marker))
}

fn normalize_transfer_error(detail: &str) -> String {
    if retryable_transfer_error(detail) && detail.is_ascii() {
        "网络连接中断，将自动续传".into()
    } else {
        detail.to_string()
    }
}

async fn send_files_inner(
    st: &Arc<AppState>,
    dev: &Device,
    msg_id: &str,
    entries: Vec<(String, PathBuf, u64, String)>,
    preview: Option<String>,
    pin: Option<String>,
) -> Result<(), String> {
    use futures_util::StreamExt;
    let control = Arc::new(crate::state::SendControl::default());
    st.send_controls.lock().await.insert(msg_id.to_string(), control.clone());

    // preview 只在「单条文字消息」时给：对端据此把它当聊天消息直接显示，不弹接收框。
    let single_preview = if entries.len() == 1 { preview } else { None };

    // SHA-256 校验和（协议 2.x 的 sha256 字段）：开了「文件校验」就先算哈希，
    // 对端（官方 LocalSend / 安卓端）能据此校验落地文件是否完好。
    let mut hashes: HashMap<String, String> = HashMap::new();
    let do_hash = st.settings.read().await.checksums;
    if do_hash {
        let jobs: Vec<(String, PathBuf)> = entries
            .iter()
            .map(|(fid, path, _size, _name)| (fid.clone(), path.clone()))
            .collect();
        let tasks = jobs.into_iter().map(|(fid, p)| async move {
            let h = tokio::task::spawn_blocking(move || crate::util::sha256_file(&p))
                .await
                .ok()
                .and_then(|r| r.ok());
            (fid, h)
        });
        let mut hs = futures_util::stream::iter(tasks).buffer_unordered(3);
        while let Some((fid, h)) = hs.next().await {
            if let Some(h) = h {
                hashes.insert(fid, h);
            }
        }
        crate::debug_log(&format!(
            "sha256 ready {}/{} for msg {}",
            hashes.len(),
            entries.len(),
            msg_id
        ));
    }

    if control.is_cancelled() {
        let did = dev.id.clone();
        let mid = msg_id.to_string();
        st.update_message(&did, &mid, |m| {
            m.state = "canceled".into();
            m.err.clear();
            for f in m.files.iter_mut() {
                if f.status != "done" { f.status = "canceled".into(); }
            }
        }).await;
        st.send_controls.lock().await.remove(msg_id);
        return Ok(());
    }

    let mut req = PrepareUploadRequest {
        info: st.info_snapshot().await,
        files: HashMap::new(),
    };
    for (fid, _path, size, name) in entries.iter() {
        req.files.insert(
            fid.clone(),
            FileDto {
                id: fid.clone(),
                file_name: name.clone(),
                size: *size,
                file_type: Some(file_type_of(name)),
                sha256: hashes.get(fid).cloned(),
                preview: single_preview.clone(),
                metadata: None,
            },
        );
    }

    let prepared = match client::prepare_upload(dev, &req, pin.as_deref()).await {
        Ok(p) => p,
        Err(e) => {
            let raw_detail = e.to_string();
            let detail = normalize_transfer_error(&raw_detail);
            let needs_pin = pin_required(&raw_detail);
            let did = dev.id.clone();
            let mid = msg_id.to_string();
            let canceled = control.is_cancelled();
            st.update_message(&did, &mid, |m| {
                m.state = if canceled { "canceled".into() } else { "failed".into() };
                m.err = if canceled { String::new() } else { detail.clone() };
                for f in m.files.iter_mut() {
                    if f.status != "done" {
                        f.status = if canceled { "canceled".into() } else { "failed".into() };
                    }
                }
            })
            .await;
            st.send_controls.lock().await.remove(msg_id);
            if canceled { return Ok(()); }
            return if needs_pin {
                Err(pin_marker(msg_id, &raw_detail))
            } else {
                Err(detail)
            };
        }
    };

    let session_id = prepared.session_id.clone().unwrap_or_default();

    // 对端把这次请求当「聊天消息」收下了：LocalSend 系的约定是消息走 preview、
    // 不接收任何文件，所以 files 为空是成功而不是失败。
    if prepared.files.is_empty() {
        let did = dev.id.clone();
        let mid = msg_id.to_string();
        st.update_message(&did, &mid, |m| {
            m.state = "done".into();
            for f in m.files.iter_mut() {
                f.status = "done".into();
                f.transferred = f.size;
            }
        })
        .await;
        st.send_controls.lock().await.remove(msg_id);
        return Ok(());
    }

    if session_id.is_empty() {
        st.send_controls.lock().await.remove(msg_id);
        return Err("对端没返回会话 ID（这次传输被对端丢掉了）".into());
    }

    if control.is_cancelled() {
        client::cancel_upload(dev, &session_id).await;
        let did = dev.id.clone();
        let mid = msg_id.to_string();
        st.update_message(&did, &mid, |m| {
            m.state = "canceled".into();
            m.err.clear();
            for f in m.files.iter_mut() {
                if f.status != "done" { f.status = "canceled".into(); }
            }
        }).await;
        st.send_controls.lock().await.remove(msg_id);
        return Ok(());
    }

    let tasks = entries.into_iter().map(|(fid, path, size, _name)| {
        let st = st.clone();
        let dev = dev.clone();
        let session_id = session_id.clone();
        let token = prepared.files.get(&fid).cloned().unwrap_or_default();
        let offset = prepared.offsets.get(&fid).copied().unwrap_or(0);
        let mid = msg_id.to_string();
        let upload_control = control.clone();
        async move {
            if upload_control.is_cancelled() {
                return Err("已取消".to_string());
            }
            if token.is_empty() {
                return Err(format!("服务端没给出 {fid} 的传输令牌"));
            }
            let st2 = st.clone();
            let did = dev.id.clone();
            let mid2 = mid.clone();
            let fid2 = fid.clone();
            let cb: Arc<dyn Fn(u64, u64) + Send + Sync> = Arc::new(move |sent, total| {
                let st3 = st2.clone();
                let did = did.clone();
                let mid3 = mid2.clone();
                let fid3 = fid2.clone();
                tokio::spawn(async move {
                    st3.update_message(&did, &mid3, |m| {
                        if let Some(f) = m.files.iter_mut().find(|f| f.id == fid3) {
                            f.transferred = sent;
                            f.status = if total > 0 && sent >= total {
                                "done".into()
                            } else {
                                "sending".into()
                            };
                        }
                    })
                    .await;
                });
            });
            match client::upload_file(&dev, &session_id, &fid, &token, &path, size, offset, upload_control, cb).await {
                Ok(_) => Ok(()),
                Err(e) => Err(format!("{e}")),
            }
        }
    });

    // 3 路并发，全部跑完再判断（单个失败不打断其它文件）
    let mut stream = futures_util::stream::iter(tasks).buffer_unordered(3);
    let mut first_err: Option<String> = None;
    while let Some(r) = stream.next().await {
        if let Err(e) = r {
            if first_err.is_none() {
                first_err = Some(e);
            }
        }
    }

    st.send_controls.lock().await.remove(msg_id);
    if control.is_cancelled() {
        let did = dev.id.clone();
        let mid = msg_id.to_string();
        st.update_message(&did, &mid, |m| {
            m.state = "canceled".into();
            m.err.clear();
            for f in m.files.iter_mut() {
                if f.status != "done" { f.status = "canceled".into(); }
            }
        }).await;
        client::cancel_upload(dev, &session_id).await;
        return Ok(());
    }

    if let Some(raw_detail) = first_err {
        let detail = normalize_transfer_error(&raw_detail);
        let did = dev.id.clone();
        let mid = msg_id.to_string();
        let err_c = detail.clone();
        st.update_message(&did, &mid, |m| {
            m.state = "failed".into();
            m.err = err_c.clone();
            for f in m.files.iter_mut() {
                if f.status != "done" {
                    f.status = "failed".into();
                }
            }
        })
        .await;
        // 通知对端释放会话（对端会保留 .part 以便续传）
        client::cancel_upload(dev, &session_id).await;
        return Err(detail);
    }

    let did = dev.id.clone();
    let mid = msg_id.to_string();
    st.update_message(&did, &mid, |m| {
        m.state = "done".into();
        m.err = String::new();
        for f in m.files.iter_mut() {
            f.status = "done".into();
            f.transferred = f.size;
        }
    })
    .await;
    Ok(())
}

#[tauri::command]
async fn cmd_cancel_send(
    state: State<'_, Arc<AppState>>,
    message_id: String,
) -> Result<(), String> {
    let control = state
        .send_controls
        .lock()
        .await
        .get(&message_id)
        .cloned()
        .ok_or_else(|| "当前没有可取消的发送任务".to_string())?;
    control.cancel();
    Ok(())
}

/// 失败重发：复用同一条消息（同一个消息 id），只重发没成功的文件。
#[tauri::command]
async fn cmd_retry_send(
    state: State<'_, Arc<AppState>>,
    device_id: String,
    message_id: String,
    pin: Option<String>,
) -> Result<Message, String> {
    let st = state.inner().clone();
    if st.send_controls.lock().await.contains_key(&message_id) {
        return Err("这条消息正在传输中".into());
    }
    let dev = get_device(&st, &device_id).await?;
    let msg = st
        .messages_for(&device_id)
        .await
        .into_iter()
        .find(|m| m.id == message_id)
        .ok_or_else(|| "这条消息不存在".to_string())?;

    retry_send_impl(&st, &dev, &msg, pin).await?;
    Ok(st
        .messages_for(&device_id)
        .await
        .into_iter()
        .find(|m| m.id == message_id)
        .unwrap_or(msg))
}

/// Reuse the existing message id and already-completed files. Shared by the
/// manual retry button and the automatic resume supervisor.
async fn retry_send_impl(
    st: &Arc<AppState>,
    dev: &Device,
    msg: &Message,
    pin: Option<String>,
) -> Result<(), String> {
    let message_id = msg.id.clone();

    let mut entries: Vec<(String, PathBuf, u64, String)> = Vec::new();
    for f in msg.files.iter() {
        if f.status == "done" {
            continue;
        }
        let path = PathBuf::from(&f.path);
        if !path.exists() {
            return Err(format!("源文件已经不在了: {}", f.name));
        }
        entries.push((f.id.clone(), path, f.size, f.name.clone()));
    }
    if entries.is_empty() {
        return Err("没有需要重发的文件".into());
    }
    debug_log(&format!("cmd_retry_send msg={message_id} files={}", entries.len()));

    st.update_message(&msg.device_id, &message_id, |m| {
        m.state = "sending".into();
        m.err = String::new();
        for f in m.files.iter_mut() {
            if f.status != "done" {
                f.status = "pending".into();
            }
        }
    })
    .await;

    // 重发时保留预览信息：单条文字消息重试后仍然是「聊天消息」而不是文件
    let retry_preview = if msg.kind == "text" && entries.len() == 1 && msg.files.len() == 1 {
        let first = msg.files.first();
        first
            .filter(|f| is_text_type(&file_type_of(&f.name)))
            .and_then(|_| std::fs::read(entries[0].1.as_path()).ok())
            .and_then(|bytes| {
                if bytes.len() <= 16 * 1024 {
                    String::from_utf8(bytes).ok()
                } else {
                    None
                }
            })
    } else {
        None
    };

    send_files_inner(st, dev, &message_id, entries, retry_preview, pin).await
}

/// LocalSend 1.19（协议 2.2）起，`fileType` 传的是 **MIME**（`text/plain`、`image/png`…），
/// 只有老版本才传枚举名（`text`/`image`…）。安卓端 1.19.1 的 `RustFileDto.toDart()`
/// 就是按 MIME 解码的：发枚举名会被解成 `other`，文字消息因此变成普通 .txt 文件。
/// 所以这里按 MIME 发，同时用 [is_text_type] 兼容两种写法。
fn file_type_of(name: &str) -> String {
    let lower = name.to_lowercase();
    let ext = lower.rsplit('.').next().unwrap_or("");
    match ext {
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "bmp" => "image/bmp",
        "heic" | "heif" => "image/heic",
        "svg" => "image/svg+xml",
        "tif" | "tiff" => "image/tiff",
        "mp4" => "video/mp4",
        "mov" => "video/quicktime",
        "mkv" => "video/x-matroska",
        "webm" => "video/webm",
        "avi" => "video/x-msvideo",
        "m4v" => "video/x-m4v",
        "wmv" => "video/x-ms-wmv",
        "flv" => "video/x-flv",
        "pdf" => "application/pdf",
        "apk" | "aab" | "xapk" => "application/vnd.android.package-archive",
        "txt" | "md" | "markdown" | "log" | "csv" | "tsv" | "xml" | "html" | "htm" | "css" | "yml" | "yaml" | "ini" | "toml" | "conf" | "sh" | "bat" | "ps1" | "rs" | "dart" | "ts" | "tsx" | "js" | "jsx" | "py" | "go" | "java" | "kt" | "c" | "h" | "cpp" | "hpp" | "cs" | "rb" | "php" | "sql" | "json" => "text/plain",
        _ => "application/octet-stream",
    }
    .to_string()
}

/// 兼容协议 2.2 的 MIME 写法和老版本的枚举写法（`text`）。
fn is_text_type(file_type: &str) -> bool {
    let t = file_type.trim().to_ascii_lowercase();
    t == "text" || t.starts_with("text/")
}

#[tauri::command]
async fn cmd_answer_request(
    state: State<'_, Arc<AppState>>,
    request_id: String,
    accept: bool,
) -> Result<(), String> {
    crate::debug_log(&format!("cmd_answer_request id={request_id} accept={accept}"));
    let sender = state.pending.lock().await.remove(&request_id);
    if let Some(tx) = sender {
        let _ = tx.send(accept);
    }
    Ok(())
}

fn parse_target(input: &str) -> Result<(String, u16), String> {
    let raw = input.trim();
    if raw.is_empty() {
        return Err("请输入 IP 地址".into());
    }
    if raw.starts_with("linsend://") || raw.contains("ip=") {
        let query = raw.split('?').nth(1).unwrap_or(raw);
        let mut ip = String::new();
        let mut port = discovery::DISCOVERY_PORT;
        for pair in query.split('&') {
            let mut kv = pair.splitn(2, '=');
            let k = kv.next().unwrap_or("");
            let v = kv.next().unwrap_or("");
            match k {
                "ip" => ip = urlencoding::decode(v).map(|v| v.to_string()).unwrap_or_default(),
                "port" => port = v.parse().unwrap_or(discovery::DISCOVERY_PORT),
                _ => {}
            }
        }
        if ip.is_empty() {
            return Err("二维码内容无效".into());
        }
        return Ok((ip, port));
    }
    let s = raw
        .trim_start_matches("https://")
        .trim_start_matches("http://");
    let s = s.split('/').next().unwrap_or(s);
    if let Some((host, port)) = s.rsplit_once(':') {
        if let Ok(p) = port.parse::<u16>() {
            return Ok((host.to_string(), p));
        }
    }
    Ok((s.to_string(), discovery::DISCOVERY_PORT))
}

#[tauri::command]
async fn cmd_connect(state: State<'_, Arc<AppState>>, input: String) -> Result<Device, String> {
    let st = state.inner().clone();
    let (ip, port) = parse_target(&input)?;
    let (info, protocol) = client::probe(&ip, port).await.map_err(|e| e.to_string())?;
    let mut dev = st.upsert_device(&info, &ip, true).await;
    dev.protocol = protocol;
    {
        let mut map = st.devices.write().await;
        if let Some(d) = map.get_mut(&dev.id) {
            d.protocol = dev.protocol.clone();
        }
    }
    let me = st.info_snapshot().await;
    let dev_for_reg = dev.clone();
    tokio::spawn(async move {
        let _ = client::register(&dev_for_reg, &me).await;
    });
    st.emit_devices().await;
    Ok(dev)
}

#[tauri::command]
async fn cmd_set_alias(state: State<'_, Arc<AppState>>, alias: String) -> Result<SelfView, String> {
    let alias = alias.trim().to_string();
    if alias.is_empty() {
        return Err("名称不能为空".into());
    }
    {
        let mut s = state.settings.write().await;
        s.alias = alias.clone();
    }
    {
        let mut info = state.info.write().await;
        info.alias = alias;
    }
    state.save_settings().await;
    let view = state.self_view().await;
    state.emit("me", view.clone());
    Ok(view)
}

#[tauri::command]
async fn cmd_set_download_dir(
    state: State<'_, Arc<AppState>>,
    dir: String,
) -> Result<SelfView, String> {
    let path = PathBuf::from(&dir);
    std::fs::create_dir_all(&path).map_err(|e| e.to_string())?;
    {
        let mut s = state.settings.write().await;
        s.download_dir = dir;
    }
    state.save_settings().await;
    let view = state.self_view().await;
    state.emit("me", view.clone());
    Ok(view)
}

#[tauri::command]
async fn cmd_set_auto_accept(state: State<'_, Arc<AppState>>, enabled: bool) -> Result<bool, String> {
    {
        let mut s = state.settings.write().await;
        s.auto_accept = enabled;
        if enabled {
            // 与「仅收藏自动接收」互斥，跟 LocalSend 的行为一致
            s.auto_accept_favorites = false;
        }
    }
    state.save_settings().await;
    Ok(enabled)
}

#[tauri::command]
async fn cmd_set_auto_accept_favorites(
    state: State<'_, Arc<AppState>>,
    enabled: bool,
) -> Result<bool, String> {
    {
        let mut s = state.settings.write().await;
        s.auto_accept_favorites = enabled;
        if enabled {
            s.auto_accept = false;
        }
    }
    state.save_settings().await;
    Ok(enabled)
}

/// 设置接收 PIN：留空表示关闭；新 PIN 必须为 6–8 位数字（旧 4 位配置仍可继续验证/关闭）。
#[tauri::command]
async fn cmd_set_pin(state: State<'_, Arc<AppState>>, pin: String) -> Result<String, String> {
    let pin = pin.trim().to_string();
    if !pin.is_empty() {
        if !(6..=8).contains(&pin.chars().count()) || !pin.chars().all(|c| c.is_ascii_digit()) {
            return Err("PIN 必须是 6–8 位数字".into());
        }
    }
    {
        let mut s = state.settings.write().await;
        s.pin = pin.clone();
    }
    state.save_settings().await;
    debug_log(&format!(
        "pin updated: {}",
        if pin.is_empty() { "off" } else { "on" }
    ));
    Ok(pin)
}

#[tauri::command]
async fn cmd_set_checksums(state: State<'_, Arc<AppState>>, on: bool) -> Result<bool, String> {
    {
        let mut s = state.settings.write().await;
        s.checksums = on;
    }
    state.save_settings().await;
    debug_log(&format!("checksums={on}"));
    Ok(on)
}

#[tauri::command]
async fn cmd_set_check_update(state: State<'_, Arc<AppState>>, on: bool) -> Result<bool, String> {
    {
        let mut s = state.settings.write().await;
        s.check_update = on;
    }
    state.save_settings().await;
    Ok(on)
}

#[tauri::command]
async fn cmd_copy_text(state: State<'_, Arc<AppState>>, text: String) -> Result<(), String> {
    clipboard::set_clipboard(&state, &text).await;
    Ok(())
}

#[tauri::command]
async fn cmd_clear_chat(state: State<'_, Arc<AppState>>, device_id: String) -> Result<(), String> {
    {
        let mut all = state.messages.write().await;
        all.insert(device_id, vec![]);
    }
    state.save_history_now().await;
    Ok(())
}

#[tauri::command]
async fn cmd_remove_device(state: State<'_, Arc<AppState>>, device_id: String) -> Result<(), String> {
    {
        let mut map = state.devices.write().await;
        map.remove(&device_id);
    }
    {
        let mut all = state.messages.write().await;
        all.remove(&device_id);
    }
    {
        let mut settings = state.settings.write().await;
        settings.favorites.retain(|id| id != &device_id);
    }
    state.save_settings().await;
    state.save_history_now().await;
    state.emit_devices().await;
    state.save_devices_now().await;
    Ok(())
}

/// Removes one completed file history item. `delete_from_disk` is true for
/// the in-conversation "delete file" action and false for history-row removal.
#[tauri::command]
async fn cmd_delete_transfer_file(
    state: State<'_, Arc<AppState>>,
    device_id: String,
    message_id: String,
    file_id: String,
    delete_from_disk: bool,
) -> Result<HashMap<String, Vec<Message>>, String> {
    if delete_from_disk {
        let path = {
            let all = state.messages.read().await;
            all.get(&device_id)
                .and_then(|list| list.iter().find(|m| m.id == message_id))
                .and_then(|m| m.files.iter().find(|f| f.id == file_id && f.status == "done"))
                .map(|f| f.path.clone())
                .filter(|p| !p.is_empty())
        };
        if let Some(path) = path {
            match tokio::fs::remove_file(&path).await {
                Ok(()) => {}
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
                Err(e) => return Err(format!("删除文件失败：{e}")),
            }
        }
    }
    let snapshot = {
        let mut all = state.messages.write().await;
        if let Some(list) = all.get_mut(&device_id) {
            let mut remove_message = false;
            if let Some(msg) = list.iter_mut().find(|m| m.id == message_id) {
                msg.files.retain(|f| f.id != file_id);
                remove_message = msg.kind == "file" && msg.files.is_empty();
            }
            if remove_message {
                list.retain(|m| m.id != message_id);
            }
        }
        all.clone()
    };
    state.save_history_now().await;
    Ok(snapshot)
}

/// Clears completed file history while leaving text chat and active/failed
/// transfers untouched. Partial files are managed separately by the receiver.
#[tauri::command]
async fn cmd_clear_transfer_history(
    state: State<'_, Arc<AppState>>,
) -> Result<HashMap<String, Vec<Message>>, String> {
    let snapshot = {
        let mut all = state.messages.write().await;
        for list in all.values_mut() {
            for msg in list.iter_mut() {
                if msg.kind == "file" {
                    msg.files.retain(|f| f.status != "done");
                }
            }
            list.retain(|m| m.kind != "file" || !m.files.is_empty());
        }
        all.clone()
    };
    state.save_history_now().await;
    Ok(snapshot)
}

#[tauri::command]
async fn cmd_open_path(app: AppHandle, path: String) -> Result<(), String> {
    use tauri_plugin_opener::OpenerExt;
    let p = PathBuf::from(&path);
    if !p.exists() {
        return Err("原文件已不在这个位置（可能被移动、改名或删除）".into());
    }
    app.opener()
        .open_path(path, None::<&str>)
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn cmd_reveal_path(app: AppHandle, path: String) -> Result<(), String> {
    use tauri_plugin_opener::OpenerExt;
    let p = PathBuf::from(&path);
    if p.is_dir() {
        app.opener()
            .open_path(path, None::<&str>)
            .map_err(|e| e.to_string())
    } else {
        app.opener()
            .reveal_item_in_dir(path)
            .map_err(|e| e.to_string())
    }
}

/// Announce on every current interface and re-register known peers. Safe to
/// call from the UI, tray shortcut and interface-change watchdog.
pub(crate) async fn refresh_now(st: Arc<AppState>) {
    let mut info = st.info_snapshot().await;
    info.announce = Some(true);
    if let Ok(payload) = serde_json::to_vec(&info) {
        discovery::send_multicast_all_interfaces(&payload);
        if let Ok(sock) = tokio::net::UdpSocket::bind("0.0.0.0:0").await {
            let _ = sock.set_multicast_ttl_v4(2);
            let _ = sock
                .send_to(
                    &payload,
                    std::net::SocketAddr::from((discovery::MULTICAST, discovery::DISCOVERY_PORT)),
                )
                .await;
        }
        for d in st.device_list().await {
            let me = info.clone();
            let dev = d.clone();
            tokio::spawn(async move {
                let _ = client::register(&dev, &me).await;
            });
        }
    }
}

#[tauri::command]
async fn cmd_refresh(state: State<'_, Arc<AppState>>) -> Result<(), String> {
    refresh_now(state.inner().clone()).await;
    Ok(())
}

/// The multicast receive socket is bound to the interfaces present at start.
/// A fresh outbound announcement on each current interface plus registration
/// of known peers makes Wi-Fi/Ethernet/USB-hotspot switches converge without
/// requiring a restart. Poll local addresses (cheap, no packets) every 3 s.
async fn network_watchdog(st: Arc<AppState>) {
    fn current() -> Vec<String> {
        let mut ips = util::local_ips();
        ips.sort();
        ips.dedup();
        ips
    }
    let mut previous = current();
    loop {
        tokio::time::sleep(Duration::from_secs(3)).await;
        let next = current();
        if next.is_empty() || next == previous {
            continue;
        }
        debug_log(&format!("network changed {previous:?} -> {next:?}"));
        previous = next.clone();
        refresh_now(st.clone()).await;
        st.emit("network-changed", serde_json::json!({ "ips": next }));
    }
}

const RESUME_MAX_ATTEMPTS: u32 = 8;

fn resume_backoff(previous_attempts: u32) -> Duration {
    let secs = 5u64.saturating_mul(1u64 << previous_attempts.min(4));
    Duration::from_secs(secs.min(60))
}

/// Resume interrupted outgoing file transfers once their peer is online again.
/// No attempt is consumed while the peer is offline. A small persisted history
/// is enough: the protocol's prepare-upload returns the server's durable
/// byte offset, and already completed files in a batch are skipped.
async fn auto_resume_supervisor(st: Arc<AppState>) {
    let mut tick = tokio::time::interval(Duration::from_secs(2));
    tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    loop {
        tick.tick().await;
        let candidates: Vec<(Device, Message)> = {
            let messages = st.messages.read().await;
            let devices = st.devices.read().await;
            messages
                .iter()
                .flat_map(|(device_id, list)| {
                    let device = devices.get(device_id).filter(|d| d.online);
                    list.iter().filter_map(move |m| {
                        let has_remaining = m
                            .files
                            .iter()
                            .any(|f| f.status != "done" && Path::new(&f.path).is_file());
                        let eligible = m.dir == "out"
                            && m.state == "failed"
                            && (m.kind == "file" || m.kind == "text")
                            && !m.files.is_empty()
                            && has_remaining
                            && retryable_transfer_error(&m.err);
                        eligible.then(|| device.cloned().map(|d| (d, m.clone())))?
                    })
                })
                .collect()
        };
        for (dev, msg) in candidates {
            if st.send_controls.lock().await.contains_key(&msg.id) {
                continue;
            }
            let allowed = {
                let attempts = st.resume_attempts.lock().await;
                match attempts.get(&msg.id) {
                    Some((n, at)) if *n >= RESUME_MAX_ATTEMPTS || at.elapsed() < resume_backoff(*n) => false,
                    _ => true,
                }
            };
            if !allowed {
                continue;
            }
            {
                let mut attempts = st.resume_attempts.lock().await;
                let entry = attempts.entry(msg.id.clone()).or_insert((0, std::time::Instant::now()));
                entry.0 += 1;
                entry.1 = std::time::Instant::now();
            }
            // Reserve the active slot before awaiting so a concurrent manual
            // retry/cancel cannot start a duplicate upload.
            st.send_controls
                .lock()
                .await
                .insert(msg.id.clone(), Arc::new(state::SendControl::default()));
            debug_log(&format!(
                "auto-resume msg={} device={} files={}",
                msg.id, dev.alias, msg.files.len()
            ));
            let result = retry_send_impl(&st, &dev, &msg, None).await;
            st.send_controls.lock().await.remove(&msg.id);
            match result {
                Ok(()) => {
                    st.resume_attempts.lock().await.remove(&msg.id);
                    debug_log(&format!("auto-resume completed msg={}", msg.id));
                }
                Err(e) => debug_log(&format!("auto-resume failed msg={}: {e}", msg.id)),
            }
        }
    }
}

#[tauri::command]
async fn cmd_list_partials(state: State<'_, Arc<AppState>>) -> Result<Vec<PartialTransfer>, String> {
    Ok(api::list_partials(state.inner()).await)
}

#[tauri::command]
async fn cmd_delete_partial(state: State<'_, Arc<AppState>>, target: String) -> Result<PartialCleanup, String> {
    let st = state.inner().clone();
    let dir = PathBuf::from(st.settings.read().await.download_dir.clone());
    let reserved = st.reservations.lock().await.clone();
    let freed = tokio::task::spawn_blocking(move || {
        api::delete_partial_in(&dir, Path::new(&target), &reserved)
    })
    .await
    .map_err(|e| format!("清理断点任务失败：{e}"))??;
    Ok(PartialCleanup { removed: 1, freed })
}

#[tauri::command]
async fn cmd_clear_partials(state: State<'_, Arc<AppState>>) -> Result<PartialCleanup, String> {
    Ok(api::clear_partials(state.inner()).await)
}

#[tauri::command]
async fn cmd_clip_history(state: State<'_, Arc<AppState>>) -> Result<Vec<ClipItem>, String> {
    Ok(state.clip_history().await)
}

#[tauri::command]
async fn cmd_reset_defaults(state: State<'_, Arc<AppState>>) -> Result<SelfView, String> {
    let alias = util::device_model();
    {
        let mut s = state.settings.write().await;
        s.alias = alias.clone();
        s.download_dir = util::default_download_dir();
        s.clipboard_sync = false;
        s.auto_accept = false;
        s.auto_accept_favorites = false;
        s.pin = String::new();
    }
    {
        let mut info = state.info.write().await;
        info.alias = alias;
    }
    state.save_settings().await;
    let view = state.self_view().await;
    state.emit("me", view.clone());
    Ok(view)
}

/* ------------------------------------------------- 跨网段扫描 / 可达性诊断 */

/// 把用户输入整理成待扫的 /24 前缀列表：
/// - 空 → 本机所有网卡的 /24
/// - "192.168.6" / "192.168.6.0/24" / "192.168.6." → 该 C 段
/// - "192.168.6.88" → 只扫这一个地址
fn scan_prefixes(input: &str) -> Vec<String> {
    let raw = input.trim().trim_end_matches('.').to_string();
    if raw.is_empty() {
        let mut out: Vec<String> = Vec::new();
        for ip in util::local_ips() {
            let parts: Vec<&str> = ip.split('.').collect();
            if parts.len() == 4 {
                let p = format!("{}.{}.{}", parts[0], parts[1], parts[2]);
                if !out.contains(&p) {
                    out.push(p);
                }
            }
        }
        return out;
    }
    // 去掉 /24 之类的掩码
    let raw = raw.split('/').next().unwrap_or(&raw).to_string();
    let parts: Vec<&str> = raw.split('.').filter(|s| !s.is_empty()).collect();
    match parts.len() {
        4 => vec![raw], // 单个地址
        3 => vec![format!("{}.{}.{}", parts[0], parts[1], parts[2])],
        2 => vec![raw],
        _ => vec![raw],
    }
}

fn ip_in_same_subnet(ip: &str, mine: &str) -> bool {
    let a: Vec<&str> = ip.split('.').collect();
    let b: Vec<&str> = mine.split('.').collect();
    a.len() == 4 && b.len() == 4 && a[0] == b[0] && a[1] == b[1] && a[2] == b[2]
}

/// 扫描局域网里的邻传/LocalSend 设备（TCP 探测比组播可靠，能跨网段/跨 VLAN）。
#[tauri::command]
async fn cmd_scan(
    state: State<'_, Arc<AppState>>,
    prefix: Option<String>,
    port: Option<u16>,
) -> Result<ScanProgress, String> {
    use futures_util::StreamExt;

    let st = state.inner().clone();
    let port = port.unwrap_or(discovery::DISCOVERY_PORT);
    let prefixes = scan_prefixes(prefix.as_deref().unwrap_or(""));
    if prefixes.is_empty() {
        return Err("没有可扫描的网段".into());
    }
    st.scan_stop.store(false, std::sync::atomic::Ordering::SeqCst);

    // 展开成具体 IP 列表
    let mut targets: Vec<String> = Vec::new();
    for p in prefixes.iter() {
        if p.split('.').count() == 4 {
            targets.push(p.clone());
        } else {
            for i in 1..=254u32 {
                targets.push(format!("{p}.{i}"));
            }
        }
    }
    let total = targets.len() as u32;
    let label = prefixes.join(" / ");
    debug_log(&format!("cmd_scan prefix={label} port={port} total={total}"));

    let mut found = 0u32;
    let mut scanned = 0u32;
    st.emit(
        "scan",
        ScanProgress {
            prefix: label.clone(),
            scanned: 0,
            total,
            found: 0,
            done: false,
            hint: "正在扫描设备…".into(),
        },
    );

    let probe_tasks = targets.into_iter().map(|ip| {
        let st3 = st.clone();
        async move {
            if st3.scan_stop.load(std::sync::atomic::Ordering::SeqCst) {
                return (ip, false);
            }
            let addr: std::net::SocketAddr = match format!("{ip}:{port}").parse() {
                Ok(a) => a,
                Err(_) => return (ip, false),
            };
            let ok = tokio::time::timeout(
                std::time::Duration::from_millis(600),
                tokio::net::TcpStream::connect(addr),
            )
            .await
            .map(|r| r.is_ok())
            .unwrap_or(false);
            if !ok {
                return (ip, false);
            }
            match client::probe(&ip, port).await {
                Ok((info, protocol)) => {
                    let me = st3.info_snapshot().await;
                    if info.fingerprint == me.fingerprint {
                        return (ip, false);
                    }
                    let mut dev = st3.upsert_device(&info, &ip, true).await;
                    dev.protocol = protocol.clone();
                    {
                        let mut map = st3.devices.write().await;
                        if let Some(d) = map.get_mut(&dev.id) {
                            d.protocol = protocol;
                        }
                    }
                    (ip, true)
                }
                Err(_) => (ip, false),
            }
        }
    });

    let mut stream = futures_util::stream::iter(probe_tasks).buffer_unordered(64);
    let mut last_ip = String::new();
    while let Some((ip, ok)) = stream.next().await {
        scanned += 1;
        last_ip = ip;
        if ok {
            found += 1;
        }
        if scanned % 4 == 0 || scanned == total {
            st.emit(
                "scan",
                ScanProgress {
                    prefix: label.clone(),
                    scanned,
                    total,
                    found,
                    done: false,
                    hint: format!("正在扫描 {last_ip}（{scanned}/{total}）"),
                },
            );
        }
    }

    let stopped = st.scan_stop.load(std::sync::atomic::Ordering::SeqCst);
    let done = ScanProgress {
        prefix: label,
        scanned,
        total,
        found,
        done: true,
        hint: if stopped {
            "已停止扫描".into()
        } else if found > 0 {
            format!("扫描完成，发现 {found} 台可连接设备")
        } else {
            "扫描完成，这个网段没找到设备。换个网段或手动填 IP 试试".into()
        },
    };
    st.emit("scan", done.clone());
    Ok(done)
}

#[tauri::command]
async fn cmd_scan_stop(state: State<'_, Arc<AppState>>) -> Result<(), String> {
    state.scan_stop.store(true, std::sync::atomic::Ordering::SeqCst);
    Ok(())
}

/// 目标可达性诊断：同/跨网段、端口通不通、是不是真的邻传对端。
#[tauri::command]
async fn cmd_diagnose(
    state: State<'_, Arc<AppState>>,
    ip: String,
    port: Option<u16>,
) -> Result<Diagnosis, String> {
    let ip = ip.trim().to_string();
    let port = port.unwrap_or(discovery::DISCOVERY_PORT);
    let mut steps: Vec<DiagStep> = Vec::new();

    let valid = ip.parse::<std::net::Ipv4Addr>().is_ok();
    steps.push(DiagStep {
        name: "地址格式".into(),
        ok: valid,
        detail: if valid { ip.clone() } else { "不是合法的 IPv4 地址".into() },
    });
    if !valid {
        return Ok(Diagnosis {
            steps,
            hint: "先填对 IP，例如 192.168.6.18".into(),
        });
    }

    let my_ips = util::local_ips();
    let same = my_ips.iter().any(|m| ip_in_same_subnet(&ip, m));
    steps.push(DiagStep {
        name: "网段".into(),
        ok: true,
        detail: if same {
            format!("与 {} 同网段", my_ips.first().cloned().unwrap_or_default())
        } else {
            format!("跨网段（本机 {}）", my_ips.join(" / "))
        },
    });

    let addr: std::net::SocketAddr = format!("{ip}:{port}").parse().unwrap();
    let tcp = tokio::time::timeout(
        std::time::Duration::from_millis(1500),
        tokio::net::TcpStream::connect(addr),
    )
    .await
    .map(|r| r.is_ok())
    .unwrap_or(false);
    steps.push(DiagStep {
        name: format!("端口 {port}"),
        ok: tcp,
        detail: if tcp {
            "TCP 可以连上".into()
        } else {
            "连不上：对端可能没开软件、端口不对，或被防火墙挡了".into()
        },
    });

    let mut is_peer = false;
    let mut peer_note = String::new();
    if tcp {
        match client::probe(&ip, port).await {
            Ok((info, protocol)) => {
                is_peer = true;
                peer_note = format!("{}（{} · {}）", info.alias, info.device_model, protocol);
                let st = state.inner().clone();
                st.upsert_device(&info, &ip, true).await;
            }
            Err(e) => peer_note = format!("端口是通的，但握手失败：{e}"),
        }
        steps.push(DiagStep {
            name: "对端身份".into(),
            ok: is_peer,
            detail: peer_note.clone(),
        });
    }

    let hint = if !tcp {
        "端口不通。先确认对方「LanSend」正在运行（端口 53317），再检查 Windows 防火墙是否放行。".to_string()
    } else if !is_peer {
        if peer_note.contains("https 连接失败") {
            format!("{peer_note}。端口是通的但 HTTPS 握手没过：对端可能开了「加密传输」，或这个端口跑的不是 LanSend/LocalSend。")
        } else {
            format!("{peer_note}。这个端口上跑的可能不是 LanSend/LocalSend。")
        }
    } else if same {
        "一切正常，可以直接连接或发文件。".to_string()
    } else {
        "跨网段也能连：组播发现到不了对端，用「扫描设备」或手动 IP 连接即可。".to_string()
    };

    Ok(Diagnosis { steps, hint })
}

/* ------------------------------------------------------- 连接码 / 收藏 / 系统 */

/// 用 6 位连接码连接（码来自对端广播的 info.lscode）。
#[tauri::command]
async fn cmd_connect_code(state: State<'_, Arc<AppState>>, code: String) -> Result<Device, String> {
    let st = state.inner().clone();
    let code = code.trim().to_string();
    if code.len() != 6 || !code.chars().all(|c| c.is_ascii_digit()) {
        return Err("连接码是 6 位数字".into());
    }
    let target = st
        .devices
        .read()
        .await
        .values()
        .find(|d| d.code == code)
        .cloned();
    let Some(dev) = target else {
        return Err("没找到这个连接码对应的设备。让对方刷新一下，或改用扫描/手动 IP".into());
    };
    let (info, protocol) = client::probe(&dev.ip, dev.port)
        .await
        .map_err(|e| e.to_string())?;
    let mut fresh = st.upsert_device(&info, &dev.ip, true).await;
    fresh.protocol = protocol.clone();
    {
        let mut map = st.devices.write().await;
        if let Some(d) = map.get_mut(&fresh.id) {
            d.protocol = protocol;
        }
    }
    let me = st.info_snapshot().await;
    let dev_for_reg = fresh.clone();
    tokio::spawn(async move {
        let _ = client::register(&dev_for_reg, &me).await;
    });
    st.emit_devices().await;
    Ok(fresh)
}

#[tauri::command]
async fn cmd_toggle_favorite(
    state: State<'_, Arc<AppState>>,
    device_id: String,
) -> Result<bool, String> {
    Ok(state.toggle_favorite(&device_id).await)
}

#[tauri::command]
async fn cmd_set_always_on_top(
    state: State<'_, Arc<AppState>>,
    window: tauri::WebviewWindow,
    enabled: bool,
) -> Result<bool, String> {
    window.set_always_on_top(enabled).map_err(|e| e.to_string())?;
    {
        let mut s = state.settings.write().await;
        s.always_on_top = enabled;
    }
    state.save_settings().await;
    Ok(enabled)
}

#[tauri::command]
async fn cmd_set_autostart(
    state: State<'_, Arc<AppState>>,
    enabled: bool,
) -> Result<bool, String> {
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let key = "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run";
    let mut cmd = std::process::Command::new("reg.exe");
    if enabled {
        // 老版本（LinSend）写过的自启项清掉，免得改名后开机起两份
        let _ = std::process::Command::new("reg.exe")
            .args(["delete", key, "/v", "LinSend", "/f"])
            .output();
        cmd.args([
            "add",
            key,
            "/v",
            "LanSend",
            "/t",
            "REG_SZ",
            "/d",
            &format!("\"{}\" --hidden", exe.display()),
            "/f",
        ]);
    } else {
        cmd.args(["delete", key, "/v", "LanSend", "/f"]);
        let _ = std::process::Command::new("reg.exe")
            .args(["delete", key, "/v", "LinSend", "/f"])
            .output();
    }
    let out = cmd.output().map_err(|e| e.to_string())?;
    debug_log(&format!(
        "autostart={enabled} status={:?} out={}",
        out.status.code(),
        String::from_utf8_lossy(&out.stdout)
    ));
    if enabled && !out.status.success() {
        return Err(format!(
            "写入开机自启失败：{}",
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }
    {
        let mut s = state.settings.write().await;
        s.auto_start = enabled;
    }
    state.save_settings().await;
    Ok(enabled)
}

/// 换一个 6 位连接码（旧码立即失效）。
#[tauri::command]
async fn cmd_regenerate_code(state: State<'_, Arc<AppState>>) -> Result<SelfView, String> {
    let code = util::rand_digits(6);
    {
        let mut s = state.settings.write().await;
        s.code = code.clone();
    }
    {
        let mut info = state.info.write().await;
        info.lscode = Some(code);
    }
    state.save_settings().await;
    let view = state.self_view().await;
    state.emit("me", view.clone());
    Ok(view)
}

/* ------------------------------------------------------------ 标题栏配色 */

/// 把 Windows 原生标题栏染成与界面一致的颜色（Win11 支持自定义标题栏底色，
/// Win10 只能切成深色/浅色标题栏）。
#[tauri::command]
fn cmd_set_titlebar(
    window: tauri::Window,
    theme: String,
    caption: Option<String>,
    foreground: Option<String>,
    overlay: Option<bool>,
) -> Result<(), String> {
    let overlay = overlay.unwrap_or(false);
    #[cfg(target_os = "windows")]
    {
        match window.hwnd() {
            Ok(hwnd) => {
                let r = winshell::set_caption(
                    hwnd.0 as isize,
                    &theme,
                    overlay,
                    caption.as_deref(),
                    foreground.as_deref(),
                );
                crate::debug_log(&format!("titlebar theme={theme} overlay={overlay} rc={r:?}"));
            }
            Err(e) => crate::debug_log(&format!("titlebar hwnd err {e}")),
        }
    }
    let _ = (&window, &theme, &caption, &foreground, overlay);
    Ok(())
}

/// Custom themed titlebar controls. Keeping these as explicit commands means
/// the frameless window needs no broad JavaScript window permissions.
#[tauri::command]
fn cmd_window_action(window: tauri::Window, action: String) -> Result<bool, String> {
    match action.as_str() {
        "minimize" => {
            window.minimize().map_err(|e| e.to_string())?;
            Ok(false)
        }
        "maximize" => {
            let maximized = window.is_maximized().map_err(|e| e.to_string())?;
            if maximized {
                window.unmaximize().map_err(|e| e.to_string())?;
            } else {
                window.maximize().map_err(|e| e.to_string())?;
            }
            Ok(!maximized)
        }
        "state" => window.is_maximized().map_err(|e| e.to_string()),
        "system_menu" => {
            #[cfg(target_os = "windows")]
            if let Ok(hwnd) = window.hwnd() {
                winshell::show_system_menu(hwnd.0 as isize);
            }
            Ok(false)
        }
        // This intentionally uses Window::close so CloseRequested runs the
        // same deferred hide-to-tray path as the native close button.
        "close" => {
            window.close().map_err(|e| e.to_string())?;
            Ok(false)
        }
        _ => Err("未知窗口操作".into()),
    }
}

/* ------------------------------------------------- 资源管理器复制的文件列表 */

/// 读取剪贴板里的 CF_HDROP（在资源管理器里 Ctrl+C 复制的文件/文件夹），
/// 返回绝对路径列表；没有文件时返回空数组。
#[tauri::command]
fn cmd_clipboard_files() -> Vec<String> {
    #[cfg(target_os = "windows")]
    {
        winshell::clipboard_files()
    }
    #[cfg(not(target_os = "windows"))]
    {
        Vec::new()
    }
}

#[cfg(target_os = "windows")]
mod winshell {
    use std::ffi::c_void;

    #[link(name = "dwmapi")]
    extern "system" {
        fn DwmSetWindowAttribute(hwnd: isize, attr: u32, pv: *const c_void, cb: u32) -> i32;
    }

    #[link(name = "user32")]
    extern "system" {
        fn OpenClipboard(hwnd: *mut c_void) -> i32;
        fn CloseClipboard() -> i32;
        fn GetClipboardData(uformat: u32) -> *mut c_void;
        fn IsClipboardFormatAvailable(uformat: u32) -> i32;
        fn SetWindowPos(
            hwnd: *mut c_void,
            insert_after: *mut c_void,
            x: i32,
            y: i32,
            cx: i32,
            cy: i32,
            flags: u32,
        ) -> i32;
        fn GetSystemMenu(hwnd: *mut c_void, revert: i32) -> *mut c_void;
        fn TrackPopupMenu(
            menu: *mut c_void,
            flags: u32,
            x: i32,
            y: i32,
            reserved: i32,
            hwnd: *mut c_void,
            rect: *const c_void,
        ) -> i32;
        fn GetCursorPos(point: *mut Point) -> i32;
        fn PostMessageW(hwnd: *mut c_void, msg: u32, wparam: usize, lparam: isize) -> i32;
    }

    #[repr(C)]
    struct Point { x: i32, y: i32 }

    #[link(name = "shell32")]
    extern "system" {
        fn DragQueryFileW(hdrop: *mut c_void, ifile: u32, buf: *mut u16, cch: u32) -> u32;
        fn SetCurrentProcessExplicitAppUserModelID(app_id: *const u16) -> i32;
        fn ShowWindow(hwnd: isize, cmd: i32) -> i32;
    }

    /// Win32 SW_HIDE=0. Used as the final authority after Tauri's async hide.
    pub fn force_hide(hwnd: isize) {
        unsafe {
            let _ = ShowWindow(hwnd, 0);
        }
    }

    /// Open the standard Windows window menu (restore/move/size/min/max/close).
    /// A selected command is posted back as WM_SYSCOMMAND so DefWindowProc
    /// handles native sizing, snapping and accessibility behaviour.
    pub fn show_system_menu(hwnd: isize) {
        unsafe {
            let h = hwnd as *mut c_void;
            let menu = GetSystemMenu(h, 0);
            if menu.is_null() {
                return;
            }
            let mut pt = Point { x: 0, y: 0 };
            if GetCursorPos(&mut pt) == 0 {
                return;
            }
            // SetForegroundWindow(HWND) takes the same native handle type.
            #[link(name = "user32")]
            extern "system" {
                fn SetForegroundWindow(hwnd: isize) -> i32;
            }
            SetForegroundWindow(hwnd);
            // TPM_RETURNCMD | TPM_RIGHTBUTTON
            let cmd = TrackPopupMenu(menu, 0x0100 | 0x0002, pt.x, pt.y, 0, h, std::ptr::null());
            if cmd != 0 {
                // WM_SYSCOMMAND = 0x0112
                PostMessageW(h, 0x0112, cmd as usize, 0);
            }
            // WM_NULL: documented workaround for a stuck menu loop.
            PostMessageW(h, 0, 0, 0);
        }
    }

    /// 给进程设置 AUMID，Windows 通知才会显示成应用自己的名字
    pub fn set_app_id(id: &str) {
        let wide: Vec<u16> = id.encode_utf16().chain(std::iter::once(0)).collect();
        unsafe {
            let _ = SetCurrentProcessExplicitAppUserModelID(wide.as_ptr());
        }
    }

    const CF_HDROP: u32 = 15;
    const DWMWA_USE_IMMERSIVE_DARK_MODE: u32 = 20;
    const DWMWA_BORDER_COLOR: u32 = 34;
    const DWMWA_CAPTION_COLOR: u32 = 35;
    const DWMWA_TEXT_COLOR: u32 = 36;

    /// COLORREF = 0x00BBGGRR
    fn colorref(r: u32, g: u32, b: u32) -> u32 {
        (b << 16) | (g << 8) | r
    }

    /// 把颜色按遮罩比例压暗（弹窗打开时让标题栏也进到遮罩下面）
    fn dimmed(c: (u32, u32, u32), scrim: (u32, u32, u32), a: f32) -> (u32, u32, u32) {
        let mix = |x: u32, y: u32| ((x as f32) * (1.0 - a) + (y as f32) * a).round() as u32;
        (mix(c.0, scrim.0), mix(c.1, scrim.1), mix(c.2, scrim.2))
    }

    fn parse_hex(value: Option<&str>) -> Option<(u32, u32, u32)> {
        let hex = value?.trim().trim_start_matches('#');
        if hex.len() != 6 { return None; }
        Some((
            u32::from_str_radix(&hex[0..2], 16).ok()?,
            u32::from_str_radix(&hex[2..4], 16).ok()?,
            u32::from_str_radix(&hex[4..6], 16).ok()?,
        ))
    }

    pub fn set_caption(
        hwnd: isize,
        theme: &str,
        overlay: bool,
        caption: Option<&str>,
        foreground: Option<&str>,
    ) -> [i32; 5] {
        let dark = theme == "dark";
        // 与 index.css 的 --canvas / --ink 对齐
        let (mut bg, mut fg) = if dark {
            ((14u32, 15u32, 19u32), (233u32, 235u32, 242u32))
        } else {
            ((244u32, 245u32, 247u32), (20u32, 22u32, 29u32))
        };
        // Exact palette tokens come from the active CSS theme, including
        // Android-style skins whose canvas is not the default light/dark.
        if let Some(color) = parse_hex(caption) { bg = color; }
        if let Some(color) = parse_hex(foreground) { fg = color; }
        if overlay {
            // 与 .ovl-mask 的 --scrim 对齐：浅色 rgba(11,14,21,.42)、深色 rgba(3,4,7,.6)
            let (scrim, a) = if dark { ((3u32, 4u32, 7u32), 0.6f32) } else { ((11u32, 14u32, 21u32), 0.42f32) };
            bg = dimmed(bg, scrim, a);
            fg = dimmed(fg, scrim, a);
        }
        let bg = colorref(bg.0, bg.1, bg.2);
        let fg = colorref(fg.0, fg.1, fg.2);
        let immersive: i32 = if dark { 1 } else { 0 };
        unsafe {
            // 20: 深色标题栏（Win10 1809+ / Win11）
            let r0 = DwmSetWindowAttribute(
                hwnd,
                DWMWA_USE_IMMERSIVE_DARK_MODE,
                &immersive as *const i32 as *const c_void,
                4,
            );
            // 35/36/34: 标题栏底色、标题文字色、边框色（Win11 22000+，旧系统返回错误码，忽略）
            let r1 = DwmSetWindowAttribute(
                hwnd,
                DWMWA_CAPTION_COLOR,
                &bg as *const u32 as *const c_void,
                4,
            );
            let r2 = DwmSetWindowAttribute(
                hwnd,
                DWMWA_TEXT_COLOR,
                &fg as *const u32 as *const c_void,
                4,
            );
            let r3 = DwmSetWindowAttribute(
                hwnd,
                DWMWA_BORDER_COLOR,
                &bg as *const u32 as *const c_void,
                4,
            );
            // DWM 只在非客户区刷新时才重绘标题栏：从深色切回浅色时如果只改属性，
            // 画面会仍然停在旧的深色底上（表现为「顶部一条深色不像主体」）。
            // 这里用 SWP_FRAMECHANGED 强制重算一次非客户区。
            let r4 = SetWindowPos(
                hwnd as *mut c_void,
                std::ptr::null_mut(),
                0,
                0,
                0,
                0,
                0x0001 | 0x0002 | 0x0004 | 0x0010 | 0x0020,
            );
            [r0, r1, r2, r3, r4]
        }
    }

    pub fn clipboard_files() -> Vec<String> {
        let mut out = Vec::new();
        unsafe {
            if IsClipboardFormatAvailable(CF_HDROP) == 0 {
                return out;
            }
            let mut opened = false;
            for _ in 0..6 {
                if OpenClipboard(std::ptr::null_mut()) != 0 {
                    opened = true;
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(25));
            }
            if !opened {
                return out;
            }
            let h = GetClipboardData(CF_HDROP);
            if !h.is_null() {
                let count = DragQueryFileW(h, u32::MAX, std::ptr::null_mut(), 0);
                for i in 0..count {
                    let need = DragQueryFileW(h, i, std::ptr::null_mut(), 0);
                    if need == 0 {
                        continue;
                    }
                    let mut buf = vec![0u16; need as usize + 1];
                    let n = DragQueryFileW(h, i, buf.as_mut_ptr(), need + 1);
                    if n > 0 {
                        buf.truncate(n as usize);
                        out.push(String::from_utf16_lossy(&buf));
                    }
                }
            }
            CloseClipboard();
        }
        out
    }
}
