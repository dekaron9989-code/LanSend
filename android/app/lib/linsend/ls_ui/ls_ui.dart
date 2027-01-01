import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_personalization.dart';
import 'package:localsend_app/linsend/ls_style.dart';

/// LanShare 设计系统（HeroUI 设计语言的 Flutter 实现）
///
/// 同一套组件，按 `LsColor.skin` 切换材质：
/// - 老主题：大圆角卡片 + 1px 细描边 + 渐变主按钮 + 玻璃胶囊导航
/// - D 极光玻璃：半透明玻璃 + 虹彩渐变胶囊
/// - E 霓虹 HUD：深色直角面板 + 青色发光描边 + 四角括号
/// - F 像素电报：墨线 + 硬阴影 + 方角 + 像素字体
/// - G 全息 Y2K：墨线 + 硬阴影 + 全息镭射渐变 + 铬银
class Ls {
  Ls._();

  // 圆角
  static const double rSm = 10;
  static const double rMd = 14;
  static const double rLg = 18;
  static const double rXl = 22;

  // 间距
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;

  /// 页面左右安全边距
  static const double pagePad = 16;

  /// 底部栏占位高度：传输时是「坞 + 导航行」，按最高态留白，避免内容被盖住
  static const double navSpace = 172;

  static LinearGradient get primaryGradient => const LinearGradient(
    colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

// ---------------------------------------------------------------------------
// 私有小工具
// ---------------------------------------------------------------------------

/// 霓虹卡片四角的 L 形括号
class _NeonCornersPainter extends CustomPainter {
  final Color color;

  const _NeonCornersPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.square;
    const l = 11.0;
    canvas.drawPath(
      Path()
        ..moveTo(0, l)
        ..lineTo(0, 0)
        ..lineTo(l, 0),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - l, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, l),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, size.height - l)
        ..lineTo(0, size.height)
        ..lineTo(l, size.height),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - l, size.height)
        ..lineTo(size.width, size.height)
        ..lineTo(size.width, size.height - l),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _NeonCornersPainter oldDelegate) => oldDelegate.color != color;
}

/// 像素 / 霓虹的分段进度条（12 格）
class _SegmentedBar extends StatelessWidget {
  final double value;
  final bool pixel;
  final double height;

  const _SegmentedBar({required this.value, required this.pixel, this.height = 10});

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    final lit = (v * 12).floor();
    return SizedBox(
      height: height,
      child: Row(
        children: [
          for (var i = 0; i < 12; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Container(
                decoration: pixel
                    ? BoxDecoration(
                        color: i < lit ? LsColor.pixelBlue : LsColor.pixelLight.surfaceAlt,
                        border: Border.all(color: LsColor.pixelInk, width: 1.4),
                      )
                    : BoxDecoration(
                        color: i < lit ? (i.isEven ? LsColor.neonCyan : const Color(0xFF7A4DFF)) : LsColor.neonCyan.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: i < lit
                            ? [BoxShadow(color: (i.isEven ? LsColor.neonCyan : const Color(0xFF7A4DFF)).withValues(alpha: 0.45), blurRadius: 6)]
                            : null,
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsCard
// ---------------------------------------------------------------------------

/// 卡片：按主题切换材质（玻璃 / HUD 面板 / 像素纸卡 / 全息硬阴影卡）
class LsCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? color;

  const LsCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin,
    this.onTap,
    this.color,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final personal = LsPersonalizationScope.of(context);
    final raw = padding.resolve(Directionality.of(context));
    final effectivePadding = personal.compactDensity
        ? EdgeInsets.fromLTRB(
            (raw.left - 3).clamp(8, double.infinity),
            (raw.top - 3).clamp(8, double.infinity),
            (raw.right - 3).clamp(8, double.infinity),
            (raw.bottom - 3).clamp(8, double.infinity),
          )
        : padding;
    Widget content;

    if (ls.isAurora && color == null) {
      // 极光玻璃：渐变描边 + 半透明白 + 柔和紫影
      content = Container(
        margin: margin,
        padding: effectivePadding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ls.cardRadius),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xE6FFFFFF), Color(0xB8FFFFFF), Color(0xCCFFFFFF)],
          ),
          border: Border.all(color: const Color(0xCCFFFFFF), width: 1.2),
          boxShadow: ls.cardShadow,
        ),
        child: child,
      );
    } else if (ls.isPixel || ls.isHolo) {
      content = Container(
        margin: margin,
        padding: effectivePadding,
        decoration: BoxDecoration(
          color: color ?? ls.surface,
          borderRadius: BorderRadius.circular(ls.cardRadius),
          border: Border.all(color: ls.line, width: ls.cardBorderWidth),
          boxShadow: ls.cardShadow,
        ),
        child: child,
      );
    } else if (ls.isNeon) {
      content = Container(
        margin: margin,
        child: Stack(
          children: [
            Container(
              padding: effectivePadding,
              decoration: BoxDecoration(
                color: color ?? ls.surface.withValues(alpha: 0.93),
                borderRadius: BorderRadius.circular(ls.cardRadius),
                border: Border.all(color: ls.accent.withValues(alpha: 0.30), width: ls.cardBorderWidth),
                boxShadow: ls.cardShadow,
              ),
              child: child,
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _NeonCornersPainter(ls.accent.withValues(alpha: 0.75))),
              ),
            ),
          ],
        ),
      );
    } else {
      content = Container(
        margin: margin,
        padding: effectivePadding,
        decoration: BoxDecoration(
          color: color ?? ls.surface,
          borderRadius: BorderRadius.circular(ls.cardRadius),
          border: Border.all(color: ls.line),
          boxShadow: ls.cardShadow,
        ),
        child: child,
      );
    }
    if (onTap == null) return content;
    // 用 GestureDetector 而不是 InkWell：按下反馈自己画，避免水波纹溢出圆角
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: content);
  }
}

// ---------------------------------------------------------------------------
// LsButton
// ---------------------------------------------------------------------------

enum LsButtonVariant { primary, ghost, soft }

