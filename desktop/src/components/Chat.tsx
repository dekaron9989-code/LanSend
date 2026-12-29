import { useEffect, useRef, useState } from "react";
import { convertFileSrc } from "@tauri-apps/api/core";
import { Badge, Button, Progress, ScrollShadow, Tooltip } from "@heroui/react";
import type { Device, Message, MsgFile, SelfView } from "../types";
import { api, humanSize, timeLabel } from "../bridge";
import { MenuItem, PopMenu } from "./Overlay";
import DeviceMark, { brandOf } from "./DeviceMark";
import {
  IconArchive,
  IconBolt,
  IconCopy,
  IconFile,
  IconFolder,
  IconFolderOpen,
  IconImage,
  IconLaptop,
  IconMore,
  IconMusic,
  IconPaperclip,
  IconPhone,
  IconRefresh,
  IconSend,
  IconShield,
  IconStar,
  IconTrash,
  IconUpload,
  IconVideo,
  IconX,
} from "../Icons";

type Props = {
  device: Device | null;
  me: SelfView | null;
  messages: Message[];
  dragging: boolean;
  onSendText: (text: string) => void;
  onPickFiles: () => void;
  onPickFolder: () => void;
  onOpenReceiveDir: () => void;
  onClearChat: () => void;
  onRemoveDevice: () => void;
  onCopy: (text: string) => void;
  onOpenFile: (path: string) => void;
  onReveal: (path: string) => void;
  onDeleteFile: (messageId: string, fileId: string, name: string) => void;
  pausedSends: Record<string, boolean>;
  onPauseSend: (messageId: string, paused: boolean) => void;
  onCancelSend: (messageId: string) => void;
  onDropFiles: (paths: string[]) => void;
  onPasteFiles: (paths: string[]) => void;
  onNotify: (text: string) => void;
  onConnect: () => void;
  onQR: () => void;
  onRetry: (messageId: string) => void;
  onToggleFavorite: () => void;
};

/** 按扩展名给文件配一个彩色小方块，比清一色灰图标更好认 */
function isImageName(name: string) {
  const ext = name.toLowerCase().split(".").pop() || "";
  return ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "heic", "avif"].includes(ext);
}

