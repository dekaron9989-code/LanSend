import { useEffect, useState } from "react";
import { api } from "../bridge";
import type { SelfView } from "../types";

/**
 * Application-drawn titlebar. It sits inside the themed surface rather than
 * in the Windows non-client area, so its material and motion match the active
 * theme. Dragging uses Tauri's drag region; controls call narrow Rust commands.
 */
export default function ThemeTitleBar({ me, ready, onStatusClick }: { me: SelfView | null; ready: boolean; onStatusClick: () => void }) {
  const [maximized, setMaximized] = useState(false);
  const online = ready && !!me;
  const tls = online && (me?.protocol || "").toLowerCase() === "https";
  const statusTitle = online
    ? `本机接收服务正常 · ${tls ? "HTTPS 加密" : "HTTP 明文"} · ${me?.ip}:${me?.port}，点击运行连接诊断`
    : "本机接收服务尚未就绪，点击查看诊断";

  useEffect(() => {
    let alive = true;
    const sync = () => api.windowAction("state").then((v) => { if (alive) setMaximized(v); }).catch(() => {});
    sync();
    const timer = window.setInterval(sync, 700);
    return () => {
      alive = false;
      window.clearInterval(timer);
    };
  }, []);

  const run = (action: "minimize" | "maximize" | "close") => {
    if (action === "minimize" || action === "close") {
      // Stop expensive global animation work while the window is not visible.
      document.documentElement.dataset.motionSuspended = "true";
    }
    api.windowAction(action).then((v) => setMaximized(v)).catch(() => {});
  };

  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.altKey && !e.ctrlKey && !e.metaKey && e.code === "Space") {
        e.preventDefault();
        api.windowAction("system_menu").catch(() => {});
      }
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, []);

  return (
    <header
      className="theme-titlebar"
      data-tauri-drag-region
      onDoubleClick={(e) => {
        if (!(e.target as Element).closest(".tb-control")) run("maximize");
      }}
      onContextMenu={(e) => {
        e.preventDefault();
        api.windowAction("system_menu").catch(() => {});
      }}
    >
      <div className="tb-lead" data-tauri-drag-region>
        <span className="tb-mark" data-tauri-drag-region><i>L</i></span>
        <b data-tauri-drag-region>LanSend</b>
        <span className="tb-edition" data-tauri-drag-region>LAN · DIRECT</span>
      </div>
      <button type="button" className={`tb-status ${online ? "is-online" : "is-offline"}`} title={statusTitle} aria-label={statusTitle} onClick={onStatusClick}>
        <span className="tb-pulse" />
        {online ? (
          <>
            <span>局域网直连</span><i>·</i><span>{tls ? "HTTPS 加密" : "HTTP 明文"}</span><i>·</i><span>在线 :{me?.port}</span>
          </>
        ) : (
          <span>{ready ? "接收服务离线 · 点击诊断" : "正在启动接收服务…"}</span>
        )}
      </button>
      <div className="tb-controls">
        <button type="button" className="tb-control" title="最小化" aria-label="最小化" onClick={() => run("minimize")}>
          <svg width="11" height="11" viewBox="0 0 11 11"><path d="M1 6h9" stroke="currentColor" strokeWidth="1.1" /></svg>
        </button>
        <button type="button" className="tb-control" title={maximized ? "还原" : "最大化"} aria-label={maximized ? "还原" : "最大化"} onClick={() => run("maximize")}>
          {maximized
            ? <svg width="11" height="11" viewBox="0 0 11 11"><rect x="1.5" y="3" width="6" height="6" rx=".8" fill="none" stroke="currentColor" strokeWidth="1.05"/><path d="M3.5 3V1.6a.6.6 0 0 1 .6-.6h4.8a.6.6 0 0 1 .6.6v4.8a.6.6 0 0 1-.6.6H8.3" fill="none" stroke="currentColor" strokeWidth="1.05"/></svg>
            : <svg width="11" height="11" viewBox="0 0 11 11"><rect x="1.6" y="1.6" width="7.8" height="7.8" rx=".8" fill="none" stroke="currentColor" strokeWidth="1.05"/></svg>}
        </button>
        <button type="button" className="tb-control tb-close" title="关闭到托盘" aria-label="关闭到托盘" onClick={() => run("close")}>
          <svg width="11" height="11" viewBox="0 0 11 11"><path d="m1.7 1.7 7.6 7.6m0-7.6L1.7 9.3" stroke="currentColor" strokeWidth="1.1" strokeLinecap="round"/></svg>
        </button>
      </div>
    </header>
  );
}
