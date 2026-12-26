import type { ReactNode } from "react";

/**
 * 图标规范（v1.3）：
 * - 24×24 网格，圆头圆角，主描边 1.7（比旧版 1.6 更清晰，缩到 12px 也不糊）
 * - 几何尽量落在半像素栅格上，避免缩放后发虚
 * - 关键形状用「实心小面积」点睛（圆点、折角、纸飞机三角），比纯线框更现代
 */

type IconProps = {
  size?: number;
  className?: string;
  /** 个别场景需要更粗/更细的描边 */
  strokeWidth?: number;
};

const Svg = ({ size = 18, className, strokeWidth = 1.7, children }: IconProps & { children: ReactNode }) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 24 24"
    fill="none"
    stroke="currentColor"
    strokeWidth={strokeWidth}
    strokeLinecap="round"
    strokeLinejoin="round"
    className={className}
    aria-hidden="true"
  >
    {children}
  </svg>
);

/* --------------------------------------------------------------- 设备 / 连接 */

export const IconLaptop = (p: IconProps) => (
  <Svg {...p}>
    <rect x="4" y="4.5" width="16" height="11" rx="2.4" />
    <path d="M2.6 19.2h18.8" />
    <path d="M9.4 19.2h5.2" opacity=".35" />
  </Svg>
);

export const IconPhone = (p: IconProps) => (
  <Svg {...p}>
    <rect x="6.4" y="2.2" width="11.2" height="19.6" rx="3.2" />
    <path d="M10.4 5.4h3.2" opacity=".4" />
    <circle cx="12" cy="18.4" r="0.95" fill="currentColor" stroke="none" />
  </Svg>
);

export const IconChevron = (p: IconProps) => (
  <Svg {...p} strokeWidth={p.strokeWidth ?? 1.9}>
    <path d="M9.6 5.6 16 12l-6.4 6.4" />
  </Svg>
);

export const IconLink = (p: IconProps) => (
  <Svg {...p}>
    <path d="M9.6 14.4a4.2 4.2 0 0 0 6 0l2.1-2.1a4.2 4.2 0 0 0-6-6l-1 1" />
    <path d="M14.4 9.6a4.2 4.2 0 0 0-6 0l-2.1 2.1a4.2 4.2 0 0 0 6 6l1-1" />
  </Svg>
);

export const IconQr = (p: IconProps) => (
  <Svg {...p}>
    <rect x="3.2" y="3.2" width="7" height="7" rx="2" />
    <rect x="13.8" y="3.2" width="7" height="7" rx="2" />
    <rect x="3.2" y="13.8" width="7" height="7" rx="2" />
    <path d="M6.9 6.9v.01M17.5 6.9v.01M6.9 17.5v.01" strokeWidth={(p.strokeWidth ?? 1.7) + 0.9} />
    <path d="M13.8 13.8h3.2v3.2h-3.2z" />
    <path d="M20.8 13.8v.01M13.8 20.8v.01M20.8 20.8v.01M17.3 20.8v.01M20.8 17.3v.01" strokeWidth={(p.strokeWidth ?? 1.7) + 0.9} />
  </Svg>
);

export const IconShield = (p: IconProps) => (
  <Svg {...p}>
    <path d="M12 3.2 5.2 5.9v5.4c0 4.3 2.8 7.3 6.8 9.1 4-1.8 6.8-4.8 6.8-9.1V5.9Z" />
    <path d="m9.2 11.9 2 2 3.6-3.8" />
  </Svg>
);

export const IconWifi = (p: IconProps) => (
  <Svg {...p}>
    <path d="M3.4 9.4a13 13 0 0 1 17.2 0" opacity=".55" />
    <path d="M6.4 12.7a8.6 8.6 0 0 1 11.2 0" opacity=".8" />
    <path d="M9.3 16a4.2 4.2 0 0 1 5.4 0" />
    <circle cx="12" cy="19.2" r="1.1" fill="currentColor" stroke="none" />
  </Svg>
);

/* ---------------------------------------------------------------- 操作类 */

export const IconSettings = (p: IconProps) => (
  <Svg {...p}>
    <circle cx="12" cy="12" r="6.9" />
    <circle cx="12" cy="12" r="2.7" />
    <path
      d="M19 12h2.6M15.5 5.94l1.3-2.25M8.5 5.94 7.2 3.69M5 12H2.4M8.5 18.06l-1.3 2.25M15.5 18.06l1.3 2.25"
      strokeWidth={(p.strokeWidth ?? 1.7) + 0.5}
    />
  </Svg>
);

