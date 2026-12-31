import { useEffect, useMemo, useRef, useState } from "react";
import {Button, Input, Spinner} from "@heroui/react";
import { getVersion } from "@tauri-apps/api/app";
import QRCode from "qrcode";
import type {
  Device,
  Diagnosis,
  IncomingRequest,
  Message,
  MsgFile,
  ScanProgress,
  SelfView,
  Settings,
  UpdateInfo,
} from "../types";
import { api, events, humanSize, timeLabel } from "../bridge";
import {
  IconCheck,
  IconBolt,
  IconChevron,
  IconCopy,
  IconDownload,
  IconFolder,
  IconFolderOpen,
  IconHistory,
  IconLaptop,
  IconLink,
  IconQr,
  IconRefresh,
  IconSearch,
  IconShield,
  IconStar,
  IconTrash,
  IconUpload,
  IconX,
} from "../Icons";
import { Sheet, SheetBody, SheetFoot, SheetHead, Toggle } from "./Overlay";
import { MOTION_MODES, THEMES, type MotionMode, type ThemeId } from "../themes";

const fieldWrap =
  "bg-raised shadow-hair rounded-[12px] data-[hover=true]:bg-raised group-data-[focus=true]:bg-raised group-data-[focus=true]:shadow-[0_0_0_1px_var(--accent),0_0_0_4px_var(--accent-soft)]";

/* ------------------------------------------------------------------ connect */

