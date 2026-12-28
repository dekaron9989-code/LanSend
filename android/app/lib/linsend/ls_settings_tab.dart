import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_contrast.dart';
import 'package:localsend_app/linsend/ls_bottom_bar.dart';
import 'package:localsend_app/linsend/ls_diagnose_page.dart';
import 'package:localsend_app/linsend/ls_help_page.dart';
import 'package:localsend_app/linsend/ls_skin_provider.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_personalization.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/pages/language_page.dart';
import 'package:localsend_app/util/native/pick_directory_path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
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
    final favorites = context.ref.watch(favoritesProvider);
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
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 12, left: Ls.pagePad, right: Ls.pagePad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '设置',
                      style: TextStyle(
                        color: ls.text,
                        fontSize: ls.isPixel ? 21 : 22,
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
          const SizedBox(height: 10),

          // ① 本机身份（名称）
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: _SettingsPanel(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      LsAvatar(name: settings.alias, fingerprint: settings.alias, size: 36),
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
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: LsField(
                          controller: _alias,
                          hint: '例如 小明的手机',
                          icon: Icons.badge_outlined,
                          maxLines: 1,
                          onSubmitted: (v) => _saveAlias(v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      LsButton(
                        label: '保存',
                        height: 44,
                        onPressed: () => _saveAlias(_alias.text),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // ② 网络（监听端口）
          LsSectionHeader(title: '网络'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: _SettingsPanel(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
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
                      LsButton(label: '应用', height: 44, onPressed: () => _savePort(_port.text)),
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
            child: _SettingsPanel(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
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
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${context.ref.watch(localIpProvider).localIps.firstOrNull ?? "—"}:${settings.port}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ls.text,
                            fontSize: ls.isPixel ? 16 : 18,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                            height: 1.25,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        label: '复制本机地址',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            final ip = context.ref.read(localIpProvider).localIps.firstOrNull ?? '';
                            Clipboard.setData(ClipboardData(text: '$ip:${settings.port}'));
                            showLsToast(context, '已复制本机地址');
                          },
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: ls.accentSoft,
                              borderRadius: BorderRadius.circular(ls.isPixel ? 3 : 12),
                            ),
                            child: Icon(Icons.copy_rounded, size: 18, color: ls.accent),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text('对方搜不到你时，在「手动连接」里填这串地址', style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.35)),
                ],
              ),
            ),
          ),

          // ④ 外观（主题 + 主题包 + 动效）
          LsSectionHeader(title: '外观'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: _SettingsPanel(
              padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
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
                                onLongPress: () => _showThemePreview(context, skin),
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

          // 个性化：强调色、透明度、密度、气泡、壁纸与高对比
          LsSectionHeader(title: lsT(context, '个性化', 'Personalization')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: _personalizationPanel(context, ls),
          ),

          // ⑤ 存储位置（自定义保存目录）
          LsSectionHeader(title: '存储位置'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: _SettingsPanel(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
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
            child: _SettingsPanel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              child: Column(
                children: [
                  LsSwitchRow(
                    title: lsT(context, '自动接收所有设备', 'Auto-accept all devices'),
                    subtitle: lsT(context, '打开后对方发起文件请求会直接保存，不再逐次确认；仅建议在可信局域网临时使用', 'Incoming file requests are saved without confirmation. Use only temporarily on a trusted LAN.'),
                    icon: Icons.download_for_offline_outlined,
                    value: settings.quickSave,
                    onChanged: (v) async {
                      await context.ref.notifier(settingsProvider).setQuickSave(v);
                      if (!mounted) return;
                      showLsToast(context, v ? lsT(context, '已开启自动接收（全部设备）', 'Auto-accept enabled for all devices') : lsT(context, '已关闭自动接收', 'Auto-accept disabled'));
                    },
                  ),
                  LsSwitchRow(
                    title: lsT(context, '自动接收收藏设备', 'Auto-accept favorite devices'),
                    subtitle: lsT(context, '只对已添加指纹的收藏设备跳过确认；陌生设备仍需手动接受', 'Skip confirmation only for fingerprinted favorite devices; unknown devices still require approval.'),
                    icon: Icons.verified_user_outlined,
                    value: settings.quickSaveFromFavorites,
                    onChanged: (v) async {
                      await context.ref.notifier(settingsProvider).setQuickSaveFromFavorites(v);
                      if (!mounted) return;
                      showLsToast(context, v ? lsT(context, '已开启收藏设备自动接收', 'Auto-accept enabled for favorite devices') : lsT(context, '已关闭收藏设备自动接收', 'Favorite auto-accept disabled'));
                    },
                  ),
                  if (favorites.isNotEmpty) ...[
                    Divider(height: 18, color: ls.line),
                    Padding(
                      padding: const EdgeInsets.only(left: 2, bottom: 4),
                      child: Row(
                        children: [
                          Icon(Icons.verified_user_rounded, size: 16, color: ls.accent),
                          const SizedBox(width: 6),
                          Text(lsT(context, '可信设备 · ${favorites.length}', 'Trusted devices · ${favorites.length}'), style: TextStyle(color: ls.text, fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    for (final favorite in favorites)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            CircleAvatar(radius: 16, backgroundColor: ls.accentSoft, child: Text(favorite.alias.isNotEmpty ? favorite.alias.substring(0, 1) : '?', style: TextStyle(color: ls.accent, fontSize: 12, fontWeight: FontWeight.w800))),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(favorite.alias, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.text, fontSize: 13, fontWeight: FontWeight.w600)),
                                  Text('${favorite.ip}:${favorite.port} · ${favorite.fingerprint.length > 8 ? favorite.fingerprint.substring(0, 8) : favorite.fingerprint}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.textDim, fontSize: 10.5, fontFamily: 'monospace')),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: lsT(context, '移出可信设备', 'Remove trusted device'),
                              icon: Icon(Icons.link_off_rounded, size: 18, color: ls.textDim),
                              onPressed: () async {
                                await context.ref.redux(favoritesProvider).dispatchAsync(RemoveFavoriteAction(deviceFingerprint: favorite.fingerprint));
                                if (context.mounted) showLsToast(context, lsT(context, '已移出可信设备', 'Removed from trusted devices'));
                              },
                            ),
                          ],
                        ),
                      ),
                    Divider(height: 12, color: ls.line),
                  ],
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
            child: _SettingsPanel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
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

  Future<void> _showThemePreview(BuildContext context, LsSkin skin) async {
    final brightness = skin.fixedBrightness ?? Theme.of(context).brightness;
    final p = LsColor.paletteOf(skin, brightness);
    final english = isLsEnglish(context);
    final onAccent = contrastRatio(Colors.white.toARGB32(), p.accent.toARGB32()) >= 4.5 ? Colors.white : Colors.black;
    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.line)),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        title: Row(
          children: [
            Expanded(child: Text(lsSkinLabel(skin, english), style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w800))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(9)),
              child: Text(brightness == Brightness.dark ? lsT(ctx, '深色', 'Dark') : lsT(ctx, '浅色', 'Light'), style: TextStyle(color: p.accent, fontSize: 10.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(lsSkinDesc(skin, english), style: TextStyle(color: p.textDim, fontSize: 11.5, height: 1.4)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.line)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(color: p.bubbleIn, borderRadius: BorderRadius.circular(p.isPixel || p.isNeon || p.isHolo ? 4 : 16), border: Border.all(color: p.line)),
                        child: Text(lsT(ctx, '你好，这是一条收到的消息', 'Hello, this is an incoming message'), style: TextStyle(color: p.text, fontSize: 12.5)),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: p.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight),
                          borderRadius: BorderRadius.circular(p.isPixel || p.isNeon || p.isHolo ? 4 : 16),
                        ),
                        child: Text(lsT(ctx, '文件已送达 ✓', 'File delivered ✓'), style: TextStyle(color: p.bubbleOutText, fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(11)),
                            child: Text(lsT(ctx, '发送文件', 'Send files'), style: TextStyle(color: onAccent, fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 42,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(11), border: Border.all(color: p.line)),
                          child: Icon(Icons.folder_outlined, size: 17, color: p.accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: Container(height: 5, decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(3)))),
                        const SizedBox(width: 8),
                        Text('68%', style: TextStyle(color: p.textDim, fontSize: 10.5, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text('${lsT(ctx, '失败气泡示例', 'Failure bubble sample')} · ${lsT(ctx, '重试', 'Retry')} ↻', style: TextStyle(color: p.textDim, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(lsT(ctx, '关闭', 'Close'), style: TextStyle(color: p.textDim))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: onAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(lsT(ctx, '应用此主题', 'Apply theme')),
          ),
        ],
      ),
    );
    if (apply == true && context.mounted) {
      await context.ref.notifier(lsSkinProvider).set(skin);
      if (context.mounted) showLsToast(context, lsT(context, '已切换主题：${skin.label}', 'Theme changed: ${lsSkinLabel(skin, true)}'));
    }
  }

  Widget _personalizationPanel(BuildContext context, LsColor ls) {
    final p = LsPersonalizationScope.of(context);
    const accents = <int>[
      0xFF5B5BF5,
      0xFF0EA5A4,
      0xFFEC4899,
      0xFFF97316,
      0xFF16A34A,
      0xFFDC2626,
      0xFF7C3AED,
      0xFF0F766E,
    ];
    final selectedAccent = p.accent?.toARGB32();
    return _SettingsPanel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _settingLabel(ls, lsT(context, '强调色', 'Accent color')),
          const SizedBox(height: 8),
          Wrap(
            spacing: 9,
            runSpacing: 8,
            children: [
              for (final argb in accents)
                Semantics(
                  button: true,
                  selected: selectedAccent == argb,
                  label: lsT(context, '自定义强调色', 'Custom accent'),
                  child: GestureDetector(
                    onTap: () => p.patch(accent: Color(argb)),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(argb),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selectedAccent == argb ? ls.text : Colors.white.withValues(alpha: 0.72),
                          width: selectedAccent == argb ? 2.5 : 1.5,
                        ),
                      ),
                      child: selectedAccent == argb ? Icon(Icons.check_rounded, size: 17, color: contrastRatio(Colors.white.toARGB32(), argb) > 3 ? Colors.white : Colors.black) : null,
                    ),
                  ),
                ),
              _settingPill(
                ls,
                label: lsT(context, '跟随主题', 'Theme'),
                selected: p.accent == null,
                onTap: () => p.patch(clearAccent: true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _settingLabel(ls, lsT(context, '卡片与背景', 'Surface')),
          const SizedBox(height: 7),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final value in LsTransparency.values)
                _settingPill(
                  ls,
                  label: switch (value) {
                    LsTransparency.solid => lsT(context, '实体', 'Solid'),
                    LsTransparency.glass => lsT(context, '玻璃', 'Glass'),
                    LsTransparency.frosted => lsT(context, '磨砂', 'Frosted'),
                  },
                  selected: p.transparency == value,
                  onTap: () => p.patch(transparency: value),
                ),
            ],
          ),
          const SizedBox(height: 10),
          LsSwitchRow(
            title: lsT(context, '紧凑密度', 'Compact density'),
            subtitle: lsT(context, '缩小卡片内边距和列表行间距，同屏显示更多内容', 'Tighter card padding and list spacing for more content'),
            icon: Icons.compress_rounded,
            value: p.compactDensity,
            onChanged: (v) => p.patch(compactDensity: v),
          ),
          const SizedBox(height: 12),
          _settingLabel(ls, lsT(context, '聊天气泡形状', 'Chat bubble shape')),
          const SizedBox(height: 7),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final value in LsBubbleStyle.values)
                _settingPill(
                  ls,
                  label: switch (value) {
                    LsBubbleStyle.theme => lsT(context, '主题默认', 'Theme'),
                    LsBubbleStyle.rounded => lsT(context, '圆润', 'Rounded'),
                    LsBubbleStyle.compact => lsT(context, '紧凑', 'Compact'),
                    LsBubbleStyle.classic => lsT(context, '经典', 'Classic'),
                  },
                  selected: p.bubbleStyle == value,
                  onTap: () => p.patch(bubbleStyle: value),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _settingLabel(ls, lsT(context, '主题化完成动效', 'Themed completion motion')),
          const SizedBox(height: 4),
          Text(
            lsT(context, '发送完成时按当前主题播放一次回执动画；关闭后完全静态', 'One-shot delivery receipt in the active theme; Off keeps it completely static'),
            style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.35),
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final value in LsMotionLevel.values)
                _settingPill(
                  ls,
                  label: switch (value) {
                    LsMotionLevel.off => lsT(context, '关闭', 'Off'),
                    LsMotionLevel.subtle => lsT(context, '克制', 'Subtle'),
                    LsMotionLevel.full => lsT(context, '完整', 'Full'),
                  },
                  selected: p.motionLevel == value,
                  onTap: () => p.patch(motionLevel: value),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _settingLabel(ls, lsT(context, '聊天壁纸', 'Chat wallpaper')),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: LsButton(
                  label: p.wallpaperPath == null ? lsT(context, '选择图片', 'Choose image') : lsT(context, '更换图片', 'Change image'),
                  icon: Icons.image_outlined,
                  variant: LsButtonVariant.soft,
                  height: 40,
                  onPressed: _pickWallpaper,
                ),
              ),
              if (p.wallpaperPath != null) ...[
                const SizedBox(width: 8),
                LsButton(
                  label: lsT(context, '移除', 'Remove'),
                  variant: LsButtonVariant.ghost,
                  height: 40,
                  onPressed: () => p.patch(clearWallpaper: true),
                ),
              ],
            ],
          ),
          if (p.wallpaperPath != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text(lsT(context, '浓度', 'Opacity'), style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                Expanded(
                  child: Slider(
                    value: p.wallpaperOpacity,
                    min: 0.06,
                    max: 0.55,
                    activeColor: ls.accent,
                    label: '${(p.wallpaperOpacity * 100).round()}%',
                    onChanged: (v) => p.patch(wallpaperOpacity: v),
                  ),
                ),
                Text('${(p.wallpaperOpacity * 100).round()}%', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
              ],
            ),
          ],
          const SizedBox(height: 8),
          LsSwitchRow(
            title: lsT(context, '高对比度', 'High contrast'),
            subtitle: lsT(context, '纯黑/纯白底、加粗边框和更高文字对比，仍可使用主题强调色', 'Pure black/white surfaces, stronger borders and text contrast while keeping the accent'),
            icon: Icons.contrast_rounded,
            value: p.highContrast,
            onChanged: (v) => p.patch(highContrast: v),
          ),
          LsSwitchRow(
            title: lsT(context, '触觉反馈', 'Haptic feedback'),
            subtitle: lsT(context, '完成、失败和复制等关键动作给轻微触感，仍遵循系统触感开关', 'Subtle feedback for completion, failure and copy actions'),
            icon: Icons.vibration_rounded,
            value: p.haptics,
            onChanged: (v) => p.patch(haptics: v),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: p.reset,
              child: Text(lsT(context, '恢复默认外观', 'Reset appearance'), style: TextStyle(color: ls.textDim, fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingLabel(LsColor ls, String text) {
    return Text(text, style: TextStyle(color: ls.text, fontSize: 12.5, fontWeight: FontWeight.w600));
  }

  Widget _settingPill(LsColor ls, {required String label, required bool selected, required VoidCallback onTap}) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? ls.accentSoft : ls.surfaceAlt,
            borderRadius: BorderRadius.circular(ls.isPixel ? 3 : 11),
            border: Border.all(color: selected ? ls.accent : ls.line, width: selected ? 1.4 : 1),
          ),
          child: Text(label, style: TextStyle(color: selected ? ls.accent : ls.textDim, fontSize: 11.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
        ),
      ),
    );
  }

  Future<void> _pickWallpaper() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1800, imageQuality: 88);
      if (picked == null || !mounted) return;
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/lanshare-chat-wallpaper.jpg');
      await File(picked.path).copy(file.path);
      await LsPersonalization.instance.patch(wallpaperPath: file.path);
      if (mounted) showLsToast(context, '聊天壁纸已更新');
    } catch (e) {
      if (mounted) showLsToast(context, '无法设置壁纸：$e', error: true);
    }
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
/// Compact settings surface. The shared LsCard keeps large showcase radii and
/// 16dp padding for feature cards; settings are dense controls, so they use a
/// tighter 14dp inset, moderate radius and quieter elevation.
class _SettingsPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _SettingsPanel({required this.child, this.padding = const EdgeInsets.all(14)});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final radius = ls.isPixel ? 4.0 : ls.isNeon ? 8.0 : ls.isHolo ? 12.0 : 16.0;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: ls.isAurora ? const Color(0xD9FFFFFF) : ls.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: ls.isAurora ? const Color(0xCCFFFFFF) : ls.line,
          width: ls.isPixel || ls.isHolo ? 1.6 : 1,
        ),
        boxShadow: ls.isPixel || ls.isHolo
            ? ls.cardShadow
            : ls.isDark
                ? null
                : [BoxShadow(color: Colors.black.withValues(alpha: 0.035), blurRadius: 12, offset: const Offset(0, 3))],
      ),
      child: child,
    );
  }
}

class _SkinSwatch extends StatelessWidget {
  final LsSkin skin;
  final bool selected;
  final LsColor ls;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _SkinSwatch({required this.skin, required this.selected, required this.ls, required this.onTap, this.onLongPress});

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
      onLongPress: onLongPress,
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
