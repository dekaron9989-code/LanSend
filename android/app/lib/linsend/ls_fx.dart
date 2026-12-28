import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_style.dart';

/// 像素主题字体族名（在 pubspec.yaml 中声明）
const String kLsPixelFont = 'Zpix';
const String kLsPixelLatin = 'Silkscreen';
const String kLsPixelTitle = 'PressStart';

/// 当前是否开启动效（由 main.dart 根据 lsFxProvider 注入，底层组件用这个读）
class LsMotion extends InheritedWidget {
  final bool enabled;

  const LsMotion({required this.enabled, required super.child, super.key});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LsMotion>()?.enabled ?? true;

  @override
  bool updateShouldNotify(LsMotion oldWidget) => oldWidget.enabled != enabled;
}

/// 全屏主题背景：老主题直接透传；四个特效主题各自画自己的底。
class LsBackdrop extends StatelessWidget {
  final Widget child;

  const LsBackdrop({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    if (!ls.isFx) return child;
    final motion = LsMotion.of(context);
    final Widget bg = switch (ls.skin) {
      LsSkin.aurora => _AuroraBg(motion: motion),
      LsSkin.neon => _NeonBg(motion: motion),
      LsSkin.pixel => const _PixelBg(),
      LsSkin.holo => _HoloBg(motion: motion),
      LsSkin.xuan || LsSkin.mist || LsSkin.obsidian || LsSkin.abyss || LsSkin.m3 => _CalmBg(skin: ls.skin, motion: motion),
      _ => const SizedBox.shrink(),
    };
    return Stack(
      children: [
        Positioned.fill(child: IgnorePointer(child: bg)),
        child,
      ],
    );
  }
}

// ============================================================================
// D · 极光玻璃背景
// ============================================================================
class _AuroraBg extends StatefulWidget {
  final bool motion;

  const _AuroraBg({required this.motion});

  @override
  State<_AuroraBg> createState() => _AuroraBgState();
}

class _AuroraBgState extends State<_AuroraBg> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 16));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _AuroraBg oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.motion && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: LsColor.auroraLight.bg,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          Widget frame(double p) {
            final t = p * math.pi * 2;
            Widget blob(double left, double top, double size, Color c, double phase) {
              final dx = math.sin(t + phase) * 26;
              final dy = math.cos(t + phase * 0.7) * 20;
              final sc = 1 + 0.07 * math.sin(t + phase * 1.3);
              return Positioned(
                left: left,
                top: top,
                child: Transform.translate(
                  offset: Offset(dx, dy),
                  child: Transform.scale(
                    scale: sc,
                    child: RepaintBoundary(
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(sigmaX: 44, sigmaY: 44),
                        child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: c)),
                      ),
                    ),
                  ),
                ),
              );
            }

            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                blob(-w * 0.28, -h * 0.14, w * 0.82, const Color(0xFF9FB9FF).withValues(alpha: 0.90), 0),
                blob(w * 0.66, h * 0.08, w * 0.74, const Color(0xFFE0B5FF).withValues(alpha: 0.78), 1.4),
                blob(-w * 0.22, h * 0.56, w * 0.72, const Color(0xFF8FF0DC).withValues(alpha: 0.62), 2.6),
                blob(w * 0.70, h * 0.74, w * 0.64, const Color(0xFFFFC0DE).withValues(alpha: 0.82), 3.7),
              ],
            );
          }

          if (!widget.motion) return frame(0);
          return AnimatedBuilder(animation: _c, builder: (_, __) => frame(_c.value));
        },
      ),
    );
  }
}

// ============================================================================
// E · 霓虹 HUD 背景
// ============================================================================
class _NeonBg extends StatefulWidget {
  final bool motion;

  const _NeonBg({required this.motion});

  @override
  State<_NeonBg> createState() => _NeonBgState();
}

