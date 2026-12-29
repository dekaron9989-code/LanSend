import { useEffect, useState } from "react";
import { api } from "../bridge";

/**
 * Application-drawn titlebar. It sits inside the themed surface rather than
 * in the Windows non-client area, so its material and motion match the active
 * theme. Dragging uses Tauri's drag region; controls call narrow Rust commands.
 */
export default function ThemeTitleBar() {
  const [maximized, setMaximized] = useState(false);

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
    api.windowAction(action).then((v) => setMaximized(v)).catch(() => {});
  };

  return (
    <header
      className="theme-titlebar"
      data-tauri-drag-region
      onDoubleClick={(e) => {
        if (!(e.target as Element).closest(".tb-control")) run("maximize");
      }}
    >
      <div className="tb-lead" data-tauri-drag-region>
        <span className="tb-mark" data-tauri-drag-region><i>L</i></span>
        <b data-tauri-drag-region>LanSend</b>
        <span className="tb-edition" data-tauri-drag-region>LAN · DIRECT</span>
      </div>
      <div className="tb-status" data-tauri-drag-region>
        <span className="tb-pulse" /><span data-tauri-drag-region>局域网直连</span>
        <i>·</i><span data-tauri-drag-region>端到端 TLS</span><i>·</i><span data-tauri-drag-region>在线</span>
      </div>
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
