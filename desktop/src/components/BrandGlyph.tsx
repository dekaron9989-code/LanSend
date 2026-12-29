/**
 * Locally drawn, small-size brand motifs for device identification.
 * These are simplified monochrome marks, not downloaded vendor artwork.
 */
export type BrandGlyphKey =
  | "honor" | "huawei" | "xiaomi" | "redmi" | "pixel" | "oppo" | "oneplus"
  | "realme" | "vivo" | "iqoo" | "samsung" | "meizu" | "moto" | "nothing"
  | "apple" | "tecno" | "zte";

function Word({ children, size = 8.2, italic = false, spacing = 0 }: { children: string; size?: number; italic?: boolean; spacing?: number }) {
  return (
    <text
      x="16"
      y="16"
      textAnchor="middle"
      dominantBaseline="central"
      fill="currentColor"
      fontSize={size}
      fontWeight={900}
      fontStyle={italic ? "italic" : "normal"}
      fontFamily="Arial, 'Segoe UI', sans-serif"
      letterSpacing={spacing}
    >
      {children}
    </text>
  );
}

export default function BrandGlyph({ brand, size = 24 }: { brand: BrandGlyphKey; size?: number }) {
  let art: React.ReactNode;
  switch (brand) {
    case "honor":
      art = (
        <>
          <path d="M6.2 10.3h3.1v4h5.4v-4h3.1v11.4h-3.1v-4.4H9.3v4.4H6.2z" fill="currentColor" />
          <path d="M20.2 13.4c1.3-1.7 4.6-1.4 5.6.5.8 1.8.6 4.5-.4 6.5" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" />
          <circle cx="24.8" cy="9.8" r="1.3" fill="currentColor" />
        </>
      );
      break;
    case "huawei":
      art = (
        <>
          {[-60, -40, -20, 0, 20, 40, 60].map((deg) => (
            <ellipse key={deg} cx="16" cy="8" rx="2.3" ry="7.3" fill="currentColor" opacity={0.68 + (60 - Math.abs(deg)) * 0.005} transform={`rotate(${deg} 16 20)`} />
          ))}
          <circle cx="16" cy="22" r="2.4" fill="currentColor" />
        </>
      );
      break;
    case "xiaomi":
      art = <Word size={13.5}>mi</Word>;
      break;
    case "redmi":
      art = <><path d="M7 10h6.2c3.1 0 5.1 1.6 5.1 4.3 0 1.7-.8 2.9-2.1 3.6l2.8 4.1h-3.7l-2.1-3.4H10V22H7zm3 2.7v2.9h2.7c1.4 0 2.2-.5 2.2-1.5s-.8-1.4-2.2-1.4z" fill="currentColor" /><path d="M20.3 10h3v12h-3z" fill="currentColor" opacity=".7" /></>;
      break;
    case "pixel":
      art = <><path d="M25 12.7A10 10 0 1 0 25.8 18H16v3h8.3A7.5 7.5 0 1 1 22.4 9.6z" fill="currentColor" /><circle cx="16" cy="16" r="3.1" fill="currentColor" /></>;
      break;
    case "apple":
      art = <><path d="M20.8 5.1c.2-2 1.3-3.6 3-4.6.3 2.2-.8 4.4-2.8 5.5-.8.4-1.8-.1-2.1-.9z" fill="currentColor" transform="translate(0 2)" /><path d="M24.3 16.2c0-3.2 2.6-5.5 3-5.8-1.7-2.6-4.4-3-5.6-3.1-2.4-.2-4.7 1.4-5.9 1.4-1.2 0-3.1-1.4-5.2-1.3-2.7 0-5.2 1.6-6.6 4-2.8 4.9-.7 12 2 16 1.3 2 2.9 4.1 5 4.1 2 0 2.8-1.3 5.3-1.3s3.2 1.3 5.4 1.3c2.2 0 3.6-2 5-4 1.6-2.3 2.2-4.5 2.2-4.6-.1 0-4.6-1.8-4.6-6.7z" fill="currentColor" transform="translate(4 2) scale(.78)" /></>;
      break;
    case "oppo":
      art = <><ellipse cx="16" cy="16" rx="10.8" ry="6.4" fill="none" stroke="currentColor" strokeWidth="3" /><ellipse cx="16" cy="16" rx="4.1" ry="2.1" fill="none" stroke="currentColor" strokeWidth="2.3" /></>;
      break;
    case "oneplus":
      art = <><rect x="5.3" y="5.3" width="21.4" height="21.4" rx="4" fill="none" stroke="currentColor" strokeWidth="1.8" /><path d="M11 22V10l-3 2M13.5 11.5h8v9h-8z" fill="none" stroke="currentColor" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round" /></>;
      break;
    case "realme":
      art = <><circle cx="16" cy="16" r="9.3" fill="none" stroke="currentColor" strokeWidth="2.2" strokeDasharray="43 7" strokeLinecap="round" /><circle cx="16" cy="16" r="4.1" fill="none" stroke="currentColor" strokeWidth="2.3" /><path d="M16 12v8" stroke="currentColor" strokeWidth="2.3" /></>;
      break;
    case "vivo":
      art = <Word size={11} italic>vivo</Word>;
      break;
    case "iqoo":
      art = <><path d="M8 23L14 9h4l6 14h-4l-1.1-3h-5.8L12 23z" fill="currentColor" /><circle cx="16" cy="16.8" r="1.6" fill="currentColor" /></>;
      break;
    case "samsung":
      art = <><ellipse cx="16" cy="16" rx="12" ry="6.5" fill="none" stroke="currentColor" strokeWidth="1.5" /><Word size={5.3} spacing={0.25}>SAMSUNG</Word></>;
      break;
    case "meizu":
      art = <><path d="M5 22V10l7 8 7-8v12" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinejoin="round" strokeLinecap="round" /><circle cx="24.3" cy="10.6" r="2.1" fill="currentColor" /></>;
      break;
    case "moto":
      art = <><circle cx="16" cy="16" r="11" fill="none" stroke="currentColor" strokeWidth="2.2" /><path d="M8.5 22V10l7.5 8.2 7.5-8.2v12" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" /></>;
      break;
    case "nothing":
      art = (
        <g fill="currentColor">
          {[8, 13, 18, 23].flatMap((x) => [8, 13, 18, 23].map((y) => (
            <rect key={`${x}-${y}`} x={x - 1.25} y={y - 1.25} width="2.5" height="2.5" rx=".55" opacity={(x + y) % 3 === 0 ? 0.35 : 1} />
          )))}
        </g>
      );
      break;
    case "zte":
      art = <><path d="M6 10h15l-11 12h16" fill="none" stroke="currentColor" strokeWidth="3.2" strokeLinecap="round" strokeLinejoin="round" /></>;
      break;
    case "tecno":
      art = <><path d="M5 22V10h13.5M5 16h10.5M11.5 22V10" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" /><circle cx="24.5" cy="20.5" r="2.1" fill="currentColor" /></>;
      break;
    default:
      art = null;
  }
  return <svg width={size} height={size} viewBox="0 0 32 32" aria-hidden="true" className="shrink-0">{art}</svg>;
}