class _NeonBgState extends State<_NeonBg> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 7));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _NeonBg oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.motion && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        return Stack(
          children: [
            const Positioned.fill(
              child: RepaintBoundary(
                child: ColoredBox(
                  color: Color(0xFF06070F),
                  child: CustomPaint(painter: _NeonGridPainter()),
                ),
              ),
            ),
            // 底部洋红地平线
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: h * 0.34,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, 1.25),
                    radius: 1.05,
                    colors: [Color(0x59FF3D9A), Color(0x00FF3D9A)],
                  ),
                ),
              ),
            ),
            if (widget.motion)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (_, __) {
                      final top = -120 + _c.value * (h + 120);
                      return Align(
                        alignment: Alignment.topCenter,
                        child: Transform.translate(
                          offset: Offset(0, top),
                          child: Container(
                            height: 110,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x002CEBFF), Color(0x222CEBFF), Color(0x552CEBFF)],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            const Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(child: CustomPaint(painter: _ScanlinePainter())),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NeonGridPainter extends CustomPainter {
  const _NeonGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x1590A0FF)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 26) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y < size.height; y += 26) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _NeonGridPainter oldDelegate) => false;
}

class _ScanlinePainter extends CustomPainter {
  const _ScanlinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x09FFFFFF);
    for (double y = 0; y < size.height; y += 3) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), p);
    }
  }

  @override
  bool shouldRepaint(covariant _ScanlinePainter oldDelegate) => false;
}

// ============================================================================
// F · 像素电报背景
// ============================================================================
class _PixelBg extends StatelessWidget {
  const _PixelBg();

