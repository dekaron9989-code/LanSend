import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_contrast.dart';
import 'package:localsend_app/linsend/ls_personalization.dart';

/// 主题包：同一套版式，多组视觉主题。
///
/// 前 4 个是老配色（各带明暗两版）；后 4 个是本轮新增的「特效主题」：
/// - [aurora] 极光玻璃：浅色极光流体 + 虹彩玻璃 + 液态进度球
/// - [neon]   霓虹 HUD：深色赛博 + 雷达扫描 + LED 进度 + 扫描线
/// - [pixel]  像素电报：米色纸感 + 像素字体 + 硬阴影窗体 + 邮票邮戳
/// - [holo]   全息 Y2K：浅紫 + 铬银渐变 + 全息镭射 + 星屑
enum LsSkin {
  violet('紫罗兰', '默认，紫渐变'),
  ocean('青蓝', '冷静，青到蓝'),
  amber('琥珀', '暖调，橙到金'),
  graphite('石墨', '近黑白，只用层级'),
  aurora('极光玻璃', '浅色 · 极光流体 · 液态进度'),
  neon('霓虹 HUD', '深色 · 雷达扫描 · LED 进度'),
  pixel('像素电报', '纸感 · 像素字体 · 邮戳'),
  holo('全息 Y2K', '浅紫 · 铬银 · 全息流光'),
  xuan('宣纸朱砂', '东方极简 · 宣纸底与朱砂印章红'),
  mist('雾霭柔光', '柔和浅色 · 雾灰蓝与棉白层次'),
  obsidian('曜石鎏金', '高级暗色 · 曜石黑配鎏金点缀'),
  abyss('深海荧光', '深海暗调 · 荧光青绿呼吸光'),
  m3('雾蓝 M3', '清新 Material 3 · 雾蓝与圆润留白');

  final String label;
  final String desc;
  const LsSkin(this.label, this.desc);

  bool get isLegacy => index < 4;
  bool get isFx => index >= 4;

  /// 特效主题固定明暗；老主题跟随系统
  Brightness? get fixedBrightness => switch (this) {
        LsSkin.neon || LsSkin.obsidian || LsSkin.abyss => Brightness.dark,
        LsSkin.aurora || LsSkin.pixel || LsSkin.holo || LsSkin.xuan || LsSkin.mist || LsSkin.m3 => Brightness.light,
        _ => null,
      };
}

/// 主题色板：颜色全部集中在这里，页面只通过 `LsColor.of(context)` 取色。
class LsColor {
  final LsSkin skin;
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color field;
  final Color line;
  final Color text;
  final Color textDim;
  final Color accent;
  final Color accentSoft;
  final Color bubbleIn;
  final List<Color> bubbleOut;
  final Color bubbleOutText;

  const LsColor({
    this.skin = LsSkin.violet,
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.field,
    required this.line,
    required this.text,
    required this.textDim,
    required this.accent,
    required this.accentSoft,
    required this.bubbleIn,
    required this.bubbleOut,
    required this.bubbleOutText,
  });

