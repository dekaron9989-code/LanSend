import 'package:flutter/material.dart';

/// 邻传视觉规范：与桌面端 v1.4.x 的浅色 / 深色双主题保持一致。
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

  static const light = LsColor(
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

  static const dark = LsColor(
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

  bool get isDark => brightness == Brightness.dark;

  static LsColor of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;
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