export function ConnectModal({
  isOpen,
  onClose,
  onConnect,
  onConnectCode,
  me,
  onScan,
}: {
  isOpen: boolean;
  onClose: () => void;
  onConnect: (input: string) => Promise<void>;
  onConnectCode: (code: string) => Promise<void>;
  me: SelfView | null;
  onScan?: () => void;
}) {
  const [value, setValue] = useState("");
  const [port, setPort] = useState("53317");
  const [code, setCode] = useState("");
  const [loading, setLoading] = useState(false);
  const [codeLoading, setCodeLoading] = useState(false);
  const [err, setErr] = useState("");
  const [codeErr, setCodeErr] = useState("");
  const [diag, setDiag] = useState<Diagnosis | null>(null);
  const [diagLoading, setDiagLoading] = useState(false);

  useEffect(() => {
    if (isOpen) {
      setValue("");
      setPort(String(me?.port ?? 53317));
      setErr("");
      setCode("");
      setCodeErr("");
      setDiag(null);
    }
  }, [isOpen, me?.port]);

  const portOk = /^\d+$/.test(port.trim()) && Number(port) > 0 && Number(port) < 65536;

  const submit = async () => {
    const ip = value.trim();
    if (!ip || loading) return;
    if (!portOk) {
      setErr("端口要是 1–65535 之间的数字");
      return;
    }
    setLoading(true);
    setErr("");
    try {
      // 已经带了端口的完整二维码/链接，原样交给后端解析
      const hasPort = /^[^:\s]+:\d+$/.test(ip);
      const input = ip.includes("://") || ip.includes("?") || hasPort ? ip : `${ip}:${port.trim()}`;
      await onConnect(input);
      onClose();
    } catch (e) {
      setErr(String(e));
    } finally {
      setLoading(false);
    }
  };

  const submitCode = async () => {
    if (code.length !== 6 || codeLoading) return;
    setCodeLoading(true);
    setCodeErr("");
    try {
      await onConnectCode(code);
      onClose();
    } catch (e) {
      setCodeErr(String(e));
    } finally {
      setCodeLoading(false);
    }
  };

  const runDiag = async () => {
    const ip = value.trim();
    if (!ip || !portOk || diagLoading) return;
    setDiagLoading(true);
    try {
      let diagIp = ip.replace(/^https?:\/\//, "").split(/[/:?]/)[0];
      let diagPort = Number(port);
      const hostPort = /^([^:\s]+):(\d+)$/.exec(ip);
      if (ip.includes("://") || ip.includes("?")) {
        try {
          const url = new URL(ip);
          diagIp = url.searchParams.get("ip") || url.hostname;
          const parsedPort = Number(url.searchParams.get("port") || url.port);
          if (parsedPort > 0 && parsedPort < 65536) diagPort = parsedPort;
        } catch {
          // Keep the plain fallback above for malformed URLs.
        }
      } else if (hostPort) {
        diagIp = hostPort[1];
        diagPort = Number(hostPort[2]);
      }
      const d = await api.diagnose(diagIp, diagPort);
      setDiag(d);
    } catch (e) {
      setDiag({
        steps: [{ name: "诊断", ok: false, detail: String(e) }],
        hint: "诊断本身出错了，先确认 IP 格式是否正确。",
      });
    } finally {
      setDiagLoading(false);
    }
  };

  return (
    <Sheet open={isOpen} onClose={onClose} width={500} label="手动连接设备">      <SheetHead
        icon={<IconLink size={16} />}
        title="手动连接设备"
        desc="跨网段、路由器关了组播、自动发现不到时用这个"
        onClose={onClose}
      />
      <SheetBody>
        <p className="text-[12.5px] leading-relaxed text-ink-soft">
          填对方的 IP 和端口（默认 <span className="font-mono num text-ink">53317</span>），
          或者把扫到的二维码内容整段粘到 IP 框里。
        </p>
        <div className="mt-3 flex items-start gap-2">
          <div className="flex-1 min-w-0">
            <Input
              autoFocus
              size="sm"
              label="IP 地址"
              placeholder="192.168.1.20 或 linsend://connect?ip=..."
              value={value}
              onValueChange={setValue}
              isInvalid={!!err}
              classNames={{
                inputWrapper: fieldWrap,
                input: "text-[13.5px] font-mono num",
                label: "text-ink-mute text-[12px]",
              }}
              onKeyDown={(e) => {
                if (e.key === "Enter" && !e.nativeEvent.isComposing && e.keyCode !== 229) submit();
              }}
              startContent={<IconLink size={14} className="text-ink-mute" />}
            />
          </div>
          <div className="w-[104px] shrink-0">
            <Input
              size="sm"
              label="端口"
              placeholder="53317"
              value={port}
              onValueChange={(v) => setPort(v.replace(/[^\d]/g, "").slice(0, 5))}
              isInvalid={!portOk}
              classNames={{
                inputWrapper: fieldWrap,
                input: "text-[13.5px] font-mono num tracking-wide",
                label: "text-ink-mute text-[12px]",
              }}
              onKeyDown={(e) => {
                if (e.key === "Enter" && !e.nativeEvent.isComposing && e.keyCode !== 229) submit();
              }}
            />
          </div>
        </div>
        {err && <div className="mt-1.5 text-[11.5px] text-danger">{err}</div>}

        {diag && (
          <div className="mt-2.5 rounded-[13px] bg-raised shadow-hair px-3 py-2.5">
            <div className="flex items-center justify-between">
              <span className="text-[12px] font-medium text-ink">连接诊断</span>
              <button
                type="button"
                onClick={() => setDiag(null)}
                className="text-[11px] text-ink-mute hover:text-ink"
              >
                收起
              </button>
            </div>
            <div className="mt-1.5 space-y-1">
              {diag.steps.map((s) => (
                <div key={s.name} className="flex items-start gap-1.5 text-[11.5px] leading-snug">
                  <span
                    className={`mt-[2px] h-3.5 w-3.5 shrink-0 rounded-full flex items-center justify-center text-[9px] ${
                      s.ok ? "bg-[color-mix(in_srgb,var(--ok,#22c55e)_18%,transparent)] text-[var(--ok,#22c55e)]" : "bg-[color-mix(in_srgb,var(--danger)_16%,transparent)] text-danger"
                    }`}
                  >
                    {s.ok ? "✓" : "!"}
                  </span>
                  <span className="min-w-0">
                    <span className="text-ink">{s.name}</span>
                    <span className="text-ink-soft"> · {s.detail}</span>
                  </span>
                </div>
              ))}
            </div>
            {diag.hint && (
              <div className="mt-2 text-[11.5px] leading-relaxed text-ink-soft">{diag.hint}</div>
            )}
          </div>
        )}

        {onScan && (
          <button
            type="button"
            onClick={onScan}
            className="mt-2.5 w-full flex items-center gap-2.5 rounded-[13px] bg-accent-soft/70 px-3 py-2.5 text-left transition-colors hover:bg-accent-soft"
          >
            <span className="h-7 w-7 shrink-0 rounded-[9px] bg-surface text-accent flex items-center justify-center shadow-hair">
              <IconSearch size={14} />
            </span>
            <span className="min-w-0 flex-1">
              <span className="block text-[12.5px] font-medium text-ink">不记得对方 IP？扫描设备</span>
              <span className="mt-0.5 block text-[11px] text-ink-soft">
                按网段逐个探测（跨网段也能找到），边扫边出结果
              </span>
            </span>
            <IconChevron size={14} className="shrink-0 text-ink-mute" />
          </button>
        )}

        <div className="mt-3 rounded-[14px] bg-raised shadow-hair px-3.5 py-3">
          <div className="text-[12px] text-ink-soft">或者输入对方的 6 位连接码</div>
          <div className="mt-2 flex items-center gap-2">
            <Input
              size="sm"
              placeholder="6 位数字"
              value={code}
              onValueChange={(v) => {
                setCode(v.replace(/[^\d]/g, "").slice(0, 6));
                setCodeErr("");
              }}
              isInvalid={!!codeErr}
              classNames={{
                inputWrapper: `${fieldWrap} bg-surface`,
                input: "text-[15px] font-mono num tracking-[0.24em]",
              }}
              onKeyDown={(e) => {
                if (e.key === "Enter" && !e.nativeEvent.isComposing && e.keyCode !== 229) submitCode();
              }}
              startContent={<IconBolt size={14} className="text-ink-mute" />}
            />
            <Button
              size="sm"
              className={[
                "h-9 shrink-0 text-[13px]",
                code.length === 6 ? "grad grad-ink shadow-glow" : "bg-surface text-ink-mute shadow-hair",
              ].join(" ")}
              isLoading={codeLoading}
              isDisabled={code.length !== 6}
              onPress={submitCode}
            >
              用连接码连接
            </Button>
          </div>
          {codeErr && <div className="mt-1.5 text-[11.5px] text-danger">{codeErr}</div>}
          {me?.code && (
            <div className="mt-2 text-[11px] text-ink-mute">
              本机连接码 <span className="num font-mono text-accent tracking-[0.16em]">{me.code}</span>
              ，对方输入它就能连到你
            </div>
          )}
        </div>

        {me && (
          <div className="mt-3 rounded-[14px] bg-raised px-3.5 py-3 text-[12px] text-ink-soft leading-relaxed shadow-hair">
            本机地址（点一下可填入，让对方反向连接）：
            <div className="mt-2 flex flex-wrap gap-1.5">
              {(me.ips?.length ? me.ips : [me.ip]).map((v) => (
                <button
                  key={v}
                  type="button"
                  onClick={() => setValue(v)}
                  className="font-mono num text-[11.5px] px-2.5 py-1 rounded-full bg-surface text-ink-soft ring-1 ring-[color:var(--line)] hover:text-accent hover:ring-[color:var(--accent)] transition-colors"
                >
                  {v}
                </button>
              ))}
            </div>
            <div className="mt-2.5 text-[11.5px] text-ink-mute">
              对方连不上时，多半是 Windows 防火墙没放行 {me.port}（TCP/UDP）。
            </div>
          </div>
        )}
      </SheetBody>
      <SheetFoot>
        <Button variant="light" className="text-ink-soft text-[13px]" onPress={onClose}>
          取消
        </Button>
        <Button
          variant="light"
          className="text-[13px] text-ink-soft"
          isLoading={diagLoading}
          isDisabled={!value.trim() || !portOk}
          onPress={runDiag}
        >
          诊断一下
        </Button>
        <Button
          className="grad grad-ink shadow-glow text-[13px]"
          isLoading={loading}
          isDisabled={!value.trim() || !portOk}
          onPress={submit}
          startContent={!loading && <IconLink size={14} />}
        >
          连接
        </Button>
      </SheetFoot>
    </Sheet>
  );
}

/* ------------------------------------------------------------------- scan */

export function ScanModal({
  isOpen,
  onClose,
  me,
  devices,
  onPickDevice,
}: {
  isOpen: boolean;
  onClose: () => void;
  me: SelfView | null;
  devices: Device[];
  onPickDevice: (id: string) => void;
}) {
  const defaultPrefix = useMemo(() => {
    const ip = me?.ip ?? "";
    const parts = ip.split(".");
    return parts.length === 4 ? parts.slice(0, 3).join(".") : "";
  }, [me?.ip]);

  const [prefix, setPrefix] = useState(defaultPrefix);
  const [port, setPort] = useState("53317");
  const [progress, setProgress] = useState<ScanProgress | null>(null);
  const [scanning, setScanning] = useState(false);
  const [err, setErr] = useState("");

  useEffect(() => {
    if (isOpen) {
      setPrefix(defaultPrefix);
      setPort(String(me?.port ?? 53317));
      setProgress(null);
      setErr("");
      setScanning(false);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isOpen, defaultPrefix]);

  useEffect(() => {
    if (!isOpen) return;
    let un: (() => void) | undefined;
    let cancelled = false;
    events
      .onScan((p) => {
        setProgress(p);
        if (p.done) setScanning(false);
      })
      .then((fn) => {
        if (cancelled) fn();
        else un = fn;
      })
      .catch(() => {});
    return () => {
      cancelled = true;
      un?.();
    };
  }, [isOpen]);

  // Closing the panel must stop an in-flight subnet scan; otherwise it keeps
  // probing behind the modal and a reopened panel can run two scans at once.
  useEffect(() => {
    if (!isOpen) return;
    return () => {
      void api.scanStop().catch(() => {});
    };
  }, [isOpen]);

  const start = async () => {
    if (scanning) return;
    setErr("");
    const portNum = Number(port);
    if (!/^\d+$/.test(port.trim()) || portNum < 1 || portNum > 65535) {
      setErr("端口必须是 1–65535 之间的数字");
      return;
    }
    const prefixText = prefix.trim().replace(/\.$/, "");
    if (prefixText) {
      const parts = prefixText.split(".");
      const valid =
        (parts.length === 3 || parts.length === 4) &&
        parts.every((p) => /^\d{1,3}$/.test(p) && Number(p) <= 255);
      if (!valid) {
        setErr("请输入合法的 /24 前缀（如 192.168.1）或单个 IPv4 地址");
        return;
      }
    }
    setScanning(true);
    setProgress({ prefix, scanned: 0, total: 0, found: 0, done: false, hint: "正在扫描设备…" });
    try {
      const res = await api.scan(prefixText, portNum);
      setProgress(res);
    } catch (e) {
      setErr(String(e));
    } finally {
      setScanning(false);
    }
  };

  const stop = async () => {
    await api.scanStop().catch(() => {});
  };

  const pct = progress && progress.total > 0 ? Math.round((progress.scanned / progress.total) * 100) : 0;
  const found = devices.filter((d) => d.online);

  return (
    <Sheet open={isOpen} onClose={onClose} width={540} label="扫描设备">
      <SheetHead
        icon={<IconSearch size={16} />}
        title="扫描设备"
        desc="按网段逐个探测端口，跨网段也能找到；不依赖组播"
        onClose={onClose}
      />
      <SheetBody>
        <div className="flex items-end gap-2">
          <div className="flex-1 min-w-0">
            <Input
              size="sm"
              label="网段前缀"
              placeholder={defaultPrefix || "192.168.1"}
              value={prefix}
              onValueChange={setPrefix}
              classNames={{
                inputWrapper: fieldWrap,
                input: "text-[13.5px] font-mono num",
                label: "text-ink-mute text-[12px]",
              }}
              startContent={<IconLaptop size={14} className="text-ink-mute" />}
            />
          </div>
          <div className="w-[112px] shrink-0">
            <Input
              size="sm"
              label="端口"
              value={port}
              onValueChange={(v) => setPort(v.replace(/[^\d]/g, "").slice(0, 5))}
              classNames={{
                inputWrapper: fieldWrap,
                input: "text-[13.5px] font-mono num tracking-wide whitespace-nowrap",
                label: "text-ink-mute text-[12px]",
              }}
            />
          </div>
          <Button
            className={[
              "h-9 text-[13px] shrink-0",
              scanning ? "bg-raised text-ink-soft shadow-hair" : "grad grad-ink shadow-glow",
            ].join(" ")}
            onPress={scanning ? stop : start}
            startContent={scanning ? <IconX size={14} /> : <IconSearch size={14} />}
          >
            {scanning ? "停止" : progress ? "重新扫描" : "开始扫描"}
          </Button>
        </div>
        <p className="mt-1.5 px-0.5 text-[11px] leading-relaxed text-ink-mute">
          留空扫本机所有网段；也可以只填一个 IP（跨网段、组播被关掉的场景用这个）
        </p>

        <div className="mt-3 rounded-[14px] bg-raised shadow-hair px-3.5 py-3">
          <div className="flex items-center justify-between gap-3">
            <span className="flex items-center gap-1.5 text-[12.5px] text-ink-soft min-w-0">
              {scanning && (
                <span className="h-1.5 w-1.5 shrink-0 rounded-full bg-accent shadow-[0_0_0_3px_var(--accent-soft)]" />
              )}
              <span className="truncate">{progress?.hint ?? "还没开始扫描"}</span>
            </span>
            <span className="num shrink-0 text-[11.5px] text-ink-mute">
              {progress ? `${progress.scanned}/${progress.total || 254}` : ""}
            </span>
          </div>
          <div className="mt-2 h-1.5 rounded-full bg-[color:var(--line)] overflow-hidden">
            <div
              className="h-full rounded-full grad transition-[width] duration-200"
              style={{ width: `${progress ? Math.max(pct, 1) : 0}%` }}
            />
          </div>
          {progress && progress.found > 0 && (
            <div className="mt-1.5 text-[11.5px] text-accent">已发现 {progress.found} 台设备</div>
          )}
        </div>
        {err && <div className="mt-2 text-[11.5px] text-danger">{err}</div>}

        <div className="mt-3">
          <div className="mb-1.5 flex items-center justify-between">
            <span className="text-[12px] font-medium text-ink-mute">在线设备</span>
            <span className="num text-[11px] text-ink-mute">{found.length} 台</span>
          </div>
          {found.length === 0 ? (
            <div className="rounded-[13px] border border-dashed border-[color:var(--line)] px-3 py-6 text-center text-[12px] text-ink-mute">
              暂时没有在线设备，扫描一下试试
            </div>
          ) : (
            <div className="rounded-[13px] bg-raised shadow-hair divide-y divide-line max-h-[190px] overflow-y-auto">
              {found.map((d) => (
                <button
                  key={d.id}
                  type="button"
                  onClick={() => {
                    onPickDevice(d.id);
                    onClose();
                  }}
                  className="w-full flex items-center gap-2.5 px-3 py-2 text-left transition-colors hover:bg-accent-soft/40"
                >
                  <span className="h-7 w-7 shrink-0 rounded-[9px] bg-surface text-accent flex items-center justify-center shadow-hair">
                    {d.deviceType === "mobile" ? <IconLaptop size={14} /> : <IconLaptop size={14} />}
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block text-[12.5px] truncate">{d.alias}</span>
                    <span className="num block font-mono text-[11px] text-ink-mute truncate">
                      {d.ip}:{d.port}
                      {d.code ? ` · 码 ${d.code}` : ""}
                    </span>
                  </span>
                  <span className="shrink-0 text-[11.5px] text-accent">打开会话</span>
                </button>
              ))}
            </div>
          )}
        </div>
      </SheetBody>
      <SheetFoot>
        <span className="mr-auto text-[11px] text-ink-mute">
          扫描用 TCP 探测端口，不依赖 224.0.0.167 组播，所以跨 VLAN 也能连
        </span>
        <Button variant="light" className="text-ink-soft text-[13px]" onPress={onClose}>
          关闭
        </Button>
      </SheetFoot>
    </Sheet>
  );
}

/* ---------------------------------------------------------------- QR code */

export function QRModal({
  isOpen,
  onClose,
  me,
  onConnect,
}: {
  isOpen: boolean;
  onClose: () => void;
  me: SelfView | null;
  onConnect: (input: string) => Promise<void>;
}) {
  const [dataUrl, setDataUrl] = useState("");
  const [scan, setScan] = useState("");
  const [err, setErr] = useState("");
  const [loading, setLoading] = useState(false);
  const [ip, setIp] = useState("");

  const ips = me?.ips?.length ? me.ips : me ? [me.ip] : [];
  const activeIp = ip || me?.ip || "";
  const qrText = me ? `linsend://connect?ip=${activeIp}&port=${me.port}` : "";

  useEffect(() => {
    if (isOpen && me) setIp(me.ip);
  }, [isOpen, me?.ip]);

  useEffect(() => {
    if (!isOpen || !qrText) return;
    QRCode.toDataURL(qrText, { width: 480, margin: 1, errorCorrectionLevel: "M" })
      .then(setDataUrl)
      .catch(() => setDataUrl(""));
  }, [isOpen, qrText]);

  const submit = async () => {
    setLoading(true);
    setErr("");
    try {
      await onConnect(scan.trim());
      onClose();
    } catch (e) {
      setErr(String(e));
    } finally {
      setLoading(false);
    }
  };

  return (
    <Sheet open={isOpen} onClose={onClose} width={460} label="扫码连接">
      <SheetHead icon={<IconQr size={16} />} title="扫码 / 二维码连接" onClose={onClose} />
      <SheetBody>
        <div className="flex flex-col items-center gap-3">
          <div className="p-3 rounded-[18px] bg-white shadow-card ring-1 ring-black/5">
            {dataUrl ? (
              <img src={dataUrl} alt="连接二维码" className="h-[180px] w-[180px]" />
            ) : (
              <div className="h-[180px] w-[180px] flex items-center justify-center text-default-300">
                <IconQr size={38} />
              </div>
            )}
          </div>
          <div className="text-center">
            <div className="text-[13.5px] font-semibold">{me?.alias}</div>
            <div className="num mt-0.5 font-mono text-[11.5px] text-ink-soft">
              {activeIp}:{me?.port}
            </div>
            {me?.code && (
              <div className="mt-1.5 inline-flex items-center gap-1.5 rounded-full bg-accent-soft px-2.5 py-1">
                <span className="text-[11px] text-ink-soft">连接码</span>
                <span className="num font-mono text-[13px] tracking-[0.18em] text-accent">{me.code}</span>
              </div>
            )}
            <div className="mt-1 text-[11.5px] text-ink-mute">
              用手机或其他设备扫描，或让对方输入上面地址
            </div>
          </div>
          {ips.length > 1 && (
            <div className="flex flex-wrap items-center justify-center gap-1.5">
              <span className="text-[11.5px] text-ink-mute">本机网卡：</span>
              {ips.map((v) => (
                <button
                  key={v}
                  type="button"
                  onClick={() => setIp(v)}
                  className={[
                    "text-[11.5px] font-mono num px-2.5 py-1 rounded-full transition-colors",
                    v === activeIp
                      ? "bg-accent-soft text-accent shadow-[inset_0_0_0_1px_var(--accent)]"
                      : "bg-raised text-ink-soft ring-1 ring-[color:var(--line)] hover:text-ink",
                  ].join(" ")}
                >
                  {v}
                </button>
              ))}
            </div>
          )}
          <div className="text-[11.5px] text-ink-mute text-center leading-relaxed">
            有多块网卡（虚拟网卡、有线+无线）时，选和对方同网段的那个地址。
          </div>
        </div>

        <div className="mt-4 pt-3.5 border-t border-line">
          <Input
            size="sm"
            label="扫到了？把内容粘贴到这里"
            placeholder="linsend://connect?ip=192.168.1.20&port=53317"
            value={scan}
            onValueChange={setScan}
            isInvalid={!!err}
            errorMessage={err}
            classNames={{
              inputWrapper: fieldWrap,
              input: "text-[12.5px] font-mono",
              label: "text-ink-mute text-[12px]",
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.nativeEvent.isComposing && e.keyCode !== 229) submit();
            }}
          />
          <Button
            size="sm"
            className={[
              "mt-2.5 w-full h-9 text-[13px]",
              scan.trim() ? "grad grad-ink shadow-glow" : "bg-raised text-ink-mute shadow-hair",
            ].join(" ")}
            isLoading={loading}
            isDisabled={!scan.trim()}
            onPress={submit}
          >
            用该内容连接
          </Button>
        </div>
      </SheetBody>
      <SheetFoot>
        <Button variant="light" className="text-ink-soft text-[13px]" onPress={onClose}>
          关闭
        </Button>
      </SheetFoot>
    </Sheet>
  );
}

/* --------------------------------------------------------------- incoming */

export function IncomingModal({
  request,
  queued = 0,
  onAnswer,
}: {
  request: IncomingRequest | null;
  queued?: number;
  onAnswer: (accept: boolean) => void;
}) {
  const files: MsgFile[] = request?.files ?? [];
  const total = request?.total ?? files.reduce((s, f) => s + f.size, 0);
  const shown = files.slice(0, 5);

  /* Enter 接收 / Esc 拒绝，跟 LocalSend 一致的手感 */
  useEffect(() => {
    if (!request) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.repeat || e.isComposing || e.ctrlKey || e.altKey || e.metaKey) return;
      const target = e.target as HTMLElement | null;
      if (
        target &&
        (target.closest("input, textarea, select, button, [contenteditable='true']") !== null)
      ) {
        return;
      }
      if (e.key === "Enter") {
        e.preventDefault();
        onAnswer(true);
      } else if (e.key === "Escape") {
        e.preventDefault();
        onAnswer(false);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [request, onAnswer]);

  return (
    <Sheet open={!!request} width={460} dismissable={false} label="收到文件请求">
      <SheetHead
        icon={<IconDownload size={16} />}
        title="收到文件请求"
        desc={request ? `来自 ${request.device.alias}` : undefined}
      />
      <SheetBody>
        <p className="text-[13px] text-ink-soft leading-relaxed">
          共 <span className="font-semibold text-ink">{files.length}</span> 个文件（
          <span className="num">{humanSize(total)}</span>），接收后保存到接收目录
        </p>
        <div className="mt-3 rounded-[14px] bg-raised shadow-hair divide-y divide-line">
          {shown.map((f) => (
            <div key={f.id} className="px-3 py-2 flex items-center justify-between gap-3">
              <span className="text-[12.5px] truncate">{f.name}</span>
              <span className="num text-[11.5px] text-ink-mute shrink-0">{humanSize(f.size)}</span>
            </div>
          ))}
          {files.length > shown.length && (
            <div className="px-3 py-2 text-[11.5px] text-ink-mute">
              还有 {files.length - shown.length} 个文件…
            </div>
          )}
        </div>
        <p className="mt-2.5 text-[11.5px] text-ink-mute">
          接收后保存到设置里的接收目录，聊天记录中可随时打开。
          <span className="ml-1 text-ink-soft">焦点不在按钮/输入框时：Enter 接收 / Esc 拒绝</span>
        </p>
        {queued > 0 && (
          <p className="mt-2 rounded-[10px] bg-accent-soft px-3 py-2 text-[11.5px] text-accent">
            后面还有 {queued} 个接收请求，处理完这个会依次显示。
          </p>
        )}
      </SheetBody>
      <SheetFoot>
        <Button
          variant="flat"
          className="bg-raised text-ink-soft shadow-hair text-[13px] data-[hover=true]:bg-danger/10 data-[hover=true]:text-danger"
          startContent={<IconX size={14} />}
          onPress={() => onAnswer(false)}
        >
          拒绝
        </Button>
        <Button
          className="grad grad-ink shadow-glow text-[13px]"
          startContent={<IconCheck size={14} />}
          onPress={() => onAnswer(true)}
        >
          接收
        </Button>
      </SheetFoot>
    </Sheet>
  );
}

/* ------------------------------------------------------------- PIN 输入 */

/** 对方开了接收 PIN，发送被拦下时弹这个：输入一次后本次运行内记住 */
export function PinModal({
  isOpen,
  alias,
  error = "",
  loading = false,
  onCancel,
  onSubmit,
}: {
  isOpen: boolean;
  alias: string;
  error?: string;
  loading?: boolean;
  onCancel: () => void;
  onSubmit: (pin: string) => void;
}) {
  const [pin, setPin] = useState("");
  const [err, setErr] = useState("");
  const [dirty, setDirty] = useState(false);

  useEffect(() => {
    if (isOpen) {
      setPin("");
      setErr("");
      setDirty(false);
    }
  }, [isOpen]);

  useEffect(() => {
    setDirty(false);
  }, [error]);

  const submit = () => {
    if (loading) return;
    const v = pin.trim();
    if (!/^\d{4,8}$/.test(v)) {
      setErr("PIN 是 4–8 位数字");
      return;
    }
    onSubmit(v);
  };

  return (
    <Sheet open={isOpen} onClose={loading ? undefined : onCancel} width={380} label="输入 PIN">
      <SheetHead icon={<IconShield size={16} />} title="需要 PIN 码" onClose={loading ? undefined : onCancel} />
      <SheetBody>
        <p className="text-[13px] text-ink-soft leading-relaxed">
          {alias} 开启了接收保护，请输入对方设备上设置的 PIN。
        </p>
        <Input
          autoFocus
          size="sm"
          type="password"
          inputMode="numeric"
          autoComplete="off"
          value={pin}
          isDisabled={loading}
          onValueChange={(v) => {
            setPin(v.replace(/\D/g, "").slice(0, 8));
            setErr("");
            setDirty(true);
          }}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !e.nativeEvent.isComposing && e.keyCode !== 229) submit();
          }}
          placeholder="4–8 位数字"
          classNames={{ inputWrapper: `${fieldWrap} mt-3`, input: "text-[15px] num tracking-[0.3em]" }}
        />
        {(err || (dirty ? "" : error)) && (
          <div className="mt-1.5 text-[11.5px] text-danger" role="alert">
            {err || error}
          </div>
        )}
      </SheetBody>
      <SheetFoot>
        <Button
          variant="flat"
          className="bg-raised text-ink-soft shadow-hair text-[13px]"
          isDisabled={loading}
          onPress={onCancel}
        >
          取消
        </Button>
        <Button className="grad grad-ink shadow-glow text-[13px]" isLoading={loading} onPress={submit}>
          验证
        </Button>
      </SheetFoot>
    </Sheet>
  );
}