  @override
  Widget build(BuildContext context) {
    return const RepaintBoundary(
      child: ColoredBox(
        color: Color(0xFFF2E7D5),
        child: CustomPaint(painter: _DotGridPainter()),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x1F78644C);
    for (double x = 8; x < size.width; x += 14) {
      for (double y = 8; y < size.height; y += 14) {
        canvas.drawRect(Rect.fromLTWH(x, y, 2, 2), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) => false;
}

// ============================================================================
// G · 全息 Y2K 背景
// ============================================================================
class _HoloBg extends StatefulWidget {
  final bool motion;

  const _HoloBg({required this.motion});

  @override
  State<_HoloBg> createState() => _HoloBgState();
}

class _HoloBgState extends State<_HoloBg> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _HoloBg oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.motion && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const stars = [
      (0.84, 0.065, 18.0, Color(0xFFFFE066)),
      (0.08, 0.10, 13.0, Color(0xFF6FE8FF)),
      (0.92, 0.55, 15.0, Color(0xFFFF55C8)),
      (0.10, 0.74, 13.0, Color(0xFFFF55C8)),
      (0.86, 0.80, 14.0, Color(0xFF6FE8FF)),
      (0.30, 0.90, 11.0, Color(0xFFFFFFFF)),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = box.maxHeight;
        Widget blob(double left, double top, double size, Color c) {
          return Positioned(
            left: left,
            top: top,
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 50, sigmaY: 50),
                child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: c)),
              ),
            ),
          );
        }

        final base = Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            blob(-w * 0.30, -h * 0.10, w * 0.86, const Color(0xFF9BEBFF).withValues(alpha: 0.85)),
            blob(w * 0.64, h * 0.04, w * 0.78, const Color(0xFFCDB8FF).withValues(alpha: 0.80)),
            blob(w * 0.58, h * 0.46, w * 0.74, const Color(0xFFFFB3E6).withValues(alpha: 0.62)),
            blob(w * 0.60, h * 0.78, w * 0.66, const Color(0xFFFFE98F).withValues(alpha: 0.60)),
            blob(-w * 0.28, h * 0.62, w * 0.74, const Color(0xFF9CFFD9).withValues(alpha: 0.66)),
          ],
        );

        Widget starsLayer(double p) {
          return Stack(
            children: [
              for (var i = 0; i < stars.length; i++)
                Positioned(
                  left: stars[i].$1 * w - stars[i].$3 / 2,
                  top: stars[i].$2 * h - stars[i].$3 / 2,
                  child: Opacity(
                    opacity: widget.motion ? 0.55 + 0.45 * math.sin((p * 2 + i * 0.23) * math.pi).abs() : 0.9,
                    child: Transform.scale(
                      scale: widget.motion ? 0.78 + 0.42 * math.sin((p * 2 + i * 0.23) * math.pi).abs() : 1,
                      child: CustomPaint(
                        size: Size.square(stars[i].$3),
                        painter: _SparklePainter(fill: stars[i].$4, stroke: const Color(0xFF17142B)),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }

        return ColoredBox(
          color: const Color(0xFFE8E3FF),
          child: Stack(
            children: [
              Positioned.fill(child: base),
              Positioned.fill(
                child: IgnorePointer(
                  child: widget.motion
                      ? AnimatedBuilder(animation: _c, builder: (_, __) => starsLayer(_c.value))
                      : starsLayer(0),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SparklePainter extends CustomPainter {
  final Color fill;
  final Color stroke;

  const _SparklePainter({required this.fill, required this.stroke});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 1;
    final inner = r * 0.32;
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final a = -math.pi / 2 + i * math.pi / 4;
      final rad = i.isEven ? r : inner;
      final pt = Offset(c.dx + math.cos(a) * rad, c.dy + math.sin(a) * rad);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklePainter oldDelegate) => oldDelegate.fill != fill || oldDelegate.stroke != stroke;
}

/// 单独可用的星屑贴纸（用在卡片角标、标题旁）
class LsSparkle extends StatelessWidget {
  final double size;
  final Color color;

  const LsSparkle({this.size = 14, this.color = const Color(0xFFFFE066), super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size.square(size), painter: _SparklePainter(fill: color, stroke: const Color(0xFF17142B)));
  }
}

// ============================================================================
// E · 雷达扫描
// ============================================================================
class LsRadar extends StatefulWidget {
  final double size;
  final bool motion;
  final Color color;

  /// 命中点（0..1 相对坐标）与颜色
  final List<(double, double, Color)> blips;

  const LsRadar({
    this.size = 84,
    this.motion = true,
    this.color = LsColor.neonCyan,
    this.blips = const [(0.68, 0.34, LsColor.neonLime), (0.30, 0.62, LsColor.neonLime), (0.58, 0.74, LsColor.neonMagenta)],
    super.key,
  });

  @override
  State<LsRadar> createState() => _LsRadarState();
}

class _LsRadarState extends State<LsRadar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant LsRadar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.motion && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: widget.motion
            ? AnimatedBuilder(
                animation: _c,
                builder: (_, __) => CustomPaint(painter: _RadarPainter(color: widget.color, blips: widget.blips, angle: _c.value * math.pi * 2)),
              )
            : CustomPaint(painter: _RadarPainter(color: widget.color, blips: widget.blips)),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final Color color;
  final List<(double, double, Color)> blips;
  final double angle;

  const _RadarPainter({required this.color, required this.blips, this.angle = 0.6});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 1;
    final rect = Rect.fromCircle(center: c, radius: r);

    canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: 0.06));
    final line = Paint()
      ..color = color.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(c, r, line);
    canvas.drawCircle(c, r * 0.66, line..color = color.withValues(alpha: 0.20));
    canvas.drawCircle(c, r * 0.33, line..color = color.withValues(alpha: 0.20));
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), line..color = color.withValues(alpha: 0.18));
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), line..color = color.withValues(alpha: 0.18));

    // 扫面扇区
    final sweep = Paint()
      ..shader = SweepGradient(
        colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: 0),
          color.withValues(alpha: 0.14),
          color.withValues(alpha: 0.55),
          color.withValues(alpha: 0.95),
        ],
        stops: const [0.0, 0.76, 0.86, 0.95, 1.0],
        transform: GradientRotation(angle),
      ).createShader(rect);
    canvas.drawCircle(c, r, sweep);

    // 扫面亮线
    final tip = Offset(c.dx + math.cos(angle) * r, c.dy + math.sin(angle) * r);
    canvas.drawLine(
      c,
      tip,
      Paint()
        ..color = color.withValues(alpha: 0.9)
        ..strokeWidth = 1.4,
    );

    // 命中点
    for (final b in blips) {
      final pos = Offset(b.$1 * size.width, b.$2 * size.height);
      final d = ((angle - math.atan2(pos.dy - c.dy, pos.dx - c.dx)) % (math.pi * 2) + math.pi * 2) % (math.pi * 2);
      final k = d < 1.6 ? 1 - d / 1.6 : 0.0;
      canvas.drawCircle(pos, 4 + 3 * k, Paint()..color = b.$3.withValues(alpha: 0.22));
      canvas.drawCircle(pos, 2.4, Paint()..color = b.$3);
    }
    canvas.drawCircle(c, 2.2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => oldDelegate.angle != angle || oldDelegate.color != color;
}

// ============================================================================
// D · 液态进度球
// ============================================================================
class LsLiquidOrb extends StatefulWidget {
  final double size;
  final double? pct; // 0..1，null 时显示待接收
  final String? centerLabel;
  final String? subLabel;
  final bool motion;

  const LsLiquidOrb({
    this.size = 146,
    this.pct,
    this.centerLabel,
    this.subLabel,
    this.motion = true,
    super.key,
  });

  @override
  State<LsLiquidOrb> createState() => _LsLiquidOrbState();
}

class _LsLiquidOrbState extends State<LsLiquidOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant LsLiquidOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.motion && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final level = widget.pct ?? 0.42;
    final core = ClipOval(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A2766), Color(0xFF1A1844)]),
            ),
          ),
          if (widget.motion)
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) => CustomPaint(painter: _LiquidPainter(phase: _c.value * math.pi * 2, level: level)),
            )
          else
            CustomPaint(painter: _LiquidPainter(phase: 0.6, level: level)),
        ],
      ),
    );

    final pctText = widget.pct != null ? '${(widget.pct! * 100).round()}%' : null;

    return RepaintBoundary(
      child: SizedBox(
        width: s + 24,
        height: s + 24,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 外环
            Container(
              width: s,
              height: s,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const SweepGradient(colors: [
                  Color(0xFF7C6CFF),
                  Color(0xFF4ADEDE),
                  Color(0xFFFFE08A),
                  Color(0xFFFF8FD0),
                  Color(0xFF7C6CFF),
                ]),
                boxShadow: [
                  BoxShadow(color: const Color(0xFF6C5CE7).withValues(alpha: 0.30), blurRadius: 28, offset: const Offset(0, 12)),
                ],
              ),
              child: core,
            ),
            // 中心文字
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pctText != null)
                  Text(
                    pctText,
                    style: TextStyle(color: Colors.white, fontSize: s * 0.27, fontWeight: FontWeight.w800, height: 1.05),
                  )
                else
                  Icon(Icons.wifi_tethering_rounded, color: Colors.white, size: s * 0.24),
                const SizedBox(height: 4),
                Text(
                  widget.centerLabel ?? (pctText != null ? '接收中' : '等待接收'),
                  style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.2),
                ),
                if (widget.subLabel != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.subLabel!,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.74), fontSize: 10.5, height: 1.2),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LiquidPainter extends CustomPainter {
  final double phase;
  final double level;

  const _LiquidPainter({required this.phase, required this.level});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseY = h * (1 - level.clamp(0.08, 0.94));
    final amp = h * 0.035;
    final k = math.pi * 2 / w;

    Path wave(double yBase, double ph, double ampScale) {
      final path = Path()..moveTo(0, h);
      for (double x = 0; x <= w; x += 2) {
        final y = yBase + math.sin(x * k * 1.8 + ph) * amp * ampScale;
        path.lineTo(x, y);
      }
      path
        ..lineTo(w, h)
        ..close();
      return path;
    }

    // 后浪
    final back = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF9CF6FF), Color(0xFFC4B5FD)],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..color = const Color(0xFF9CF6FF).withValues(alpha: 0.45);
    canvas.drawPath(wave(baseY + amp * 1.6, -phase + 1.2, 0.9), back);

    // 前浪
    final front = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2BC8E6), Color(0xFF6C5CE7), Color(0xFFFF6FB5)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(wave(baseY + amp, phase, 1.0), front);

    // 上浮气泡
    final bubble = Paint()..color = Colors.white.withValues(alpha: 0.55);
    for (var i = 0; i < 3; i++) {
      final t = (phase / (math.pi * 2) + i * 0.33) % 1;
      final bx = w * (0.36 + i * 0.12) + math.sin(phase * 2 + i) * 4;
      final by = h * 0.86 - t * (h * 0.42);
      canvas.drawCircle(Offset(bx, by), i == 1 ? 2 : 3, bubble);
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidPainter oldDelegate) => oldDelegate.phase != phase || oldDelegate.level != level;
}

