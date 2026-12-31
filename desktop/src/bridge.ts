import { invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";
import type {
  ClipItem,
  Device,
  Diagnosis,
  IncomingRequest,
  Message,
  PartialCleanup,
  PartialTransfer,
  ScanProgress,
  SelfView,
  Snapshot,
  UpdateInfo,
  UpdateProgress,
} from "./types";

/** 统一入口：任何 invoke 失败都回报给后端日志，便于排查（不影响原有错误抛出） */
function call<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  return invoke<T>(cmd, args).catch((e) => {
    const raw = typeof e === "string" ? e : JSON.stringify(e);
    void invoke("cmd_js_error", { msg: `${cmd} 失败: ${raw}` }).catch(() => {});
    // 后端错误本身已经是中文说明，界面上不要再套一层 "Error:/cmd_x 失败:"
    const clean = raw.replace(/^Error:\s*/i, "").replace(new RegExp(`^${cmd}\\s*失败[:：]\\s*`), "");
    throw new Error(clean);
  });
}

export const api = {
  snapshot: () => call<Snapshot>("cmd_snapshot"),
  sendText: (deviceId: string, text: string, pin?: string, existingMessageId?: string) =>
    call<Message>("cmd_send_text", {
      deviceId,
      text,
      pin: pin ?? null,
      existingMessageId: existingMessageId ?? null,
    }),
  sendFiles: (deviceId: string, paths: string[], pin?: string, existingMessageId?: string) =>
    call<Message>("cmd_send_files", {
      deviceId,
      paths,
      pin: pin ?? null,
      existingMessageId: existingMessageId ?? null,
    }),
  cancelSend: (messageId: string) => call<void>("cmd_cancel_send", { messageId }),
  answer: (requestId: string, accept: boolean) => call<void>("cmd_answer_request", { requestId, accept }),
  connect: (input: string) => call<Device>("cmd_connect", { input }),
  setAlias: (alias: string) => call<SelfView>("cmd_set_alias", { alias }),
  setDownloadDir: (dir: string) => call<SelfView>("cmd_set_download_dir", { dir }),
  setAutoAccept: (enabled: boolean) => call<boolean>("cmd_set_auto_accept", { enabled }),
  /** 仅收藏（信任）设备自动接收，与 setAutoAccept 互斥 */
  setAutoAcceptFavorites: (enabled: boolean) =>
    call<boolean>("cmd_set_auto_accept_favorites", { enabled }),
  /** 本机接收 PIN：空字符串表示关闭 */
  setPin: (pin: string) => call<string>("cmd_set_pin", { pin }),
  copyText: (text: string) => call<void>("cmd_copy_text", { text }),
  clearChat: (deviceId: string) => call<void>("cmd_clear_chat", { deviceId }),
  removeDevice: (deviceId: string) => call<void>("cmd_remove_device", { deviceId }),
  deleteTransferFile: (deviceId: string, messageId: string, fileId: string, deleteFromDisk: boolean) =>
    call<Record<string, Message[]>>("cmd_delete_transfer_file", {
      deviceId,
      messageId,
      fileId,
      deleteFromDisk,
    }),
  clearTransferHistory: () => call<Record<string, Message[]>>("cmd_clear_transfer_history"),
  openPath: (path: string) => call<void>("cmd_open_path", { path }),
  revealPath: (path: string) => call<void>("cmd_reveal_path", { path }),
  refresh: () => call<void>("cmd_refresh"),
  listPartials: () => call<PartialTransfer[]>("cmd_list_partials"),
  deletePartial: (target: string) => call<PartialCleanup>("cmd_delete_partial", { target }),
  clearPartials: () => call<PartialCleanup>("cmd_clear_partials"),
  clipHistory: () => call<ClipItem[]>("cmd_clip_history"),
  resetDefaults: () => call<SelfView>("cmd_reset_defaults"),
  setTitlebar: (theme: "light" | "dark", caption: string, foreground: string, overlay = false) =>
    call<void>("cmd_set_titlebar", { theme, caption, foreground, overlay }),
  windowAction: (action: "minimize" | "maximize" | "close" | "state" | "system_menu") =>
    call<boolean>("cmd_window_action", { action }),
  /** 读取资源管理器里 Ctrl+C 复制的文件路径；没有文件时返回空数组 */
  clipboardFiles: () => call<string[]>("cmd_clipboard_files"),
  /** 重发一条失败的文件消息（只重发没成功的文件） */
  retrySend: (deviceId: string, messageId: string, pin?: string) =>
    call<Message>("cmd_retry_send", { deviceId, messageId, pin: pin ?? null }),
  /** 跨网段扫描（TCP 探测），prefix 留空则扫本机所有网卡的 /24 */
  scan: (prefix: string, port: number) => call<ScanProgress>("cmd_scan", { prefix, port }),
  scanStop: () => call<void>("cmd_scan_stop"),
  diagnose: (ip: string, port: number) => call<Diagnosis>("cmd_diagnose", { ip, port }),
  connectCode: (code: string) => call<Device>("cmd_connect_code", { code }),
  toggleFavorite: (deviceId: string) => call<boolean>("cmd_toggle_favorite", { deviceId }),
  setAlwaysOnTop: (enabled: boolean) => call<boolean>("cmd_set_always_on_top", { enabled }),
  setAutostart: (enabled: boolean) => call<boolean>("cmd_set_autostart", { enabled }),
  regenerateCode: () => call<SelfView>("cmd_regenerate_code"),
  /** 文件校验开关（SHA-256） */
  setChecksums: (on: boolean) => call<boolean>("cmd_set_checksums", { on }),
  /** 启动时自动检查更新 */
  setCheckUpdate: (on: boolean) => call<boolean>("cmd_set_check_update", { on }),
  checkUpdate: () => call<UpdateInfo>("cmd_check_update"),
  downloadUpdate: (url: string, name: string, sha256: string) =>
    call<string>("cmd_download_update", { url, name, sha256 }),
  installUpdate: (path: string) => call<void>("cmd_install_update", { path }),
  openUpdateDir: (path: string) => call<void>("cmd_open_update_dir", { path }),
};