/// 按钮：主按钮按主题走渐变 / 实心 / 硬阴影
class LsButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final LsButtonVariant variant;
  final bool expand;
  final bool loading;
  final double height;

  const LsButton({
    required this.label,
    this.onPressed,
    this.icon,
    this.variant = LsButtonVariant.primary,
    this.expand = false,
    this.loading = false,
    this.height = 46,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final enabled = onPressed != null && !loading;

    Color? bg;
    Gradient? gradient;
    Color fg;
    Border? border;
    List<BoxShadow>? shadow;
    double radius = Ls.rMd;
    double borderWidth = 1;

    if (ls.isAurora) {
      radius = 999;
      switch (variant) {
        case LsButtonVariant.primary:
          gradient = enabled ? ls.grad : LinearGradient(colors: [ls.surfaceAlt, ls.surfaceAlt]);
          fg = enabled ? ls.bubbleOutText : ls.textDim;
          border = Border.all(color: Colors.white.withValues(alpha: 0.38), width: 1);
          if (enabled) shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.34), blurRadius: 18, offset: const Offset(0, 7))];
          break;
        case LsButtonVariant.soft:
          bg = enabled ? const Color(0xD9FFFFFF) : ls.surfaceAlt;
          fg = enabled ? ls.accent : ls.textDim;
          border = Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1);
          if (enabled) shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.14), blurRadius: 14, offset: const Offset(0, 5))];
          break;
        case LsButtonVariant.ghost:
          bg = Colors.transparent;
          fg = enabled ? ls.text : ls.textDim;
          border = Border.all(color: Colors.white.withValues(alpha: 0.85), width: 1.2);
          break;
      }
    } else if (ls.isNeon) {
      radius = 8;
      switch (variant) {
        case LsButtonVariant.primary:
          bg = enabled ? LsColor.neonCyan : ls.surfaceAlt;
          fg = enabled ? const Color(0xFF04121A) : ls.textDim;
          border = Border.all(color: enabled ? LsColor.neonCyan : ls.line, width: 1.2);
          if (enabled) shadow = [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.42), blurRadius: 16, offset: const Offset(0, 5))];
          break;
        case LsButtonVariant.soft:
          bg = enabled ? LsColor.neonCyan.withValues(alpha: 0.10) : ls.surfaceAlt;
          fg = enabled ? LsColor.neonCyan : ls.textDim;
          border = Border.all(color: enabled ? LsColor.neonCyan.withValues(alpha: 0.55) : ls.line, width: 1.2);
          break;
        case LsButtonVariant.ghost:
          bg = Colors.transparent;
          fg = enabled ? ls.text : ls.textDim;
          border = Border.all(color: LsColor.neonCyan.withValues(alpha: 0.30), width: 1.2);
          break;
      }
    } else if (ls.isPixel) {
      radius = 3;
      borderWidth = 2;
      switch (variant) {
        case LsButtonVariant.primary:
          bg = enabled ? LsColor.pixelBlue : ls.surfaceAlt;
          gradient = null;
          fg = enabled ? ls.bubbleOutText : ls.textDim;
          border = Border.all(color: enabled ? LsColor.pixelInk : ls.line, width: borderWidth);
          if (enabled) shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(3, 3))];
          break;
        case LsButtonVariant.soft:
          bg = enabled ? LsColor.pixelYellow : ls.surfaceAlt;
          fg = enabled ? LsColor.pixelInk : ls.textDim;
          border = Border.all(color: enabled ? LsColor.pixelInk : ls.line, width: borderWidth);
          if (enabled) shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(3, 3))];
          break;
        case LsButtonVariant.ghost:
          bg = enabled ? ls.surface : ls.surfaceAlt;
          fg = enabled ? LsColor.pixelInk : ls.textDim;
          border = Border.all(color: enabled ? LsColor.pixelInk : ls.line, width: borderWidth);
          if (enabled) shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2.5, 2.5))];
          break;
      }
    } else if (ls.isHolo) {
      radius = 999;
      borderWidth = 2;
      switch (variant) {
        case LsButtonVariant.primary:
          gradient = enabled ? LsColor.holoGrad2 : LinearGradient(colors: [ls.surfaceAlt, ls.surfaceAlt]);
          fg = enabled ? LsColor.holoInk : ls.textDim;
          border = Border.all(color: enabled ? LsColor.holoInk : ls.line.withValues(alpha: 0.3), width: borderWidth);
          if (enabled) shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(3, 3))];
          break;
        case LsButtonVariant.soft:
          bg = enabled ? Colors.white : ls.surfaceAlt;
          fg = enabled ? LsColor.holoInk : ls.textDim;
          border = Border.all(color: enabled ? LsColor.holoInk : ls.line.withValues(alpha: 0.3), width: borderWidth);
          if (enabled) shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(3, 3))];
          break;
        case LsButtonVariant.ghost:
          bg = enabled ? ls.surfaceAlt : ls.surfaceAlt;
          fg = enabled ? LsColor.holoInk : ls.textDim;
          border = Border.all(color: enabled ? LsColor.holoInk : ls.line.withValues(alpha: 0.3), width: borderWidth);
          break;
      }
    } else {
      // 老主题保持原样
      switch (variant) {
        case LsButtonVariant.primary:
          gradient = enabled ? ls.grad : LinearGradient(colors: [ls.surfaceAlt, ls.surfaceAlt]);
          fg = enabled ? ls.bubbleOutText : ls.textDim;
          if (enabled) shadow = [BoxShadow(color: ls.bubbleOut.first.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 6))];
          break;
        case LsButtonVariant.soft:
          bg = enabled ? ls.accentSoft : ls.surfaceAlt;
          fg = enabled ? ls.accent : ls.textDim;
          break;
        case LsButtonVariant.ghost:
          bg = Colors.transparent;
          fg = enabled ? ls.text : ls.textDim;
          border = Border.all(color: ls.line);
          break;
      }
    }

    final btn = Container(
      // Height is a minimum, not a hard cap: labels grow with system font scale.
      constraints: BoxConstraints(minHeight: height),
      padding: EdgeInsets.symmetric(horizontal: ls.isPixel ? 14 : 18, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: border,
        boxShadow: shadow,
      ),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading)
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
          else if (icon != null)
            Icon(icon, size: 18, color: fg),
          if (loading || icon != null) const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: ls.isPixel ? 13 : 14.5,
              fontWeight: ls.isPixel || ls.isHolo ? FontWeight.w800 : FontWeight.w600,
              height: 1.2,
              letterSpacing: ls.isNeon ? 0.6 : 0,
            ),
          ),
        ],
      ),
    );

    return GestureDetector(
      onTap: enabled ? onPressed : null,
      behavior: HitTestBehavior.opaque,
      child: expand ? SizedBox(width: double.infinity, child: btn) : btn,
    );
  }
}

// ---------------------------------------------------------------------------
// LsIconButton
// ---------------------------------------------------------------------------