// ============================================================================
// G · 全息液态球
// ============================================================================
class LsHoloOrb extends StatefulWidget {
  final double size;
  final double? pct;
  final String? centerLabel;
  final String? subLabel;
  final bool motion;

  const LsHoloOrb({
    this.size = 186,
    this.pct,
    this.centerLabel,
    this.subLabel,
    this.motion = true,
    super.key,
  });

  @override
  State<LsHoloOrb> createState() => _LsHoloOrbState();
}

class _LsHoloOrbState extends State<LsHoloOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant LsHoloOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.motion && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final p = widget.pct ?? 0.62;

    Widget body(double angle) {
      return SizedBox(
        width: s,
        height: s,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(s),
              painter: _HoloRingPainter(angle: angle, progress: p),
            ),
            Container(
              width: s - 34,
              height: s - 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: Alignment(math.cos(angle - math.pi / 2) * 0.5, math.sin(angle - math.pi / 2) * 0.5),
                  radius: 0.95,
                  colors: const [Color(0xFFFFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF)],
                  stops: const [0.0, 0.42, 1.0],
                ),
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LsColor.chromeGrad,
                  border: Border.all(color: LsColor.holoInk, width: 2),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(p * 100).round()}%',
                      style: TextStyle(color: LsColor.holoInk, fontSize: s * 0.21, fontWeight: FontWeight.w900, height: 1.0, letterSpacing: -1),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.centerLabel ?? '接收中…',
                      style: const TextStyle(color: LsColor.holoInk, fontSize: 11.5, fontWeight: FontWeight.w800, height: 1.2),
                    ),
                    if (widget.subLabel != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subLabel!,
                        style: const TextStyle(color: Color(0x9917142B), fontSize: 10, fontWeight: FontWeight.w700, height: 1.2),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RepaintBoundary(
      child: widget.motion
          ? AnimatedBuilder(animation: _c, builder: (_, __) => body(_c.value * math.pi * 2))
          : body(0.4),
    );
  }
}