function fileKind(name: string) {
  const ext = name.toLowerCase().split(".").pop() || "";
  if (["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "heic"].includes(ext))
    return { icon: <IconImage size={18} />, tint: "text-[#3B82F6] bg-[#3B82F6]/12" };
  if (["mp4", "mov", "mkv", "avi", "webm"].includes(ext))
    return { icon: <IconVideo size={18} />, tint: "text-[#8B5CF6] bg-[#8B5CF6]/12" };
  if (["mp3", "wav", "flac", "aac", "m4a"].includes(ext))
    return { icon: <IconMusic size={18} />, tint: "text-[#EC4899] bg-[#EC4899]/12" };
  if (["zip", "7z", "rar", "tar", "gz"].includes(ext))
    return { icon: <IconArchive size={18} />, tint: "text-[#F59E0B] bg-[#F59E0B]/14" };
  if (["pdf"].includes(ext))
    return { icon: <IconFile size={18} />, tint: "text-[#EF4444] bg-[#EF4444]/12" };
  if (["doc", "docx", "txt", "md", "rtf"].includes(ext))
    return { icon: <IconFile size={18} />, tint: "text-[#0EA5E9] bg-[#0EA5E9]/12" };
  if (["xls", "xlsx", "csv"].includes(ext))
    return { icon: <IconFile size={18} />, tint: "text-[#10B981] bg-[#10B981]/12" };
  return { icon: <IconFile size={18} />, tint: "text-ink-soft bg-[color:var(--line)]" };
}

function FileRow({
  file,
  dir,
  state,
  out,
  onOpen,
  onReveal,
  onDelete,
  paused,
  onPause,
  onCancel,
}: {
  file: MsgFile;
  dir: string;
  state: string;
  out: boolean;
  onOpen: (p: string) => void;
  onReveal: (p: string) => void;
  onDelete: () => void;
  paused: boolean;
  onPause: () => void;
  onCancel: () => void;
}) {
  const sending =
    file.status === "sending" ||
    (state === "sending" && file.status !== "done") ||
    (state === "receiving" && file.status !== "done" && file.status !== "failed");
  const pct = file.size > 0 ? Math.min(100, Math.round((file.transferred / file.size) * 100)) : 0;
  // 速度/剩余时间：进度事件约 8fps 推过来，这里按 400ms 采样做一次指数平滑，避免数字乱跳
  const sample = useRef({ sent: 0, t: 0, speed: 0 });
  let speed = 0;
  if (sending) {
    const now = Date.now();
    const s = sample.current;
    if (s.t === 0) {
      s.t = now;
      s.sent = file.transferred;
    } else if (file.transferred !== s.sent) {
      const dt = (now - s.t) / 1000;
      if (dt >= 0.4) {
        const inst = Math.max(0, file.transferred - s.sent) / dt;
        s.speed = s.speed > 0 ? s.speed * 0.6 + inst * 0.4 : inst;
        s.sent = file.transferred;
        s.t = now;
      }
    }
    speed = s.speed;
  }
  const rest = Math.max(0, file.size - file.transferred);
  const eta = speed > 1 ? rest / speed : 0;
  const speedText = speed > 1 ? `${humanSize(speed)}/s` : "";
  const etaTotal = Math.round(eta);
  const etaText =
    eta > 0 && eta < 86400
      ? eta >= 60
        ? `${Math.floor(etaTotal / 60)}:${String(etaTotal % 60).padStart(2, "0")}`
        : `${Math.max(1, etaTotal)} 秒`
      : "";
  const failed = file.status === "failed" || state === "failed";
  const canceled = state === "canceled" || file.status === "canceled";
  const done = file.status === "done";
  const kind = fileKind(file.name);
  const isImage = isImageName(file.name);
  const [broken, setBroken] = useState(false);
  const [menu, setMenu] = useState<{ x: number; y: number } | null>(null);
  useEffect(() => {
    if (!menu) return;
    const close = () => setMenu(null);
    const key = (e: KeyboardEvent) => e.key === "Escape" && close();
    window.addEventListener("pointerdown", close);
    window.addEventListener("keydown", key);
    window.addEventListener("blur", close);
    return () => {
      window.removeEventListener("pointerdown", close);
      window.removeEventListener("keydown", key);
      window.removeEventListener("blur", close);
    };
  }, [menu]);
  useEffect(() => {
    setBroken(false);
  }, [file.status, file.path]);
  useEffect(() => {
    if (!sending) sample.current = { sent: 0, t: 0, speed: 0 };
  }, [sending]);
  // 发出的气泡是渐变紫底，写死的深色语义 token 会糊在紫底上，改成跟随气泡前景色
  const chip = out ? "bg-black/15 text-[color:var(--accent-fg)]" : kind.tint;
  const meta = out ? "text-[color:var(--accent-fg)] opacity-75" : "text-ink-mute";
  const act = out
    ? "text-[color:var(--accent-fg)] opacity-60 hover:opacity-100"
    : "text-ink-mute hover:text-accent";
  const open = () => onOpen(file.path);
  const openContext = (e: React.MouseEvent) => {
    if (!sending && (!done || !file.path)) return;
    e.preventDefault();
    e.stopPropagation();
    setMenu({ x: Math.max(8, Math.min(e.clientX, window.innerWidth - 188)), y: Math.max(8, Math.min(e.clientY, window.innerHeight - (sending ? 92 : 116))) });
  };
  const contextMenu = menu && (
    <div
      role="menu"
      aria-label={`${file.name} 文件操作`}
      onPointerDown={(e) => e.stopPropagation()}
      onContextMenu={(e) => e.preventDefault()}
      className="fixed z-[210] w-[180px] rounded-[12px] bg-surface shadow-float ring-1 ring-[color:var(--line)] p-1.5 text-[12.5px]"
      style={{ left: menu.x, top: menu.y }}
    >
      {sending ? (
        <>
          <button type="button" role="menuitem" className="w-full h-8 px-2.5 rounded-[8px] flex items-center gap-2 text-left text-ink-soft hover:bg-raised hover:text-ink" onClick={() => { setMenu(null); onPause(); }}>
            <IconBolt size={14} /> {paused ? "继续发送" : "暂停发送"}
          </button>
          <button type="button" role="menuitem" className="w-full h-8 px-2.5 rounded-[8px] flex items-center gap-2 text-left text-danger hover:bg-danger/10" onClick={() => { setMenu(null); onCancel(); }}>
            <IconX size={14} /> 取消发送
          </button>
        </>
      ) : (
        <>
          <button type="button" role="menuitem" className="w-full h-8 px-2.5 rounded-[8px] flex items-center gap-2 text-left text-ink-soft hover:bg-raised hover:text-ink" onClick={() => { setMenu(null); open(); }}>
            <IconFolderOpen size={14} /> 打开
          </button>
          <button type="button" role="menuitem" className="w-full h-8 px-2.5 rounded-[8px] flex items-center gap-2 text-left text-ink-soft hover:bg-raised hover:text-ink" onClick={() => { setMenu(null); onReveal(file.path); }}>
            <IconFolder size={14} /> 打开所在文件夹
          </button>
          <button type="button" role="menuitem" className="w-full h-8 px-2.5 rounded-[8px] flex items-center gap-2 text-left text-danger hover:bg-danger/10" onClick={() => { setMenu(null); onDelete(); }}>
            <IconTrash size={14} /> 删除文件
          </button>
        </>
      )}
    </div>
  );

  // 图片：直接铺一张缩略图，单击/双击都能打开；缩略图加载失败时退回普通文件行
  if (isImage && !broken && file.status === "done") {
    return (
      <div className="py-0.5">
        <button
          type="button"
          onClick={open}
          onContextMenu={openContext}
          title="点击打开原图"
          className="block rounded-[12px] overflow-hidden bg-black/10 max-w-[300px] focus:outline-none focus-visible:ring-2 focus-visible:ring-white/40"
        >
          <img
            src={convertFileSrc(file.path)}
            alt={file.name}
            onError={() => setBroken(true)}
            className="block max-h-[240px] max-w-full object-cover transition-transform duration-150 hover:scale-[1.015]"
            draggable={false}
          />
        </button>
        <div className="flex items-center gap-2 mt-1.5">
          <span className={`text-[11.5px] truncate max-w-[220px] selectable ${meta}`} title={file.name}>
            {file.name}
          </span>
          <span className={`num text-[11px] ${meta}`}>{humanSize(file.size)}</span>
          {done && <span className={`text-[11px] ${meta}`}>· 已完成</span>}
          {failed && <span className="text-[11px] text-danger">· 失败</span>}
        </div>
        {contextMenu}
      </div>
    );
  }

  return (
    <div
      className="flex items-center gap-2.5 py-0.5 w-fit min-w-[236px] max-w-[344px]"
      onContextMenu={openContext}
      onDoubleClick={(e) => {
        if (done && !(e.target as Element).closest("button")) open();
      }}
      title={done ? "双击打开" : undefined}
    >
      <span className={`h-9 w-9 shrink-0 rounded-[11px] flex items-center justify-center ${chip}`}>
        {kind.icon}
      </span>
      <span className="min-w-0 flex-1">
        <span className="block text-[13.5px] truncate selectable" title={file.name}>
          {file.name}
        </span>
        <span className={`num mt-0.5 block text-[11.5px] ${meta}`}>
          {humanSize(file.size)}
          {sending && (paused
            ? ` · 已暂停${pct > 0 ? ` · ${pct}%` : ""}`
            : file.transferred === 0
              ? ` · ${state === "receiving" ? "等待接收…" : "准备中…"}`
              : ` · ${pct}%${speedText ? ` · ${speedText}` : ""}${etaText ? ` · 剩 ${etaText}` : ""}`)}
          {done && " · 已完成"}
          {canceled && " · 已取消"}
          {failed && <span className="text-danger"> · 失败</span>}
        </span>
        {sending && (
          <Progress
            size="sm"
            value={pct}
            className="mt-1.5 h-1"
            classNames={{
              track: out
                ? "bg-black/15"
                : "bg-[color-mix(in_srgb,var(--accent)_16%,transparent)]",
              indicator: out ? "bg-[color:var(--accent-fg)]" : "grad",
            }}
            aria-label="传输进度"
          />
        )}
      </span>
      <span className="flex items-center gap-0.5 shrink-0 opacity-0 transition-opacity duration-150 group-hover/bubble:opacity-100 focus-within:opacity-100">
        {done && (
          <Tooltip content="打开文件">
            <Button
              isIconOnly
              size="sm"
              variant="light"
              className={`w-7 h-7 min-w-0 ${act}`}
              onPress={open}
            >
              <IconFolderOpen size={15} />
            </Button>
          </Tooltip>
        )}
        <Tooltip content="在文件夹中显示">
          <Button
            isIconOnly
            size="sm"
            variant="light"
            className={`w-7 h-7 min-w-0 ${act}`}
            onPress={() => onReveal(file.path)}
          >
            <IconFolder size={15} />
          </Button>
        </Tooltip>
      </span>
      {contextMenu}
    </div>
  );
}

function Bubble({
  msg,
  onCopy,
  onOpenFile,
  onReveal,
  onDeleteFile,
  paused = false,
  onPause,
  onCancel,
  onRetry,
}: {
  msg: Message;
  onCopy: (t: string) => void;
  onOpenFile: (p: string) => void;
  onReveal: (p: string) => void;
  onDeleteFile: (messageId: string, fileId: string, name: string) => void;
  paused?: boolean;
  onPause?: () => void;
  onCancel?: () => void;
  onRetry: (messageId: string) => void;
}) {
  if (msg.kind === "system") {
    return (
      <div className="flex justify-center my-2">
        <span className="text-[11.5px] text-ink-mute bg-raised shadow-hair rounded-full px-3 py-1">
          {msg.text}
        </span>
      </div>
    );
  }
  const out = msg.dir === "out";
  const failed = msg.state === "failed";
  const canceled = msg.state === "canceled";
  return (
    <div className={`msg-enter flex ${out ? "justify-end" : "justify-start"} mb-3`}>
      <div className={`group/bubble max-w-[76%] ${out ? "items-end" : "items-start"} flex flex-col`}>
        <div
          className={[
            "text-[13.5px] leading-[1.65] px-3.5 py-2.5",
            out
              ? "grad grad-ink rounded-[16px] bubble-out shadow-glow"
              : "in-bubble text-ink rounded-[16px] bubble-in shadow-hair",
          ].join(" ")}
        >
          {(msg.kind === "text" || msg.kind === "clipboard") && (
            <div className="whitespace-pre-wrap break-words selectable">{msg.text}</div>
          )}
          {msg.kind === "file" &&
            msg.files.map((f) => (
              <FileRow
                key={f.id}
                file={f}
                dir={msg.dir}
                state={msg.state}
                out={out}
                onOpen={onOpenFile}
                onReveal={onReveal}
                onDelete={() => onDeleteFile(msg.id, f.id, f.name)}
                paused={paused}
                onPause={() => onPause?.()}
                onCancel={() => onCancel?.()}
              />
            ))}
        </div>
        <div className="flex items-center gap-2 px-1 mt-1.5">
          <span className="num text-[11px] text-ink-mute">{timeLabel(msg.ts)}</span>
          {failed && (
            <span
              className="text-[11px] text-danger cursor-default"
              title={msg.err || "发送失败"}
            >
              {out ? "发送失败" : "接收失败"}
            </span>
          )}
          {canceled && (
            <span className="text-[11px] text-ink-mute">{out ? "已取消发送" : "已取消"}</span>
          )}
          {failed && out && (msg.kind === "file" || msg.files.length > 0) && (
            <button
              className="flex items-center gap-1 h-5 px-1.5 rounded-full text-[11px] text-accent bg-accent-soft hover:bg-[color-mix(in_srgb,var(--accent)_22%,transparent)] transition-colors"
              onClick={() => onRetry(msg.id)}
            >
              <IconRefresh size={11} /> 重试
            </button>
          )}
          {msg.kind !== "file" && (
            <button
              className="text-[11px] text-ink-mute hover:text-accent transition-all flex items-center gap-0.5 opacity-0 group-hover/bubble:opacity-100 group-focus-within/bubble:opacity-100 focus-visible:opacity-100"
              onClick={() => onCopy(msg.text)}
            >
              <IconCopy size={11} /> 复制
            </button>
          )}
        </div>
        {failed && !!msg.err && (
          <div className="mt-1 px-1 max-w-[320px] text-[11px] leading-relaxed text-danger break-words" role="status">
            {msg.err}
          </div>
        )}
      </div>
    </div>
  );
}

/** 空状态插画：两台设备 + 虚线传输路径 */
function PairArt({ size = 132 }: { size?: number }) {
  return (
    <svg width={size} height={size * 0.72} viewBox="0 0 132 95" fill="none">
      <defs>
        <linearGradient id="pairGrad" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="var(--accent)" />
          <stop offset="1" stopColor="var(--accent-2)" />
        </linearGradient>
      </defs>
      <rect x="6" y="22" width="42" height="54" rx="10" stroke="var(--line-strong)" strokeWidth="1.6" />
      <rect x="15" y="31" width="24" height="26" rx="5" stroke="var(--line-strong)" strokeWidth="1.2" opacity=".7" />
      <rect x="84" y="34" width="42" height="30" rx="8" stroke="var(--line-strong)" strokeWidth="1.6" />
      <path d="M84 54h42" stroke="var(--line-strong)" strokeWidth="1.3" opacity=".6" />
      <path
        d="M50 46h18c6 0 6-8 12-8"
        stroke="url(#pairGrad)"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeDasharray="4 5"
      />
      <circle cx="46" cy="46" r="3.4" fill="url(#pairGrad)" />
      <circle cx="80" cy="38" r="3.4" fill="url(#pairGrad)" />
      <circle cx="66" cy="46" r="11" fill="url(#pairGrad)" opacity=".1" />
    </svg>
  );
}

function EmptyState({ onConnect, onQR }: { onConnect: () => void; onQR: () => void }) {
  return (
    <div className="flex-1 flex flex-col items-center justify-center px-10 text-center">
      <div className="rounded-[26px] bg-raised shadow-hair px-8 py-7 mb-6">
        <PairArt />
      </div>
      <h2 className="text-[18px] font-semibold tracking-[-0.01em]">选一台设备，像聊天一样传文件</h2>
      <p className="mt-2 text-[13px] leading-relaxed text-ink-soft max-w-[420px]">
        同一局域网内自动发现设备，点开即是会话：文字、文件都能直接发。
        数据只在本地网络里走，不经过任何服务器。
      </p>
      <div className="mt-6 flex gap-2">
        <Button
          radius="md"
          className="h-9 text-[13px] bg-surface text-ink-soft shadow-hair data-[hover=true]:bg-raised data-[hover=true]:text-ink"
          variant="flat"
          startContent={<IconSend size={14} />}
          onPress={onConnect}
        >
          输入 IP 连接
        </Button>
        <Button
          radius="md"
          className="h-9 text-[13px] grad grad-ink shadow-glow"
          startContent={<IconShield size={14} />}
          onPress={onQR}
        >
          扫码连接
        </Button>
      </div>
      <div className="mt-9 grid grid-cols-3 gap-2.5 text-left max-w-[540px] w-full">
        {[
          ["聊天式收发", "文字、文件混排，历史留痕"],
          ["粘贴即发送", "资源管理器复制文件，Ctrl+V 直接发"],
          ["完全离线", "不联网也能传，速度更快"],
        ].map(([t, d]) => (
          <div key={t} className="rounded-[14px] bg-raised shadow-hair px-3.5 py-3">
            <div className="text-[12.5px] font-medium text-ink">{t}</div>
            <div className="mt-1 text-[11.5px] leading-relaxed text-ink-mute">{d}</div>
          </div>
        ))}
      </div>
    </div>
  );
}

export default function Chat({
  device,
  me,
  messages,
  dragging,
  onSendText,
  onPickFiles,
  onPickFolder,
  onOpenReceiveDir,
  onClearChat,
  onRemoveDevice,
  onCopy,
  onOpenFile,
  onReveal,
  onDeleteFile,
  pausedSends,
  onPauseSend,
  onCancelSend,
  onPasteFiles,
  onNotify,
  onConnect,
  onQR,
  onRetry,
  onToggleFavorite,
}: Props) {
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [menu, setMenu] = useState<"more" | "clip" | null>(null);
  const scrollRef = useRef<HTMLDivElement>(null);
  const contentRef = useRef<HTMLDivElement>(null);
  const activeSample = useRef({ bytes: 0, at: 0, speed: 0 });
  const textareaRef = useRef<HTMLTextAreaElement>(null);
  const stickToBottomRef = useRef(true);
  const draftKey = device?.id ?? "";
  const brand = device ? brandOf(device) : null;
  const text = drafts[draftKey] ?? "";
  const setText = (v: string) => setDrafts((d) => ({ ...d, [draftKey]: v }));
  const lastState = messages[messages.length - 1]?.state;
  const activeTransfer = messages.some(
    (m) => m.kind === "file" && (m.state === "sending" || m.state === "receiving") &&
      m.files.some((f) => f.status !== "done" && f.status !== "failed")
  );
  const activePaused = messages.some(
    (m) => m.kind === "file" && m.state === "sending" && !!pausedSends[m.id] &&
      m.files.some((f) => f.status !== "done" && f.status !== "failed")
  );
  let activeSpeed = 0;
  if (activeTransfer) {
    const now = Date.now();
    const bytes = messages.reduce(
      (sum, m) => sum + (m.kind === "file" ? m.files.reduce((n, f) => n + (f.status === "done" ? f.size : Math.min(f.transferred, f.size)), 0) : 0),
      0
    );
    const s = activeSample.current;
    if (s.at === 0) {
      s.bytes = bytes;
      s.at = now;
    } else if (bytes !== s.bytes) {
      const dt = (now - s.at) / 1000;
      if (dt >= 0.25) {
        const instant = Math.max(0, bytes - s.bytes) / dt;
        s.speed = s.speed > 0 ? s.speed * 0.55 + instant * 0.45 : instant;
        s.bytes = bytes;
        s.at = now;
      }
    }
    activeSpeed = s.speed;
  } else if (activeSample.current.at !== 0) {
    activeSample.current = { bytes: 0, at: 0, speed: 0 };
  }

  useEffect(() => {
    stickToBottomRef.current = true;
    const el = scrollRef.current;
    if (el) el.scrollTop = el.scrollHeight;
  }, [device?.id]);

  useEffect(() => {
    if (!stickToBottomRef.current) return;
    const el = scrollRef.current;
    if (el) el.scrollTop = el.scrollHeight;
  }, [messages.length, lastState]);

  useEffect(() => {
    const el = textareaRef.current;
    if (el && !text) el.style.height = "auto";
  }, [text, draftKey]);

  /* 缩略图/长文件名加载完会把列表撑高：只要用户原本就贴着底部，就继续跟随，
     否则别抢走他正在往上翻的历史 */
  useEffect(() => {
    const el = scrollRef.current;
    const inner = contentRef.current;
    if (!el || !inner || typeof ResizeObserver === "undefined") return;
    const ro = new ResizeObserver(() => {
      if (stickToBottomRef.current && el.scrollHeight - el.scrollTop - el.clientHeight < 200) {
        el.scrollTop = el.scrollHeight;
      }
    });
    ro.observe(inner);
    return () => ro.disconnect();
  }, [device?.id]);

  /* 资源管理器里 Ctrl+C 复制的文件，粘到窗口里就直接发 */
  useEffect(() => {
    const onPaste = (e: ClipboardEvent) => {
      const dt = e.clipboardData;
      if (!dt) return;
      const hasFiles = dt.files.length > 0 || Array.from(dt.types).includes("Files");
      if (!hasFiles) return;
      e.preventDefault();
      void api
        .clipboardFiles()
        .then((paths) => {
          if (paths.length) onPasteFiles(paths);
          else onNotify("剪贴板里没有本地文件（网页里复制的图片没有真实路径，先存到本地再发）");
        })
        .catch(() => onNotify("读取剪贴板失败，请重试"));
    };
    window.addEventListener("paste", onPaste);
    return () => window.removeEventListener("paste", onPaste);
  }, [onPasteFiles, onNotify]);

  if (!device) {
    return (
      <section className="chat-panel flex-1 min-w-0 flex flex-col relative">
        <EmptyState onConnect={onConnect} onQR={onQR} />
      </section>
    );
  }

  const send = () => {
    const t = text.trim();
    if (!t) return;
    onSendText(t);
    setText("");
  };

  return (
    <section className="chat-panel flex-1 min-w-0 flex flex-col relative">
      <header className="bar h-[54px] shrink-0 px-4 flex items-center gap-2.5 border-b">
        <Badge
          isDot
          color={device.online ? "success" : "default"}
          placement="bottom-right"
          shape="circle"
          size="sm"
          classNames={{ badge: "border-2 border-[var(--surface)]" }}
        >
          <span className="flex items-center justify-center">
            <DeviceMark device={device} size={32} radius={11} active={device.online} />
          </span>
        </Badge>
        <div className="min-w-0">
          <div className="flex items-center gap-1.5">
            <span className="text-[14px] font-semibold truncate">{device.alias}</span>
            {brand && (
              <span
                className="text-[10.5px] leading-[15px] px-1.5 rounded-full text-white shrink-0"
                style={{ background: `linear-gradient(135deg, ${brand.from}, ${brand.to})` }}
              >
                {brand.name}
              </span>
            )}
            <span
              className={[
                "inline-flex items-center gap-1 text-[11px] leading-[16px] px-1.5 rounded-full",
                device.online ? "bg-success/10 text-success" : "bg-raised text-ink-mute",
              ].join(" ")}
            >
              <span
                className={[
                  "h-1 w-1 rounded-full",
                  device.online ? "bg-success" : "bg-ink-mute",
                ].join(" ")}
              />
              {device.online ? "在线" : "离线"}
            </span>
          </div>
          <div className="num mt-0.5 font-mono text-[11.5px] text-ink-mute truncate">
            {device.ip}:{device.port}
            <span className="mx-1.5 opacity-40">|</span>
            {device.protocol} · {device.version || "v2"}
          </div>
        </div>

        <div className="ml-auto flex items-center gap-1.5">
          {activeTransfer && (
            <span
              role="status"
              aria-live="polite"
              className="num flex items-center gap-1.5 h-8 px-2.5 rounded-full bg-accent-soft text-accent text-[11.5px] font-medium whitespace-nowrap"
            >
              <IconBolt size={13} />
              {activePaused ? "已暂停" : activeSpeed > 1 ? `${humanSize(activeSpeed)}/s` : "测速中…"}
            </span>
          )}
          <span className="hidden md:flex items-center gap-1.5 h-8 px-2.5 rounded-full bg-raised shadow-hair text-[11.5px] text-ink-mute whitespace-nowrap">
            <IconPaperclip size={13} />
            复制文件后 Ctrl+V 直接发
          </span>
          <Tooltip content={device.favorite ? "已信任：收到它的文件会自动接收" : "信任该设备：收到文件自动接收"}>
            <Button
              isIconOnly
              size="sm"
              variant="light"
              className={[
                "w-8 h-8 min-w-0 rounded-full",
                device.favorite
                  ? "text-[color:var(--warning-fg)] hover:bg-raised"
                  : "text-ink-mute hover:text-ink hover:bg-raised",
              ].join(" ")}
              onPress={onToggleFavorite}
            >
              <IconStar size={16} filled={device.favorite} />
            </Button>
          </Tooltip>
          <div className="relative">
            <Button
              isIconOnly
              size="sm"
              variant="light"
              className="w-8 h-8 min-w-0 rounded-full text-ink-mute hover:text-ink hover:bg-raised"
              onPress={() => setMenu(menu === "more" ? null : "more")}
            >
              <IconMore size={16} />
            </Button>
            <PopMenu open={menu === "more"} onClose={() => setMenu(null)}>
              <MenuItem icon={<IconFolderOpen size={15} />} onClick={() => { setMenu(null); onOpenReceiveDir(); }}>
                打开接收文件夹
              </MenuItem>
              <MenuItem icon={<IconTrash size={15} />} onClick={() => { setMenu(null); onClearChat(); }}>
                清空聊天记录
              </MenuItem>
              <MenuItem danger icon={<IconX size={15} />} onClick={() => { setMenu(null); onRemoveDevice(); }}>
                移除该设备
              </MenuItem>
            </PopMenu>
          </div>
        </div>
      </header>

      <ScrollShadow
        ref={scrollRef}
        className="flex-1 overflow-y-auto px-5 py-5"
        onScroll={(e) => {
          const el = e.currentTarget;
          stickToBottomRef.current = el.scrollHeight - el.scrollTop - el.clientHeight < 80;
        }}
      >
        <div ref={contentRef} className="min-h-full">
          {messages.length === 0 && (
            <div className="h-full flex flex-col items-center justify-center text-center">
              <div className="h-12 w-12 rounded-[15px] bg-raised shadow-hair flex items-center justify-center text-ink-mute mb-3">
                <IconUpload size={20} />
              </div>
              <p className="text-[13px] text-ink-soft">和 {device.alias} 的会话还没有内容</p>
              <p className="mt-1 text-[11.5px] text-ink-mute">
                发条消息、拖个文件进来，或在资源管理器复制文件后按 Ctrl+V
              </p>
            </div>
          )}
          {messages.map((m) => (
            <Bubble
              key={m.id}
              msg={m}
              onCopy={onCopy}
              onOpenFile={onOpenFile}
              onReveal={onReveal}
              onDeleteFile={onDeleteFile}
              paused={!!pausedSends[m.id]}
              onPause={() => onPauseSend(m.id, !pausedSends[m.id])}
              onCancel={() => onCancelSend(m.id)}
              onRetry={onRetry}
            />
          ))}
        </div>
      </ScrollShadow>

      <div className="bar px-3 pb-2.5 pt-2.5 border-t">
        <div className="flex items-end gap-2">
          <div className="relative shrink-0 mb-0.5">
            <Button
              isIconOnly
              radius="full"
              className="w-9 h-9 min-w-0 bg-raised text-ink-soft shadow-hair data-[hover=true]:text-accent data-[hover=true]:bg-raised"
              onPress={() => setMenu(menu === "clip" ? null : "clip")}
            >
              <IconPaperclip size={17} />
            </Button>
            <PopMenu
              open={menu === "clip"}
              onClose={() => setMenu(null)}
              side="top"
              align="start"
              width={188}
            >
              <MenuItem icon={<IconFile size={15} />} onClick={() => { setMenu(null); onPickFiles(); }}>
                选择文件
              </MenuItem>
              <MenuItem icon={<IconFolder size={15} />} onClick={() => { setMenu(null); onPickFolder(); }}>
                选择文件夹
              </MenuItem>
            </PopMenu>
          </div>
          {/* 原生 textarea：HeroUI 的 flat 变体会自带一圈底和描边，这里直接自绘，
              只留一层纯色底（--field），焦点时才出现 1px 强调色环 */}
          <div className="composer-field flex-1 min-w-0 rounded-[14px] bg-[var(--field)] focus-within:shadow-[0_0_0_1px_var(--accent)]">
            <textarea
              ref={textareaRef}
              value={text}
              rows={1}
              placeholder={`发消息给 ${device.alias}，Enter 发送 / Shift+Enter 换行`}
              className="block w-full resize-none bg-transparent px-3.5 py-[7px] text-[13.5px] leading-6 text-ink outline-none placeholder:text-ink-mute max-h-[124px]"
              onChange={(e) => setText(e.target.value)}
              onInput={(e) => {
                const el = e.currentTarget;
                el.style.height = "auto";
                el.style.height = `${Math.min(el.scrollHeight, 124)}px`;
              }}
              onKeyDown={(e) => {
                if (e.nativeEvent.isComposing || e.keyCode === 229) return;
                if (e.key === "Enter" && !e.shiftKey) {
                  e.preventDefault();
                  send();
                  (e.currentTarget as HTMLTextAreaElement).style.height = "auto";
                }
              }}
            />
          </div>
          <Tooltip content="发送">
            <Button
              isIconOnly
              radius="full"
              className={[
                "shrink-0 mb-0.5 w-9 h-9 min-w-0 transition-all",
                text.trim() ? "grad grad-ink shadow-glow" : "bg-raised text-ink-mute shadow-hair",
              ].join(" ")}
              isDisabled={!text.trim()}
              onPress={send}
            >
              <IconSend size={17} />
            </Button>
          </Tooltip>
        </div>
        <div className="flex items-center justify-between mt-1.5 px-1">
          <span className="num text-[11px] text-ink-mute">
            {me ? `本机 ${me.alias} · ${me.ip}` : ""}
          </span>
          <span className="text-[11px] text-ink-mute">拖拽文件 / 文件夹到窗口即可发送 · 局域网直连</span>
        </div>
      </div>

      {dragging && (
        <div className="absolute inset-2 z-30 flex items-center justify-center rounded-[18px] bg-[color-mix(in_srgb,var(--accent)_8%,transparent)] border border-dashed border-accent/60">
          <div className="px-5 py-3.5 rounded-[14px] bg-surface shadow-float flex items-center gap-2.5">
            <IconUpload size={20} className="text-accent" />
            <span className="text-[13px] font-medium">松开即可发送给 {device.alias}</span>
          </div>
        </div>
      )}
    </section>
  );
}