  // ---------------------------------------------------------------- 紫罗兰（默认）
  static const violetLight = LsColor(
    skin: LsSkin.violet,
    brightness: Brightness.light,
    bg: Color(0xFFF5F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEFF1F7),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFE3E6EF),
    text: Color(0xFF14161C),
    textDim: Color(0xFF666D7E),
    accent: Color(0xFF5B5BF5),
    accentSoft: Color(0xFFE9E9FE),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF4F46E5), Color(0xFF6D28D9)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const violetDark = LsColor(
    skin: LsSkin.violet,
    brightness: Brightness.dark,
    bg: Color(0xFF0E1116),
    surface: Color(0xFF171B22),
    surfaceAlt: Color(0xFF1E232C),
    field: Color(0xFF20242D),
    line: Color(0xFF272C36),
    text: Color(0xFFF2F4F8),
    textDim: Color(0xFF8890A2),
    accent: Color(0xFF8B8CF7),
    accentSoft: Color(0xFF23243A),
    bubbleIn: Color(0xFF1D222B),
    bubbleOut: [Color(0xFF4338CA), Color(0xFF5B21B6)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- 青蓝
  static const oceanLight = LsColor(
    skin: LsSkin.ocean,
    brightness: Brightness.light,
    bg: Color(0xFFF4F8FB),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE8F1F7),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFDCE7EF),
    text: Color(0xFF101820),
    textDim: Color(0xFF5A7080),
    accent: Color(0xFF0E7490),
    accentSoft: Color(0xFFE0F2F7),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF0369A1), Color(0xFF0E7490)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const oceanDark = LsColor(
    skin: LsSkin.ocean,
    brightness: Brightness.dark,
    bg: Color(0xFF0A1216),
    surface: Color(0xFF131E24),
    surfaceAlt: Color(0xFF1A282F),
    field: Color(0xFF1C2B33),
    line: Color(0xFF23353E),
    text: Color(0xFFEDF6F9),
    textDim: Color(0xFF8AA3AE),
    accent: Color(0xFF38BDF8),
    accentSoft: Color(0xFF16303B),
    bubbleIn: Color(0xFF16242A),
    bubbleOut: [Color(0xFF075985), Color(0xFF0E7490)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- 琥珀
  static const amberLight = LsColor(
    skin: LsSkin.amber,
    brightness: Brightness.light,
    bg: Color(0xFFFBF7F1),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF5EDE0),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFEADFCC),
    text: Color(0xFF1B1610),
    textDim: Color(0xFF7A6A52),
    accent: Color(0xFFB45309),
    accentSoft: Color(0xFFFDECD8),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFFB45309), Color(0xFF9A3412)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const amberDark = LsColor(
    skin: LsSkin.amber,
    brightness: Brightness.dark,
    bg: Color(0xFF12100C),
    surface: Color(0xFF1C1913),
    surfaceAlt: Color(0xFF241F17),
    field: Color(0xFF26211A),
    line: Color(0xFF332C21),
    text: Color(0xFFF7F1E6),
    textDim: Color(0xFFA2937C),
    accent: Color(0xFFFBBF24),
    accentSoft: Color(0xFF2E2415),
    bubbleIn: Color(0xFF221F17),
    bubbleOut: [Color(0xFFB45309), Color(0xFF9A3412)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- 石墨
  static const graphiteLight = LsColor(
    skin: LsSkin.graphite,
    brightness: Brightness.light,
    bg: Color(0xFFF4F4F5),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEBEBED),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFE0E0E3),
    text: Color(0xFF0B0B0C),
    textDim: Color(0xFF67676F),
    accent: Color(0xFF18181B),
    accentSoft: Color(0xFFE7E7EA),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF3F3F46), Color(0xFF18181B)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const graphiteDark = LsColor(
    skin: LsSkin.graphite,
    brightness: Brightness.dark,
    bg: Color(0xFF08080A),
    surface: Color(0xFF131316),
    surfaceAlt: Color(0xFF1B1B1F),
    field: Color(0xFF1E1E22),
    line: Color(0xFF2A2A30),
    text: Color(0xFFF5F5F6),
    textDim: Color(0xFF8E8E96),
    accent: Color(0xFFE4E4E7),
    accentSoft: Color(0xFF26262B),
    bubbleIn: Color(0xFF1A1A1E),
    bubbleOut: [Color(0xFF3F3F46), Color(0xFF52525B)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- D · 极光玻璃
  static const auroraLight = LsColor(
    skin: LsSkin.aurora,
    brightness: Brightness.light,
    bg: Color(0xFFEDEFFB),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEEF0FB),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFE1E3F5),
    text: Color(0xFF181B33),
    textDim: Color(0xFF626A8E),
    accent: Color(0xFF6C5CE7),
    accentSoft: Color(0xFFE9E7FF),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF5B4BD6), Color(0xFFB03A7A)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- E · 霓虹 HUD
  static const neonDark = LsColor(
    skin: LsSkin.neon,
    brightness: Brightness.dark,
    bg: Color(0xFF06070F),
    surface: Color(0xFF0C1224),
    surfaceAlt: Color(0xFF111A30),
    field: Color(0xFF0D1528),
    line: Color(0xFF1E3552),
    text: Color(0xFFE8F3FF),
    textDim: Color(0xFF7C8FB6),
    accent: Color(0xFF2CEBFF),
    accentSoft: Color(0xFF0C2A3A),
    bubbleIn: Color(0xFF0D1526),
    bubbleOut: [Color(0xFF6D28D9), Color(0xFF4C1D95)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- F · 像素电报
  static const pixelLight = LsColor(
    skin: LsSkin.pixel,
    brightness: Brightness.light,
    bg: Color(0xFFF2E7D5),
    surface: Color(0xFFFFFBF2),
    surfaceAlt: Color(0xFFEFE3CE),
    field: Color(0xFFFFFBF2),
    line: Color(0xFF241F1A),
    text: Color(0xFF241F1A),
    textDim: Color(0xFF8B7B66),
    accent: Color(0xFF3558FF),
    accentSoft: Color(0xFFFFE2D2),
    bubbleIn: Color(0xFFFFFBF2),
    bubbleOut: [Color(0xFF3558FF), Color(0xFF3558FF)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- G · 全息 Y2K
  static const holoLight = LsColor(
    skin: LsSkin.holo,
    brightness: Brightness.light,
    bg: Color(0xFFE8E3FF),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF1EEFF),
    field: Color(0xFFFFFFFF),
    line: Color(0xFF17142B),
    text: Color(0xFF17142B),
    textDim: Color(0xFF60588E),
    accent: Color(0xFF6B4EFF),
    accentSoft: Color(0xFFEDE8FF),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF9BEBFF), Color(0xFFCDB8FF), Color(0xFFFFB3E6), Color(0xFFFFE98F)],
    bubbleOutText: Color(0xFF17142B),
  );

  // ---------------------------------------------------------------- H · 宣纸朱砂
  static const xuanLight = LsColor(
    skin: LsSkin.xuan,
    brightness: Brightness.light,
    bg: Color(0xFFF6F1E7),
    surface: Color(0xFFFFFDF8),
    surfaceAlt: Color(0xFFF0E8DA),
    field: Color(0xFFFFFDF8),
    line: Color(0xFFE2D6C2),
    text: Color(0xFF241E17),
    textDim: Color(0xFF7D7060),
    accent: Color(0xFFB4232A),
    accentSoft: Color(0xFFF7E3DD),
    bubbleIn: Color(0xFFFFFDF8),
    bubbleOut: [Color(0xFFB4232A), Color(0xFF8C1C24)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- I · 雾霭柔光
  static const mistLight = LsColor(
    skin: LsSkin.mist,
    brightness: Brightness.light,
    bg: Color(0xFFF2F5F7),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE9EFF2),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFDBE4E9),
    text: Color(0xFF1B2429),
    textDim: Color(0xFF6C7C85),
    accent: Color(0xFF3F7E92),
    accentSoft: Color(0xFFE2EFF3),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF2F6475), Color(0xFF3F7E78)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- J · 曜石鎏金
  static const obsidianDark = LsColor(
    skin: LsSkin.obsidian,
    brightness: Brightness.dark,
    bg: Color(0xFF0B0B0D),
    surface: Color(0xFF141417),
    surfaceAlt: Color(0xFF1B1B20),
    field: Color(0xFF17171B),
    line: Color(0xFF2B2B32),
    text: Color(0xFFF3EFE6),
    textDim: Color(0xFF9A9284),
    accent: Color(0xFFD4AF37),
    accentSoft: Color(0xFF2A2416),
    bubbleIn: Color(0xFF1A1A1F),
    bubbleOut: [Color(0xFFD4AF37), Color(0xFF9C7A1C)],
    bubbleOutText: Color(0xFF171205),
  );

  // ---------------------------------------------------------------- K · 深海荧光
  static const abyssDark = LsColor(
    skin: LsSkin.abyss,
    brightness: Brightness.dark,
    bg: Color(0xFF04121B),
    surface: Color(0xFF08202C),
    surfaceAlt: Color(0xFF0B2A38),
    field: Color(0xFF0A2431),
    line: Color(0xFF14394A),
    text: Color(0xFFE3FAFF),
    textDim: Color(0xFF7FA8B8),
    accent: Color(0xFF35F2C8),
    accentSoft: Color(0xFF0C2F33),
    bubbleIn: Color(0xFF0A2431),
    bubbleOut: [Color(0xFF22D3A8), Color(0xFF1FA9C9)],
    bubbleOutText: Color(0xFF032018),
  );

  // ---------------------------------------------------------------- L · 雾蓝 M3
  static const m3Light = LsColor(
    skin: LsSkin.m3,
    brightness: Brightness.light,
    bg: Color(0xFFF7F9FF),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEDF1FA),
    field: Color(0xFFF2F5FC),
    line: Color(0xFFDDE3F0),
    text: Color(0xFF1A1C20),
    textDim: Color(0xFF5A6273),
    accent: Color(0xFF3E63DD),
    accentSoft: Color(0xFFE4EBFE),
    bubbleIn: Color(0xFFEDF1FA),
    bubbleOut: [Color(0xFF2F4FC0), Color(0xFF3E63DD)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  /// 兼容旧调用：默认主题包的明暗两版
  static const light = violetLight;
  static const dark = violetDark;

  bool get isDark => brightness == Brightness.dark;

  bool get isLegacy => skin.isLegacy;
  bool get isAurora => skin == LsSkin.aurora;
  bool get isNeon => skin == LsSkin.neon;
  bool get isPixel => skin == LsSkin.pixel;
  bool get isHolo => skin == LsSkin.holo;
  bool get isXuan => skin == LsSkin.xuan;
  bool get isMist => skin == LsSkin.mist;
  bool get isObsidian => skin == LsSkin.obsidian;
  bool get isAbyss => skin == LsSkin.abyss;
  bool get isM3 => skin == LsSkin.m3;
  bool get isFx => skin.isFx;

  /// 主渐变：跟主题包走，页面里不要再写死紫色
  LinearGradient get grad => LinearGradient(colors: bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight);

  /// 导航条底色（浅色下需要更高不透明度，否则糊成一片灰）
  Color get glass => surface.withValues(alpha: isDark ? 0.74 : 0.86);

  // ---- 各主题的专属色（页面上统一从这里取，不散落魔数） ----
  Color get auroraAqua => const Color(0xFF18BFD4);
  Color get auroraPink => const Color(0xFFFF6FB5);
  Color get auroraIndigo => const Color(0xFF6C5CE7);

  static const Color neonCyan = Color(0xFF2CEBFF);
  static const Color neonMagenta = Color(0xFFFF3D9A);
  static const Color neonLime = Color(0xFFC6FF4D);

  static const Color pixelInk = Color(0xFF241F1A);
  static const Color pixelRed = Color(0xFFFF5B3A);
  static const Color pixelBlue = Color(0xFF3558FF);
  static const Color pixelYellow = Color(0xFFFFC93C);
  static const Color pixelGreen = Color(0xFF2FAF74);

  static const Color holoInk = Color(0xFF17142B);
  static const List<Color> holoColors = [
    Color(0xFF9BEBFF),
    Color(0xFFCDB8FF),
    Color(0xFFFFB3E6),
    Color(0xFFFFE98F),
    Color(0xFF9CFFD9),
  ];
  static const LinearGradient holoGrad = LinearGradient(colors: [
    Color(0xFF9BEBFF),
    Color(0xFFCDB8FF),
    Color(0xFFFFB3E6),
    Color(0xFFFFE98F),
    Color(0xFF9CFFD9),
  ]);
  static const LinearGradient holoGrad2 = LinearGradient(
    colors: [Color(0xFF6FE8FF), Color(0xFFB39BFF), Color(0xFFFF8FE0), Color(0xFFFFE066)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const LinearGradient chromeGrad = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.16, 0.36, 0.5, 0.62, 0.84, 1.0],
    colors: [
      Color(0xFFFFFFFF),
      Color(0xFFE9E6FF),
      Color(0xFFA7A2DA),
      Color(0xFFFFFFFF),
      Color(0xFFCFCBEF),
      Color(0xFF8681B6),
      Color(0xFFF2F0FF),
    ],
  );

  // ---- 结构规范 ----
  double get cardRadius => switch (skin) {
        LsSkin.aurora => 24,
        LsSkin.neon => 10,
        LsSkin.pixel => 4,
        LsSkin.holo => 22,
        LsSkin.xuan => 10,
        LsSkin.mist => 20,
        LsSkin.obsidian => 14,
        LsSkin.abyss => 16,
        LsSkin.m3 => 26,
        _ => 18,
      };

  double get cardBorderWidth => switch (skin) {
        LsSkin.aurora => 1.2,
        LsSkin.neon => 1.2,
        LsSkin.pixel => 2.2,
        LsSkin.holo => 2,
        LsSkin.xuan => 1.2,
        LsSkin.obsidian => 1.2,
        LsSkin.abyss => 1.2,
        _ => 1,
      };

  List<BoxShadow> get cardShadow => switch (skin) {
        LsSkin.pixel => const [BoxShadow(color: pixelInk, offset: Offset(4, 4))],
        LsSkin.holo => const [BoxShadow(color: holoInk, offset: Offset(4, 4))],
        LsSkin.neon => [BoxShadow(color: accent.withValues(alpha: 0.10), blurRadius: 14, offset: const Offset(0, 4))],
        LsSkin.aurora => [BoxShadow(color: const Color(0xFF4A42AA).withValues(alpha: 0.10), blurRadius: 20, offset: const Offset(0, 8))],
        LsSkin.xuan => [BoxShadow(color: const Color(0xFF8C7A5B).withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 3))],
        LsSkin.mist => [BoxShadow(color: const Color(0xFF3F6E80).withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, 6))],
        LsSkin.obsidian => [BoxShadow(color: const Color(0xFFD4AF37).withValues(alpha: 0.07), blurRadius: 16, offset: const Offset(0, 5))],
        LsSkin.abyss => [BoxShadow(color: const Color(0xFF35F2C8).withValues(alpha: 0.09), blurRadius: 18, offset: const Offset(0, 6))],
        LsSkin.m3 => [BoxShadow(color: const Color(0xFF3E63DD).withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, 6))],
        _ => const [],
      };

  static LsColor paletteOf(LsSkin skin, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    switch (skin) {
      case LsSkin.violet:
        return dark ? violetDark : violetLight;
      case LsSkin.ocean:
        return dark ? oceanDark : oceanLight;
      case LsSkin.amber:
        return dark ? amberDark : amberLight;
      case LsSkin.graphite:
        return dark ? graphiteDark : graphiteLight;
      case LsSkin.aurora:
        return auroraLight;
      case LsSkin.neon:
        return neonDark;
      case LsSkin.pixel:
        return pixelLight;
      case LsSkin.holo:
        return holoLight;
      case LsSkin.xuan:
        return xuanLight;
      case LsSkin.mist:
        return mistLight;
      case LsSkin.obsidian:
        return obsidianDark;
      case LsSkin.abyss:
        return abyssDark;
      case LsSkin.m3:
        return m3Light;
    }
  }

  static LsColor of(BuildContext context) {
    final ext = Theme.of(context).extension<LsTheme>();
    final base = ext != null ? ext.color : (Theme.of(context).brightness == Brightness.dark ? dark : light);
    final personal = LsPersonalization.instance;
    final customAccent = personal.accent;
    if (customAccent == null && personal.transparency == LsTransparency.solid && !personal.highContrast) return base;

    final isDark = base.brightness == Brightness.dark;
    final alpha = switch (personal.transparency) {
      LsTransparency.solid => 1.0,
      LsTransparency.glass => 0.86,
      LsTransparency.frosted => 0.68,
    };
    var bg = base.bg.withValues(alpha: alpha);
    var surface = base.surface.withValues(alpha: (alpha - (isDark ? 0.04 : 0.08)).clamp(0.45, 1.0));
    var surfaceAlt = base.surfaceAlt.withValues(alpha: alpha);
    var field = base.field.withValues(alpha: (alpha + 0.04).clamp(0.0, 1.0));
    var line = base.line;
    var text = base.text;
    var textDim = base.textDim;
    var accent = base.accent;
    var accentSoft = base.accentSoft;
    var bubbleIn = base.bubbleIn;
    var bubbleOut = base.bubbleOut;
    var bubbleOutText = base.bubbleOutText;

    if (personal.highContrast) {
      bg = (isDark ? Colors.black : Colors.white).withValues(alpha: alpha);
      surface = (isDark ? const Color(0xFF0B0B0B) : Colors.white).withValues(alpha: (alpha + 0.06).clamp(0.0, 1.0));
      surfaceAlt = isDark ? const Color(0xFF171717) : const Color(0xFFF1F1F1);
      field = surface;
      line = isDark ? const Color(0xFF8A8A8A) : const Color(0xFF555555);
      text = isDark ? Colors.white : Colors.black;
      textDim = isDark ? const Color(0xFFE5E5E5) : const Color(0xFF333333);
      bubbleIn = isDark ? const Color(0xFF121212) : const Color(0xFFECECEC);
    }

    if (customAccent != null) {
      accent = customAccent;
      accentSoft = Color.alphaBlend(customAccent.withValues(alpha: isDark ? 0.24 : 0.14), surface);
      final end = Color.lerp(customAccent, isDark ? Colors.black : Colors.white, 0.28)!;
      bubbleOut = [customAccent, end];
      // Pick black or white by WCAG contrast against both gradient endpoints.
      final whiteScore = [customAccent, end].map((c) => contrastRatio(Colors.white.toARGB32(), c.toARGB32())).reduce((a, b) => a < b ? a : b);
      final blackScore = [customAccent, end].map((c) => contrastRatio(Colors.black.toARGB32(), c.toARGB32())).reduce((a, b) => a < b ? a : b);
      bubbleOutText = whiteScore >= blackScore ? Colors.white : Colors.black;
    }

    return LsColor(
      skin: base.skin,
      brightness: base.brightness,
      bg: bg,
      surface: surface,
      surfaceAlt: surfaceAlt,
      field: field,
      line: line,
      text: text,
      textDim: textDim,
      accent: accent,
      accentSoft: accentSoft,
      bubbleIn: bubbleIn,
      bubbleOut: bubbleOut,
      bubbleOutText: bubbleOutText,
    );
  }
}