class _HoloRingPainter extends CustomPainter {
  final double angle;
  final double progress;

  const _HoloRingPainter({required this.angle, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: c, radius: size.width / 2 - 8);

    // 底环
    canvas.drawCircle(
      c,
      rect.width / 2,
      Paint()
        ..color = const Color(0x2017142B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11,
    );

    // 全息进度环
    final sweep = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: const [
          Color(0xFF6FE8FF),
          Color(0xFFB39BFF),
          Color(0xFFFF8FE0),
          Color(0xFFFFE066),
          Color(0xFF9CFFD9),
          Color(0xFF6FE8FF),
        ],
        transform: GradientRotation(angle - math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, angle - math.pi / 2, math.pi * 2 * progress.clamp(0.0, 1.0), false, sweep);

    // 外圈墨线
    canvas.drawCircle(
      c,
      size.width / 2 - 1.5,
      Paint()
        ..color = LsColor.holoInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _HoloRingPainter oldDelegate) => oldDelegate.angle != angle || oldDelegate.progress != progress;
}

// ============================================================================
// F · 像素小组件
// ============================================================================

/// 像素窗体的墨色标题条：左侧标题，右侧两颗小方块
class PixelTitleBar extends StatelessWidget {
  final String title;
  final Color dotA;
  final Color dotB;

  const PixelTitleBar(this.title, {this.dotA = LsColor.pixelYellow, this.dotB = LsColor.pixelRed, super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      color: LsColor.pixelInk,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: kLsPixelTitle,
                fontSize: 8,
                letterSpacing: 0.8,
                height: 1.2,
              ),
            ),
          ),
          Container(width: 7, height: 7, color: dotA),
          const SizedBox(width: 5),
          Container(width: 7, height: 7, color: dotB),
        ],
      ),
    );
  }
}

/// 像素信封（8-bit，用方块拼出来）
class PixelEnvelope extends StatelessWidget {
  final double size;

  const PixelEnvelope({this.size = 58, super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size.square(size), painter: _PixelEnvelopePainter());
  }
}

