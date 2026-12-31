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
import { PartialsModal } from "./components/PartialsModal";
import ThemeTitleBar from "./components/ThemeTitleBar";
import type { Device, IncomingRequest, Message, SelfView, Settings } from "./types";
import { motionInfo, themeInfo, type MotionMode, type ThemeId } from "./themes";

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
  const [showPartials, setShowPartials] = useState(false);
  // PIN：本次运行内记住每台设备的 PIN；pinAsk 非空时弹输入框
  const pinsRef = useRef<Record<string, string>>({});
  const [pinAsk, setPinAsk] = useState<{ deviceId: string; alias: string; error: string } | null>(null);
  const [pinChecking, setPinChecking] = useState(false);
  const pinResolver = useRef<((pin: string | null) => void) | null>(null);
  const [themeId, setThemeId] = useState<ThemeId>(() => themeInfo(localStorage.getItem("linsend-theme-v2")).id);
  const themeMeta = themeInfo(themeId);
  const [motionMode, setMotionMode] = useState<MotionMode>(() => motionInfo(localStorage.getItem("linsend-motion-v1")));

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

  const checkService = useCallback(async () => {
    if (!me) {
      notify("本机接收服务尚未就绪，请稍后重试", "err");
      return;
    }
    try {
      const result = await api.diagnose(me.ip, me.port);
      const failed = result.steps.find((step) => !step.ok);
      if (failed) notify(`${failed.name}：${failed.detail}`, "err");
      else notify(result.hint || "本机接收服务正常", "ok");
    } catch (e) {
      notify(`服务诊断失败：${String(e)}`, "err");
    }
  }, [me, notify]);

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
    document.documentElement.classList.toggle("dark", themeMeta.dark);
    document.documentElement.classList.toggle("light", !themeMeta.dark);
    document.documentElement.dataset.theme = themeId;
    delete document.documentElement.dataset.skin;
    localStorage.setItem("linsend-theme-v2", themeId);
  }, [themeId, themeMeta.dark]);

  useEffect(() => {
    const root = document.documentElement;
    root.dataset.motion = motionMode;
    localStorage.setItem("linsend-motion-v1", motionMode);
  }, [motionMode]);

  useEffect(() => {
    const root = document.documentElement;
    const syncVisibility = () => {
      if (document.hidden) root.dataset.motionSuspended = "true";
      else delete root.dataset.motionSuspended;
    };
    const suspend = () => { root.dataset.motionSuspended = "true"; };
    document.addEventListener("visibilitychange", syncVisibility);
    window.addEventListener("focus", syncVisibility);
    window.addEventListener("pageshow", syncVisibility);
    window.addEventListener("linsend-window-hidden", suspend);
    syncVisibility();
    return () => {
      document.removeEventListener("visibilitychange", syncVisibility);
      window.removeEventListener("focus", syncVisibility);
      window.removeEventListener("pageshow", syncVisibility);
      window.removeEventListener("linsend-window-hidden", suspend);
    };
  }, []);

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
    unsubs.push(
      events.onOpenConversation((payload) => {
        // Clicking an incoming Windows toast brings the user straight to the sender.
        // During bootstrap the device list may not be in React state yet, so defer the lookup
        // until after the 'devices' / snapshot update has been delivered.
        window.setTimeout(() => {
          const exists = devicesRef.current.some((d) => d.id === payload.deviceId);
          if (!exists) return;
          setSelected(payload.deviceId);
          selectedRef.current = payload.deviceId;
          setShowSettings(false);
          setShowHistory(false);
          setShowPartials(false);
          setShowQR(false);
          setShowScan(false);
          setShowConnect(false);
        }, 0);
      })
    );
    unsubs.push(
      events.onNetworkChanged((ips) => {
        if (ips.length > 0) notify(`网络已切换（${ips.join("、")}），正在刷新附近设备`, "info");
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

  const cancelSend = useCallback(async (messageId: string) => {
    try {
      await api.cancelSend(messageId);
    } catch (e) {
      notify(`取消失败：${String(e)}`, "err");
    }
  }, [notify]);

  return (
    <div className="app-shell h-screen w-screen flex flex-col overflow-hidden bg-[var(--canvas)] text-ink select-none">
      <ThemeTitleBar me={me} ready={!loading && !!settings} onStatusClick={() => { void checkService(); }} />
      <div className="theme-workspace flex-1 min-h-0 flex overflow-hidden">
      <Sidebar
        me={me}
        devices={devices}
        selected={selected}
        messages={messages}
        onSelect={setSelected}
        onConnect={() => setShowConnect(true)}
        onQR={() => setShowQR(true)}
        onScan={() => setShowScan(true)}
        onHistory={() => setShowHistory(true)}
        onSettings={() => setShowSettings(true)}
        onRefresh={refresh}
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
        onCancelSend={(messageId) => { void cancelSend(messageId); }}
        onDropFiles={sendFilesInternal}
        onPasteFiles={sendFilesInternal}
        onNotify={(t) => notify(t, "info")}
        onConnect={() => setShowConnect(true)}
        onQR={() => setShowQR(true)}
        onRetry={retrySend}
        onToggleFavorite={toggleFavorite}
      />
      </div>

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
        onManagePartials={() => {
          setShowHistory(false);
          setShowPartials(true);
        }}
        messages={messages}
        devices={devices}
        onOpenFile={(p) => api.openPath(p).catch((e: Error) => notify(e.message || "无法打开文件", "err"))}
        onReveal={(p) => api.revealPath(p).catch((e: Error) => notify(e.message || "无法定位文件", "err"))}
        onDelete={(deviceId, messageId, fileId) => { void deleteTransferFile(deviceId, messageId, fileId, false); }}
        onClear={clearTransferHistory}
      />
      <PartialsModal
        isOpen={showPartials}
        onClose={() => setShowPartials(false)}
        onReveal={(path) => void api.revealPath(path).catch((e) => notify(String(e), "err"))}
        onNotify={notify}
      />
      <QRModal isOpen={showQR} onClose={() => setShowQR(false)} me={me} onConnect={connect} />
      <SettingsModal
        isOpen={showSettings}
        onClose={() => setShowSettings(false)}
        me={me}
        settings={settings}
        themeId={themeId}
        onSelectTheme={(id) => setThemeId(themeInfo(id).id)}
        motionMode={motionMode}
        onSelectMotion={(mode) => setMotionMode(motionInfo(mode))}
        onSaveAlias={saveAlias}
        onPickDir={pickDownloadDir}
        onToggleAutoAccept={toggleAutoAccept}
        onSetAutoAcceptMode={setAutoAcceptMode}
        onSetPin={savePin}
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