/// 把当前主题包挂到 ThemeData 上，`LsColor.of(context)` 从扩展里取。
class LsTheme extends ThemeExtension<LsTheme> {
  final LsColor color;

  const LsTheme({required this.color});

  @override
  ThemeExtension<LsTheme> copyWith({LsColor? color}) => LsTheme(color: color ?? this.color);

  @override
  ThemeExtension<LsTheme> lerp(ThemeExtension<LsTheme>? other, double t) {
    if (other is! LsTheme) return this;
    return t < 0.5 ? this : other;
  }
}

/// 设备头像：取别名首字，颜色按指纹散列；按主题切换形态（圆/方/彩虹环/镀铬环）。
class LsAvatar extends StatelessWidget {
  final String name;
  final String fingerprint;
  final double size;
  final bool online;

  const LsAvatar({required this.name, required this.fingerprint, this.size = 44, this.online = true, super.key});

  static const _palette = [
    [Color(0xFF6366F1), Color(0xFF8B5CF6)],
    [Color(0xFF0EA5E9), Color(0xFF22D3EE)],
    [Color(0xFF10B981), Color(0xFF34D399)],
    [Color(0xFFF59E0B), Color(0xFFFB923C)],
    [Color(0xFFEC4899), Color(0xFFF472B6)],
  ];

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final hash = fingerprint.isEmpty ? 0 : fingerprint.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
    final colors = _palette[hash % _palette.length];
    final initial = name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();

