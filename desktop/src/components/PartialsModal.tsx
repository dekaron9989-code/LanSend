import { useEffect, useState } from "react";
import { Button } from "@heroui/react";
import { api, humanSize, timeLabel } from "../bridge";
import type { PartialTransfer } from "../types";
import { IconFolderOpen, IconHistory, IconRefresh, IconTrash } from "../Icons";
import { Sheet, SheetBody, SheetFoot, SheetHead } from "./Overlay";

const messageOf = (e: unknown) => (e instanceof Error ? e.message : String(e));

/** Unfinished incoming files are kept by the receiver. Removing here never interrupts an active upload. */
export function PartialsModal({
  isOpen,
  onClose,
  onReveal,
  onNotify,
}: {
  isOpen: boolean;
  onClose: () => void;
  onReveal: (path: string) => void;
  onNotify: (text: string, type: "ok" | "err" | "info") => void;
}) {
  const [items, setItems] = useState<PartialTransfer[]>([]);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    if (!isOpen) return;
    let alive = true;
    const load = async (initial: boolean) => {
      if (initial) setLoading(true);
      try {
        const list = await api.listPartials();
        if (alive) setItems(list);
      } catch (e) {
        if (alive && initial) onNotify(messageOf(e), "err");
      } finally {
        if (alive && initial) setLoading(false);
      }
    };
    void load(true);
    // Active transfers become idle when the sender cancels, so keep this small list fresh.
    const timer = window.setInterval(() => void load(false), 3000);
    return () => {
      alive = false;
      window.clearInterval(timer);
    };
  }, [isOpen, onNotify]);

  const removeOne = async (item: PartialTransfer) => {
    if (!window.confirm(`确定删除“${item.name}”的接收断点吗？已下载的部分将永久删除；想继续传输时需要对方从头发送。`)) return;
    setBusy(item.target);
    try {
      const result = await api.deletePartial(item.target);
      onNotify(`已删除断点，释放 ${humanSize(result.freed)}`, "ok");
      setItems(await api.listPartials());
    } catch (e) {
      onNotify(messageOf(e), "err");
    } finally {
      setBusy(null);
    }
  };

  const removeAll = async () => {
    const idle = items.filter((item) => !item.active);
    if (idle.length === 0) return;
    if (!window.confirm(`确定删除全部 ${idle.length} 个未完成文件的接收断点吗？已下载的部分将永久删除，正在进行中的传输不会被中断。`)) return;
    setBusy("*");
    try {
      const result = await api.clearPartials();
      const skipped = idle.length - result.removed;
      onNotify(
        result.removed > 0
          ? `已清理 ${result.removed} 个断点，释放 ${humanSize(result.freed)}${skipped > 0 ? `；${skipped} 个刚刚开始传输，已保留` : ""}`
          : "没有可清理的断点；正在进行的传输不会被中断",
        result.removed > 0 ? "ok" : "info",
      );
      setItems(await api.listPartials());
    } catch (e) {
      onNotify(messageOf(e), "err");
    } finally {
      setBusy(null);
    }
  };

  const idle = items.filter((item) => !item.active);
  const idleSize = idle.reduce((sum, item) => sum + item.received, 0);
  const dir = items[0]?.target.replace(/[\\/][^\\/]+$/, "") ?? "";

  return (
    <Sheet open={isOpen} onClose={onClose} width={620} label="断点任务">
      <SheetHead
        icon={<IconHistory size={16} />}
        title="断点任务"
        desc={loading ? "正在读取本机断点…" : `${items.length} 个未完成文件 · 已下载 ${humanSize(items.reduce((sum, item) => sum + item.received, 0))}`}
        onClose={onClose}
      />
      <SheetBody>
        <div className="rounded-[12px] bg-raised px-3.5 py-3 text-[12px] leading-5 text-ink-soft shadow-hair">
          文件没有传完时，接收端会保留已下载的部分。发送端重新发送同一文件即可接着传；断点 7 天未使用会自动清理。
        </div>
        <div className="mt-3 rounded-[14px] bg-raised shadow-hair divide-y divide-line max-h-[330px] overflow-y-auto" aria-live="polite">
          {!loading && items.length === 0 && (
            <div className="px-4 py-10 text-center text-[12px] leading-5 text-ink-mute">
              没有未完成的接收任务。
              <br />
              上传中途取消或连接断开后，断点会出现在这里。
            </div>
          )}
          {items.map((item) => {
            const percent = item.size > 0 ? Math.min(100, (item.received / item.size) * 100) : 0;
            return (
              <div key={item.target} className="flex items-start gap-3 px-3.5 py-3">
                <span className={`mt-0.5 flex h-8 w-8 shrink-0 items-center justify-center rounded-[10px] ${item.active ? "bg-accent-soft text-accent" : "bg-raised text-ink-soft shadow-hair"}`}>
                  <IconHistory size={15} />
                </span>
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-2">
                    <span className="truncate text-[12.5px] font-medium text-ink" title={item.name}>{item.name}</span>
                    <span className={`shrink-0 rounded-full px-2 py-0.5 text-[10.5px] ${item.active ? "bg-accent-soft text-accent" : "bg-raised text-ink-mute shadow-hair"}`}>
                      {item.active ? "正在接收，可继续传输" : "已暂停，等待续传"}
                    </span>
                  </div>
                  <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-line" role="progressbar" aria-label={`${item.name} 已下载进度`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(percent)}>
                    <div className="h-full rounded-full bg-accent transition-[width] duration-300" style={{ width: `${percent}%` }} />
                  </div>
                  <div className="num mt-1.5 text-[11px] text-ink-mute">
                    {humanSize(item.received)} / {humanSize(item.size)} · {percent.toFixed(percent >= 10 ? 0 : 1)}% · 最近活动 {timeLabel(item.modifiedMs)}
                  </div>
                </div>
                <span className="flex shrink-0 items-center gap-0.5 pt-0.5">
                  <Button
                    isIconOnly
                    size="sm"
                    variant="light"
                    aria-label={`定位 ${item.name} 的断点文件`}
                    title="定位断点文件"
                    isDisabled={item.active || busy !== null}
                    className="h-7 w-7 min-w-0 text-ink-mute data-[hover=true]:text-accent"
                    onPress={() => onReveal(`${item.target}.part`)}
                  >
                    <IconFolderOpen size={14} />
                  </Button>
                  <Button
                    isIconOnly
                    size="sm"
                    variant="light"
                    aria-label={`删除 ${item.name} 的断点`}
                    title={item.active ? "正在接收，请先在发送端取消后再删除" : "删除断点（不删除其他文件）"}
                    isDisabled={item.active || busy !== null}
                    className="h-7 w-7 min-w-0 text-ink-mute data-[hover=true]:text-danger data-[disabled=true]:opacity-35"
                    onPress={() => void removeOne(item)}
                  >
                    <IconTrash size={14} />
                  </Button>
                </span>
              </div>
            );
          })}
        </div>
      </SheetBody>
      <SheetFoot>
        <div className="mr-auto flex items-center gap-1.5">
          {dir && (
            <Button
              size="sm"
              variant="flat"
              className="h-8 min-w-0 gap-1.5 bg-transparent px-2.5 text-[12px] text-ink-soft"
              startContent={<IconFolderOpen size={14} />}
              onPress={() => onReveal(dir)}
            >
              打开断点文件夹
            </Button>
          )}
          <Button
            size="sm"
            variant="flat"
            isDisabled={busy !== null || idle.length === 0}
            className="h-8 min-w-0 gap-1.5 px-2.5 text-[12px] text-danger data-[disabled=true]:opacity-40"
            startContent={busy === "*" ? undefined : <IconTrash size={14} />}
            onPress={() => void removeAll()}
          >
            {busy === "*" ? "正在清理…" : `清理未完成文件${idle.length > 0 ? `（${humanSize(idleSize)}）` : ""}`}
          </Button>
          <Button
            isIconOnly
            size="sm"
            variant="light"
            aria-label="刷新断点列表"
            title="刷新"
            isDisabled={loading || busy !== null}
            className="h-8 w-8 min-w-0 text-ink-mute"
            onPress={() => {
              setLoading(true);
              void api.listPartials().then(setItems).catch((e) => onNotify(messageOf(e), "err")).finally(() => setLoading(false));
            }}
          >
            <IconRefresh size={14} />
          </Button>
        </div>
        <Button variant="light" className="text-[13px] text-ink-soft" onPress={onClose}>
          关闭
        </Button>
      </SheetFoot>
    </Sheet>
  );
}
