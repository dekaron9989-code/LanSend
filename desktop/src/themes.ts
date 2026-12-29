export type SkinId =
  | "violet" | "ocean" | "amber" | "graphite" | "aurora"
  | "neon" | "pixel" | "holo" | "xuan" | "mist" | "obsidian" | "abyss" | "m3";

export type SkinInfo = {
  id: SkinId;
  label: string;
  desc: string;
  /** null follows the light/dark toggle; true/false is fixed like Android. */
  dark: boolean | null;
  swatch: [string, string];
};

/** Palette metadata mirrors the Android LsSkin catalogue. */
export const SKINS: SkinInfo[] = [
  { id: "violet", label: "紫罗兰", desc: "默认紫渐变", dark: null, swatch: ["#5b5bf5", "#a78bfa"] },
  { id: "ocean", label: "青蓝", desc: "冷静青到蓝", dark: true, swatch: ["#38bdf8", "#0ea5e9"] },
  { id: "amber", label: "琥珀", desc: "暖调橙到金", dark: false, swatch: ["#d97706", "#f59e0b"] },
  { id: "graphite", label: "石墨", desc: "近黑白层级", dark: true, swatch: ["#e5e5e5", "#737373"] },
  { id: "aurora", label: "极光玻璃", desc: "浅色极光流体", dark: false, swatch: ["#3b82f6", "#22d3ee"] },
  { id: "neon", label: "霓虹 HUD", desc: "深色雷达扫描", dark: true, swatch: ["#00e5ff", "#ff2bd6"] },
  { id: "pixel", label: "像素电报", desc: "纸感像素邮戳", dark: false, swatch: ["#2b59c3", "#1d4ed8"] },
  { id: "holo", label: "全息 Y2K", desc: "浅紫铬银流光", dark: false, swatch: ["#a855f7", "#ec4899"] },
  { id: "xuan", label: "宣纸朱砂", desc: "东方宣纸印章红", dark: false, swatch: ["#b93a32", "#8c2d26"] },
  { id: "mist", label: "雾霭柔光", desc: "柔和浅色雾灰蓝", dark: false, swatch: ["#64748b", "#94a3b8"] },
  { id: "obsidian", label: "曜石鎏金", desc: "曜石黑配鎏金", dark: true, swatch: ["#d4af37", "#f0d078"] },
  { id: "abyss", label: "深海荧光", desc: "深海暗调荧光青", dark: true, swatch: ["#2dd4bf", "#14b8a6"] },
  { id: "m3", label: "雾蓝 M3", desc: "清新雾蓝留白", dark: false, swatch: ["#4f7cac", "#78a6c8"] },
];

export function skinInfo(id: string): SkinInfo {
  return SKINS.find((skin) => skin.id === id) ?? SKINS[0];
}
