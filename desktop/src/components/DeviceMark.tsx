import { IconLaptop, IconPhone } from "../Icons";
import type { Device } from "../types";
import BrandGlyph, { type BrandGlyphKey } from "./BrandGlyph";

/**
 * 终端品牌识别。
 *
 * 只在局域网内靠对端自己报的 `model` / `alias` 猜（LocalSend 协议里 `deviceModel`
 * 通常是 "HONOR BVL-AN00"、"Redmi Note 12" 这类），认出来就用品牌色 + 品牌名，
 * 认不出退回「手机 / 电脑」的通用图标。
 *
 * 说明：没有内嵌厂商官方 logo——那是有商标的图形，随包分发不合适；这里用品牌主色
 * + 设备轮廓 + 品牌文字，视觉上一眼能看出是荣耀/华为/小米。
 */
export type Brand = {
  key: string;
  name: string;
  from: string;
  to: string;
  glyph: BrandGlyphKey;
  fg?: string;
};

const BRANDS: { match: RegExp; brand: Brand }[] = [
  { match: /honor|荣耀|\bbvl\b|any-an|elp-/i, brand: { key: "honor", name: "荣耀", from: "#0B2A6B", to: "#1877F2", glyph: "honor" } },
  { match: /huawei|华为|\bhma\b|\bhnm\b/i, brand: { key: "huawei", name: "华为", from: "#A31515", to: "#EE3F3F", glyph: "huawei" } },
  { match: /redmi|红米/i, brand: { key: "redmi", name: "Redmi", from: "#D83A16", to: "#FF6B35", glyph: "redmi" } },
  { match: /xiaomi|小米|poco/i, brand: { key: "xiaomi", name: "小米", from: "#F15A10", to: "#FF9F1A", glyph: "xiaomi" } },
  { match: /oneplus|一加/i, brand: { key: "oneplus", name: "一加", from: "#A8000B", to: "#F52B38", glyph: "oneplus" } },
  { match: /realme|真我/i, brand: { key: "realme", name: "realme", from: "#0A2A43", to: "#0078C8", glyph: "realme" } },
  { match: /iqoo/i, brand: { key: "iqoo", name: "iQOO", from: "#E6A800", to: "#FFD52E", glyph: "iqoo", fg: "#15120A" } },
  { match: /oppo|欧珀/i, brand: { key: "oppo", name: "OPPO", from: "#086A42", to: "#24B56F", glyph: "oppo" } },
  { match: /vivo/i, brand: { key: "vivo", name: "vivo", from: "#1450C8", to: "#4B93FF", glyph: "vivo" } },
  { match: /samsung|三星|\bsm-[a-z0-9]/i, brand: { key: "samsung", name: "三星", from: "#101D4B", to: "#1742B8", glyph: "samsung" } },
  { match: /pixel|google|谷歌/i, brand: { key: "pixel", name: "Pixel", from: "#1473E6", to: "#30A46C", glyph: "pixel" } },
  { match: /nothing( phone)?|一加.*nothing/i, brand: { key: "nothing", name: "Nothing", from: "#17171B", to: "#4B4B55", glyph: "nothing" } },
  { match: /apple|iphone|ipad|ios/i, brand: { key: "apple", name: "iPhone", from: "#27272D", to: "#666873", glyph: "apple" } },
  { match: /meizu|魅族/i, brand: { key: "meizu", name: "魅族", from: "#07518C", to: "#00A0E9", glyph: "meizu" } },
  { match: /motorola|moto/i, brand: { key: "moto", name: "moto", from: "#17458F", to: "#23A9E8", glyph: "moto" } },
  { match: /nubia|中兴|zte/i, brand: { key: "zte", name: "中兴", from: "#0D4DAB", to: "#007BFF", glyph: "zte" } },
  { match: /tecno|传音|infinix|itel/i, brand: { key: "tecno", name: "TECNO", from: "#1B3C8C", to: "#2876E8", glyph: "tecno" } },
];

export function brandOf(device: Pick<Device, "model" | "alias">): Brand | null {
  const hay = `${device.model || ""} ${device.alias || ""}`;
  for (const { match, brand } of BRANDS) {
    if (match.test(hay)) return brand;
  }
  return null;
}

export default function DeviceMark({
  device,
  size = 36,
  radius = 12,
  active = false,
}: {
  device: Pick<Device, "model" | "alias" | "deviceType">;
  size?: number;
  radius?: number;
  active?: boolean;
}) {
  const mobile = device.deviceType === "mobile";
  const brand = mobile ? brandOf(device) : null;
  const glyph = Math.round(size * (mobile ? 0.5 : 0.46));

  if (brand) {
    return (
      <span
        className="flex items-center justify-center shadow-hair"
        title={`${brand.name} ${device.model || ""}`.trim()}
        style={{
          height: size,
          width: size,
          borderRadius: radius,
          background: `linear-gradient(135deg, ${brand.from}, ${brand.to})`,
          color: brand.fg ?? "#ffffff",
        }}
      >
        <BrandGlyph brand={brand.glyph} size={Math.round(size * 0.7)} />
      </span>
    );
  }

  return (
    <span
      className={[
        "flex items-center justify-center transition-colors shadow-hair",
        active ? "grad grad-ink shadow-glow" : "bg-surface text-ink-soft",
      ].join(" ")}
      style={{ height: size, width: size, borderRadius: radius }}
    >
      {mobile ? <IconPhone size={glyph} /> : <IconLaptop size={glyph} />}
    </span>
  );
}