/// 图标按钮：按主题切换形状（圆 / 方角 / 墨线硬阴影）
class LsIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final bool busy;
  final String semanticLabel;

  const LsIconButton({
    required this.icon,
    this.onPressed,
    this.size = 40,
    this.busy = false,
    this.semanticLabel = '',
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    Color bg = ls.surface;
    Color iconColor = ls.textDim;
    Color borderColor = ls.line;
    double borderWidth = 1;
    double radius = size * 0.32;
    List<BoxShadow>? shadow;

    if (ls.isAurora) {
      bg = const Color(0xD9FFFFFF);
      borderColor = const Color(0xE6FFFFFF);
      radius = size;
      iconColor = ls.accent;
      shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.14), blurRadius: 12, offset: const Offset(0, 4))];
    } else if (ls.isNeon) {
      bg = const Color(0xFF0C1526);
      borderColor = ls.accent.withValues(alpha: 0.45);
      borderWidth = 1.2;
      radius = 8;
      iconColor = ls.accent;
    } else if (ls.isPixel) {
      bg = ls.surface;
      borderColor = LsColor.pixelInk;
      borderWidth = 2;
      radius = 3;
      iconColor = LsColor.pixelInk;
      shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2.5, 2.5))];
    } else if (ls.isHolo) {
      bg = Colors.white;
      borderColor = LsColor.holoInk;
      borderWidth = 2;
      radius = size;
      iconColor = LsColor.holoInk;
      shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))];
    }

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel.isEmpty ? null : semanticLabel,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: borderColor, width: borderWidth),
            boxShadow: shadow,
          ),
          alignment: Alignment.center,
          child: busy
              ? Padding(
                  padding: EdgeInsets.all(size * 0.3),
                  child: CircularProgressIndicator(strokeWidth: 2, color: ls.accent),
                )
              : Icon(icon, size: size * 0.48, color: iconColor),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsField
// ---------------------------------------------------------------------------

/// 输入框：外层容器自己画描边，内部 TextField 关闭所有边框
class LsField extends StatelessWidget {
  final TextEditingController? controller;
  final String? hint;
  final IconData? icon;
  final TextInputType? keyboardType;
  final bool obscure;
  final bool enabled;
  final int? maxLines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final EdgeInsetsGeometry padding;
  final bool compact;

  const LsField({
    this.controller,
    this.hint,
    this.icon,
    this.keyboardType,
    this.obscure = false,
    this.enabled = true,
    this.maxLines = 1,
    this.onChanged,
    this.onSubmitted,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    this.compact = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final multiline = (maxLines ?? 1) > 1;

    Color bg = ls.field;
    Color borderColor = ls.line;
    double borderWidth = 1;
    double radius = Ls.rMd;
    List<BoxShadow>? shadow;
    if (ls.isAurora) {
      bg = const Color(0xD9FFFFFF);
      borderColor = const Color(0xF2FFFFFF);
      radius = multiline ? 18 : 22;
      shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 3))];
    } else if (ls.isNeon) {
      bg = const Color(0xFF0A1322);
      borderColor = ls.accent.withValues(alpha: 0.36);
      borderWidth = 1.2;
      radius = 8;
    } else if (ls.isPixel) {
      bg = ls.surface;
      borderColor = LsColor.pixelInk;
      borderWidth = 2;
      radius = 3;
      shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2.5, 2.5))];
    } else if (ls.isHolo) {
      bg = Colors.white;
      borderColor = LsColor.holoInk;
      borderWidth = 2;
      radius = multiline ? 16 : 999;
      shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2.5, 2.5))];
    }

    return Container(
      constraints: BoxConstraints(minHeight: compact ? 36 : 46, maxHeight: multiline ? 180 : double.infinity),
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: shadow,
      ),
      child: Row(
        crossAxisAlignment: multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Padding(
              padding: EdgeInsets.only(top: multiline ? 11 : 0),
              child: Icon(icon, size: 18, color: ls.isNeon ? ls.accent : ls.textDim),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled,
              obscureText: obscure,
              keyboardType: keyboardType,
              minLines: 1,
              maxLines: maxLines,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: multiline ? TextInputAction.newline : TextInputAction.done,
              style: TextStyle(
                color: ls.text,
                fontSize: ls.isPixel ? 13 : (compact ? 13 : 14.5),
                height: 1.4,
                fontFamily: ls.isPixel ? kLsPixelFont : null,
                fontFamilyFallback: ls.isPixel ? const [kLsPixelLatin] : null,
              ),
              cursorColor: ls.accent,
              cursorWidth: ls.isPixel ? 2.4 : 1.6,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                hintText: hint,
                hintStyle: TextStyle(color: ls.textDim, fontSize: ls.isPixel ? 12.5 : 14),
                contentPadding: EdgeInsets.symmetric(vertical: compact ? 7 : 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsSwitchRow
// ---------------------------------------------------------------------------

/// 开关行
class LsSwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const LsSwitchRow({
    required this.title,
    required this.value,
    this.onChanged,
    this.subtitle,
    this.icon,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final compact = LsPersonalizationScope.of(context).compactDensity;
    final active = ls.isPixel
        ? LsColor.pixelBlue
        : ls.isHolo
        ? LsColor.holoInk
        : ls.isNeon
        ? LsColor.neonCyan
        : ls.accent;
    return Semantics(
      button: true,
      toggled: value,
      enabled: onChanged != null,
      label: subtitle == null ? title : '$title. $subtitle',
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 3 : 5),
            child: Row(
              children: [
                if (icon != null) ...[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: ls.isPixel
                          ? LsColor.pixelYellow
                          : ls.isNeon
                          ? ls.accent.withValues(alpha: 0.10)
                          : ls.accentSoft,
                      borderRadius: BorderRadius.circular(
                        ls.isPixel
                            ? 2
                            : ls.isNeon
                            ? 6
                            : ls.isHolo
                            ? 10
                            : ls.isAurora
                            ? 12
                            : 10,
                      ),
                      border: ls.isPixel
                          ? Border.all(color: LsColor.pixelInk, width: 1.8)
                          : ls.isHolo
                          ? Border.all(color: LsColor.holoInk, width: 1.6)
                          : ls.isNeon
                          ? Border.all(color: ls.accent.withValues(alpha: 0.40), width: 1)
                          : null,
                    ),
                    child: Icon(
                      icon,
                      size: 17,
                      color: ls.isPixel
                          ? LsColor.pixelInk
                          : ls.isNeon
                          ? ls.accent
                          : ls.isHolo
                          ? LsColor.holoInk
                          : ls.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w500, height: 1.3),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.3)),
                      ],
                    ],
                  ),
                ),
                _LsToggle(value: value, active: active, ls: ls),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Color itemColor(LsColor ls) => ls.accent;
}

