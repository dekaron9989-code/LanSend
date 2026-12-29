import { Button, ScrollShadow, Tooltip } from "@heroui/react";
import { useEffect, useState } from "react";
import type { Device, Message, SelfView } from "../types";
import { humanSize, timeLabel } from "../bridge";
import DeviceMark, { brandOf } from "./DeviceMark";
import {
  IconHistory,
  IconLink,
  IconMoon,
  IconQr,
  IconRefresh,
  IconSearch,
  IconSettings,
  IconSun,
  IconTrash,
  IconWifi,
} from "../Icons";

type Props = {
  me: SelfView | null;
  devices: Device[];
  selected: string | null;
  messages: Record<string, Message[]>;
  theme: "light" | "dark";
  onSelect: (id: string) => void;
  onConnect: () => void;
  onQR: () => void;
  onScan: () => void;
  onHistory: () => void;
  onSettings: () => void;
  onRefresh: () => void;
  onToggleTheme: () => void;
  onClearChat: (deviceId: string) => void;
  onRemoveDevice: (deviceId: string) => void;
};

function preview(msg?: Message): string {
  if (!msg) return "点击开始聊天与传输";
  if (msg.kind === "file") {
    const out = msg.dir === "out";
    const prefix =
      msg.state === "failed"
        ? out
          ? "发送失败"
          : "接收失败"
        : msg.state === "canceled"
          ? out
            ? "已取消发送"
            : "已取消"
        : msg.state === "sending"
          ? "正在发送"
          : msg.state === "receiving"
            ? "正在接收"
            : msg.state === "offered"
              ? "等待接收"
              : out
                ? "已发送"
                : "收到";
    if (msg.files.length === 1) return `${prefix} ${msg.files[0].name}`;
    return `${prefix} ${msg.files.length} 个文件（${humanSize(
      msg.files.reduce((s, f) => s + f.size, 0)
    )}）`;
  }
  if (msg.kind === "system") return msg.text || "系统消息";
  return msg.text;
}

function DeviceRow({
  device,
  active,
  last,
  onPress,
  onContextMenu,
}: {
  device: Device;
  active: boolean;
  last?: Message;
  onPress: () => void;
  onContextMenu: (x: number, y: number) => void;
}) {
  const isMobile = device.deviceType === "mobile";
  const brand = isMobile ? brandOf(device) : null;
  return (
    <button
      onClick={onPress}
      onContextMenu={(e) => {
        if (device.online) return;
        e.preventDefault();
        onContextMenu(e.clientX, e.clientY);
      }}
      className={[
        "group relative w-full flex items-center gap-2.5 pl-3 pr-2.5 py-2 rounded-[13px] text-left lift",
        active
          ? "bg-accent-soft shadow-[inset_0_0_0_1px_var(--line)]"
          : "hover:bg-raised hover:shadow-hair",
      ].join(" ")}
    >
      {active && (
        <span className="absolute left-0 top-1/2 -translate-y-1/2 h-6 w-[3px] rounded-full grad" />
      )}
      <span className="relative shrink-0">
        <DeviceMark device={device} size={36} radius={12} active={active} />
        <span
          className={[
            "absolute -bottom-0.5 -right-0.5 h-2.5 w-2.5 rounded-full",
            device.online ? "bg-success" : "bg-ink-mute opacity-60",
          ].join(" ")}
          style={{ boxShadow: "0 0 0 2px var(--canvas)" }}
        />
      </span>
      <span className="min-w-0 flex-1">
        <span className="flex items-center gap-1.5">
          <span className={["text-[13.5px] truncate", active ? "font-semibold" : "font-medium"].join(" ")}>
            {device.alias}
          </span>
          {brand && (
            <span
              className="text-[10.5px] leading-[15px] px-1.5 rounded-full text-white shrink-0"
              style={{ background: `linear-gradient(135deg, ${brand.from}, ${brand.to})` }}
            >
              {brand.name}
            </span>
          )}
          {device.manual && (
            <span className="text-[10.5px] leading-[15px] px-1.5 rounded-full bg-accent-soft text-accent shrink-0">
              手动
            </span>
          )}
          {device.favorite && (
            <span className="text-[10.5px] leading-[15px] px-1.5 rounded-full bg-warning/15 text-[color:var(--warning-fg)] shrink-0">
              信任
            </span>
          )}
          {!device.online && <span className="text-[10.5px] text-ink-mute shrink-0">离线</span>}
        </span>
        <span className="mt-0.5 block text-[12px] leading-[17px] text-ink-mute truncate">
          {device.online ? preview(last) : `上次在线 ${timeLabel(device.lastSeen || 0)}`}
        </span>
      </span>
      {(last && device.online) && (
        <span className="num text-[10.5px] text-ink-mute shrink-0 self-start mt-[3px]">{timeLabel(last.ts)}</span>
      )}
    </button>
  );
}