/* --------------------------------------------------------------- settings */

export function SettingsModal({
  isOpen,
  onClose,
  me,
  settings,
  themeId,
  onSelectTheme,
  motionMode,
  onSelectMotion,
  onSaveAlias,
  onPickDir,
  onToggleAutoAccept,
  onSetAutoAcceptMode,
  onSetPin,
  onOpenDir,
  onToggleAlwaysOnTop,
  onToggleAutostart,
  onToggleChecksums,
  onToggleCheckUpdate,
  onRegenerateCode,
}: {
  isOpen: boolean;
  onClose: () => void;
  me: SelfView | null;
  settings: Settings | null;
  themeId: ThemeId;
  onSelectTheme: (theme: ThemeId) => void;
  motionMode: MotionMode;
  onSelectMotion: (mode: MotionMode) => void;
  onSaveAlias: (alias: string) => Promise<void>;
  onPickDir: () => Promise<void>;
  onToggleAutoAccept: (v: boolean) => void;
  onSetAutoAcceptMode: (mode: "off" | "favorites" | "all") => void;
  onSetPin: (pin: string) => Promise<void>;
  onOpenDir: () => void;
  onToggleAlwaysOnTop: (v: boolean) => void;
  onToggleAutostart: (v: boolean) => void;
  onToggleChecksums: (v: boolean) => void;
  onToggleCheckUpdate: (v: boolean) => void;
  onRegenerateCode: () => void;
}) {
  const [alias, setAlias] = useState(settings?.alias ?? "");
  const [saving, setSaving] = useState(false);
  const [version, setVersion] = useState("");
  const [pinDraft, setPinDraft] = useState(settings?.pin ?? "");
  const [pinEditing, setPinEditing] = useState(false);
  const [pinError, setPinError] = useState("");
  const [pinSaving, setPinSaving] = useState(false);

  /* ---------------------------------------------------------- 版本更新状态 */
  const [upd, setUpd] = useState<UpdateInfo | null>(null);
  const [updPhase, setUpdPhase] = useState<
    "idle" | "checking" | "latest" | "found" | "downloading" | "ready" | "error"
  >("idle");
  const [updPct, setUpdPct] = useState(0);
  const [updMsg, setUpdMsg] = useState("");
  const [updPath, setUpdPath] = useState("");
  const [updRetry, setUpdRetry] = useState<"check" | "download">("check");
  const autoCheckedRef = useRef(false);

  useEffect(() => {
    if (!isOpen) return;
    let gone = false;
    const un = events.onUpdateProgress((p) => {
      if (gone) return;
      const pct = p.total > 0 ? Math.min(100, Math.round((p.received / p.total) * 100)) : 0;
      setUpdPct(pct);
    });
    return () => {
      gone = true;
      void un.then((f) => f());
    };
  }, [isOpen]);

  const runCheck = async (silent = false) => {
    setUpdRetry("check");
    setUpdPhase("checking");
    setUpdMsg("");
    try {
      const r = await api.checkUpdate();
      setUpd(r);
      if (r.hasUpdate) setUpdPhase("found");
      else if (r.error) {
        if (silent) {
          setUpdPhase("idle");
        } else {
          setUpdPhase("error");
          setUpdMsg(r.error);
        }
      } else setUpdPhase("latest");
    } catch (e) {
      setUpdPhase("error");
      setUpdMsg(String(e));
    }
  };

  // 打开设置面板时：开着「启动检查更新」且还没查过，就后台静默查一次
  useEffect(() => {
    if (!isOpen) {
      autoCheckedRef.current = false;
      return;
    }
    if (autoCheckedRef.current) return;
    autoCheckedRef.current = true;
    if (settings?.checkUpdate) void runCheck(true);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isOpen, settings?.checkUpdate]);

  const runDownload = async () => {
    if (!upd?.assetUrl) return;
    setUpdRetry("download");
    setUpdPhase("downloading");
    setUpdPct(0);
    setUpdMsg("");
    try {
      const p = await api.downloadUpdate(upd.assetUrl, upd.assetName, upd.sha256);
      setUpdPath(p);
      setUpdPhase("ready");
    } catch (e) {
      setUpdPhase("error");
      setUpdMsg(String(e));
    }
  };

  const runInstall = async () => {
    if (!updPath) return;
    try {
      await api.installUpdate(updPath);
    } catch (e) {
      setUpdRetry("download");
      setUpdPhase("error");
      setUpdMsg(String(e));
    }
  };

  useEffect(() => {
    setPinDraft(settings?.pin ?? "");
    setPinError("");
    if (!isOpen) setPinEditing(false);
  }, [settings?.pin, isOpen]);

  useEffect(() => {
    // 版本号直接读打包时写进 exe 的那份（tauri.conf.json → package version）
    getVersion()
      .then((v) => setVersion(v))
      .catch(() => setVersion(""));
  }, []);

  useEffect(() => {
    setAlias(settings?.alias ?? "");
  }, [settings?.alias, isOpen]);

  const save = async () => {
    if (!alias.trim()) return;
    setSaving(true);
    try {
      await onSaveAlias(alias.trim());
    } finally {
      setSaving(false);
    }
  };

  const savePinDraft = async () => {
    const value = pinDraft.trim();
    if (!/^\d{6,8}$/.test(value)) {
      setPinError("PIN 必须是 6–8 位数字");
      return;
    }
    setPinSaving(true);
    setPinError("");
    try {
      await onSetPin(value);
      setPinEditing(false);
    } catch (e) {
      setPinError(String(e));
    } finally {
      setPinSaving(false);
    }
  };

  const disablePin = async () => {
    setPinSaving(true);
    setPinError("");
    try {
      await onSetPin("");
      setPinEditing(false);
    } catch (e) {
      setPinError(String(e));
    } finally {
      setPinSaving(false);
    }
  };

  const info = useMemo(
    () => [
      ["版本", version ? `v${version}` : "—"],
      ["设备指纹", me?.shortFingerprint ?? "—"],
      ["监听端口", me ? String(me.port) : "—"],
      ["传输协议", me ? `${me.protocol} (LocalSend v2 兼容)` : "—"],
      ["局域网地址", me ? `${me.ip}${(me.ips?.length ?? 0) > 1 ? ` 等 ${me.ips.length} 个网卡` : ""}` : "—"],
    ],
    [me, version]
  );

  return (
    <Sheet open={isOpen} onClose={onClose} width={540} label="设置">
      <SheetHead icon={<IconShield size={16} />} title="设置" onClose={onClose} />
      <SheetBody>
        <div>
          <div className="text-[12px] font-medium text-ink-mute mb-1.5">本机名称</div>
          <div className="flex gap-2">
            <Input
              size="sm"
              value={alias}
              onValueChange={setAlias}
              placeholder="其他设备上显示的名字"
              classNames={{ inputWrapper: fieldWrap, input: "text-[13px]" }}
              startContent={<IconLaptop size={14} className="text-ink-mute" />}
            />
            <Button size="sm" className="grad grad-ink shadow-glow text-[13px]" isLoading={saving} onPress={save}>
              保存
            </Button>
          </div>
        </div>

        <div className="mt-4">
          <div className="text-[12px] font-medium text-ink-mute mb-1.5">接收文件保存到</div>
          <div className="flex gap-2">
            <Input
              size="sm"
              value={settings?.downloadDir ?? ""}
              isReadOnly
              classNames={{ inputWrapper: "bg-raised shadow-hair rounded-[12px]", input: "text-[12px] text-ink-soft" }}
            />
            <Button title="选择目录" size="sm" variant="flat" className="bg-raised text-ink-soft shadow-hair text-[13px] data-[hover=true]:text-ink" onPress={onPickDir}>
                选择
              </Button>
            
            <Button title="打开目录" size="sm" isIconOnly variant="flat" className="bg-raised text-ink-soft shadow-hair data-[hover=true]:text-accent" onPress={onOpenDir}>
                <IconDownload size={15} />
              </Button>
            
          </div>
        </div>

        <div className="mt-4 rounded-[14px] bg-raised shadow-hair divide-y divide-line">
          <div className="px-3.5 py-2.5">
            <div className="flex items-start justify-between gap-3">
              <div>
                <div className="text-[13px] text-ink">自动接收文件</div>
                <div className="mt-0.5 text-[11.5px] text-ink-mute">
                  {settings?.autoAccept
                    ? "任何设备发来的文件都直接收下，不再询问"
                    : settings?.autoAcceptFavorites
                    ? "只有「信任的设备」直接收下，其他设备会弹窗询问"
                    : "都弹窗询问是否接收，最安全"}
                </div>
              </div>
            </div>
            <div className="mt-2 flex gap-1 p-0.5 rounded-[10px] bg-[color-mix(in_srgb,var(--ink)_5%,transparent)]">
              {(
                [
                  ["off", "关闭"],
                  ["favorites", "仅信任设备"],
                  ["all", "全部设备"],
                ] as const
              ).map(([mode, label]) => {
                const active = settings?.autoAccept
                  ? mode === "all"
                  : settings?.autoAcceptFavorites
                  ? mode === "favorites"
                  : mode === "off";
                return (
                  <button
                    key={mode}
                    type="button"
                    onClick={() => onSetAutoAcceptMode(mode)}
                    className={`flex-1 h-7 rounded-[8px] text-[12px] transition-colors ${
                      active
                        ? "bg-[var(--canvas)] text-accent shadow-hair font-medium"
                        : "text-ink-mute hover:text-ink"
                    }`}
                  >
                    {label}
                  </button>
                );
              })}
            </div>
          </div>

          <div className="px-3.5 py-2.5">
            <div className="flex items-center justify-between gap-3">
              <div className="min-w-0">
                <div className="text-[13px] text-ink">接收 PIN 码</div>
                <div className="mt-0.5 text-[11.5px] text-ink-mute">
                  开启后，对方必须输入这串数字才能给你发东西；新 PIN 为 6–8 位数字
                </div>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={!!settings?.pin}
                className="shrink-0"
                onClick={() => {
                  if (pinSaving) return;
                  if (settings?.pin) void disablePin();
                  else setPinEditing(true);
                }}
              >
                <Toggle checked={!!settings?.pin} />
              </button>
            </div>
            {(!!settings?.pin || pinEditing) && (
              <div className="mt-2">
                <div className="flex gap-2">
                  <Input
                    size="sm"
                    type="password"
                    inputMode="numeric"
                    autoComplete="new-password"
                    value={pinDraft}
                    onValueChange={(v) => {
                      setPinDraft(v.replace(/\D/g, "").slice(0, 8));
                      setPinError("");
                    }}
                    isInvalid={!!pinError}
                    maxLength={8}
                    placeholder="6–8 位数字"
                    classNames={{ inputWrapper: fieldWrap, input: "text-[13px] num tracking-[0.2em]" }}
                  />
                  <Button
                    size="sm"
                    className="grad grad-ink shadow-glow text-[13px]"
                    isLoading={pinSaving}
                    onPress={() => void savePinDraft()}
                  >
                    保存 PIN
                  </Button>
                </div>
                {pinError && <div className="mt-1.5 text-[11.5px] text-danger">{pinError}</div>}
                {!settings?.pin && (
                  <div className="mt-1.5 text-[11px] text-ink-mute">
                    输入有效 PIN 并保存后才会开启，不再使用默认 1234。
                  </div>
                )}
              </div>
            )}
          </div>

          <button
            type="button"
            role="switch"
            aria-checked={!!settings?.alwaysOnTop}
            onClick={() => onToggleAlwaysOnTop(!settings?.alwaysOnTop)}
            className="w-full flex items-center justify-between px-3.5 py-2.5 text-left transition-colors hover:bg-accent-soft/40"
          >
            <div>
              <div className="text-[13px] text-ink">窗口置顶</div>
              <div className="mt-0.5 text-[11.5px] text-ink-mute">传文件时不被别的窗口挡住</div>
            </div>
            <Toggle checked={!!settings?.alwaysOnTop} />
          </button>
          <button
            type="button"
            role="switch"
            aria-checked={!!settings?.autoStart}
            onClick={() => onToggleAutostart(!settings?.autoStart)}
            className="w-full flex items-center justify-between px-3.5 py-2.5 text-left transition-colors hover:bg-accent-soft/40"
          >
            <div>
              <div className="text-[13px] text-ink">开机自启</div>
              <div className="mt-0.5 text-[11.5px] text-ink-mute">登录后自动启动并隐藏到托盘</div>
            </div>
            <Toggle checked={!!settings?.autoStart} />
          </button>
          <button
            type="button"
            role="switch"
            aria-checked={!!settings?.checksums}
            onClick={() => onToggleChecksums(!settings?.checksums)}
            className="w-full flex items-center justify-between px-3.5 py-2.5 text-left transition-colors hover:bg-accent-soft/40"
          >
            <div>
              <div className="text-[13px] text-ink">文件校验（SHA-256）</div>
              <div className="mt-0.5 text-[11.5px] text-ink-mute">
                双方都提供校验和时核对 SHA-256；不一致会删除并提示
              </div>
            </div>
            <Toggle checked={!!settings?.checksums} />
          </button>
          <button
            type="button"
            role="switch"
            aria-checked={!!settings?.checkUpdate}
            onClick={() => onToggleCheckUpdate(!settings?.checkUpdate)}
            className="w-full flex items-center justify-between px-3.5 py-2.5 text-left transition-colors hover:bg-accent-soft/40"
          >
            <div>
              <div className="text-[13px] text-ink">打开设置时检查更新</div>
              <div className="mt-0.5 text-[11.5px] text-ink-mute">只查询 GitHub 官方 Release，不传设备信息</div>
            </div>
            <Toggle checked={!!settings?.checkUpdate} />
          </button>
          <div className="px-3.5 py-3 border-t border-line rounded-b-[14px]">
            <div className="flex items-baseline justify-between gap-3">
              <div className="text-[13px] text-ink">主题氛围</div>
              <div className="text-[11px] text-ink-mute">当前：{THEMES.find((item) => item.id === themeId)?.label}</div>
            </div>
            <div className="mt-2.5 grid gap-2" role="radiogroup" aria-label="主题氛围">
              {THEMES.map((item) => {
                const active = item.id === themeId;
                return (
                  <button
                    key={item.id}
                    type="button"
                    role="radio"
                    aria-checked={active}
                    onClick={() => onSelectTheme(item.id)}
                    className={[
                      "relative overflow-hidden rounded-[13px] px-3 py-2.5 text-left transition-all duration-200",
                      active ? "shadow-[0_0_0_2px_var(--accent),0_10px_24px_-16px_var(--accent)]" : "opacity-85 hover:opacity-100 hover:-translate-y-px",
                    ].join(" ")}
                    style={{
                      background: `linear-gradient(125deg, ${item.swatch[2] ?? item.swatch[0]} 8%, ${item.swatch[0]}22 56%, ${item.swatch[1]}30 100%)`,
                      color: item.dark ? "#f1f5ff" : "#143b34",
                    }}
                  >
                    <span className="flex items-center gap-2.5">
                      <span className="flex -space-x-1.5 shrink-0">
                        {item.swatch.map((color, i) => <span key={i} className="h-5 w-5 rounded-full ring-2 ring-white/40" style={{ background: color }} />)}
                      </span>
                      <span className="min-w-0 flex-1">
                        <span className="text-[13px] font-bold tracking-wide">{item.label}</span>
                        <span className="ml-2 text-[9px] font-semibold tracking-[0.16em] opacity-60">{item.en}</span>
                        <span className="mt-0.5 block truncate text-[11px] opacity-75">{item.desc}</span>
                      </span>
                      {active && <span className="rounded-full bg-white/15 px-2 py-0.5 text-[10px] font-semibold">使用中</span>}
                    </span>
                    <span className="mt-1.5 block text-[10px] tracking-wide opacity-65">✦ {item.effect}</span>
                  </button>
                );
              })}
            </div>
            <div className="mt-2 text-[11px] leading-relaxed text-ink-mute">
              5 套完整氛围均由全局动态背景、玻璃材质、流光描边、强调渐变与自绘标题栏共同组成。
            </div>
            <div className="mt-3 pt-3 border-t border-line">
              <div className="flex items-baseline justify-between gap-3">
                <div className="text-[12px] font-medium text-ink">动效性能</div>
                <div className="text-[11px] text-ink-mute">窗口隐藏时自动暂停动画</div>
              </div>
              <div className="mt-2 grid grid-cols-3 gap-1.5" role="radiogroup" aria-label="动效性能">
                {MOTION_MODES.map((mode) => {
                  const active = mode.id === motionMode;
                  return (
                    <button
                      key={mode.id}
                      type="button"
                      role="radio"
                      aria-checked={active}
                      title={mode.desc}
                      onClick={() => onSelectMotion(mode.id)}
                      className={[
                        "h-8 rounded-[9px] px-2 text-[11.5px] font-medium transition-colors",
                        active
                          ? "bg-accent-soft text-accent shadow-[inset_0_0_0_1px_var(--accent)]"
                          : "bg-surface text-ink-soft ring-1 ring-[color:var(--line)] hover:bg-accent-soft/40",
                      ].join(" ")}
                    >
                      {mode.label}
                    </button>
                  );
                })}
              </div>
              <div className="mt-1.5 text-[10.5px] leading-relaxed text-ink-mute">
                {MOTION_MODES.find((mode) => mode.id === motionMode)?.desc}；系统“减少动态效果”优先。
              </div>
            </div>
          </div>
        </div>

        <div className="mt-4 rounded-[14px] bg-raised shadow-hair px-3.5 py-3">
          <div className="flex items-center justify-between gap-3">
            <div className="min-w-0">
              <div className="text-[13px] text-ink">本机连接码</div>
              <div className="mt-0.5 text-[11.5px] text-ink-mute">
                对方在「连接码」里输入这 6 位数字就能连到你
              </div>
            </div>
            <div className="flex items-center gap-2 shrink-0">
              <span className="num font-mono text-[19px] tracking-[0.22em] text-accent">
                {settings?.code || "——————"}
              </span>
              <Button title="换一个连接码"
                  size="sm"
                  isIconOnly
                  variant="flat"
                  className="w-8 h-8 min-w-0 bg-surface text-ink-soft shadow-hair data-[hover=true]:text-accent"
                  onPress={onRegenerateCode}
                >
                  <IconRefresh size={14} />
                </Button>
              
            </div>
          </div>
        </div>

        <div className="mt-4 rounded-[14px] bg-raised shadow-hair px-3.5 py-3">
          <div className="flex items-center justify-between gap-3">
            <div className="min-w-0">
              <div className="text-[13px] text-ink">版本更新</div>
              <div className="mt-0.5 text-[11.5px] text-ink-mute">
                {updPhase === "checking"
                  ? "正在向 GitHub 查询最新版本…"
                  : updPhase === "downloading"
                  ? `正在下载 ${upd?.assetName || "安装包"} · ${updPct}%`
                  : updPhase === "ready"
                  ? "安装包已下载，点击右侧「安装」会静默升级并自动重启"
                  : updPhase === "found"
                  ? `有新版 v${upd?.latest}（当前 v${upd?.current || version}）`
                  : updPhase === "latest"
                  ? `已是最新版本 v${version}`
                  : updPhase === "error"
                  ? `检查失败：${updMsg || "网络不通"}`
                  : "当前版本 v" + (version || "—")}
              </div>
            </div>
            <div className="shrink-0">
              {updPhase === "downloading" ? (
                <span className="num text-[13px] text-accent font-medium">{updPct}%</span>
              ) : updPhase === "ready" ? (
                <Button size="sm" className="grad grad-ink shadow-glow text-[13px]" onPress={runInstall}>
                  安装并重启
                </Button>
              ) : updPhase === "found" ? (
                <Button size="sm" className="grad grad-ink shadow-glow text-[13px]" onPress={runDownload}>
                  下载更新
                </Button>
              ) : (
                <Button
                  size="sm"
                  variant="flat"
                  className="bg-surface text-ink-soft shadow-hair text-[13px] data-[hover=true]:text-accent"
                  isLoading={updPhase === "checking"}
                  onPress={() => void (updPhase === "error" && updRetry === "download" ? runDownload() : runCheck(false))}
                >
                  {updPhase === "error" ? (updRetry === "download" ? "重新下载" : "重试检查") : "检查更新"}
                </Button>
              )}
            </div>
          </div>
          {updPhase === "downloading" && (
            <div className="mt-2 h-1.5 rounded-full bg-[color-mix(in_srgb,var(--ink)_8%,transparent)] overflow-hidden">
              <div
                className="h-full rounded-full grad"
                style={{ width: `${updPct}%`, transition: "width 180ms linear" }}
              />
            </div>
          )}
          {updPhase === "found" && !!upd?.notes && (
            <div className="mt-2 max-h-[92px] overflow-auto whitespace-pre-wrap text-[11px] leading-relaxed text-ink-mute">
              {upd.notes.slice(0, 600)}
            </div>
          )}
          {updPhase === "error" && !!updMsg && (
            <div className="mt-1.5 text-[11px] text-ink-mute break-all">{updMsg.slice(0, 200)}</div>
          )}
        </div>

        <div className="mt-4 rounded-[14px] bg-raised ring-1 ring-warning/25 px-3.5 py-3 text-[11.5px] leading-relaxed text-[color:var(--ink-2)]">
          <span className="font-medium text-[color:var(--warning-fg)]">对方连不上？</span> 请在本机放行防火墙 53317 端口（TCP + UDP）。首次运行 Windows 会弹窗询问，
          勾选「专用网络」并允许即可。
        </div>

        <div className="mt-3 mb-1 rounded-[14px] bg-raised shadow-hair px-3.5 py-3">
          <div className="flex items-center gap-1.5 text-[12px] font-medium text-ink-mute mb-2">
            <IconShield size={13} /> 关于
          </div>
          <div className="space-y-1">
            {info.map(([k, v]) => (
              <div key={k} className="flex gap-2 text-[11.5px]">
                <span className="text-ink-mute w-[68px] shrink-0">{k}</span>
                <span className="num text-ink-soft break-all font-mono">{v}</span>
              </div>
            ))}
          </div>
          <p className="mt-2.5 text-[11px] text-ink-mute leading-relaxed">
            LanSend {version ? `v${version}` : ""} · 基于 LocalSend 协议的二次开发版本（Apache-2.0）。传输全程只走局域网，
            使用自签证书的 HTTPS 加密，不依赖任何云服务。
          </p>
        </div>
      </SheetBody>
      <SheetFoot>
        <Button variant="light" className="text-ink-soft text-[13px]" onPress={onClose}>
          关闭
        </Button>
      </SheetFoot>
    </Sheet>
  );
}

