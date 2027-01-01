import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_style.dart';

/// 2027 悬浮导航坞：一屏只保留一个底部操作区，图标 + 短标签让三个入口
/// 一眼可辨。选中态是带主题色的胶囊，未选中项退后一层。
///
/// 普通主题共享同一套材质；极光、霓虹、像素、全息保留各自的专属外观。
/// 颜色全部由 [LsColor] 提供，因此自定义强调色、高对比度与透明度同样生效。
class LsNavDock extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChange;
  final int unread;

  /// 传输坞叠在它上面时传 [EdgeInsets.zero]，避免底部留白重复计算。
  final EdgeInsetsGeometry? padding;

  const LsNavDock({
    required this.index,
    required this.onChange,
    this.unread = 0,
    this.padding,
    super.key,
  });

  static const _items = [
    (tab: 0, icon: Icons.forum_rounded),
    (tab: 1, icon: Icons.move_to_inbox_rounded),
    (tab: 2, icon: Icons.tune_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final pad = padding ?? EdgeInsets.fromLTRB(16, 8, 16, bottom + (bottom > 0 ? 8 : 14));

    final Color barBg;
    final Color barBorder;
    double barBorderW = 1;
    double barRadius = 28;
    List<BoxShadow>? barShadow;
    bool blur = false;

    if (ls.isAurora) {
      barBg = const Color(0xE6FFFFFF);
      barBorder = Colors.white.withValues(alpha: 0.92);
      barBorderW = 1.2;
      barShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.20), blurRadius: 26, offset: const Offset(0, 10))];
    } else if (ls.isNeon || ls.isAbyss) {
      barBg = ls.isNeon ? const Color(0xF7070D1C) : const Color(0xF008202C);
      barBorder = ls.accent.withValues(alpha: 0.42);
      barBorderW = 1.2;
      barRadius = ls.isNeon ? 14 : 22;
      barShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.16), blurRadius: 22, offset: const Offset(0, 8))];
    } else if (ls.isPixel) {
      barBg = ls.surface;
      barBorder = LsColor.pixelInk;
      barBorderW = 2.2;
      barRadius = 4;
      barShadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(5, 5))];
    } else if (ls.isHolo) {
      barBg = Colors.white;
      barBorder = LsColor.holoInk;
      barBorderW = 2;
      barShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(5, 5))];
    } else {
      // 悬浮在内容之上时保持足够的不透明度，滚动经过的正文不会和图标混在一起。
      barBg = ls.surface.withValues(alpha: ls.isDark ? 0.97 : 0.98);
      barBorder = ls.line;
      barRadius = ls.isXuan
          ? 16
          : ls.isObsidian
          ? 20
          : 28;
      barShadow = [
        BoxShadow(
          color: (ls.isDark ? Colors.black : ls.bubbleOut.first).withValues(alpha: ls.isDark ? 0.42 : 0.12),
          blurRadius: 28,
          offset: const Offset(0, 10),
        ),
      ];
      blur = true;
    }

    Widget items = Padding(
      padding: const EdgeInsets.all(6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < _items.length; i++) _item(context, ls, i),
        ],
      ),
    );
    if (blur) {
      items = ClipRRect(
        borderRadius: BorderRadius.circular(barRadius - 1),
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: items),
      );
    }

    return Container(
      padding: pad,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // 底部完全遮住滚动内容，只在上沿留一点柔和的过渡。
          colors: [ls.bg.withValues(alpha: 0.94), ls.bg, ls.bg],
          stops: const [0.0, 0.35, 1.0],
        ),
      ),
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: barBg,
          borderRadius: BorderRadius.circular(barRadius),
          border: Border.all(color: barBorder, width: barBorderW),
          boxShadow: barShadow,
        ),
        child: items,
      ),
    );
  }

  Widget _item(BuildContext context, LsColor ls, int i) {
    final tab = _items[i].tab;
    final icon = _items[i].icon;
    final selected = tab == index;
    final reduceMotion = !LsMotion.of(context);
    final label = switch (tab) {
      0 => lsT(context, '会话', 'Chats'),
      1 => lsT(context, '接收', 'Receive'),
      _ => lsT(context, '设置', 'Settings'),
    };

    Color fg;
    Color? bg;
    Gradient? gradient;
    Border? border;
    List<BoxShadow>? shadow;

    if (ls.isNeon || ls.isAbyss) {
      fg = selected ? ls.bubbleOutText : ls.textDim;
      if (selected) {
        gradient = ls.grad;
        shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.30), blurRadius: 14, offset: const Offset(0, 4))];
      }
    } else if (ls.isPixel) {
      fg = selected ? LsColor.pixelInk : LsColor.pixelInk.withValues(alpha: 0.70);
      if (selected) {
        bg = LsColor.pixelYellow;
        border = Border.all(color: LsColor.pixelInk, width: 2);
        shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2, 2))];
      }
    } else if (ls.isHolo) {
      fg = selected ? LsColor.holoInk : LsColor.holoInk.withValues(alpha: 0.64);
      if (selected) {
        gradient = LsColor.holoGrad;
        border = Border.all(color: LsColor.holoInk, width: 1.8);
        shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))];
      }
    } else {
      // 经典四色与宣纸、雾霭、曜石、雾蓝共用清晰的层级；选中胶囊使用
      // 主题渐变与其经过对比度校验的前景色。
      fg = selected ? ls.bubbleOutText : ls.textDim;
      if (selected) {
        gradient = ls.grad;
        shadow = selected
            ? [
                BoxShadow(
                  color: ls.accent.withValues(alpha: ls.isDark ? 0.28 : 0.22),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ]
            : null;
      }
    }

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChange(tab),
          child: AnimatedContainer(
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            width: double.infinity,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: bg,
              gradient: gradient,
              borderRadius: BorderRadius.circular(
                ls.isPixel
                    ? 3
                    : ls.isNeon
                    ? 8
                    : ls.isHolo
                    ? 21
                    : 21,
              ),
              border: border,
              boxShadow: shadow,
            ),
            child: ExcludeSemantics(
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: selected ? 22 : 21, color: fg),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: TextStyle(
                          color: fg,
                          fontSize: 11.5,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                          height: 1.15,
                          letterSpacing: ls.isNeon
                              ? 0.8
                              : ls.isPixel
                              ? 0.5
                              : 0.1,
                        ),
                      ),
                    ],
                  ),
                  if (tab == 0 && unread > 0)
                    Positioned(
                      right: 5,
                      top: 0,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ls.isPixel ? LsColor.pixelRed : const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(ls.isPixel ? 2 : 9),
                          border: ls.isPixel
                              ? Border.all(color: LsColor.pixelInk, width: 1.4)
                              : ls.isHolo
                              ? Border.all(color: LsColor.holoInk, width: 1.4)
                              : Border.all(color: Colors.white.withValues(alpha: 0.92), width: 1.6),
                        ),
                        child: Text(
                          unread > 99 ? '99+' : '$unread',
                          style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800, height: 1.1),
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