/// 主题开关：关闭时是描边滑轨，打开时滑轨填色、滑钮反色，始终看得清位置。
/// 不等宽的原生 Material 开关在不同厂商 ROM 上外观差别很大，这里自己画。
class _LsToggle extends StatelessWidget {
  final bool value;
  final Color active;
  final LsColor ls;

  const _LsToggle({required this.value, required this.active, required this.ls});

  @override
  Widget build(BuildContext context) {
    final reduceMotion = !LsMotion.of(context);
    final radius = ls.isPixel
        ? 3.0
        : ls.isNeon
        ? 8.0
        : 15.0;
    final thumbRadius = ls.isPixel
        ? 2.0
        : ls.isNeon
        ? 5.0
        : 11.0;
    final onColor = ls.isNeon
        ? const Color(0xFF04121A)
        : ls.isPixel || ls.isHolo
        ? Colors.white
        : ls.bubbleOutText;
    final hardInk = ls.isPixel || ls.isHolo;
    return Container(
      width: 50,
      height: 30,
      padding: const EdgeInsets.all(3),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: value ? active : ls.surfaceAlt,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: hardInk
              ? ls.line
              : value
              ? active
              : ls.line,
          width: hardInk ? 1.8 : 1,
        ),
        boxShadow: value
            ? [
                BoxShadow(
                  color: hardInk ? ls.line : active.withValues(alpha: 0.24),
                  offset: hardInk ? const Offset(2, 2) : const Offset(0, 2),
                  blurRadius: hardInk ? 0 : 6,
                ),
              ]
            : null,
      ),
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: value ? onColor : ls.surface,
          borderRadius: BorderRadius.circular(thumbRadius),
          border: hardInk ? Border.all(color: ls.line, width: 1.4) : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: value ? 0.14 : 0.16),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsSectionHeader
// ---------------------------------------------------------------------------

