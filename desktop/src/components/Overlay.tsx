import { useEffect, useRef, type ReactNode } from "react";
import { createPortal } from "react-dom";

/**
 * 静态遮罩弹窗 / 静态下拉菜单
 *
 * 为什么不用 HeroUI 的 Modal / Dropdown：它们基于 React Aria 的 presence + 浮层测量，
 * 打开时先挂载再测量定位，配合全局 backdrop-filter 会让整屏重算一次模糊，
 * 在 WebView2 上表现为「闪一下」。这里改成一次性渲染、无入场动画、无模糊的纯 CSS 浮层。
 */

export function Sheet({
  open,
  onClose,
  width = 460,
  dismissable = true,
  children,
  label,
}: {
  open: boolean;
  onClose?: () => void;
  width?: number;
  dismissable?: boolean;
  children: ReactNode;
  label?: string;
}) {
  const cardRef = useRef<HTMLDivElement>(null);
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape" && dismissable && onCloseRef.current) {
        e.stopPropagation();
        onCloseRef.current();
      }
    };
    window.addEventListener("keydown", onKey, true);
    // 打开后把焦点留在卡片上：焦点掉出 webview 会让 Windows 把标题栏画成「非激活」色，
    // 看起来像「点开设置后顶部标题栏自己变了样式」。这里主动聚焦，保持窗口激活态。
    const t = window.setTimeout(() => {
      const card = cardRef.current;
      if (!card) return;
      const active = document.activeElement;
      // Keep autoFocus on inputs; only focus the dialog itself when focus is elsewhere.
      if (!active || active === document.body || !card.contains(active)) {
        card.focus({ preventScroll: true });
      }
    }, 0);
    return () => {
      window.clearTimeout(t);
      window.removeEventListener("keydown", onKey, true);
    };
  }, [open, dismissable]);

  if (!open) return null;

  return createPortal(
    <div
      className="ovl-mask"
      role="presentation"
      onMouseDown={(e) => {
        if (dismissable && onClose && e.target === e.currentTarget) onClose();
      }}
    >
      <div
        ref={cardRef}
        tabIndex={-1}
        className="ovl-card outline-none"
        role="dialog"
        aria-modal="true"
        aria-label={label}
        style={{ width }}
      >
        {children}
      </div>
    </div>,
    document.body
  );
}

export function SheetHead({
  icon,
  title,
  desc,
  onClose,
}: {
  icon?: ReactNode;
  title: string;
  desc?: string;
  onClose?: () => void;
}) {
  return (
    <div className="flex items-start gap-2.5 px-5 pt-4 pb-3">
      {icon && (
        <span className="mt-0.5 h-8 w-8 shrink-0 rounded-[11px] bg-accent-soft text-accent flex items-center justify-center">
          {icon}
        </span>
      )}
      <div className="min-w-0 flex-1">
        <div className="text-[15px] font-semibold leading-7 text-ink">{title}</div>
        {desc && <div className="text-[11.5px] text-ink-mute leading-relaxed">{desc}</div>}
      </div>
      {onClose && (
        <button
          type="button"
          onClick={onClose}
          aria-label="关闭"
          className="shrink-0 -mr-1 h-7 w-7 rounded-full text-ink-mute hover:text-ink hover:bg-raised flex items-center justify-center transition-colors"
        >
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
            <path d="M17.8 6.2 6.2 17.8M6.2 6.2l11.6 11.6" />
          </svg>
        </button>
      )}
    </div>
  );
}

export function SheetBody({ children, className = "" }: { children: ReactNode; className?: string }) {
  return <div className={`px-5 pb-1 min-h-0 flex-1 overflow-y-auto overscroll-contain ${className}`}>{children}</div>;
}

export function SheetFoot({ children }: { children: ReactNode }) {
  return <div className="flex items-center justify-end gap-2 px-5 pt-3 pb-4">{children}</div>;
}

/* ------------------------------------------------------------------ menu */

export function PopMenu({
  open,
  onClose,
  side = "bottom",
  align = "end",
  width = 208,
  children,
}: {
  open: boolean;
  onClose: () => void;
  side?: "bottom" | "top";
  align?: "start" | "end";
  width?: number;
  children: ReactNode;
}) {
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <>
      {/* 点击外部关闭：单独一层透明遮罩，避免整页 blur */}
      <div className="fixed inset-0 z-[55]" onMouseDown={onClose} />
      <div
        className={[
          "absolute z-[56] p-1.5 rounded-[14px] bg-surface shadow-float ring-1 ring-[color:var(--line)]",
          side === "bottom" ? "top-full mt-1.5" : "bottom-full mb-1.5",
          align === "end" ? "right-0" : "left-0",
        ].join(" ")}
        style={{ width }}
        role="menu"
      >
        {children}
      </div>
    </>
  );
}

/* ---------------------------------------------------------------- toggle */

/**
 * 开关的「外观」部分（纯展示、不可聚焦）。
 *
 * 不用 HeroUI 的 Switch：它内部是「隐藏 input + React Aria press 事件」，
 * 在 WebView2 里真实鼠标点击这个 30px 的小控件时容易收不到 press，点了没反应；
 * 而且小尺寸命中区本来就难按。现在改成：整行是一个 role="switch" 的原生 button，
 * 这里只负责画轨道和滑块，命中区是整行（宽 ~500px），必然点得到。
 */
export function Toggle({ checked }: { checked: boolean }) {
  return (
    <span
      aria-hidden="true"
      className={[
        "relative inline-block h-[21px] w-[37px] shrink-0 rounded-full transition-colors duration-150",
        checked ? "bg-accent" : "bg-[color:var(--line)]",
      ].join(" ")}
    >
      <span
        className={[
          "absolute top-[3px] h-[15px] w-[15px] rounded-full bg-white transition-all duration-150",
          checked ? "left-[19px] shadow-[0_1px_3px_rgba(0,0,0,.28)]" : "left-[3px] shadow-[0_1px_2px_rgba(0,0,0,.18)]",
        ].join(" ")}
      />
    </span>
  );
}

export function MenuItem({
  icon,
  children,
  onClick,
  danger = false,
  hint,
}: {
  icon?: ReactNode;
  children: ReactNode;
  onClick?: () => void;
  danger?: boolean;
  hint?: string;
}) {
  return (
    <button
      type="button"
      role="menuitem"
      onClick={onClick}
      className={[
        "w-full flex items-center gap-2.5 h-9 px-2.5 rounded-[10px] text-[12.5px] text-left transition-colors",
        danger ? "text-danger hover:bg-danger/10" : "text-ink-soft hover:text-ink hover:bg-raised",
      ].join(" ")}
    >
      {icon && <span className="shrink-0 opacity-80">{icon}</span>}
      <span className="flex-1 truncate">{children}</span>
      {hint && <span className="text-[10.5px] text-ink-mute shrink-0">{hint}</span>}
    </button>
  );
}