class _PixelEnvelopePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 16;
    void block(double x, double y, double w, double h, Color c) {
      canvas.drawRect(Rect.fromLTWH(x * u, y * u, w * u, h * u), Paint()..color = c);
    }

    block(0, 0, 16, 16, LsColor.pixelYellow);
    block(0, 0, 16, 1, LsColor.pixelInk);
    block(0, 15, 16, 1, LsColor.pixelInk);
    block(0, 0, 1, 16, LsColor.pixelInk);
    block(15, 0, 1, 16, LsColor.pixelInk);
    // 信封主体
    block(2, 3, 12, 9, LsColor.pixelInk);
    block(3, 4, 10, 7, const Color(0xFFFFFBF2));
    block(3, 10, 10, 1, LsColor.pixelInk);
    // 封口
    block(6, 9, 4, 3, LsColor.pixelInk);
    // 红色来信箭头（↑）
    block(7.5, 5, 1, 3, LsColor.pixelRed);
    block(7, 7, 2, 1, LsColor.pixelRed);
    block(6, 8, 4, 1, LsColor.pixelRed);
  }

  @override
  bool shouldRepaint(covariant _PixelEnvelopePainter oldDelegate) => false;
}

/// 像素打字机光标（方块闪烁）
class PixelCursor extends StatefulWidget {
  final double height;
  final Color color;

  const PixelCursor({this.height = 20, this.color = LsColor.pixelRed, super.key});

  @override
  State<PixelCursor> createState() => _PixelCursorState();
}

class _PixelCursorState extends State<PixelCursor> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    _c.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!LsMotion.of(context) && _c.isAnimating) {
      _c.stop();
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = Container(width: widget.height * 0.5, height: widget.height, color: widget.color);
    if (!LsMotion.of(context)) return child;
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.15).animate(_c),
      child: child,
    );
  }
}

/// 像素纸屑：只在像素主题 + 动效开启时显示，画 12 个小方块飘落
class PixelConfettiOverlay extends StatefulWidget {
  const PixelConfettiOverlay({super.key});

  @override
  State<PixelConfettiOverlay> createState() => _PixelConfettiOverlayState();
}

