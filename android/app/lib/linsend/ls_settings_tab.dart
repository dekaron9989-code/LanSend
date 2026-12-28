import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_bottom_bar.dart';
import 'package:localsend_app/linsend/ls_diagnose_page.dart';
import 'package:localsend_app/linsend/ls_help_page.dart';
import 'package:localsend_app/linsend/ls_skin_provider.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/pages/language_page.dart';
import 'package:localsend_app/util/native/pick_directory_path.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

/// LanShare 设置页：常用项全部内置，不再跳「原版设置」或任何官网/仓库。
class LsSettingsTab extends StatefulWidget {
  const LsSettingsTab({super.key});

  @override
  State<LsSettingsTab> createState() => _LsSettingsTabState();
}

class _LsSettingsTabState extends State<LsSettingsTab> {
  final _alias = TextEditingController();
  final _port = TextEditingController();
  bool _aliasInited = false;
  bool _portInited = false;

  @override
  void dispose() {
    _alias.dispose();
    _port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final settings = context.ref.watch(settingsProvider);
    final currentSkin = context.ref.watch(lsSkinProvider);
    final fxMotion = context.ref.watch(lsFxProvider);
    if (!_aliasInited) {
      _alias.text = settings.alias;
      _aliasInited = true;
    }
    if (!_portInited) {
      _port.text = '${settings.port}';
      _portInited = true;
    }

    return Container(
      color: ls.isFx ? Colors.transparent : ls.bg,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Padding(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 16, left: Ls.pagePad, right: Ls.pagePad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '设置',
                      style: TextStyle(
                        color: ls.text,
                        fontSize: ls.isPixel ? 22 : 24,
                        fontWeight: ls.isHolo ? FontWeight.w900 : FontWeight.w700,
                        height: 1.15,
                        letterSpacing: ls.isNeon ? 2 : ls.isPixel ? 1 : 0,
                      ),
                    ),
                    if (ls.isPixel) Padding(padding: const EdgeInsets.only(left: 7, top: 3), child: PixelCursor(height: 18)),
                    if (ls.isNeon) Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text('// CFG', style: TextStyle(color: LsColor.neonCyan.withValues(alpha: 0.85), fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                    ),
                    if (ls.isHolo) const Padding(padding: EdgeInsets.only(left: 7, top: 3), child: LsSparkle(size: 16, color: Color(0xFFFFB3E6))),
                  ],
                ),
                const SizedBox(height: 4),
                Text('本机名称、端口与高级选项', style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.3)),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ① 本机身份（名称）
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      LsAvatar(name: settings.alias, fingerprint: settings.alias, size: 38),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('本机名称', style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text('对方在设备列表里看到的名字', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LsField(
                    controller: _alias,
                    hint: '例如 小明的手机',
                    icon: Icons.badge_outlined,
                    maxLines: 1,
                    onSubmitted: (v) => _saveAlias(v),
                  ),
                  const SizedBox(height: 10),
                  LsButton(
                    label: '保存名称',
                    expand: true,
                    height: 42,
                    onPressed: () => _saveAlias(_alias.text),
                  ),
                ],
              ),
            ),
          ),

          // ② 网络（监听端口）
          LsSectionHeader(title: '网络'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('监听端口', style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('默认 53317；改完会重启接收服务', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: LsField(
                          controller: _port,
                          hint: '53317',
                          keyboardType: TextInputType.number,
                          icon: Icons.settings_ethernet_rounded,
                          onSubmitted: (v) => _savePort(v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      LsButton(label: '应用', height: 46, onPressed: () => _savePort(_port.text)),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // ③ 本机连接信息（大号，照着念给对方就能连）
          LsSectionHeader(title: '本机连接信息'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lan_outlined, size: 15, color: ls.textDim),
                      const SizedBox(width: 6),
                      Text('本机地址', style: TextStyle(color: ls.text, fontSize: 13, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      LsChip(label: settings.https ? 'HTTPS' : 'HTTP', color: ls.accent),
                      const SizedBox(width: 6),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          final ip = context.ref.read(localIpProvider).localIps.firstOrNull ?? '';
                          Clipboard.setData(ClipboardData(text: '$ip:${settings.port}'));
                          showLsToast(context, '已复制本机地址');
                        },
                        child: Icon(Icons.copy_rounded, size: 16, color: ls.textDim),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LsBigValue(
                    value: '${context.ref.watch(localIpProvider).localIps.firstOrNull ?? "—"}:${settings.port}',
                    caption: '对方搜不到你时，在「手动连接」里填这串地址',
                  ),
                ],
              ),
            ),
          ),

          // ④ 外观（主题 + 主题包 + 动效）
          LsSectionHeader(title: '外观'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.palette_outlined, size: 15, color: ls.textDim),
                      const SizedBox(width: 6),
                      Text('主题', style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text(
                        currentSkin.fixedBrightness != null
                            ? '${currentSkin.fixedBrightness == Brightness.dark ? '深色' : '浅色'} · 主题包固定'
                            : settings.theme == ThemeMode.system
                                ? '跟随系统'
                                : (settings.theme == ThemeMode.dark ? '深色' : '浅色'),
                        style: TextStyle(color: ls.textDim, fontSize: 11.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LsSegmented<ThemeMode>(
                    value: settings.theme,
                    onChanged: (v) => context.ref.notifier(settingsProvider).setTheme(v),
                    options: const [
                      (ThemeMode.system, '跟随系统'),
                      (ThemeMode.light, '浅色'),
                      (ThemeMode.dark, '深色'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Divider(height: 1, color: ls.line),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(lsT(context, '主题包', 'Themes'), style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          currentSkin == LsSkin.violet
                              ? lsT(context, '切换后立即生效', 'Applies immediately')
                              : lsT(
                                  context,
                                  '当前：${currentSkin.label} · ${currentSkin.desc}',
                                  'Current: ${lsSkinLabel(currentSkin, true)} · ${lsSkinDesc(currentSkin, true)}',
                                ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ls.textDim, fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final group in const [
                    (title: '核心主题 · 经典渐变', enTitle: 'Core · Classic gradients', hint: '稳定、清晰，适合日常长期使用', enHint: 'Stable and clear for everyday use', skins: [LsSkin.violet, LsSkin.ocean, LsSkin.amber, LsSkin.graphite]),
                    (title: '质感主题 · 柔和材质', enTitle: 'Textured · Soft materials', hint: '宣纸、雾面与深色高级质感', enHint: 'Paper, mist, and premium dark surfaces', skins: [LsSkin.xuan, LsSkin.mist, LsSkin.m3, LsSkin.obsidian, LsSkin.abyss]),
                    (title: '实验主题 · 材质与动效', enTitle: 'Experimental · Materials & motion', hint: '个性更强，低端机建议关闭主题动效', enHint: 'More expressive; turn off theme motion on low-end devices', skins: [LsSkin.aurora, LsSkin.neon, LsSkin.pixel, LsSkin.holo]),
                  ]) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 7),
                      child: Row(
                        children: [
                          Text(lsT(context, group.title, group.enTitle), style: TextStyle(color: ls.text, fontSize: 12.5, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              lsT(context, group.hint, group.enHint),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: ls.textDim, fontSize: 10.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final scale = MediaQuery.textScalerOf(context).scale(1.0);
                        final columns = scale >= 1.8
                            ? 2
                            : scale >= 1.3 || constraints.maxWidth < 360
                                ? 3
                                : 4;
                        return GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
                          crossAxisCount: columns,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: scale >= 1.8 ? 0.95 : scale >= 1.3 ? 0.85 : 0.8,
                          children: [
                            for (final skin in group.skins)
                              _SkinSwatch(
                                skin: skin,
                                selected: currentSkin == skin,
                                ls: ls,
                                onTap: () {
                                  context.ref.notifier(lsSkinProvider).set(skin);
                                  showLsToast(context, lsT(context, '已切换主题：${skin.label}', 'Theme changed: ${lsSkinLabel(skin, true)}'));
                                },
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 12),
                  Divider(height: 1, color: ls.line),
                  const SizedBox(height: 4),
                  LsSwitchRow(
                    title: '主题动效',
                    subtitle: '极光流体 · 雷达扫描 · 像素纸屑 · 全息流光 · 呼吸光晕；关掉后全部静态化，更省电',
                    icon: Icons.auto_awesome_rounded,
                    value: fxMotion,
                    onChanged: (v) {
                      context.ref.notifier(lsFxProvider).set(v);
                      showLsToast(context, v ? '主题动效已开启' : '主题动效已关闭（静态模式）');
                    },
                  ),
                ],
              ),
            ),
          ),

          // ⑤ 存储位置（自定义保存目录）
          LsSectionHeader(title: '存储位置'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.folder_outlined, size: 15, color: ls.textDim),
                      const SizedBox(width: 6),
                      Text('收到的文件存到', style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text(
                        settings.destination == null ? '默认' : '自定义',
                        style: TextStyle(color: settings.destination == null ? ls.textDim : ls.accent, fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    settings.destination ?? '系统「下载」目录（默认）',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: LsButton(
                          label: '选择文件夹',
                          icon: Icons.drive_file_move_outline,
                          variant: LsButtonVariant.soft,
                          height: 42,
                          onPressed: _pickDirectory,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: LsButton(
                          label: '恢复默认',
                          variant: LsButtonVariant.ghost,
                          height: 42,
                          onPressed: settings.destination == null ? null : _resetDirectory,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '可指定任意目录（含 SD 卡）；换目录后已收到的文件不会自动搬家。',
                    style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.4),
                  ),
                ],
              ),
            ),
          ),

          // ⑥ 传输（校验 / 加密 / 收尾）
          LsSectionHeader(title: '传输'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  LsSwitchRow(
                    title: '文件校验（SHA-256）',
                    subtitle: '发送时算校验和、接收时核对，坏文件不会被当成好的收下',
                    icon: Icons.verified_outlined,
                    value: settings.createChecksums && settings.verifyChecksums,
                    onChanged: (v) async {
                      await context.ref.notifier(settingsProvider).setCreateChecksums(v);
                      await context.ref.notifier(settingsProvider).setVerifyChecksums(v);
                      await context.ref.notifier(serverProvider).restartServerFromSettings();
                      if (!mounted) return;
                      showLsToast(context, v ? '已开启文件校验' : '已关闭文件校验');
                    },
                  ),
                  LsSwitchRow(
                    title: '加密传输（HTTPS）',
                    subtitle: '与对方互换证书，逐次校验指纹；关闭后退回 http',
                    icon: Icons.lock_outline_rounded,
                    value: settings.https,
                    onChanged: (v) async {
                      await context.ref.notifier(settingsProvider).setHttps(v);
                      await context.ref.notifier(serverProvider).restartServerFromSettings();
                      if (!mounted) return;
                      showLsToast(context, v ? '已切换为 HTTPS（接收服务已重启）' : '已切换为 HTTP（接收服务已重启）');
                    },
                  ),
                  LsSwitchRow(
                    title: '完成即保存到历史',
                    subtitle: '传输完成后自动清理缓存',
                    icon: Icons.auto_delete_outlined,
                    value: settings.autoFinish,
                    onChanged: (v) => context.ref.notifier(settingsProvider).setAutoFinish(v),
                  ),
                ],
              ),
            ),
          ),

          // ⑦ 入口
          LsSectionHeader(title: '更多'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  LsListTile(
                    icon: Icons.menu_book_rounded,
                    title: '帮助与关于',
                    subtitle: '使用说明、保存位置、协议与隐私都写在 App 内',
                    onTap: () => context.push(() => const LsHelpPage()),
                  ),
                  LsListTile(
                    icon: Icons.translate_rounded,
                    title: '语言',
                    trailingText: settings.locale?.languageCode ?? '跟随系统',
                    onTap: () => context.push(() => const LanguagePage()),
                  ),
                  LsListTile(
                    icon: Icons.health_and_safety_outlined,
                    title: '连接诊断',
                    subtitle: '网络、服务、端口、权限逐项真检测（全 App 唯一入口）',
                    onTap: () => context.push(() => const LsDiagnosePage()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Text(
              'LanShare ${LsHelpPage.appVersion} · 兼容 LocalSend 协议',
              style: TextStyle(color: ls.textDim, fontSize: 11),
            ),
          ),
          SizedBox(
            height: LsBottomInset.of(context, fallback: Ls.navSpace + MediaQuery.paddingOf(context).bottom) + 12,
          ),
        ],
      ),
    );
  }

  Future<void> _pickDirectory() async {
    final path = await pickDirectoryPath();
    if (path == null || path.trim().isEmpty) {
      showLsToast(context, '没有选择文件夹', error: true);
      return;
    }
    await context.ref.notifier(settingsProvider).setDestination(path.trim());
    if (!mounted) return;
    showLsToast(context, '已改为保存到该目录');
  }

  Future<void> _resetDirectory() async {
    await context.ref.notifier(settingsProvider).setDestination(null);
    if (!mounted) return;
    showLsToast(context, '已恢复默认下载目录');
  }

  Future<void> _saveAlias(String value) async {
    final v = value.trim();
    if (v.isEmpty) {
      showLsToast(context, '名称不能为空', error: true);
      return;
    }
    await context.ref.notifier(settingsProvider).setAlias(v);
    await context.ref.notifier(serverProvider).restartServerFromSettings();
    if (!mounted) return;
    showLsToast(context, '已保存并重启接收服务');
  }

  Future<void> _savePort(String value) async {
    final p = int.tryParse(value.trim());
    if (p == null || p < 1024 || p > 65535) {
      showLsToast(context, '端口范围 1024 - 65535', error: true);
      return;
    }
    await context.ref.notifier(settingsProvider).setPort(p);
    await context.ref.notifier(serverProvider).restartServerFromSettings();
    if (!mounted) return;
    showLsToast(context, '端口已改为 $p，接收服务已重启');
  }
}

/// 主题包色卡：每种主题一个带自己材质的小预览 + 名称，选中的高亮描边
class _SkinSwatch extends StatelessWidget {
  final LsSkin skin;
  final bool selected;
  final LsColor ls;
  final VoidCallback onTap;

  const _SkinSwatch({required this.skin, required this.selected, required this.ls, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = LsColor.paletteOf(skin, Brightness.light);
    Color bg;
    Gradient? gradient;
    if (selected) {
      if (ls.isPixel) {
        bg = LsColor.pixelYellow;
      } else if (ls.isAurora) {
        bg = const Color(0xFFEDE9FF);
      } else if (ls.isNeon) {
        bg = const Color(0xFF10263A);
      } else if (ls.isHolo) {
        bg = Colors.white;
        gradient = LsColor.holoGrad;
      } else {
        bg = ls.accentSoft;
      }
    } else {
      bg = ls.isNeon
          ? const Color(0xFF0A1322)
          : ls.isPixel
              ? ls.surface
              : ls.isHolo
                  ? const Color(0xCCFFFFFF)
                  : ls.surfaceAlt;
    }
    final borderColor = selected
        ? (ls.isPixel || ls.isHolo ? ls.line : ls.accent)
        : (ls.isNeon ? ls.line.withValues(alpha: 0.75) : ls.line);
    final borderWidth = selected ? (ls.isPixel || ls.isHolo ? 2.0 : 1.6) : 1.0;
    final labelColor = selected
        ? (ls.isNeon ? ls.accent : (ls.isPixel || ls.isHolo) ? ls.text : ls.accent)
        : ls.textDim;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 3),
        decoration: BoxDecoration(
          color: bg,
          gradient: gradient,
          borderRadius: BorderRadius.circular(ls.isPixel ? 3 : ls.isNeon ? 8 : ls.isHolo ? 14 : 14),
          border: Border.all(color: borderColor, width: borderWidth),
          boxShadow: (ls.isPixel || ls.isHolo) && selected
              ? const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 50, child: Center(child: _preview(context, palette))),
            const SizedBox(height: 5),
            Text(
              lsT(context, skin.label, lsSkinLabel(skin, true)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: labelColor,
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                fontFamily: ls.isPixel ? kLsPixelFont : null,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A miniature real chat surface: themed background, outgoing gradient bubble,
  /// incoming bubble and primary accent. The old icons only hinted at the material.
  Widget _preview(BuildContext context, LsColor palette) {
    final radius = skin == LsSkin.pixel
        ? 3.0
        : skin == LsSkin.neon
            ? 6.0
            : skin == LsSkin.holo
                ? 13.0
                : 11.0;
    final bubbleRadius = skin == LsSkin.pixel
        ? 2.0
        : skin == LsSkin.neon
            ? 3.0
            : 7.0;
    return Semantics(
      label: lsT(context, '${skin.label}聊天气泡预览', '${lsSkinLabel(skin, true)} chat bubble preview'),
      child: Container(
        width: 52,
        height: 48,
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 5),
        decoration: BoxDecoration(
          color: palette.bg,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: skin == LsSkin.pixel || skin == LsSkin.holo ? palette.line : palette.line.withValues(alpha: 0.8),
            width: skin == LsSkin.pixel || skin == LsSkin.holo ? 1.4 : 1,
          ),
          boxShadow: skin == LsSkin.pixel || skin == LsSkin.holo
              ? [BoxShadow(color: palette.line, offset: const Offset(2, 2))]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: 27,
                height: 12,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.centerRight,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: palette.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(bubbleRadius),
                ),
                child: Container(
                  width: 11,
                  height: 2,
                  color: palette.bubbleOutText.withValues(alpha: 0.85),
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 30,
                height: 11,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: palette.bubbleIn,
                  borderRadius: BorderRadius.circular(bubbleRadius),
                  border: Border.all(color: palette.line.withValues(alpha: 0.55), width: 0.6),
                ),
                child: Container(
                  width: 12,
                  height: 2,
                  color: palette.text.withValues(alpha: 0.55),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 7,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(bubbleRadius),
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Container(
                  width: 9,
                  height: 7,
                  decoration: BoxDecoration(
                    color: palette.accentSoft,
                    borderRadius: BorderRadius.circular(bubbleRadius),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