/// 分区标题
class LsSectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;

  const LsSectionHeader({required this.title, this.action, this.onAction, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final compact = LsPersonalizationScope.of(context).compactDensity;
    Widget titleWidget;
    if (ls.isPixel) {
      titleWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, color: LsColor.pixelRed),
          const SizedBox(width: 6),
          Text(
            title,
            style: const TextStyle(
              color: LsColor.pixelInk,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              fontFamily: kLsPixelFont,
            ),
          ),
        ],
      );
    } else if (ls.isNeon) {
      titleWidget = Text(
        '// $title',
        style: TextStyle(
          color: ls.accent.withValues(alpha: 0.88),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.3,
          fontFamily: 'monospace',
        ),
      );
    } else if (ls.isHolo) {
      titleWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LsSparkle(size: 11, color: Color(0xFFFFE066)),
          const SizedBox(width: 5),
          Text(
            title,
            style: const TextStyle(color: LsColor.holoInk, fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 0.7),
          ),
        ],
      );
    } else {
      titleWidget = Text(
        title,
        style: TextStyle(color: ls.textDim, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(Ls.pagePad, compact ? 10 : 14, Ls.pagePad, compact ? 4 : 6),
      child: Row(
        children: [
          Expanded(child: titleWidget),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  action!,
                  style: TextStyle(
                    color: ls.accent,
                    fontSize: ls.isNeon ? 11.5 : 12,
                    fontWeight: ls.isHolo || ls.isPixel ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: ls.isNeon ? 0.8 : 0,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsChip
// ---------------------------------------------------------------------------

/// 小标签
class LsChip extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;

  const LsChip({required this.label, this.color, this.icon, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final c = color ?? ls.accent;
    Color bg = c.withValues(alpha: 0.12);
    Color fg = c;
    Color? borderColor;
    double borderWidth = 1;
    double radius = 8;
    EdgeInsetsGeometry pad = const EdgeInsets.symmetric(horizontal: 8, vertical: 3);
    List<BoxShadow>? shadow;

    if (ls.isAurora) {
      bg = const Color(0xCCFFFFFF);
      borderColor = const Color(0xE6FFFFFF);
      radius = 999;
      pad = const EdgeInsets.symmetric(horizontal: 10, vertical: 4);
    } else if (ls.isNeon) {
      bg = c.withValues(alpha: 0.10);
      borderColor = c.withValues(alpha: 0.55);
      borderWidth = 1;
      radius = 4;
    } else if (ls.isPixel) {
      bg = color ?? LsColor.pixelYellow;
      fg = LsColor.pixelInk;
      borderColor = LsColor.pixelInk;
      borderWidth = 1.6;
      radius = 2;
    } else if (ls.isHolo) {
      bg = Colors.white;
      fg = LsColor.holoInk;
      borderColor = LsColor.holoInk;
      borderWidth = 1.8;
      radius = 999;
      shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(1.5, 1.5))];
    }

    return Container(
      padding: pad,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: borderColor == null ? null : Border.all(color: borderColor, width: borderWidth),
        boxShadow: shadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: ls.isPixel ? 10 : 10.5,
              fontWeight: ls.isNeon || ls.isPixel || ls.isHolo ? FontWeight.w800 : FontWeight.w600,
              height: 1.2,
              letterSpacing: ls.isNeon ? 0.8 : 0,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsProgress
// ---------------------------------------------------------------------------

/// 进度条：像素/霓虹是 12 格分段，全息是镀铬管，极光是发光渐变
class LsProgress extends StatefulWidget {
  final double value; // 0..1
  final double height;
  final bool animated;

  const LsProgress({required this.value, this.height = 6, this.animated = false, super.key});

  @override
  State<LsProgress> createState() => _LsProgressState();
}

class _LsProgressState extends State<LsProgress> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  bool get _unknown => widget.animated && widget.value <= 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant LsProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final shouldRun = _unknown && LsMotion.of(context);
    if (shouldRun) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      if (!_unknown) _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final v = widget.value.clamp(0.0, 1.0);
    final height = widget.height;
    // Unknown progress is a real moving bar when motion is enabled. With
    // reduced motion it stays empty rather than pretending to be at 40%.
    final effective = _unknown ? (LsMotion.of(context) ? 0.12 + 0.72 * Curves.easeInOut.transform(_controller.value) : 0.0) : v;

    if (ls.isPixel || ls.isNeon) {
      return _SegmentedBar(value: effective, pixel: ls.isPixel, height: (height + 4).clamp(8, 16));
    }

    if (ls.isHolo) {
      return Container(
        height: height + 4,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: LsColor.holoInk, width: 1.6),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            FractionallySizedBox(
              widthFactor: effective,
              child: Container(
                decoration: const BoxDecoration(gradient: LsColor.holoGrad2),
              ),
            ),
          ],
        ),
      );
    }

    if (ls.isAurora) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xB3FFFFFF),
          borderRadius: BorderRadius.circular(height),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            FractionallySizedBox(
              widthFactor: effective,
              child: Container(
                decoration: BoxDecoration(
                  gradient: ls.grad,
                  borderRadius: BorderRadius.circular(height),
                  boxShadow: [BoxShadow(color: ls.accent.withValues(alpha: 0.45), blurRadius: 8)],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Container(color: ls.surfaceAlt),
            FractionallySizedBox(
              widthFactor: effective,
              child: Container(
                decoration: BoxDecoration(
                  gradient: ls.grad,
                  borderRadius: BorderRadius.circular(height),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsEmpty
// ---------------------------------------------------------------------------

/// 空态
class LsEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const LsEmpty({
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    BoxDecoration box;
    Color iconColor = ls.accent;
    if (ls.isPixel) {
      box = BoxDecoration(
        color: LsColor.pixelYellow,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: LsColor.pixelInk, width: 2),
        boxShadow: const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2.5, 2.5))],
      );
      iconColor = LsColor.pixelInk;
    } else if (ls.isHolo) {
      box = BoxDecoration(
        gradient: LsColor.holoGrad2,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LsColor.holoInk, width: 2),
        boxShadow: const [BoxShadow(color: LsColor.holoInk, offset: Offset(3, 3))],
      );
      iconColor = LsColor.holoInk;
    } else if (ls.isNeon) {
      box = BoxDecoration(
        color: ls.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ls.accent.withValues(alpha: 0.45)),
      );
      iconColor = ls.accent;
    } else if (ls.isAurora) {
      box = BoxDecoration(
        color: const Color(0xD9FFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white),
      );
      iconColor = ls.accent;
    } else {
      box = BoxDecoration(color: ls.accentSoft, borderRadius: BorderRadius.circular(18));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
      child: LsCard(
        padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: box,
              child: Icon(icon, size: 26, color: iconColor),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(color: ls.text, fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.55),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              LsButton(label: actionLabel!, onPressed: onAction, variant: LsButtonVariant.soft, height: 38),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsListTile
// ---------------------------------------------------------------------------

/// 列表行（设置页入口、历史项）
class LsListTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? iconColor;

  const LsListTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.trailing,
    this.onTap,
    this.iconColor,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final compact = LsPersonalizationScope.of(context).compactDensity;
    final c = iconColor ?? ls.accent;
    Color boxBg = c.withValues(alpha: 0.12);
    Color iconC = c;
    Color? boxBorder;
    double boxBorderW = 1;
    double radius = 11;
    List<BoxShadow>? boxShadow;
    if (ls.isPixel) {
      boxBg = LsColor.pixelYellow;
      iconC = LsColor.pixelInk;
      boxBorder = LsColor.pixelInk;
      boxBorderW = 1.8;
      radius = 2;
    } else if (ls.isHolo) {
      boxBg = Colors.white;
      iconC = LsColor.holoInk;
      boxBorder = LsColor.holoInk;
      boxBorderW = 1.6;
      radius = 11;
      boxShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(1.5, 1.5))];
    } else if (ls.isNeon) {
      boxBg = c.withValues(alpha: 0.10);
      boxBorder = c.withValues(alpha: 0.45);
      radius = 6;
    } else if (ls.isAurora) {
      boxBg = const Color(0xCCFFFFFF);
      boxBorder = Colors.white;
      radius = 12;
    }
    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      label: [title, if (subtitle != null) subtitle!, if (trailingText != null) trailingText!].join('. '),
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 6 : 8),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: boxBg,
                    borderRadius: BorderRadius.circular(radius),
                    border: boxBorder == null ? null : Border.all(color: boxBorder, width: boxBorderW),
                    boxShadow: boxShadow,
                  ),
                  child: Icon(icon, size: 18, color: iconC),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w500),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ls.textDim, fontSize: 11.5),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailingText != null) Text(trailingText!, style: TextStyle(color: ls.textDim, fontSize: 12)),
                if (trailing != null) trailing!,
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 18, color: ls.textDim),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LsNavBar
// ---------------------------------------------------------------------------

