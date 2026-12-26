import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_style.dart';

/// LanSend 设计系统（HeroUI 设计语言的 Flutter 实现）
///
/// 桌面端用的是 React + HeroUI，Flutter 无法直接引用组件库，
/// 所以这里把 HeroUI 的形态固化成一组基础组件：大圆角卡片 + 1px 细描边 +
/// 渐变主按钮 + 悬浮胶囊导航 + 静态浮层（不做缩放动画，避免点开闪一帧）。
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
  static const double navSpace = 152;

  static LinearGradient get primaryGradient => const LinearGradient(
        colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
}

/// 卡片：surface 底 + 1px 描边 + 大圆角
class LsCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? color;

  const LsCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.color,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final content = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? ls.surface,
        borderRadius: BorderRadius.circular(Ls.rLg),
        border: Border.all(color: ls.line),
      ),
      child: child,
    );
    if (onTap == null) return content;
    // 用 GestureDetector 而不是 InkWell：HeroUI 风格的按下反馈自己画，避免水波纹溢出圆角
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: content);
  }
}

enum LsButtonVariant { primary, ghost, soft }

/// 按钮：主按钮渐变，次按钮描边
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
    switch (variant) {
      case LsButtonVariant.primary:
        gradient = enabled ? ls.grad : LinearGradient(colors: [ls.surfaceAlt, ls.surfaceAlt]);
        fg = enabled ? Colors.white : ls.textDim;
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

    final btn = Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: bg,
        gradient: gradient,
        borderRadius: BorderRadius.circular(Ls.rMd),
        border: border,
        boxShadow: variant == LsButtonVariant.primary && enabled
            ? [BoxShadow(color: ls.bubbleOut.first.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 6))]
            : null,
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
          Text(label, style: TextStyle(color: fg, fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.2)),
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

/// 圆形 / 圆角图标按钮（头部右侧那种）
class LsIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final bool busy;

  const LsIconButton({
    required this.icon,
    this.onPressed,
    this.size = 40,
    this.busy = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return GestureDetector(
      onTap: onPressed,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: ls.surface,
          borderRadius: BorderRadius.circular(size * 0.32),
          border: Border.all(color: ls.line),
        ),
        alignment: Alignment.center,
        child: busy
            ? Padding(
                padding: EdgeInsets.all(size * 0.3),
                child: CircularProgressIndicator(strokeWidth: 2, color: ls.accent),
              )
            : Icon(icon, size: size * 0.48, color: ls.textDim),
      ),
    );
  }
}

/// 输入框：外层容器自己画描边，内部 TextField 关闭所有边框
/// （关掉 OutlineInputBorder 是修掉「输入框内还有一圈白色框线」的关键）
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
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final multiline = (maxLines ?? 1) > 1;
    return Container(
      constraints: BoxConstraints(minHeight: 46, maxHeight: multiline ? 132 : 46),
      padding: padding,
      decoration: BoxDecoration(
        color: ls.field,
        borderRadius: BorderRadius.circular(Ls.rMd),
        border: Border.all(color: ls.line),
      ),
      child: Row(
        crossAxisAlignment: multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Padding(
              padding: EdgeInsets.only(top: multiline ? 11 : 0),
              child: Icon(icon, size: 18, color: ls.textDim),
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
              style: TextStyle(color: ls.text, fontSize: 14.5, height: 1.4),
              cursorColor: ls.accent,
              cursorWidth: 1.6,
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
                hintStyle: TextStyle(color: ls.textDim, fontSize: 14),
                contentPadding: EdgeInsets.symmetric(vertical: multiline ? 10 : 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: ls.accentSoft, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: ls.accent),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w500, height: 1.3)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.3)),
                  ],
                ],
              ),
            ),
            Switch.adaptive(
              value: value,
              onChanged: onChanged,
              activeThumbColor: itemColor(ls),
              activeTrackColor: itemColor(ls),
            ),
          ],
        ),
      ),
    );
  }

  static Color itemColor(LsColor ls) => ls.accent;
}

/// 分区标题
class LsSectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;

  const LsSectionHeader({required this.title, this.action, this.onAction, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ls.pagePad, 18, Ls.pagePad, 8),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(color: ls.textDim, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6),
          ),
          const Spacer(),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(action!, style: TextStyle(color: ls.accent, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ),
        ],
      ),
    );
  }
}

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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: c),
            const SizedBox(width: 3),
          ],
          Text(label, style: TextStyle(color: c, fontSize: 10.5, fontWeight: FontWeight.w600, height: 1.2)),
        ],
      ),
    );
  }
}

/// 细进度条（渐变）
class LsProgress extends StatelessWidget {
  final double value; // 0..1
  final double height;
  final bool animated;