export const events = {
  onDevices: (cb: (devices: Device[]) => void) =>
    listen<Device[]>("devices", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onMessage: (cb: (msg: Message) => void) =>
    listen<Message>("message", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onIncoming: (cb: (req: IncomingRequest) => void) =>
    listen<IncomingRequest>("incoming", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onIncomingClosed: (cb: (requestId: string) => void) =>
    listen<{ requestId: string }>("incoming-closed", (e) => cb(e.payload.requestId)) as Promise<UnlistenFn>,
  onNotify: (cb: (payload: { kind: string; deviceId: string; text: string }) => void) =>
    listen<{ kind: string; deviceId: string; text: string }>("notify", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onMe: (cb: (me: SelfView) => void) =>
    listen<SelfView>("me", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onScan: (cb: (p: ScanProgress) => void) =>
    listen<ScanProgress>("scan", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onUpdateProgress: (cb: (p: UpdateProgress) => void) =>
    listen<UpdateProgress>("update-progress", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onOpenConversation: (cb: (payload: { deviceId: string; kind: string }) => void) =>
    listen<{ deviceId: string; kind: string }>("open-conversation", (e) => cb(e.payload)) as Promise<UnlistenFn>,
  onNetworkChanged: (cb: (ips: string[]) => void) =>
    listen<{ ips: string[] }>("network-changed", (e) => cb(e.payload.ips)) as Promise<UnlistenFn>,
};

/** 十进制单位（1 KB = 1000 B），跟 Windows 资源管理器、手机上的显示一致 */
export function humanSize(n: number): string {
  if (!n) return "0 B";
  const units = ["B", "KB", "MB", "GB", "TB"];
  let v = n;
  let i = 0;
  while (v >= 1000 && i < units.length - 1) {
    v /= 1000;
    i += 1;
  }
  return i === 0 ? `${n} B` : `${v.toFixed(v >= 100 ? 0 : 1)} ${units[i]}`;
}

export function timeLabel(ts: number): string {
  const d = new Date(ts);
  const now = new Date();
  const pad = (x: number) => String(x).padStart(2, "0");
  const hm = `${pad(d.getHours())}:${pad(d.getMinutes())}`;
  if (d.toDateString() === now.toDateString()) return hm;
  return `${d.getMonth() + 1}/${d.getDate()} ${hm}`;
}
