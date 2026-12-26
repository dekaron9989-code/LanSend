import { IconLaptop, IconPhone } from "../Icons";
import type { Device } from "../types";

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
};

const BRANDS: { match: RegExp; brand: Brand }[] = [
  { match: /honor|荣耀|\bbvl\b|\bany-|\belp-/i, brand: { key: "honor", name: "荣耀", from: "#142A6B", to: "#2E8BFF" } },
  { match: /huawei|华为|\bhma\b|\bhnm\b/i, brand: { key: "huawei", name: "华为", from: "#8E1B1B", to: "#E23B3B" } },
  { match: /xiaomi|redmi|小米|红米|poco/i, brand: { key: "xiaomi", name: "小米", from: "#F60", to: "#FF9F1A" } },
  { match: /oppo|oneplus|一加|realme|真我/i, brand: { key: "oppo", name: "OPPO", from: "#0B6B3A", to: "#27B36B" } },
  { match: /vivo|iqoo/i, brand: { key: "vivo", name: "vivo", from: "#123A8C", to: "#3D7EF5" } },
  { match: /samsung|三星|\bsm-/i, brand: { key: "samsung", name: "三星", from: "#0F1B4C", to: "#1428A0" } },
  { match: /apple|iphone|ipad|ios/i, brand: { key: "apple", name: "iPhone", from: "#33343A", to: "#6B6C74" } },
  { match: /meizu|魅族/i, brand: { key: "meizu", name: "魅族", from: "#0A5C8A", to: "#00A0E9" } },
  { match: /motorola|\bmoto\b/i, brand: { key: "moto", name: "moto", from: "#1B3E6F", to: "#2E7BD6" } },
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
        className="flex items-center justify-center text-white shadow-hair"
        style={{
          height: size,
          width: size,
          borderRadius: radius,
          background: `linear-gradient(135deg, ${brand.from}, ${brand.to})`,
        }}
        title={`${brand.name} ${device.model || ""}`.trim()}
      >
        <IconPhone size={glyph} />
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
