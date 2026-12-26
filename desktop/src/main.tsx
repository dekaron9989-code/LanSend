import React from "react";
import ReactDOM from "react-dom/client";
import { invoke } from "@tauri-apps/api/core";
import { HeroUIProvider } from "@heroui/react";
import App from "./App";
import "./index.css";

// 运行期错误统一回报给后端日志，便于在没有 DevTools 的发行版里排查
const report = (msg: string) => {
  void invoke("cmd_js_error", { msg: msg.slice(0, 2000) }).catch(() => {});
};
window.addEventListener("error", (e) => {
  report(`window.error: ${e.message} @ ${e.filename}:${e.lineno}:${e.colno}`);
});
window.addEventListener("unhandledrejection", (e) => {
  const r = e.reason as unknown;
  report(`unhandledrejection: ${r instanceof Error ? `${r.name}: ${r.message}\n${r.stack ?? ""}` : String(r)}`);
});
report(
  `viewport ${window.innerWidth}x${window.innerHeight} dpr=${window.devicePixelRatio} doc=${document.documentElement.clientWidth}x${document.documentElement.clientHeight}`
);

ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(
  <React.StrictMode>
    <HeroUIProvider>
      <App />
    </HeroUIProvider>
  </React.StrictMode>
);