    if (ls.isAurora) {
      return _ringed(
        ls: ls,
        size: size,
        ringGradient: const SweepGradient(colors: [
          Color(0xFF7C6CFF),
          Color(0xFF4ADEDE),
          Color(0xFFFFE08A),
          Color(0xFFFF8FD0),
          Color(0xFF7C6CFF),
        ]),
        inner: _initialBox(initial, size, colors: colors, chrome: false, shadow: true),
        pad: size * 0.055,
      );
    }
    if (ls.isHolo) {
      return _ringed(
        ls: ls,
        size: size,
        ringGradient: const SweepGradient(colors: [
          Color(0xFF9BEBFF),
          Color(0xFFCDB8FF),
          Color(0xFFFFB3E6),
          Color(0xFFFFE98F),
          Color(0xFF9CFFD9),
          Color(0xFF9BEBFF),
        ]),
        inner: _initialBox(initial, size, colors: colors, chrome: true),
        pad: size * 0.06,
      );
    }
    if (ls.isNeon) {
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF0F2A44), Color(0xFF1B1440)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(size * 0.22),
                border: Border.all(color: LsColor.neonCyan.withValues(alpha: 0.75), width: 1.4),
                boxShadow: [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.25), blurRadius: size * 0.35)],
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: TextStyle(color: const Color(0xFFEAF7FF), fontSize: size * 0.40, fontWeight: FontWeight.w700, height: 1),
              ),
            ),
            if (online)
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: size * 0.26,
                  height: size * 0.26,
                  decoration: BoxDecoration(
                    color: LsColor.neonLime,
                    borderRadius: BorderRadius.circular(3),
                    boxShadow: [BoxShadow(color: LsColor.neonLime.withValues(alpha: 0.6), blurRadius: 6)],
                  ),
                ),
              ),
          ],
        ),
      );
    }
    if (ls.isPixel) {
      // 像素方块头：纯色 + 墨线 + 硬阴影
      final blockColors = [LsColor.pixelBlue, LsColor.pixelRed, LsColor.pixelYellow, LsColor.pixelGreen];
      final c = blockColors[hash % blockColors.length];
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: LsColor.pixelInk, width: 2.2),
                boxShadow: const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2.5, 2.5))],
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: TextStyle(
                  color: c == LsColor.pixelYellow ? LsColor.pixelInk : Colors.white,
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w700,
                  height: 1,
                ),
              ),
            ),
            if (online)
              Positioned(
                right: -3,
                bottom: -3,
                child: Container(
                  width: size * 0.24,
                  height: size * 0.24,
                  decoration: BoxDecoration(
                    color: LsColor.pixelGreen,
                    border: Border.all(color: LsColor.pixelInk, width: 2),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    // 老主题：圆角方块 + 渐变
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(size * 0.32),
              boxShadow: [
                BoxShadow(color: colors[0].withValues(alpha: 0.28), blurRadius: size * 0.32, offset: Offset(0, size * 0.1)),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.w600, height: 1),
            ),
          ),
          if (online)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: size * 0.28,
                height: size * 0.28,
                decoration: BoxDecoration(
                  color: const Color(0xFF22C55E),
                  shape: BoxShape.circle,
                  border: Border.all(color: ls.bg, width: size * 0.055),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _ringed({
    required LsColor ls,
    required double size,
    required Gradient ringGradient,
    required Widget inner,
    required double pad,
  }) {
    return SizedBox(
      width: size,
      height: size,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: ringGradient,
          boxShadow: ls.isHolo ? const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))] : null,
        ),
        padding: EdgeInsets.all(pad),
        child: inner,
      ),
    );
  }

  Widget _initialBox(String initial, double size, {required List<Color> colors, bool shadow = false, bool chrome = false}) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: chrome ? LsColor.chromeGrad : LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: const Color(0xFF17142B), width: 1.6),
        boxShadow: shadow ? [BoxShadow(color: colors.first.withValues(alpha: 0.25), blurRadius: 10, offset: const Offset(0, 3))] : null,
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: chrome ? const Color(0xFF17142B) : Colors.white,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    );
  }
}