/// 底部导航：老主题是玻璃胶囊；极光是白胶囊 + 渐变选中块；霓虹是 HUD 面板；
/// 像素是墨线纸卡 + 黄色选中块；全息是白胶囊 + 镭射选中块。
class LsNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChange;
  final int unread;

  /// 传输坞叠在它上面时传 [EdgeInsets.zero]，避免底部留白重复计算
  final EdgeInsetsGeometry? padding;

  const LsNavBar({
    required this.index,
    required this.onChange,
    this.unread = 0,
    this.padding,
    super.key,
  });

  static const _items = [
    (label: '会话', tab: 0),
    (label: '接收', tab: 1),
    (label: '设置', tab: 2),
  ];

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final pad = padding ?? EdgeInsets.fromLTRB(Ls.pagePad, 8, Ls.pagePad, bottom + (bottom > 0 ? 8 : 14));

    // 外层容器装饰
    Color? barBg;
    Gradient? barGradient;
    Color? barBorder;
    double barBorderW = 1;
    double barRadius = 23;
    List<BoxShadow>? barShadow;
    bool blur = false;
    double hInset = 0;

    if (ls.isAurora) {
      barBg = const Color(0xCCFFFFFF);
      barBorder = Colors.white;
      barBorderW = 1.2;
      barRadius = 26;
      barShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.16), blurRadius: 22, offset: const Offset(0, 8))];
    } else if (ls.isNeon) {
      barBg = const Color(0xF2070D1C);
      barBorder = ls.accent.withValues(alpha: 0.45);
      barBorderW = 1.2;
      barRadius = 10;
      barShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.16), blurRadius: 18, offset: const Offset(0, 6))];
    } else if (ls.isPixel) {
      barBg = ls.surface;
      barBorder = LsColor.pixelInk;
      barBorderW = 2.2;
      barRadius = 3;
      barShadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(4, 4))];
      hInset = 4;
    } else if (ls.isHolo) {
      barBg = Colors.white;
      barBorder = LsColor.holoInk;
      barBorderW = 2;
      barRadius = 26;
      barShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(4, 4))];
      hInset = 4;
    } else {
      barBg = ls.glass;
      barBorder = ls.line;
      blur = true;
    }

    Widget barChild = Container(
      padding: EdgeInsets.symmetric(horizontal: hInset),
      decoration: BoxDecoration(
        color: barBg,
        gradient: barGradient,
        borderRadius: BorderRadius.circular(barRadius),
        border: Border.all(color: barBorder, width: barBorderW),
        boxShadow: barShadow,
      ),
      child: Row(
        children: [
          for (var i = 0; i < _items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChange(i),
                child: Center(child: _itemWidget(context, ls, i)),
              ),
            ),
        ],
      ),
    );

    if (blur) {
      barChild = ClipRRect(
        borderRadius: BorderRadius.circular(barRadius),
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: barChild),
      );
    }

    return Container(
      padding: pad,
      child: SizedBox(height: 46, child: barChild),
    );
  }

  Widget _itemWidget(BuildContext context, LsColor ls, int i) {
    final sel = i == index;
    Color fg;
    Color? decoColor;
    Gradient? decoGrad;
    Border? decoBorder;
    double decoRadius = 0;
    EdgeInsets decoPad = EdgeInsets.zero;
    List<BoxShadow>? decoShadow;

    if (ls.isLegacy) {
      fg = sel ? ls.accent : ls.textDim;
    } else if (ls.isAurora) {
      decoPad = const EdgeInsets.symmetric(horizontal: 20, vertical: 7);
      decoRadius = 999;
      if (sel) {
        decoGrad = const LinearGradient(colors: [Color(0xFF6C5CE7), Color(0xFFFF6FB5)]);
        decoShadow = [BoxShadow(color: const Color(0xFF6C5CE7).withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4))];
      } else if (i == 0 && unread > 0) {
        decoPad = EdgeInsets.zero;
      }
      fg = sel ? Colors.white : ls.textDim;
    } else if (ls.isNeon) {
      decoPad = const EdgeInsets.symmetric(horizontal: 16, vertical: 6);
      decoRadius = 6;
      if (sel) {
        decoColor = LsColor.neonCyan;
        decoShadow = [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.45), blurRadius: 12, offset: const Offset(0, 3))];
      } else if (i == 0 && unread > 0) {
        decoPad = EdgeInsets.zero;
      }
      fg = sel ? const Color(0xFF04121A) : ls.textDim;
    } else if (ls.isPixel) {
      decoPad = const EdgeInsets.symmetric(horizontal: 14, vertical: 5);
      decoRadius = 2;
      if (sel) {
        decoColor = LsColor.pixelYellow;
        decoBorder = Border.all(color: LsColor.pixelInk, width: 2);
        decoShadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2, 2))];
      } else if (i == 0 && unread > 0) {
        decoPad = EdgeInsets.zero;
      }
      fg = sel ? LsColor.pixelInk : ls.textDim;
    } else {
      // holo
      decoPad = const EdgeInsets.symmetric(horizontal: 18, vertical: 6);
      decoRadius = 999;
      if (sel) {
        decoGrad = const LinearGradient(colors: [Color(0xFF9BEBFF), Color(0xFFCDB8FF), Color(0xFFFFB3E6), Color(0xFFFFE98F)]);
        decoBorder = Border.all(color: LsColor.holoInk, width: 1.8);
        decoShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))];
      } else if (i == 0 && unread > 0) {
        decoPad = EdgeInsets.zero;
      }
      fg = sel ? LsColor.holoInk : ls.textDim;
    }

    final stack = Stack(
      clipBehavior: Clip.none,
      children: [
        Text(
          switch (_items[i].tab) {
            0 => lsT(context, '会话', 'Chats'),
            1 => lsT(context, '接收', 'Receive'),
            _ => lsT(context, '设置', 'Settings'),
          },
          style: TextStyle(
            color: fg,
            fontSize: 13.5,
            fontWeight: sel || ls.isPixel ? FontWeight.w700 : FontWeight.w500,
            height: 1.2,
            letterSpacing: ls.isNeon ? 1.0 : 0,
          ),
        ),
        if (i == 0 && unread > 0)
          Positioned(
            right: -10,
            top: -6,
            child: Container(
              constraints: const BoxConstraints(minWidth: 15),
              height: 15,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: ls.isPixel ? LsColor.pixelRed : const Color(0xFFEF4444),
                borderRadius: BorderRadius.circular(ls.isPixel ? 2 : 8),
                border: ls.isPixel
                    ? Border.all(color: LsColor.pixelInk, width: 1.5)
                    : ls.isHolo
                    ? Border.all(color: LsColor.holoInk, width: 1.4)
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(
                unread > 99 ? '99+' : '$unread',
                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700, height: 1),
              ),
            ),
          ),
      ],
    );

    if (ls.isLegacy) return stack;
    return Container(
      padding: decoPad,
      decoration: BoxDecoration(
        color: decoColor,
        gradient: decoGrad,
        borderRadius: BorderRadius.circular(decoRadius),
        border: decoBorder,
        boxShadow: decoShadow,
      ),
      child: stack,
    );
  }
}

// ---------------------------------------------------------------------------
// LsTaskDock
// ---------------------------------------------------------------------------

/// 传输态任务坞：顶部一条进度线 + 主题化胶囊（进度环 / 文件名 / 速度与剩余 / 取消）。
class LsTaskDock extends StatelessWidget {
  final String title;
  final String subtitle;
  final double progress; // 0..1
  final VoidCallback? onCancel;