export const IconRefresh = (p: IconProps) => (
  <Svg {...p}>
    <path d="M20.4 12a8.4 8.4 0 1 1-2.5-5.9" />
    <path d="M20.6 3.6v4.6h-4.6" />
  </Svg>
);

export const IconPaperclip = (p: IconProps) => (
  <Svg {...p}>
    <path d="M20.2 11.4 12 19.6a4.8 4.8 0 0 1-6.8-6.8l8-8a3.3 3.3 0 0 1 4.7 4.7l-8 8a1.8 1.8 0 0 1-2.5-2.5l7.4-7.4" />
  </Svg>
);

export const IconSend = (p: IconProps) => (
  <Svg {...p}>
    <path d="M21 3.4 13.6 21l-2.9-6.9-6.9-2.9Z" />
    <path d="M21 3.4 10.7 14.1" opacity=".55" />
  </Svg>
);

export const IconTrash = (p: IconProps) => (
  <Svg {...p}>
    <path d="M3.6 6.4h16.8" />
    <path d="M9 6.4V4.2h6v2.2" />
    <path d="M5.8 6.4 6.9 19.6a1.9 1.9 0 0 0 1.9 1.7h6.4a1.9 1.9 0 0 0 1.9-1.7l1.1-13.2" />
    <path d="M10.4 10.2v7M13.6 10.2v7" opacity=".45" />
  </Svg>
);

export const IconCopy = (p: IconProps) => (
  <Svg {...p}>
    <rect x="9" y="9" width="11.4" height="11.4" rx="2.6" />
    <path d="M15.4 5.9A2.9 2.9 0 0 0 12.5 3H5.6A2.6 2.6 0 0 0 3 5.6v6.9a2.9 2.9 0 0 0 2.9 2.9" />
  </Svg>
);

export const IconCheck = (p: IconProps) => (
  <Svg {...p}>
    <path d="m19.6 6.4-10.9 11L4.4 13" />
  </Svg>
);

export const IconX = (p: IconProps) => (
  <Svg {...p}>
    <path d="M17.8 6.2 6.2 17.8M6.2 6.2l11.6 11.6" />
  </Svg>
);

export const IconMore = (p: IconProps) => (
  <Svg {...p}>
    <circle cx="12" cy="5.2" r="1.55" fill="currentColor" stroke="none" />
    <circle cx="12" cy="12" r="1.55" fill="currentColor" stroke="none" />
    <circle cx="12" cy="18.8" r="1.55" fill="currentColor" stroke="none" />
  </Svg>
);

export const IconDownload = (p: IconProps) => (
  <Svg {...p}>
    <path d="M12 3.6v11.2" />
    <path d="m7.4 10.6 4.6 4.6 4.6-4.6" />
    <path d="M4.2 19.8h15.6" />
  </Svg>
);

export const IconUpload = (p: IconProps) => (
  <Svg {...p}>
    <path d="M12 20.4V9.2" />
    <path d="m7.4 13.4 4.6-4.6 4.6 4.6" />
    <path d="M4.2 4.2h15.6" />
  </Svg>
);

/* --------------------------------------------------------------- 文件类型 */

export const IconFolder = (p: IconProps) => (
  <Svg {...p}>
    <path d="M3.2 7.4a2.4 2.4 0 0 1 2.4-2.4h3.2l2 2.6h7.6a2.4 2.4 0 0 1 2.4 2.4v7.6a2.4 2.4 0 0 1-2.4 2.4H5.6a2.4 2.4 0 0 1-2.4-2.4Z" />
  </Svg>
);

export const IconFolderOpen = (p: IconProps) => (
  <Svg {...p}>
    <path d="M3.2 8.4V6.2a2.2 2.2 0 0 1 2.2-2.2h3.3l2 2.6h6.3a2.2 2.2 0 0 1 2.2 2.2v1.4" />
    <path d="M3.4 9.6h17.3l-2 8.8a2.3 2.3 0 0 1-2.2 1.8H6.9a2.3 2.3 0 0 1-2.2-1.8Z" />
  </Svg>
);

export const IconFile = (p: IconProps) => (
  <Svg {...p}>
    <path d="M14.2 3.2H7.4a2.4 2.4 0 0 0-2.4 2.4v12.8a2.4 2.4 0 0 0 2.4 2.4h9.2a2.4 2.4 0 0 0 2.4-2.4V7.8Z" />
    <path d="M14.2 3.2v4.6h4.8" />
  </Svg>
);

export const IconImage = (p: IconProps) => (
  <Svg {...p}>
    <rect x="3.2" y="3.6" width="17.6" height="16.8" rx="3" />
    <circle cx="8.7" cy="9" r="1.6" />
    <path d="m4.4 17.6 4.4-4.2a2 2 0 0 1 2.7 0l3.1 3 1.7-1.6a2 2 0 0 1 2.7 0l1 1" />
  </Svg>
);