class _PixelConfettiOverlayState extends State<PixelConfettiOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldRun = LsColor.of(context).isPixel && LsMotion.of(context);
    if (!shouldRun && _c.isAnimating) {
      _c.stop();
    } else if (shouldRun && !_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    if (!ls.isPixel || !LsMotion.of(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(painter: _ConfettiPainter(t: _c.value), size: Size.infinite),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  final double t;

  const _ConfettiPainter({required this.t});

  static const _cols = [LsColor.pixelYellow, LsColor.pixelRed, LsColor.pixelBlue, LsColor.pixelGreen, Color(0xFFFF8FB0)];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 12; i++) {
      final speed = 0.75 + (i % 4) * 0.09;
      final tt = (t * speed + i * 0.137) % 1;
      final y = -16 + tt * (size.height + 32);
      final x = 8.0 + ((i * 97.0) % math.max(1.0, size.width - 24)) + math.sin((t * 2 + i * 0.7) * math.pi * 2) * 12;
      final s = 6.0 + (i % 3) * 2;
      final rect = Rect.fromLTWH(x, y, s, s);
      canvas.drawRect(rect, Paint()..color = _cols[i % _cols.length]);
      canvas.drawRect(
        rect,
        Paint()
          ..color = LsColor.pixelInk
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) => oldDelegate.t != t;
}

/// 像素邮票卡片：给接收历史套一层邮票 + 邮戳
class PixelStamp extends StatelessWidget {
  final Widget child;
  final String stamp;
  final Color accent;

  const PixelStamp({required this.child, this.stamp = '已收到', this.accent = LsColor.pixelRed, super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 46, 8),
          decoration: BoxDecoration(
            color: LsColor.pixelLight.surface,
            border: Border.all(color: LsColor.pixelInk, width: 2),
            boxShadow: const [BoxShadow(color: LsColor.pixelInk, offset: Offset(3, 3))],
          ),
          child: child,
        ),
        Positioned(
          right: 6,
          top: 10,
          child: Transform.rotate(
            angle: -0.22,
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: accent.withValues(alpha: 0.85), width: 2),
              ),
              child: Text(
                stamp,
                textAlign: TextAlign.center,
                style: TextStyle(color: accent, fontSize: 8, fontFamily: kLsPixelFont, fontWeight: FontWeight.w800, height: 1.1),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 通用小工具
// ============================================================================

/// 像素主题的卡片窗体：可选标题条 + 纸面内容
class PixelWindow extends StatelessWidget {
  final String? title;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const PixelWindow({this.title, required this.child, this.padding = const EdgeInsets.all(12), super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: LsColor.pixelLight.surface,
        border: Border.all(color: LsColor.pixelInk, width: 2.2),
        boxShadow: const [BoxShadow(color: LsColor.pixelInk, offset: Offset(4, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) PixelTitleBar(title!),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// 全息渐变条（卡片顶部的镭射条）
class HoloStripe extends StatelessWidget {
  final double height;

  const HoloStripe({this.height = 10, super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: const BoxDecoration(
        gradient: LsColor.holoGrad,
        border: Border(bottom: BorderSide(color: LsColor.holoInk, width: 2)),
      ),
    );
  }
}

// ============================================================================
// H-L · 五套新主题的静态底：一层纸感/雾感渐变 + 两团极慢呼吸的光晕
// 动效关闭时只是一张静态渐变图，零 Ticker，低端机也稳。
// ============================================================================
class _CalmBg extends StatefulWidget {
  final LsSkin skin;
  final bool motion;

  const _CalmBg({required this.skin, required this.motion});

  @override
  State<_CalmBg> createState() => _CalmBgState();
}

class _CalmBgState extends State<_CalmBg> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 26));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _CalmBg oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.motion && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = LsColor.paletteOf(widget.skin, widget.skin.fixedBrightness ?? Brightness.light);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          painter: _CalmPainter(skin: widget.skin, palette: p, t: _c.value),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _CalmPainter extends CustomPainter {
  final LsSkin skin;
  final LsColor palette;
  final double t;

  const _CalmPainter({required this.skin, required this.palette, required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // 底色：自上而下轻微渐变，宣纸/雾面更明显
    final baseTop = switch (skin) {
      LsSkin.xuan => const Color(0xFFF8F3EA),
      LsSkin.mist => const Color(0xFFF5F8FA),
      LsSkin.obsidian => const Color(0xFF0C0C0F),
      LsSkin.abyss => const Color(0xFF05151F),
      _ => const Color(0xFFFAFBFF),
    };
    final baseBottom = palette.bg;
    canvas.drawRect(
      rect,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [baseTop, baseBottom]).createShader(rect),
    );

    void glow(Offset center, double radius, Color color) {
      final c = center;
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: radius)),
      );
    }

    final w = size.width;
    final h = size.height;
    final a = t * math.pi * 2;

    switch (skin) {
      case LsSkin.xuan:
        // 朱砂晕：右上角一枚极淡的印章红，左下一点旧纸黄
        glow(Offset(w * (0.86 + 0.02 * math.sin(a)), h * 0.08), w * 0.55, const Color(0xFFB4232A).withValues(alpha: 0.10));
        glow(Offset(w * 0.1, h * (0.72 + 0.02 * math.cos(a))), w * 0.6, const Color(0xFFB99A5B).withValues(alpha: 0.10));
      case LsSkin.mist:
        glow(Offset(w * (0.18 + 0.03 * math.sin(a)), h * 0.06), w * 0.62, const Color(0xFF9CC7D6).withValues(alpha: 0.35));
        glow(Offset(w * 0.92, h * (0.4 + 0.03 * math.cos(a))), w * 0.58, const Color(0xFFBFD4DE).withValues(alpha: 0.30));
      case LsSkin.obsidian:
        glow(Offset(w * 0.88, h * (0.1 + 0.015 * math.sin(a))), w * 0.55, const Color(0xFFD4AF37).withValues(alpha: 0.12));
        glow(Offset(w * 0.05, h * 0.86), w * 0.5, const Color(0xFF8C6E2A).withValues(alpha: 0.08));
      case LsSkin.abyss:
        glow(Offset(w * (0.2 + 0.02 * math.cos(a)), h * 0.12), w * 0.6, const Color(0xFF35F2C8).withValues(alpha: 0.13));
        glow(Offset(w * 0.9, h * 0.78), w * 0.62, const Color(0xFF1F7FC9).withValues(alpha: 0.12));
      default:
        glow(Offset(w * 0.1, h * 0.05), w * 0.6, const Color(0xFF7FA0FF).withValues(alpha: 0.16));
        glow(Offset(w * (0.95 + 0.01 * math.sin(a)), h * 0.6), w * 0.55, const Color(0xFFB6C8FF).withValues(alpha: 0.16));
    }
  }

  @override
  bool shouldRepaint(covariant _CalmPainter old) => old.t != t || old.skin != skin;
}