/* ---------------------------------------------------------------- history */

type HistoryRow = {
  id: string;
  deviceId: string;
  messageId: string;
  fileId: string;
  name: string;
  size: number;
  path: string;
  dir: string;
  ts: number;
  device: string;
  category: Exclude<HistoryCategory, "all">;
};

/** 传输历史：直接从聊天记录里筛「已完成的文件」，不额外存库 */
type HistoryCategory = "all" | "image" | "document" | "video" | "audio" | "archive" | "other";
function historyCategory(name: string): Exclude<HistoryCategory, "all"> {
  const ext = name.toLowerCase().split(".").pop() ?? "";
  if (["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "heic", "heif", "avif", "ico", "tif", "tiff"].includes(ext)) return "image";
  if (["mp4", "mkv", "mov", "avi", "wmv", "webm", "flv", "m4v", "ts"].includes(ext)) return "video";
  if (["mp3", "wav", "flac", "aac", "ogg", "m4a", "opus", "wma"].includes(ext)) return "audio";
  if (["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "rtf", "csv", "json", "xml", "html", "epub"].includes(ext)) return "document";
  if (["zip", "rar", "7z", "tar", "gz", "bz2", "xz", "iso"].includes(ext)) return "archive";
  return "other";
}

export function HistoryModal({
  isOpen,
  onClose,
  messages,
  devices,
  onOpenFile,
  onReveal,
  onDelete,
  onClear,
  onManagePartials,
}: {
  isOpen: boolean;
  onClose: () => void;
  messages: Record<string, Message[]>;
  devices: Device[];
  onOpenFile: (p: string) => void;
  onReveal: (p: string) => void;
  onDelete: (deviceId: string, messageId: string, fileId: string) => void;
  onClear: () => void;
  onManagePartials: () => void;
}) {
  const [filter, setFilter] = useState<"all" | "in" | "out">("all");
  const [category, setCategory] = useState<HistoryCategory>("all");

  const allRows = useMemo(() => {
    const out: HistoryRow[] = [];
    for (const [deviceId, list] of Object.entries(messages)) {
      const dev = devices.find((d) => d.id === deviceId);
      for (const m of list) {
        if (m.kind !== "file") continue;
        for (const f of m.files) {
          if (f.status !== "done") continue;
          out.push({
            id: `${m.id}-${f.id}`,
            deviceId,
            messageId: m.id,
            fileId: f.id,
            name: f.name,
            category: historyCategory(f.name),
            size: f.size,
            path: f.path,
            dir: m.dir,
            ts: m.ts,
            device: dev?.alias ?? "已移除的设备",
          });
        }
      }
    }
    out.sort((a, b) => b.ts - a.ts);
    return out;
  }, [messages, devices]);

  const rows = allRows.filter((r) => (filter === "all" || r.dir === filter) && (category === "all" || r.category === category));
  const categoryCount = (key: HistoryCategory) => key === "all" ? allRows.length : allRows.filter((r) => r.category === key).length;

  const totalSize = rows.reduce((s, r) => s + r.size, 0);

  return (
    <Sheet open={isOpen} onClose={onClose} width={580} label="传输历史">
      <SheetHead
        icon={<IconHistory size={16} />}
        title="传输历史"
        desc={`本机记录里已完成的文件 · ${rows.length} 个 · ${humanSize(totalSize)}`}
        onClose={onClose}
      />
      <SheetBody>
        <div className="flex items-center gap-1.5">
          {(
            [
              ["all", "全部"],
              ["in", "接收"],
              ["out", "发送"],
            ] as const
          ).map(([k, label]) => (
            <button
              key={k}
              type="button"
              aria-pressed={filter === k}
              onClick={() => setFilter(k)}
              className={[
                "h-7 px-3 rounded-full text-[12px] transition-colors",
                filter === k
                  ? "bg-accent-soft text-accent shadow-[inset_0_0_0_1px_var(--accent)]"
                  : "bg-raised text-ink-soft ring-1 ring-[color:var(--line)] hover:text-ink",
              ].join(" ")}
            >
              {label}
            </button>
          ))}
          <Button
            size="sm"
            variant="flat"
            className="ml-auto h-7 min-w-0 gap-1.5 bg-transparent px-2.5 text-[11.5px] text-ink-soft"
            startContent={<IconHistory size={12} />}
            onPress={onManagePartials}
          >
            断点任务
          </Button>
          <Button
            size="sm"
            variant="flat"
            isDisabled={allRows.length === 0}
            className="h-7 min-w-0 px-2.5 bg-transparent text-[11.5px] text-danger data-[disabled=true]:opacity-40"
            startContent={<IconTrash size={12} />}
            onPress={onClear}
          >
            清空历史
          </Button>
        </div>

        <div className="mt-2 flex flex-wrap items-center gap-1.5" role="group" aria-label="文件分类">
          {([
            ["all", "全部类型"],
            ["image", "图片"],
            ["document", "文档"],
            ["video", "视频"],
            ["audio", "音频"],
            ["archive", "压缩包"],
            ["other", "其他"],
          ] as const).map(([key, label]) => (
            <button
              key={key}
              type="button"
              aria-pressed={category === key}
              onClick={() => setCategory(key)}
              className={[
                "h-6 px-2 rounded-[8px] text-[11px] transition-colors",
                category === key
                  ? "bg-accent-soft text-accent shadow-[inset_0_0_0_1px_var(--accent)]"
                  : "text-ink-mute hover:bg-raised hover:text-ink",
              ].join(" ")}
            >
              {label}<span className="num ml-1 opacity-60">{categoryCount(key)}</span>
            </button>
          ))}
        </div>

        <div className="mt-3 rounded-[14px] bg-raised shadow-hair divide-y divide-line max-h-[320px] overflow-y-auto">
          {rows.length === 0 && (
            <div className="px-3 py-10 text-center text-[12px] text-ink-mute">
              {allRows.length === 0 ? "还没有传过文件。发一个试试？" : "当前筛选下没有文件，换一个方向或类型。"}
            </div>
          )}
          {rows.map((r) => (
            <div key={r.id} className="flex items-center gap-2.5 px-3 py-2">
              <span
                className={[
                  "h-7 w-7 shrink-0 rounded-[9px] flex items-center justify-center",
                  r.dir === "in" ? "bg-success/10 text-success" : "bg-accent-soft text-accent",
                ].join(" ")}
              >
                {r.dir === "in" ? <IconDownload size={14} /> : <IconUpload size={14} />}
              </span>
              <span className="min-w-0 flex-1">
                <span className="block text-[12.5px] truncate" title={r.name}>
                  {r.name}
                </span>
                <span className="num block text-[11px] text-ink-mute truncate">
                  {r.device} · {humanSize(r.size)} · {timeLabel(r.ts)}
                </span>
              </span>
              <span className="flex items-center gap-0.5 shrink-0">
                <Button title="打开" aria-label={`打开 ${r.name}`}
                    isIconOnly
                    size="sm"
                    variant="light"
                    className="w-7 h-7 min-w-0 text-ink-mute hover:text-accent"
                    onPress={() => onOpenFile(r.path)}
                  >
                    <IconFolderOpen size={14} />
                  </Button>
                
                <Button title="在文件夹中显示" aria-label={`在文件夹中显示 ${r.name}`}
                    isIconOnly
                    size="sm"
                    variant="light"
                    className="w-7 h-7 min-w-0 text-ink-mute hover:text-accent"
                    onPress={() => onReveal(r.path)}
                  >
                    <IconFolder size={14} />
                  </Button>
                
                <Button title="删除这条历史记录（不删除磁盘文件）"
                    isIconOnly
                    size="sm"
                    variant="light"
                    aria-label={`删除 ${r.name} 的历史记录`}
                    className="w-7 h-7 min-w-0 text-ink-mute hover:text-danger"
                    onPress={() => onDelete(r.deviceId, r.messageId, r.fileId)}
                  >
                    <IconTrash size={14} />
                  </Button>
                
              </span>
            </div>
          ))}
        </div>
      </SheetBody>
      <SheetFoot>
        <Button variant="light" className="text-ink-soft text-[13px]" onPress={onClose}>
          关闭
        </Button>
      </SheetFoot>
    </Sheet>
  );
}

/* ------------------------------------------------------------------ toast */

export function Toast({ text, type }: { text: string; type: "ok" | "err" | "info" }) {
  const skin =
    type === "err"
      ? "bg-danger text-white"
      : type === "ok"
        ? "bg-[var(--ink)] text-[var(--surface)]"
        : "bg-surface text-ink shadow-float";
  return (
    <div
      className="fixed bottom-24 left-1/2 -translate-x-1/2 z-[100] pointer-events-none w-max max-w-[calc(100vw-32px)]"
      role={type === "err" ? "alert" : "status"}
      aria-live={type === "err" ? "assertive" : "polite"}
    >
      <div className={`flex items-center gap-2 px-3.5 py-2 rounded-full text-[12.5px] shadow-float break-words [overflow-wrap:anywhere] ${skin}`}>
        <span className="h-1.5 w-1.5 rounded-full bg-current opacity-70" />
        {text}
      </div>
    </div>
  );
}

export function SpinnerOverlay({ show }: { show: boolean }) {
  if (!show) return null;
  return (
    <div className="fixed inset-0 z-[90] bg-[color:var(--canvas)]/70 flex items-center justify-center">
      <Spinner color="primary" />
    </div>
  );
}