  const LsTaskDock({
    required this.title,
    required this.subtitle,
    required this.progress,
    this.onCancel,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final pct = (progress.clamp(0.0, 1.0) * 100).round();

    final Widget topLine;
    if (ls.isPixel || ls.isNeon || ls.isHolo || ls.isAurora) {
      topLine = LsProgress(value: progress, height: 8);
    } else {
      topLine = ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 3,
          child: Stack(
            children: [
              Container(color: ls.surfaceAlt),
              FractionallySizedBox(
                widthFactor: progress.clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(gradient: ls.grad, borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 坞容器装饰
    Color? dockBg;
    Gradient? dockGradient;
    Color dockBorder = ls.line;
    double dockBorderW = 1;
    double dockRadius = 30;
    List<BoxShadow>? dockShadow;
    bool blur = false;

    if (ls.isAurora) {
      dockBg = const Color(0xC7FFFFFF);
      dockBorder = Colors.white;
      dockBorderW = 1.2;
      dockRadius = 28;
      dockShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.20), blurRadius: 24, offset: const Offset(0, 10))];
    } else if (ls.isNeon) {
      dockBg = const Color(0xF5070D1C);
      dockBorder = ls.accent.withValues(alpha: 0.5);
      dockBorderW = 1.2;
      dockRadius = 10;
      dockShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.20), blurRadius: 18, offset: const Offset(0, 6))];
    } else if (ls.isPixel) {
      dockBg = ls.surface;
      dockBorder = LsColor.pixelInk;
      dockBorderW = 2.2;
      dockRadius = 3;
      dockShadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(4, 4))];
    } else if (ls.isHolo) {
      dockBg = Colors.white;
      dockBorder = LsColor.holoInk;
      dockBorderW = 2;
      dockRadius = 28;
      dockShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(4, 4))];
    } else {
      dockBg = ls.glass;
      dockRadius = 30;
      blur = true;
      dockShadow = [
        BoxShadow(
          color: Colors.black.withValues(alpha: ls.isDark ? 0.5 : 0.1),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ];
    }

    final ringColor = ls.isPixel
        ? LsColor.pixelBlue
        : ls.isHolo
        ? LsColor.holoInk
        : ls.isNeon
        ? LsColor.neonCyan
        : ls.accent;

    Widget content = Container(
      constraints: const BoxConstraints(minHeight: 70),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: dockBg,
        gradient: dockGradient,
        borderRadius: BorderRadius.circular(dockRadius),
        border: Border.all(color: dockBorder, width: dockBorderW),
        boxShadow: dockShadow,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: CircularProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    strokeWidth: 3.5,
                    backgroundColor: ls.surfaceAlt,
                    valueColor: AlwaysStoppedAnimation(ringColor),
                  ),
                ),
                Text(
                  '$pct',
                  style: TextStyle(color: ls.text, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.2),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onCancel,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: ls.isPixel
                    ? LsColor.pixelYellow
                    : ls.isNeon
                    ? ls.accent.withValues(alpha: 0.10)
                    : ls.isHolo
                    ? Colors.white
                    : ls.isAurora
                    ? const Color(0xD9FFFFFF)
                    : ls.surfaceAlt,
                shape: ls.isPixel || ls.isNeon ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: ls.isPixel
                    ? BorderRadius.circular(3)
                    : ls.isNeon
                    ? BorderRadius.circular(6)
                    : null,
                border: Border.all(
                  color: ls.isPixel
                      ? LsColor.pixelInk
                      : ls.isHolo
                      ? LsColor.holoInk
                      : ls.isNeon
                      ? ls.accent.withValues(alpha: 0.45)
                      : ls.isAurora
                      ? Colors.white
                      : ls.line,
                  width: ls.isPixel || ls.isHolo ? 2 : 1,
                ),
              ),
              child: Icon(
                Icons.close_rounded,
                size: 18,
                color: ls.isPixel
                    ? LsColor.pixelInk
                    : ls.isNeon
                    ? ls.accent
                    : ls.isHolo
                    ? LsColor.holoInk
                    : ls.textDim,
              ),
            ),
          ),
        ],
      ),
    );

    if (blur) {
      content = ClipRRect(
        borderRadius: BorderRadius.circular(dockRadius),
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: content),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        topLine,
        const SizedBox(height: 8),
        content,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// showLsSheet
// ---------------------------------------------------------------------------

/// 静态浮层：底部抽屉（不做缩放动画，避免点开闪一下）
Future<T?> showLsSheet<T>(
  BuildContext context, {
  required String title,
  required Widget child,
  bool dismissible = true,
}) {
  final ls = LsColor.of(context);
  final Color sheetBg = ls.isPixel
      ? LsColor.pixelLight.surface
      : ls.isNeon
      ? const Color(0xFF0A1122)
      : ls.isHolo
      ? Colors.white
      : ls.isAurora
      ? const Color(0xFFF7F8FF)
      : ls.bg;
  final Color borderColor = ls.isPixel
      ? LsColor.pixelInk
      : ls.isHolo
      ? LsColor.holoInk
      : ls.isNeon
      ? LsColor.neonCyan.withValues(alpha: 0.40)
      : ls.isAurora
      ? Colors.white
      : ls.line;
  final double borderWidth = ls.isPixel
      ? 2.2
      : ls.isHolo
      ? 2
      : ls.isNeon
      ? 1.4
      : 1;
  final double radius = ls.isPixel
      ? 4
      : ls.isNeon
      ? 14
      : ls.isHolo
      ? 26
      : ls.isAurora
      ? 28
      : Ls.rXl;

  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
            border: Border.all(color: borderColor, width: borderWidth),
            boxShadow: ls.isPixel || ls.isHolo ? const [BoxShadow(color: LsColor.pixelInk, offset: Offset(0, -3))] : null,
          ),
          padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(ctx).bottom + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ls.isNeon
                        ? ls.accent.withValues(alpha: 0.6)
                        : ls.isPixel || ls.isHolo
                        ? ls.line
                        : ls.line,
                    borderRadius: BorderRadius.circular(ls.isPixel ? 0 : 2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              child,
            ],
          ),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// LsBigValue
// ---------------------------------------------------------------------------

/// 大号等宽展示块：地址 / 连接码这类「要照着念给对方」的信息
class LsBigValue extends StatelessWidget {
  final String value;
  final String? caption;
  final IconData? icon;
  final VoidCallback? onTap;
  final double fontSize;

