/** @type {import('tailwindcss').Config} */
import { heroui } from "@heroui/react";

export default {
  content: [
    "./index.html",
    "./src/**/*.{js,ts,jsx,tsx}",
    "./node_modules/@heroui/theme/dist/**/*.{js,ts,jsx,tsx}",
    // npm 嵌套安装时主题包会落在子目录里，需一并扫描，否则弹窗/开关等组件样式缺失
    "./node_modules/@heroui/**/node_modules/@heroui/theme/dist/**/*.{js,ts,jsx,tsx}",
  ],
  theme: {
    extend: {
      fontFamily: {
        sans: [
          "Inter Variable",
          "Inter",
          "Segoe UI Variable Text",
          "PingFang SC",
          "HarmonyOS Sans SC",
          "Microsoft YaHei UI",
          "Microsoft YaHei",
          "Segoe UI",
          "system-ui",
          "sans-serif",
        ],
        mono: ["JetBrains Mono", "Cascadia Mono", "Consolas", "ui-monospace", "monospace"],
      },
      colors: {
        /* 语义化色板：值随主题在 index.css 里切换 */
        canvas: "var(--canvas)",
        surface: "var(--surface)",
        raised: "var(--raised)",
        line: "var(--line)",
        strong: "var(--line-strong)",
        ink: {
          DEFAULT: "var(--ink)",
          soft: "var(--ink-2)",
          mute: "var(--ink-3)",
        },
        accent: {
          DEFAULT: "var(--accent)",
          2: "var(--accent-2)",
          soft: "var(--accent-soft)",
        },
      },
      boxShadow: {
        hair: "var(--shadow-hair)",
        card: "var(--shadow-card)",
        float: "var(--shadow-float)",
        glow: "var(--shadow-glow)",
        hi: "var(--shadow-hi)",
      },
      borderRadius: {
        xl2: "18px",
        xl3: "22px",
      },
      transitionTimingFunction: {
        smooth: "cubic-bezier(.2,0,0,1)",
      },
      keyframes: {
        fade: { "0%": { opacity: "0" }, "100%": { opacity: "1" } },
      },
      animation: { fade: "fade .16s cubic-bezier(.2,0,0,1)" },
    },
  },
  darkMode: "class",
  plugins: [
    heroui({
      layout: {
        radius: { small: "9px", medium: "12px", large: "16px" },
      },
      themes: {
        light: {
          colors: {
            background: "#f4f5f7",
            foreground: "#14161d",
            content1: "#ffffff",
            content2: "#fafafb",
            content3: "#f1f2f5",
            content4: "#e9ebef",
            divider: "rgba(17,24,39,0.08)",
            overlay: "#0b0e15",
            focus: "#5b5bf5",
            primary: { DEFAULT: "#5b5bf5", foreground: "#ffffff" },
            secondary: { DEFAULT: "#7c6cff", foreground: "#ffffff" },
            success: { DEFAULT: "#12b76a", foreground: "#ffffff" },
            warning: { DEFAULT: "#f79009", foreground: "#ffffff" },
            danger: { DEFAULT: "#f04438", foreground: "#ffffff" },
            default: {
              50: "#f7f8fa",
              100: "#f1f2f5",
              200: "#e6e8ed",
              300: "#d3d6de",
              400: "#a2a8b6",
              500: "#787f92",
              600: "#5a6072",
              700: "#454a59",
              800: "#2e323d",
              900: "#1b1e26",
            },
          },
        },
        dark: {
          colors: {
            background: "#0e0f13",
            foreground: "#e9ebf2",
            content1: "#16181f",
            content2: "#1b1e26",
            content3: "#22252e",
            content4: "#2a2e38",
            divider: "rgba(255,255,255,0.09)",
            overlay: "#05060a",
            focus: "#8b8cf7",
            primary: { DEFAULT: "#8b8cf7", foreground: "#0e0f13" },
            secondary: { DEFAULT: "#a78bfa", foreground: "#0e0f13" },
            success: { DEFAULT: "#34d399", foreground: "#06120c" },
            warning: { DEFAULT: "#fbbf24", foreground: "#161005" },
            danger: { DEFAULT: "#fb7185", foreground: "#160609" },
            default: {
              50: "#15171d",
              100: "#1b1e26",
              200: "#22252e",
              300: "#2c303a",
              400: "#4a4f5c",
              500: "#6e7484",
              600: "#8f95a5",
              700: "#b4bac8",
              800: "#d5d9e2",
              900: "#edeff4",
            },
          },
        },
      },
    }),
  ],
};