  const LsProgress({required this.value, this.height = 6, this.animated = false, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final v = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Container(color: ls.surfaceAlt),
            FractionallySizedBox(
              widthFactor: animated && v <= 0 ? 0.4 : v,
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
      child: LsCard(
        padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: ls.accentSoft, borderRadius: BorderRadius.circular(18)),
              child: Icon(icon, size: 26, color: ls.accent),
            ),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: TextStyle(color: ls.text, fontSize: 14.5, fontWeight: FontWeight.w600)),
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
    final c = iconColor ?? ls.accent;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, size: 18, color: c),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w500)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                  ],
                ],
              ),
            ),
            if (trailingText != null)
              Text(trailingText!, style: TextStyle(color: ls.textDim, fontSize: 12)),
            if (trailing != null) trailing!,
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: ls.textDim),
            ],
          ],
        ),
      ),
    );
  }
}

/// 悬浮胶囊导航：紧凑文字行（会话 / 接收 / 设置），选中项用强调色加粗。
/// 只做文字不做图标块，是第二版稿子的形态：底栏安静，把重量留给内容。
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
    return Container(
      padding: padding ?? EdgeInsets.fromLTRB(Ls.pagePad, 8, Ls.pagePad, bottom > 0 ? 8 : 14),
      child: SizedBox(
        height: 46,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(23),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              decoration: BoxDecoration(
                color: ls.glass,
                borderRadius: BorderRadius.circular(23),
                border: Border.all(color: ls.line),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < _items.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChange(i),
                        child: Center(
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Text(
                                _items[i].label,
                                style: TextStyle(
                                  color: i == index ? ls.accent : ls.textDim,
                                  fontSize: 13.5,
                                  fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                                  height: 1.2,
                                ),
                              ),
                              if (i == 0 && unread > 0)
                                Positioned(
                                  right: -10,
                                  top: -4,
                                  child: Container(
                                    constraints: const BoxConstraints(minWidth: 15),
                                    height: 15,
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEF4444),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      unread > 99 ? '99+' : '$unread',
                                      style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700, height: 1),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 传输态任务坞：顶部一条渐变细进度线 + 玻璃胶囊（进度环 / 文件名 / 速度与剩余 / 取消）。
/// 只负责坞本身，底部导航行由调用方（LsBottomBar）接在下面。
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 细进度线：整宽，跟着真实进度走
        ClipRRect(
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
        ),
        const SizedBox(height: 8),
        Container(
          height: 70,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: ls.isDark ? 0.5 : 0.1),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                decoration: BoxDecoration(
                  color: ls.glass,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: ls.line),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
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
                              valueColor: AlwaysStoppedAnimation(ls.accent),
                            ),
                          ),
                          Text('$pct', style: TextStyle(color: ls.text, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1)),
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
                          color: ls.surfaceAlt,
                          shape: BoxShape.circle,
                          border: Border.all(color: ls.line),
                        ),
                        child: Icon(Icons.close_rounded, size: 18, color: ls.textDim),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 静态浮层：底部抽屉（不做缩放动画，避免点开闪一下）
Future<T?> showLsSheet<T>(
  BuildContext context, {
  required String title,
  required Widget child,
  bool dismissible = true,
}) {
  final ls = LsColor.of(context);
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
            color: ls.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(Ls.rXl)),
            border: Border.all(color: ls.line),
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
                  decoration: BoxDecoration(color: ls.line, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              Text(title, style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              child,
            ],
          ),
        ),
      );
    },
  );
}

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
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: ls.surfaceAlt,
          borderRadius: BorderRadius.circular(Ls.rMd),
          border: Border.all(color: ls.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                color: ls.accent,
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                letterSpacing: 2.2,
                height: 1.2,
                fontFeatures: const [FontFeature.tabularFigures()],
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
void showLsToast(BuildContext context, String message, {bool error = false}) {  final ls = LsColor.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? const Color(0xFFB3261E) : ls.surface,
        elevation: 0,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Ls.rMd),
          side: BorderSide(color: error ? Colors.transparent : ls.line),
        ),
        content: Text(
          message,
          style: TextStyle(color: error ? Colors.white : ls.text, fontSize: 13),
        ),
      ),
    );
}

/// 胶囊分段控件：主题这类「三选一」用它，比开关更直观
class LsSegmented<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  const LsSegmented({required this.options, required this.value, required this.onChanged, super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: ls.surfaceAlt,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ls.line),
      ),
      child: Row(
        children: [
          for (final (v, label) in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(v),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: v == value ? ls.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: v == value
                        ? [BoxShadow(color: Colors.black.withValues(alpha: ls.isDark ? 0.4 : 0.06), blurRadius: 6, offset: const Offset(0, 2))]
                        : null,
                  ),
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: v == value ? ls.accent : ls.textDim,
                        fontSize: 12,
                        fontWeight: v == value ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