  const LsBigValue({
    required this.value,
    this.caption,
    this.icon,
    this.onTap,
    this.fontSize = 24,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    Color bg = ls.surfaceAlt;
    Color borderColor = ls.line;
    double borderWidth = 1;
    double radius = Ls.rMd;
    Color valueColor = ls.accent;
    List<BoxShadow>? shadow;
    List<Shadow>? textShadow;
    String? fontFamily;

    if (ls.isAurora) {
      bg = const Color(0xD9FFFFFF);
      borderColor = const Color(0xF2FFFFFF);
      radius = 18;
      shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.10), blurRadius: 12, offset: const Offset(0, 4))];
    } else if (ls.isNeon) {
      bg = const Color(0xFF081120);
      borderColor = ls.accent.withValues(alpha: 0.35);
      borderWidth = 1.2;
      radius = 8;
      valueColor = LsColor.neonCyan;
      fontFamily = 'monospace';
      textShadow = [Shadow(color: LsColor.neonCyan.withValues(alpha: 0.55), blurRadius: 14)];
    } else if (ls.isPixel) {
      bg = ls.surface;
      borderColor = LsColor.pixelInk;
      borderWidth = 2;
      radius = 3;
      valueColor = LsColor.pixelBlue;
      shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(3, 3))];
      fontFamily = kLsPixelFont;
    } else if (ls.isHolo) {
      bg = Colors.white;
      borderColor = LsColor.holoInk;
      borderWidth = 2;
      radius = 16;
      valueColor = LsColor.holoInk;
      shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2.5, 2.5))];
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor, width: borderWidth),
          boxShadow: shadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                color: valueColor,
                fontSize: ls.isPixel ? fontSize - 3 : fontSize,
                fontWeight: ls.isPixel || ls.isNeon ? FontWeight.w700 : FontWeight.w700,
                letterSpacing: ls.isPixel ? 1.2 : 2.2,
                height: 1.2,
                fontFamily: fontFamily,
                fontFeatures: const [FontFeature.tabularFigures()],
                shadows: textShadow,
              ),
            ),
            if (caption != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 12, color: ls.textDim),
                    const SizedBox(width: 5),
                  ],
                  Expanded(
                    child: Text(caption!, style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.3)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum LsStepState { idle, ok, warn, fail }

/// 诊断步骤行：灰点待检 / 绿勾通过 / 橙叹号可疑 / 红叉失败
class LsStepRow extends StatelessWidget {
  final String label;
  final String? detail;
  final LsStepState state;

  const LsStepRow({required this.label, required this.state, this.detail, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final (icon, color) = switch (state) {
      LsStepState.idle => (Icons.circle_outlined, ls.textDim),
      LsStepState.ok => (Icons.check_circle_rounded, const Color(0xFF22C55E)),
      LsStepState.warn => (Icons.error_rounded, const Color(0xFFF59E0B)),
      LsStepState.fail => (Icons.cancel_rounded, const Color(0xFFEF4444)),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: state == LsStepState.idle ? ls.textDim : ls.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 1),
                  Text(detail!, style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.35)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 轻提示
void showLsToast(BuildContext context, String message, {bool error = false}) {
  final ls = LsColor.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final thick = ls.isPixel || ls.isHolo;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? const Color(0xFFB3261E) : ls.surface,
        elevation: 0,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            ls.isPixel
                ? 3
                : ls.isNeon
                ? 10
                : Ls.rMd,
          ),
          side: BorderSide(color: error ? Colors.transparent : ls.line, width: thick ? 2 : 1),
        ),
        content: Text(
          message,
          style: TextStyle(color: error ? Colors.white : ls.text, fontSize: 13),
        ),
      ),
    );
}

// ---------------------------------------------------------------------------
// LsSegmented
// ---------------------------------------------------------------------------

/// 分段控件：主题这类「三选一」用它，比开关更直观
class LsSegmented<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  const LsSegmented({required this.options, required this.value, required this.onChanged, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    Color trackBg = ls.surfaceAlt;
    Color trackBorder = ls.line;
    double trackBorderW = 1;
    double trackRadius = 999;

    if (ls.isPixel) {
      trackBg = ls.surfaceAlt;
      trackBorder = LsColor.pixelInk;
      trackBorderW = 2;
      trackRadius = 3;
    } else if (ls.isNeon) {
      trackBg = const Color(0xFF0A1322);
      trackBorder = ls.accent.withValues(alpha: 0.35);
      trackBorderW = 1.2;
      trackRadius = 8;
    } else if (ls.isHolo) {
      trackBg = Colors.white;
      trackBorder = LsColor.holoInk;
      trackBorderW = 2;
      trackRadius = 999;
    } else if (ls.isAurora) {
      trackBg = const Color(0x99FFFFFF);
      trackBorder = Colors.white;
      trackBorderW = 1.2;
      trackRadius = 999;
    }

    Widget item(T v, String label) {
      final sel = v == value;
      BoxDecoration deco;
      Color fg;
      if (ls.isLegacy) {
        deco = BoxDecoration(
          color: sel ? ls.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: sel
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: ls.isDark ? 0.4 : 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        );
        fg = sel ? ls.accent : ls.textDim;
      } else if (ls.isAurora) {
        deco = BoxDecoration(
          gradient: sel ? const LinearGradient(colors: [Color(0xFF6C5CE7), Color(0xFFFF6FB5)]) : null,
          borderRadius: BorderRadius.circular(999),
          boxShadow: sel ? [BoxShadow(color: const Color(0xFF6C5CE7).withValues(alpha: 0.30), blurRadius: 10, offset: const Offset(0, 3))] : null,
        );
        fg = sel ? Colors.white : ls.textDim;
      } else if (ls.isNeon) {
        deco = BoxDecoration(
          color: sel ? LsColor.neonCyan : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          boxShadow: sel ? [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.40), blurRadius: 10)] : null,
        );
        fg = sel ? const Color(0xFF04121A) : ls.textDim;
      } else if (ls.isPixel) {
        deco = BoxDecoration(
          color: sel ? LsColor.pixelYellow : Colors.transparent,
          borderRadius: BorderRadius.circular(2),
          border: sel ? Border.all(color: LsColor.pixelInk, width: 1.8) : null,
          boxShadow: sel ? const [BoxShadow(color: LsColor.pixelInk, offset: Offset(1.5, 1.5))] : null,
        );
        fg = sel ? LsColor.pixelInk : ls.textDim;
      } else {
        // holo
        deco = BoxDecoration(
          gradient: sel ? const LinearGradient(colors: [Color(0xFF9BEBFF), Color(0xFFCDB8FF), Color(0xFFFFB3E6), Color(0xFFFFE98F)]) : null,
          borderRadius: BorderRadius.circular(999),
          border: sel ? Border.all(color: LsColor.holoInk, width: 1.8) : null,
          boxShadow: sel ? const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))] : null,
        );
        fg = sel ? LsColor.holoInk : ls.textDim;
      }
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(v),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
            decoration: deco,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: ls.isPixel ? 11.5 : 12,
                  fontWeight: sel || ls.isPixel || ls.isHolo ? FontWeight.w700 : FontWeight.w500,
                  letterSpacing: ls.isNeon ? 0.5 : 0,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(trackRadius),
        border: Border.all(color: trackBorder, width: trackBorderW),
      ),
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            item(options[i].$1, options[i].$2),
          ],
        ],
      ),
    );
  }
}
