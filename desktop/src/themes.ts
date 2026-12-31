export type ThemeId = "prism" | "obsidian" | "verdant" | "citrus" | "titanium";
export type MotionMode = "full" | "balanced" | "static";

export const MOTION_MODES: { id: MotionMode; label: string; desc: string }[] = [
  { id: "full", label: "完整动效", desc: "全部背景流动、粒子、扫光与渐变" },
  { id: "balanced", label: "均衡性能", desc: "保留按钮/进度反馈，减弱大面积背景动画" },
  { id: "static", label: "静态省电", desc: "关闭动画与模糊，保留完整配色和材质层次" },
];

export function motionInfo(id: string | null | undefined): MotionMode {
  return id === "balanced" || id === "static" ? id : "full";
}

export type ThemeInfo = {
  id: ThemeId;
  label: string;
  en: string;
  desc: string;
  effect: string;
  dark: boolean;
  swatch: [string, string, string];
};

/** Five complete visual languages shared by the app shell, components and custom titlebar. */
export const THEMES: ThemeInfo[] = [
  {
    id: "prism",
    label: "流光棱镜",
    en: "PRISM GLASS",
    desc: "珠光液态玻璃、虹彩流光与星尘散景",
    effect: "虹彩漂移 · 玻璃反光 · 渐变幻彩",
    dark: false,
    swatch: ["#ff8ecb", "#7b74ff", "#50dcff"],
  },
  {
    id: "obsidian",
    label: "曜夜脉冲",
    en: "OBSIDIAN FLUX",
    desc: "深空暗紫、霓虹光束与透视电网",
    effect: "网格穿行 · 光束呼吸 · 霓虹脉冲",
    dark: true,
    swatch: ["#42e3ff", "#7468ff", "#f963d5"],
  },
  {
    id: "verdant",
    label: "森氧呼吸",
    en: "VERDANT BLOOM",
    desc: "深林绿丝绒侧栏、象牙留白与叶影",
    effect: "叶影摇曳 · 有机形变 · 呼吸微光",
    dark: false,
    swatch: ["#143f34", "#73d58d", "#d5f36a"],
  },
  {
    id: "citrus",
    label: "橘子汽水",
    en: "CITRUS SODA",
    desc: "奶油底色、电光蓝与果冻橙气泡",
    effect: "流体色块 · 果冻高光 · 条纹脉冲",
    dark: false,
    swatch: ["#ffbf3d", "#ff5a2b", "#245cff"],
  },
  {
    id: "titanium",
    label: "钛银流线",
    en: "TITANIUM SILK",
    desc: "液态铬银、深石墨与青柠信号光",
    effect: "铬银流线 · 机械扫光 · 信号呼吸",
    dark: false,
    swatch: ["#c8f34b", "#93a6b7", "#111820"],
  },
];

export function themeInfo(id: string | null | undefined): ThemeInfo {
  return THEMES.find((item) => item.id === id) ?? THEMES[0];
}
