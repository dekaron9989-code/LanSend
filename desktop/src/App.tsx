import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { open } from "@tauri-apps/plugin-dialog";
import { getCurrentWebview } from "@tauri-apps/api/webview";
import Sidebar from "./components/Sidebar";
import Chat from "./components/Chat";
import {
  ConnectModal,
  HistoryModal,
  IncomingModal,
  PinModal,
  QRModal,
  ScanModal,
  SettingsModal,
  Toast,
} from "./components/Modals";
import { api, events } from "./bridge";
import type { Device, IncomingRequest, Message, SelfView, Settings } from "./types";
import { skinInfo, type SkinId } from "./themes";

type ToastState = { id: number; text: string; type: "ok" | "err" | "info" } | null;

type PinFailure = { detail: string; messageId?: string };

function parsePinFailure(error: unknown): PinFailure | null {
  const raw = String((error as Error)?.message ?? error);
  const match = /^PIN_REQUIRED\|([^|]+)\|([\s\S]*)$/.exec(raw);
  if (!match) return null;
  return { messageId: match[1], detail: match[2] || "PIN 不正确，请重新输入" };
}

export default function App() {
  const [me, setMe] = useState<SelfView | null>(null);
  const [settings, setSettings] = useState<Settings | null>(null);
  const [devices, setDevices] = useState<Device[]>([]);
  const [messages, setMessages] = useState<Record<string, Message[]>>({});
  const [pausedSends, setPausedSends] = useState<Record<string, boolean>>({});
  const [selected, setSelected] = useState<string | null>(null);
  const [incoming, setIncoming] = useState<IncomingRequest[]>([]);
  const [toast, setToast] = useState<ToastState>(null);
  const [dragging, setDragging] = useState(false);
  const [loading, setLoading] = useState(true);

  const [showConnect, setShowConnect] = useState(false);
  const [showQR, setShowQR] = useState(false);
  const [showSettings, setShowSettings] = useState(false);
  const [showScan, setShowScan] = useState(false);
  const [showHistory, setShowHistory] = useState(false);
  // PIN：本次运行内记住每台设备的 PIN；pinAsk 非空时弹输入框
  const pinsRef = useRef<Record<string, string>>({});
  const [pinAsk, setPinAsk] = useState<{ deviceId: string; alias: string; error: string } | null>(null);
  const [pinChecking, setPinChecking] = useState(false);
  const pinResolver = useRef<((pin: string | null) => void) | null>(null);
  const anyOverlay =
    showConnect || showQR || showSettings || showScan || showHistory || incoming.length > 0 || !!pinAsk;
  const [theme, setTheme] = useState<"light" | "dark">(
    (localStorage.getItem("linsend-theme") as "light" | "dark") || "light"
  );
  const [skin, setSkin] = useState<SkinId>(() => skinInfo(localStorage.getItem("linsend-skin") || "").id);
  const skinMeta = skinInfo(skin);
  const effectiveDark = skinMeta.dark ?? theme === "dark";
  const effectiveTheme = effectiveDark ? "dark" : "light";
  const toggleTheme = useCallback(() => {
    // Fixed-light/dark skins mirror Android; toggling the base mode returns
    // to the default skin so the click always has a visible effect.
    if (skinMeta.dark !== null) setSkin("violet");
    setTheme((t) => (t === "dark" ? "light" : "dark"));
  }, [skinMeta.dark]);

  const selectedRef = useRef<string | null>(null);
  selectedRef.current = selected;
  const devicesRef = useRef<Device[]>([]);
  devicesRef.current = devices;

  const notify = useCallback((text: string, type: "ok" | "err" | "info" = "info") => {
    const id = Date.now();
    setToast({ id, text, type });
    setTimeout(() => {
      setToast((t) => (t && t.id === id ? null : t));
    }, 2600);
  }, []);

  /* 对方开了接收 PIN 时，发东西会被 401 拦下：这里弹框问一次 PIN，
     记住后自动带 pin 重试，同一台设备不用反复输。 */
  const askPin = useCallback((deviceId: string, alias: string, error: string) => {
    setPinChecking(false);
    setPinAsk({ deviceId, alias, error });
    return new Promise<string | null>((resolve) => {
      pinResolver.current = resolve;
    });
  }, []);

  const submitPin = useCallback((pin: string) => {
    setPinChecking(true);
    pinResolver.current?.(pin);
    pinResolver.current = null;
  }, []);

  const cancelPin = useCallback(() => {
    setPinAsk(null);
    setPinChecking(false);
    pinResolver.current?.(null);
    pinResolver.current = null;
  }, []);

  const withPin = useCallback(
    async <T,>(
      deviceId: string,
      alias: string,
      fn: (pin?: string, existingMessageId?: string) => Promise<T>
    ): Promise<T> => {
      let existingMessageId: string | undefined;
      let pin: string | undefined = pinsRef.current[deviceId];
      let prompted = !!pin;
      let detail = "需要 PIN 码：对方开启了接收保护";
      let serverDetail = detail;
      for (;;) {
        try {
          const result = await fn(pin, existingMessageId);
          setPinAsk(null);
          setPinChecking(false);
          if (pin) pinsRef.current[deviceId] = pin;
          return result;
        } catch (error) {
          const failure = parsePinFailure(error);
          if (!failure) {
            setPinAsk(null);
            setPinChecking(false);
            if (pin) delete pinsRef.current[deviceId];
            throw error;
          }
          existingMessageId = failure.messageId ?? existingMessageId;
          serverDetail = failure.detail;
          detail = prompted ? "PIN 不正确，请重新输入" : "";
          prompted = true;
          pin = undefined;
          delete pinsRef.current[deviceId];
          const next = await askPin(deviceId, alias, detail);
          if (!next) {
            setPinAsk(null);
            setPinChecking(false);
            throw new Error(detail || serverDetail);
          }
          pin = next;
        }
      }
    },
    [askPin]
  );

  useEffect(() => {
    document.documentElement.classList.toggle("dark", effectiveDark);
    document.documentElement.classList.toggle("light", !effectiveDark);
    document.documentElement.dataset.skin = skin;
    localStorage.setItem("linsend-theme", theme);
    localStorage.setItem("linsend-skin", skin);
    const css = getComputedStyle(document.documentElement);
    const caption = css.getPropertyValue("--canvas").trim();
    const foreground = css.getPropertyValue("--ink").trim();
    // 原生标题栏跟着主题走，避免顶部一条蓝框和主体脱节
    api.setTitlebar(effectiveTheme, caption, foreground, anyOverlay).catch(() => {});
  }, [theme, skin, effectiveDark, effectiveTheme]);

  /* 弹窗打开时：
     1) 标题栏一起压暗，混进遮罩里（否则遮罩盖不住原生标题栏，顶部会留一条亮带）；
     2) 再刷一次属性，避免 DWM 把它画成「非激活」色。 */
  useEffect(() => {
    const t = window.setTimeout(() => {
      const css = getComputedStyle(document.documentElement);
      api.setTitlebar(
        effectiveTheme,
        css.getPropertyValue("--canvas").trim(),
        css.getPropertyValue("--ink").trim(),
        anyOverlay
      ).catch(() => {});
    }, 40);
    return () => window.clearTimeout(t);
  }, [
    showConnect,
    showQR,
    showSettings,
    showScan,
    showHistory,
    incoming,
    theme,
    effectiveTheme,
    anyOverlay,
  ]);

  /* ------------------------------------------------------------ bootstrap */
  useEffect(() => {
    let mounted = true;
    api
      .snapshot()
      .then((snap) => {
        if (!mounted) return;
        setMe(snap.me);
        setSettings(snap.settings);
        setDevices(snap.devices);
        setMessages(snap.messages ?? {});
        const firstOnline = snap.devices.find((d) => d.online) ?? snap.devices[0];
        if (firstOnline) setSelected(firstOnline.id);
      })
      .catch((e) => notify(`初始化失败：${e}`, "err"))
      .finally(() => mounted && setLoading(false));
    return () => {
      mounted = false;
    };
  }, [notify]);

  /* --------------------------------------------------------------- events */
  useEffect(() => {
    const unsubs: Array<Promise<() => void>> = [];

    unsubs.push(
      events.onDevices((list) => {
        setDevices(list);
        setSelected((cur) => {
          if (cur && list.some((d) => d.id === cur)) return cur;
          const first = list.find((d) => d.online) ?? list[0];
          return first ? first.id : null;
        });
      })
    );

    unsubs.push(
      events.onMessage((msg) => {
        setMessages((prev) => {
          const list = [...(prev[msg.deviceId] ?? [])];
          const idx = list.findIndex((m) => m.id === msg.id);
          if (idx >= 0) list[idx] = msg;
          else list.push(msg);
          return { ...prev, [msg.deviceId]: list };
        });
      })
    );

    unsubs.push(
      events.onIncoming((req) =>
        setIncoming((queue) => (queue.some((item) => item.requestId === req.requestId) ? queue : [...queue, req]))
      )
    );
    unsubs.push(
      events.onIncomingClosed((requestId) =>
        setIncoming((queue) => queue.filter((item) => item.requestId !== requestId))
      )
    );
    unsubs.push(events.onMe((view) => setMe(view)));

    unsubs.push(
      events.onNotify((payload) => {
        const dev = devicesRef.current.find((d) => d.id === payload.deviceId);
        const name = dev?.alias ?? "对方设备";
        notify(`收到 ${name} 的消息`, "ok");
      })
    );

    return () => {
      unsubs.forEach((p) => p.then((fn) => fn()).catch(() => {}));
    };
  }, [notify]);

  /* ------------------------------------------------------------ drag/drop */
  useEffect(() => {
    let alive = true;
    let unlisten: (() => void) | undefined;
    getCurrentWebview()
      .onDragDropEvent((event) => {
        if (!alive) return;
        const p = event.payload;
        if (p.type === "enter" || p.type === "over") setDragging(true);
        else if (p.type === "leave") setDragging(false);
        else if (p.type === "drop") {
          setDragging(false);
          const paths = (p as { paths?: string[] }).paths ?? [];
          if (paths.length) void sendFilesInternal(paths);
        }
      })
      .then((fn) => {
        unlisten = fn;
      })
      .catch(() => {});
    return () => {
      alive = false;
      unlisten?.();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  /* --------------------------------------------------------------- actions */
  const currentDevice = useMemo(
    () => devices.find((d) => d.id === selected) ?? null,
    [devices, selected]
  );

  const currentMessages = useMemo(() => {
    if (!selected) return [];
    return (messages[selected] ?? []).filter((m) => !(m.kind === "system" && !m.text));
  }, [messages, selected]);

  const sendText = useCallback(
    async (text: string) => {
      const dev = selectedRef.current;
      if (!dev) return;
      const target = devicesRef.current.find((d) => d.id === dev);
      try {
        await withPin(dev, target?.alias ?? dev, (pin, existingId) =>
          api.sendText(dev, text, pin, existingId)
        );
        // Android LanShare / 标准 LocalSend 通过单文件 preview 收到并内联显示为文字；
        // 这是协议内的正常文本传输路径，不再误报“对方不是客户端/按 txt 文件发送”。
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify, withPin]
  );

  const sendFilesInternal = useCallback(
    async (paths: string[]) => {
      const dev = selectedRef.current;
      if (!dev) {
        notify("请先在左侧选择一个设备", "err");
        return;
      }
      const target = devicesRef.current.find((d) => d.id === dev);
      try {
        await withPin(dev, target?.alias ?? dev, (pin, existingId) =>
          api.sendFiles(dev, paths, pin, existingId)
        );
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify, withPin]
  );

  const pickFiles = useCallback(async () => {
    const res = await open({ multiple: true, directory: false, title: "选择要发送的文件" });
    if (!res) return;
    const paths = Array.isArray(res) ? res : [res];
    if (paths.length) await sendFilesInternal(paths as string[]);
  }, [sendFilesInternal]);

  const pickFolder = useCallback(async () => {
    const res = await open({ multiple: false, directory: true, title: "选择要发送的文件夹" });
    if (!res) return;
    await sendFilesInternal([res as string]);
  }, [sendFilesInternal]);

  const connect = useCallback(
    async (input: string) => {
      const dev = await api.connect(input);
      setSelected(dev.id);
      notify(`已连接 ${dev.alias}`, "ok");
    },
    [notify]
  );

  const connectByCode = useCallback(
    async (code: string) => {
      const dev = await api.connectCode(code);
      setSelected(dev.id);
      notify(`已连接到 ${dev.alias}`, "ok");
    },
    [notify]
  );

  const answer = useCallback(
    async (accept: boolean) => {
      const req = incoming[0];
      if (!req) return;
      setIncoming((queue) => queue.filter((item) => item.requestId !== req.requestId));
      try {
        await api.answer(req.requestId, accept);
        if (accept) {
          setSelected(req.device.id);
          notify(`正在接收来自 ${req.device.alias} 的文件`, "ok");
        }
      } catch (e) {
        notify(`回复接收请求失败：${String(e)}`, "err");
      }
    },
    [incoming, notify]
  );

  const copy = useCallback(
    async (text: string) => {
      await api.copyText(text).catch(() => {});
      notify("已复制到剪贴板", "ok");
    },
    [notify]
  );

  const toggleAutoAccept = useCallback(
    async (v: boolean) => {
      await api.setAutoAccept(v);
      setSettings((s) => (s ? { ...s, autoAccept: v, autoAcceptFavorites: v ? false : s.autoAcceptFavorites } : s));
      notify(v ? "已开启自动接收" : "已关闭自动接收", "ok");
    },
    [notify]
  );

  /** 自动接收三态：off / 仅信任设备 / 全部设备（与 LocalSend 的 Quick Save 两档对齐） */
  const setAutoAcceptMode = useCallback(
    async (mode: "off" | "favorites" | "all") => {
      try {
        await api.setAutoAccept(mode === "all");
        await api.setAutoAcceptFavorites(mode === "favorites");
        setSettings((s) =>
          s ? { ...s, autoAccept: mode === "all", autoAcceptFavorites: mode === "favorites" } : s
        );
        notify(
          mode === "all" ? "已开启自动接收（所有设备）" : mode === "favorites" ? "仅信任设备自动接收" : "已关闭自动接收",
          "ok"
        );
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify]
  );

  const savePin = useCallback(
    async (pin: string) => {
      const saved = await api.setPin(pin);
      setSettings((s) => (s ? { ...s, pin: saved } : s));
      notify(saved ? "已开启接收 PIN" : "已关闭接收 PIN", "ok");
    },
    [notify]
  );

  const saveAlias = useCallback(
    async (alias: string) => {
      const view = await api.setAlias(alias);
      setMe(view);
      setSettings((s) => (s ? { ...s, alias } : s));
      notify("设备名称已更新", "ok");
    },
    [notify]
  );

  const pickDownloadDir = useCallback(async () => {
    const res = await open({ multiple: false, directory: true, title: "选择接收文件保存目录" });
    if (!res) return;
    const view = await api.setDownloadDir(res as string);
    setMe(view);
    setSettings((s) => (s ? { ...s, downloadDir: view.downloadDir } : s));
    notify("接收目录已更新", "ok");
  }, [notify]);

  const refresh = useCallback(async () => {
    await api.refresh().catch(() => {});
    notify("正在搜索附近设备…", "info");
  }, [notify]);

  const retrySend = useCallback(
    async (messageId: string) => {
      const dev = selectedRef.current;
      if (!dev) return;
      const target = devicesRef.current.find((d) => d.id === dev);
      notify("正在重发失败的文件…", "info");
      try {
        await withPin(dev, target?.alias ?? dev, (pin) => api.retrySend(dev, messageId, pin));
        notify("重发完成", "ok");
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify, withPin]
  );

  const toggleFavorite = useCallback(async () => {
    const dev = selectedRef.current;
    if (!dev) return;
    try {
      const now = await api.toggleFavorite(dev);
      setDevices((list) => list.map((d) => (d.id === dev ? { ...d, favorite: now } : d)));
      notify(now ? "已信任该设备（可在设置里让它自动接收）" : "已取消信任", "ok");
    } catch (e) {
      notify(String(e), "err");
    }
  }, [notify]);

  const toggleAlwaysOnTop = useCallback(
    async (v: boolean) => {
      try {
        const actual = await api.setAlwaysOnTop(v);
        setSettings((s) => (s ? { ...s, alwaysOnTop: actual } : s));
        notify(actual ? "窗口已置顶" : "已取消置顶", "ok");
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify]
  );

  const toggleAutostart = useCallback(
    async (v: boolean) => {
      try {
        await api.setAutostart(v);
        setSettings((s) => (s ? { ...s, autoStart: v } : s));
        notify(v ? "已设置开机自启" : "已关闭开机自启", "ok");
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify]
  );

  const toggleChecksums = useCallback(
    async (v: boolean) => {
      try {
        const on = await api.setChecksums(v);
        setSettings((s) => (s ? { ...s, checksums: on } : s));
        notify(on ? "已开启文件校验（SHA-256）" : "已关闭文件校验", "ok");
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify]
  );

  const toggleCheckUpdate = useCallback(
    async (v: boolean) => {
      try {
        const on = await api.setCheckUpdate(v);
        setSettings((s) => (s ? { ...s, checkUpdate: on } : s));
        notify(on ? "启动时会检查新版本" : "已关闭启动检查更新", "ok");
      } catch (e) {
        notify(String(e), "err");
      }
    },
    [notify]
  );

  const regenerateCode = useCallback(async () => {
    const view = await api.regenerateCode().catch((e) => {
      notify(String(e), "err");
      return null;
    });
    if (!view) return;
    setMe(view);
    setSettings((s) => (s ? { ...s, code: view.code } : s));
    notify(`新连接码：${view.code}`, "ok");
  }, [notify]);

  const clearChatFor = useCallback(async (deviceId: string) => {
    try {
      await api.clearChat(deviceId);
      setMessages((prev) => ({ ...prev, [deviceId]: [] }));
      notify("聊天记录已清空", "ok");
    } catch (e) {
      notify(`清空失败：${String(e)}`, "err");
    }
  }, [notify]);

  const removeDeviceById = useCallback(async (deviceId: string) => {
    try {
      await api.removeDevice(deviceId);
      setMessages((prev) => {
        const next = { ...prev };
        delete next[deviceId];
        return next;
      });
      setSelected((cur) => (cur === deviceId ? null : cur));
      notify("设备已删除", "ok");
    } catch (e) {
      notify(`删除失败：${String(e)}`, "err");
    }
  }, [notify]);

  const deleteTransferFile = useCallback(async (
    deviceId: string,
    messageId: string,
    fileId: string,
    deleteFromDisk: boolean
  ) => {
    try {
      const snapshot = await api.deleteTransferFile(deviceId, messageId, fileId, deleteFromDisk);
      setMessages(snapshot);
      notify(deleteFromDisk ? "文件已删除" : "历史记录已删除", "ok");
    } catch (e) {
      notify(`删除失败：${String(e)}`, "err");
    }
  }, [notify]);

  const clearTransferHistory = useCallback(async () => {
    try {
      const snapshot = await api.clearTransferHistory();
      setMessages(snapshot);
      notify("传输历史已清空，文字聊天仍保留", "ok");
    } catch (e) {
      notify(`清空失败：${String(e)}`, "err");
    }
  }, [notify]);

  const pauseSend = useCallback(async (messageId: string, paused: boolean) => {
    try {
      const next = await api.pauseSend(messageId, paused);
      setPausedSends((prev) => ({ ...prev, [messageId]: next }));
    } catch (e) {
      notify(`暂停操作失败：${String(e)}`, "err");
    }
  }, [notify]);

  const cancelSend = useCallback(async (messageId: string) => {
    try {
      await api.cancelSend(messageId);
      setPausedSends((prev) => {
        const next = { ...prev };
        delete next[messageId];
        return next;
      });
    } catch (e) {
      notify(`取消失败：${String(e)}`, "err");
    }
  }, [notify]);

  return (
    <div className="h-screen w-screen flex overflow-hidden bg-[var(--canvas)] text-ink select-none">
      <Sidebar
        me={me}
        devices={devices}
        selected={selected}
        messages={messages}
        theme={effectiveTheme}
        onSelect={setSelected}
        onConnect={() => setShowConnect(true)}
        onQR={() => setShowQR(true)}
        onScan={() => setShowScan(true)}
        onHistory={() => setShowHistory(true)}
        onSettings={() => setShowSettings(true)}
        onRefresh={refresh}
        onToggleTheme={toggleTheme}
        onClearChat={(id) => { void clearChatFor(id); }}
        onRemoveDevice={(id) => { void removeDeviceById(id); }}
      />

      <Chat
        device={currentDevice}
        me={me}
        messages={currentMessages}
        dragging={dragging}
        onSendText={sendText}
        onPickFiles={pickFiles}
        onPickFolder={pickFolder}
        onOpenReceiveDir={() => me && api.openPath(me.downloadDir).catch(() => {})}
        onClearChat={() => { if (selected) void clearChatFor(selected); }}
        onRemoveDevice={() => { if (selected) void removeDeviceById(selected); }}
        onCopy={copy}
        onOpenFile={(p) => api.openPath(p).catch((e: Error) => notify(e.message || "无法打开文件", "err"))}
        onReveal={(p) => api.revealPath(p).catch((e: Error) => notify(e.message || "无法定位文件", "err"))}
        onDeleteFile={(messageId, fileId, name) => {
          if (!selected) return;
          if (!window.confirm(`确定从磁盘永久删除“${name}”吗？此操作不可撤销。`)) return;
          void deleteTransferFile(selected, messageId, fileId, true);
        }}
        pausedSends={pausedSends}
        onPauseSend={(messageId, paused) => { void pauseSend(messageId, paused); }}
        onCancelSend={(messageId) => { void cancelSend(messageId); }}
        onDropFiles={sendFilesInternal}
        onPasteFiles={sendFilesInternal}
        onNotify={(t) => notify(t, "info")}
        onConnect={() => setShowConnect(true)}
        onQR={() => setShowQR(true)}
        onRetry={retrySend}
        onToggleFavorite={toggleFavorite}
      />

      <ConnectModal
        isOpen={showConnect}
        onClose={() => setShowConnect(false)}
        onConnect={connect}
        onConnectCode={connectByCode}
        me={me}
        onScan={() => {
          setShowConnect(false);
          setShowScan(true);
        }}
      />
      <ScanModal
        isOpen={showScan}
        onClose={() => setShowScan(false)}
        me={me}
        devices={devices}
        onPickDevice={(id) => setSelected(id)}
      />
      <HistoryModal
        isOpen={showHistory}
        onClose={() => setShowHistory(false)}
        messages={messages}
        devices={devices}
        onOpenFile={(p) => api.openPath(p).catch((e: Error) => notify(e.message || "无法打开文件", "err"))}
        onReveal={(p) => api.revealPath(p).catch((e: Error) => notify(e.message || "无法定位文件", "err"))}
        onDelete={(deviceId, messageId, fileId) => { void deleteTransferFile(deviceId, messageId, fileId, false); }}
        onClear={clearTransferHistory}
      />
      <QRModal isOpen={showQR} onClose={() => setShowQR(false)} me={me} onConnect={connect} />
      <SettingsModal
        isOpen={showSettings}
        onClose={() => setShowSettings(false)}
        me={me}
        settings={settings}
        theme={effectiveTheme}
        skin={skin}
        onSelectSkin={(id) => setSkin(skinInfo(id).id)}
        onSaveAlias={saveAlias}
        onPickDir={pickDownloadDir}
        onToggleAutoAccept={toggleAutoAccept}
        onSetAutoAcceptMode={setAutoAcceptMode}
        onSetPin={savePin}
        onToggleTheme={toggleTheme}
        onOpenDir={() => me && api.openPath(me.downloadDir).catch(() => {})}
        onToggleAlwaysOnTop={toggleAlwaysOnTop}
        onToggleAutostart={toggleAutostart}
        onToggleChecksums={toggleChecksums}
        onToggleCheckUpdate={toggleCheckUpdate}
        onRegenerateCode={regenerateCode}
      />
      <IncomingModal request={incoming[0] ?? null} queued={Math.max(0, incoming.length - 1)} onAnswer={answer} />
      <PinModal
        isOpen={!!pinAsk}
        alias={pinAsk?.alias ?? ""}
        error={pinAsk?.error ?? ""}
        loading={pinChecking}
        onCancel={cancelPin}
        onSubmit={submitPin}
      />

      {toast && <Toast text={toast.text} type={toast.type} />}

      {loading && (
        <div className="fixed inset-0 z-[80] bg-[var(--canvas)] flex flex-col items-center justify-center gap-3">
          <div className="h-9 w-9 rounded-[12px] grad shadow-glow" />
          <span className="text-[12px] text-ink-mute">正在启动局域网服务…</span>
        </div>
      )}
    </div>
  );
}
