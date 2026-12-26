import 'package:flutter/material.dart';

/// 主题包：同一套版式，四组配色。每包都自带明暗两版，避免「琥珀浅色」这类组合的对比度塌陷。
enum LsSkin {
  violet('紫罗兰', '默认，紫渐变'),
  ocean('青蓝', '冷静，青到蓝'),
  amber('琥珀', '暖调，橙到金'),
  graphite('石墨', '近黑白，只用层级');

  final String label;
  final String desc;
  const LsSkin(this.label, this.desc);
}

/// 邻传视觉规范：颜色全部集中在这里，页面只通过 `LsColor.of(context)` 取色。
class LsColor {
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
    brightness: Brightness.light,
    bg: Color(0xFFF5F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEFF1F7),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFE3E6EF),
    text: Color(0xFF14161C),
    textDim: Color(0xFF767C8C),
    accent: Color(0xFF5B5BF5),
    accentSoft: Color(0xFFE9E9FE),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const violetDark = LsColor(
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
    bubbleOut: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- 青蓝
  static const oceanLight = LsColor(
    brightness: Brightness.light,
    bg: Color(0xFFF4F8FB),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE8F1F7),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFDCE7EF),
    text: Color(0xFF101820),
    textDim: Color(0xFF62788A),
    accent: Color(0xFF0E7490),
    accentSoft: Color(0xFFE0F2F7),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF0EA5E9), Color(0xFF06B6D4)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const oceanDark = LsColor(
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
    bubbleOut: [Color(0xFF0284C7), Color(0xFF06B6D4)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- 琥珀
  static const amberLight = LsColor(
    brightness: Brightness.light,
    bg: Color(0xFFFBF7F1),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF5EDE0),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFEADFCC),
    text: Color(0xFF1B1610),
    textDim: Color(0xFF8A7A63),
    accent: Color(0xFFB45309),
    accentSoft: Color(0xFFFDECD8),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFFF59E0B), Color(0xFFEA580C)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const amberDark = LsColor(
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
    bubbleIn: Color(0xFF221E17),
    bubbleOut: [Color(0xFFD97706), Color(0xFFC2410C)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  // ---------------------------------------------------------------- 石墨
  static const graphiteLight = LsColor(
    brightness: Brightness.light,
    bg: Color(0xFFF4F4F5),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEBEBED),
    field: Color(0xFFFFFFFF),
    line: Color(0xFFE0E0E3),
    text: Color(0xFF0B0B0C),
    textDim: Color(0xFF6E6E76),
    accent: Color(0xFF18181B),
    accentSoft: Color(0xFFE7E7EA),
    bubbleIn: Color(0xFFFFFFFF),
    bubbleOut: [Color(0xFF3F3F46), Color(0xFF18181B)],
    bubbleOutText: Color(0xFFFFFFFF),
  );

  static const graphiteDark = LsColor(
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

  /// 兼容旧调用：默认主题包的明暗两版
  static const light = violetLight;
  static const dark = violetDark;

  bool get isDark => brightness == Brightness.dark;

  /// 主渐变：跟主题包走，页面里不要再写死紫色
  LinearGradient get grad => LinearGradient(colors: bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight);

  /// 导航条毛玻璃底色（浅色下需要更高不透明度，否则糊成一片灰）
  Color get glass => surface.withValues(alpha: isDark ? 0.74 : 0.86);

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
    }
  }

  static LsColor of(BuildContext context) {
    final ext = Theme.of(context).extension<LsTheme>();
    if (ext != null) return ext.color;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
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

/// 设备头像：取别名首字，颜色按指纹散列。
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
}