export const IconVideo = (p: IconProps) => (
  <Svg {...p}>
    <rect x="2.6" y="5.4" width="13.2" height="13.2" rx="3" />
    <path d="m16.6 10.4 3.8-2.4v8l-3.8-2.4" />
  </Svg>
);

export const IconMusic = (p: IconProps) => (
  <Svg {...p}>
    <path d="M9.2 17.4V6.6l10.6-2v10.8" />
    <circle cx="6.4" cy="17.8" r="2.8" />
    <circle cx="17" cy="15.8" r="2.8" />
  </Svg>
);

export const IconArchive = (p: IconProps) => (
  <Svg {...p}>
    <rect x="3.2" y="3.8" width="17.6" height="4.6" rx="1.8" />
    <path d="M5 8.4v9.4a2.4 2.4 0 0 0 2.4 2.4h9.2a2.4 2.4 0 0 0 2.4-2.4V8.4" />
    <path d="M10.2 12.6h3.6" />
  </Svg>
);

/* --------------------------------------------------------------- 状态 / 其他 */

export const IconMoon = (p: IconProps) => (
  <Svg {...p}>
    <path d="M20.6 13.4A8.6 8.6 0 1 1 10.6 3.4a6.9 6.9 0 0 0 10 10Z" />
  </Svg>
);

export const IconSun = (p: IconProps) => (
  <Svg {...p}>
    <circle cx="12" cy="12" r="4.1" />
    <path d="M12 2.6v2.2M12 19.2v2.2M2.6 12h2.2M19.2 12h2.2M5.3 5.3l1.6 1.6M17.1 17.1l1.6 1.6M18.7 5.3l-1.6 1.6M6.9 17.1l-1.6 1.6" />
  </Svg>
);

export const IconChat = (p: IconProps) => (
  <Svg {...p}>
    <path d="M20.8 11.8a8.2 8.2 0 0 1-8.2 8.2H9.4l-5 2.2 1.5-4.5a8.2 8.2 0 1 1 14.9-5.9Z" />
  </Svg>
);

export const IconClipboard = (p: IconProps) => (
  <Svg {...p}>
    <rect x="8.4" y="2.8" width="7.2" height="3.8" rx="1.7" />
    <path d="M15.6 4.8h1.8a2.4 2.4 0 0 1 2.4 2.4v11.6a2.4 2.4 0 0 1-2.4 2.4H6.6a2.4 2.4 0 0 1-2.4-2.4V7.2a2.4 2.4 0 0 1 2.4-2.4h1.8" />
  </Svg>
);

export const IconImageAdd = (p: IconProps) => (
  <Svg {...p}>
    <rect x="3.2" y="3.6" width="17.6" height="16.8" rx="3" />
    <path d="M12 8.6v6.8M8.6 12h6.8" />
  </Svg>
);

/** 收藏设备（filled=true 时实心，表示已信任） */
export const IconStar = (p: IconProps & { filled?: boolean }) => (
  <Svg {...p} strokeWidth={p.strokeWidth ?? 1.7}>
    <path
      d="m12 3.8 2.5 5.1 5.6.8-4.1 4 1 5.6-5-2.7-5 2.7 1-5.6-4.1-4 5.6-.8Z"
      fill={p.filled ? "currentColor" : "none"}
      strokeLinejoin="round"
    />
  </Svg>
);

/** 窗口置顶 */
export const IconPin = (p: IconProps) => (
  <Svg {...p}>
    <path d="M9.2 3.6h5.6l-.8 5.2 3.4 2.6v1.8H6.6v-1.8l3.4-2.6Z" />
    <path d="M12 13.2v6.8" />
  </Svg>
);

/** 传输历史 / 已完成 */
export const IconHistory = (p: IconProps) => (
  <Svg {...p}>
    <path d="M3.6 12a8.4 8.4 0 1 0 2.6-6.1" />
    <path d="M3.4 4.4v4.8h4.8" />
    <path d="M12 8.2V12l2.8 1.8" />
  </Svg>
);

export const IconSearch = (p: IconProps) => (
  <Svg {...p}>
    <circle cx="11" cy="11" r="6.6" />
    <path d="m16 16 4 4" />
  </Svg>
);

export const IconBolt = (p: IconProps) => (
  <Svg {...p}>
    <path d="M13.4 2.6 5.2 13.8h5.6l-.8 7.6 8.4-11.6h-5.8Z" />
  </Svg>
);
