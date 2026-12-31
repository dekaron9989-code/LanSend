export type Device = {
  id: string;
  alias: string;
  model: string;
  deviceType: string;
  ip: string;
  port: number;
  protocol: string;
  version: string;
  online: boolean;
  lastSeen: number;
  manual: boolean;
  /** 已收藏（信任）设备：收到文件不再询问 */
  favorite: boolean;
  /** 对端广播的 6 位连接码 */
  code: string;
};

export type MsgFile = {
  id: string;
  name: string;
  size: number;
  path: string;
  transferred: number;
  status: string;
};

export type Message = {
  id: string;
  deviceId: string;
  dir: "in" | "out";
  kind: "text" | "file" | "clipboard" | "system";
  text: string;
  files: MsgFile[];
  ts: number;
  state: string;
  /** 失败原因 */
  err: string;
};

export type Settings = {
  alias: string;
  port: number;
  downloadDir: string;
  clipboardSync: boolean;
  autoAccept: boolean;
  autoAcceptFavorites: boolean;
  pin: string;
  fingerprint: string;
  favorites: string[];
  code: string;
  alwaysOnTop: boolean;
  autoStart: boolean;
  /** 发送算 SHA-256、接收校验 */
  checksums: boolean;
  /** 启动时静默检查新版本 */
  checkUpdate: boolean;
};

export type SelfView = {
  alias: string;
  fingerprint: string;
  shortFingerprint: string;
  model: string;
  ip: string;
  ips: string[];
  port: number;
  protocol: string;
  qr: string;
  downloadDir: string;
  code: string;
};

export type ClipItem = {
  id: string;
  text: string;
  dir: string;
  from: string;
  ts: number;
};

export type Snapshot = {
  me: SelfView;
  settings: Settings;
  devices: Device[];
  messages: Record<string, Message[]>;
  clipboard: ClipItem[];
  version: string;
};

export type IncomingRequest = {
  requestId: string;
  device: Device;
  files: MsgFile[];
  total: number;
  resume?: number;
};

export type ScanProgress = {
  prefix: string;
  scanned: number;
  total: number;
  found: number;
  done: boolean;
  hint: string;
};

export type DiagStep = { name: string; ok: boolean; detail: string };
export type Diagnosis = { steps: DiagStep[]; hint: string };

/** 自动更新：GitHub Release 检查结果 */
export type UpdateInfo = {
  current: string;
  latest: string;
  hasUpdate: boolean;
  notes: string;
  assetName: string;
  assetUrl: string;
  size: number;
  sha256: string;
  source: string;
  error: string;
};

export type UpdateProgress = { received: number; total: number };

/** An unfinished incoming file retained for protocol resume. */
export type PartialTransfer = {
  target: string;
  name: string;
  size: number;
  received: number;
  modifiedMs: number;
  /** True while an accepted upload still owns this checkpoint; cannot delete. */
  active: boolean;
};

export type PartialCleanup = { removed: number; freed: number };