export default function Sidebar({
  me,
  devices,
  selected,
  messages,
  theme,
  onSelect,
  onConnect,
  onQR,
  onScan,
  onHistory,
  onSettings,
  onRefresh,
  onToggleTheme,
  onClearChat,
  onRemoveDevice,
}: Props) {
  const [menu, setMenu] = useState<{ device: Device; x: number; y: number } | null>(null);
  useEffect(() => {
    if (!menu) return;
    const close = () => setMenu(null);
    const key = (e: KeyboardEvent) => e.key === "Escape" && close();
    window.addEventListener("pointerdown", close);
    window.addEventListener("keydown", key);
    window.addEventListener("blur", close);
    window.addEventListener("resize", close);
    return () => {
      window.removeEventListener("pointerdown", close);
      window.removeEventListener("keydown", key);
      window.removeEventListener("blur", close);
      window.removeEventListener("resize", close);
    };
  }, [menu]);
  const onlineList = devices.filter((d) => d.online);
  const offlineList = devices.filter((d) => !d.online);
  const onlineCount = onlineList.length;
  return (
    <>
    <aside className="side-panel w-[288px] shrink-0 h-full flex flex-col">
      {/* 本机 */}
      <div className="px-4 pt-4 pb-3 flex items-center gap-2.5">
        <span className="relative h-10 w-10 shrink-0 rounded-[13px] grad grad-ink flex items-center justify-center text-[15px] font-semibold shadow-glow">
          {(me?.alias || "邻").slice(0, 1)}
          <span className="absolute inset-0 rounded-[13px] shadow-hi pointer-events-none" />
        </span>
        <div className="min-w-0 flex-1">
          <div className="text-[14px] font-semibold truncate">{me?.alias ?? "未命名设备"}</div>
          <div className="mt-0.5 flex items-center gap-1 text-[11.5px] text-ink-mute" title={me ? `${me.ip}:${me.port}` : ""}>
            <IconWifi size={12} />
            <span className="num font-mono truncate">
              {me ? me.ip : "—"}
            </span>
          </div>
        </div>
        <Tooltip content={theme === "dark" ? "切换到浅色" : "切换到深色"}>
          <Button
            isIconOnly
            size="sm"
            variant="light"
            className="text-ink-mute hover:text-ink min-w-0 w-8 h-8 rounded-full hover:bg-raised"
            onPress={onToggleTheme}
          >
            {theme === "dark" ? <IconSun size={16} /> : <IconMoon size={16} />}
          </Button>
        </Tooltip>
        <Tooltip content="设置">
          <Button
            isIconOnly
            size="sm"
            variant="light"
            className="text-ink-mute hover:text-ink min-w-0 w-8 h-8 rounded-full hover:bg-raised"
            onPress={onSettings}
          >
            <IconSettings size={16} />
          </Button>
        </Tooltip>
      </div>

      {/* 分组标题 */}
      <div className="px-4 pb-1.5 flex items-center justify-between">
        <span className="text-[11.5px] font-medium tracking-[0.04em] text-ink-mute">
          附近设备
          <span className="ml-1.5 num text-ink-mute/70">{onlineCount}</span>
        </span>
        <Tooltip content="扫描设备（可跨网段）">
          <Button
            isIconOnly
            size="sm"
            variant="light"
            className="text-ink-mute hover:text-ink min-w-0 w-7 h-7 rounded-full hover:bg-raised"
            onPress={onScan}
          >
            <IconSearch size={15} />
          </Button>
        </Tooltip>
        <Tooltip content="重新搜索设备">
          <Button
            isIconOnly
            size="sm"
            variant="light"
            className="text-ink-mute hover:text-ink min-w-0 w-7 h-7 rounded-full hover:bg-raised"
            onPress={onRefresh}
          >
            <IconRefresh size={15} />
          </Button>
        </Tooltip>
      </div>

      <ScrollShadow className="flex-1 px-2 overflow-y-auto">
        {devices.length === 0 ? (
          <div className="px-4 py-12 text-center">
            <svg width="72" height="56" viewBox="0 0 72 56" className="mx-auto mb-3.5" fill="none">
              <rect x="1.5" y="14" width="22" height="30" rx="5" stroke="var(--line-strong)" strokeWidth="1.4" />
              <rect x="48.5" y="20" width="22" height="18" rx="4" stroke="var(--line-strong)" strokeWidth="1.4" />
              <path
                d="M25 29h18.5"
                stroke="var(--accent)"
                strokeWidth="1.4"
                strokeLinecap="round"
                strokeDasharray="3 4"
                opacity=".8"
              />
              <circle cx="47" cy="29" r="2" fill="var(--accent)" />
            </svg>
            <p className="text-[13.5px] font-medium text-ink-soft">还没有发现设备</p>
            <p className="mt-1.5 text-[11.5px] leading-relaxed text-ink-mute">
              确保双方在同一 Wi-Fi / 局域网，
              <br />
              或用下方 IP、二维码手动连接
            </p>
          </div>
        ) : (
          <div className="flex flex-col gap-1 pb-2">
            {onlineList.map((d) => (
              <DeviceRow
                key={d.id}
                device={d}
                active={selected === d.id}
                last={messages[d.id]?.filter((m) => m.kind !== "system").at(-1)}
                onPress={() => onSelect(d.id)}
                onContextMenu={(x, y) => setMenu({ device: d, x, y })}
              />
            ))}
            {offlineList.length > 0 && (
              <>
                <div className="mt-2 px-2 flex items-center gap-1.5">
                  <span className="text-[11px] font-medium tracking-[0.04em] text-ink-mute/80">离线设备</span>
                  <span className="num text-[11px] text-ink-mute/60">{offlineList.length}</span>
                  <span className="h-px flex-1 bg-line" />
                </div>
                {offlineList.map((d) => (
                  <DeviceRow
                    key={d.id}
                    device={d}
                    active={selected === d.id}
                    last={messages[d.id]?.filter((m) => m.kind !== "system").at(-1)}
                    onPress={() => onSelect(d.id)}
                    onContextMenu={(x, y) => setMenu({ device: d, x, y })}
                  />
                ))}
              </>
            )}
          </div>
        )}
      </ScrollShadow>

      {/* 底部操作 */}
      <div className="p-2.5 border-t border-line flex gap-1.5">
        <Button
          size="sm"
          radius="md"
          variant="flat"
          className="flex-1 h-9 min-w-0 text-[12.5px] bg-surface text-ink-soft shadow-hair data-[hover=true]:bg-raised data-[hover=true]:text-ink"
          startContent={<IconLink size={13} />}
          onPress={onConnect}
        >
          输入 IP
        </Button>
        <Button
          size="sm"
          radius="md"
          variant="flat"
          className="flex-1 h-9 min-w-0 text-[12.5px] bg-surface text-ink-soft shadow-hair data-[hover=true]:bg-raised data-[hover=true]:text-ink"
          startContent={<IconQr size={13} />}
          onPress={onQR}
        >
          二维码
        </Button>
        <Tooltip content="传输历史">
          <Button
            size="sm"
            radius="md"
            isIconOnly
            variant="flat"
            className="h-9 w-9 min-w-0 bg-surface text-ink-soft shadow-hair data-[hover=true]:bg-raised data-[hover=true]:text-accent"
            onPress={onHistory}
          >
            <IconHistory size={15} />
          </Button>
        </Tooltip>
      </div>
    </aside>
    {menu && (
      <div
        role="menu"
        aria-label={`${menu.device.alias} 的设备操作`}
        data-device-menu
        onPointerDown={(e) => e.stopPropagation()}
        className="fixed z-[200] w-[188px] rounded-[13px] bg-surface shadow-float ring-1 ring-[color:var(--line)] p-1.5 text-[12.5px]"
        style={{ left: Math.max(8, Math.min(menu.x, window.innerWidth - 196)), top: Math.max(8, Math.min(menu.y, window.innerHeight - 100)) }}
      >
        <button
          type="button"
          role="menuitem"
          className="w-full h-8 px-2.5 rounded-[9px] flex items-center gap-2 text-left text-ink-soft hover:bg-raised hover:text-ink"
          onClick={() => { const id = menu.device.id; setMenu(null); onClearChat(id); }}
        >
          <IconTrash size={14} /> 清空聊天记录
        </button>
        <button
          type="button"
          role="menuitem"
          className="w-full h-8 px-2.5 rounded-[9px] flex items-center gap-2 text-left text-danger hover:bg-danger/10"
          onClick={() => { const id = menu.device.id; setMenu(null); onRemoveDevice(id); }}
        >
          <IconTrash size={14} /> 删除设备
        </button>
      </div>
    )}
    </>
  );
}
