export type ThemeId = "aurora" | "ember" | "celadon";

export type ThemeInfo = {
  id: ThemeId;
  label: string;
  en: string;
  desc: string;
  effect: string;
  dark: boolean;
  swatch: [string, string, string?];
};

/** Three identity themes; motion and materials live in index.css, not just a different accent. */
export const THEMES: ThemeInfo[] = [
  {
    id: "aurora",
    label: "极光星穹",
    en: "AURORA VEIL",
    desc: "深海蓝玻璃、流动极光与星屑微光",
    effect: "极光流体 · 星屑呼吸 · 渐变流光",
    dark: true,
    swatch: ["#22d3ee", "#818cf8", "#0b1630"],
  },
  {
    id: "ember",
    label: "鎏金余烬",
    en: "GILDED EMBER",
    desc: "曜石暖黑、琥珀金线与缓慢上升的火星",
    effect: "金线扫光 · 余烬浮升 · 暖色辉光",
    dark: true,
    swatch: ["#fbbf24", "#fb7185", "#24130c"],
  },
  {
    id: "celadon",
    label: "青瓷流云",
    en: "CELADON MIST",
    desc: "温润瓷白、青绿烟云与半透宋瓷釉面",
    effect: "流云漂移 · 釉面高光 · 青绿渐变",
    dark: false,
    swatch: ["#14b8a6", "#7dd3fc", "#f4fbf7"],
  },
];

export function themeInfo(id: string | null | undefined): ThemeInfo {
  return THEMES.find((item) => item.id === id) ?? THEMES[0];
}
