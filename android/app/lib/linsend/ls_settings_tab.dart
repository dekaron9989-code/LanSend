import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_diagnose_page.dart';
import 'package:localsend_app/linsend/ls_help_page.dart';
import 'package:localsend_app/linsend/ls_skin_provider.dart';
import 'package:localsend_app/linsend/ls_style.dart';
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
                      Text('主题包', style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          currentSkin == LsSkin.violet ? '切换后立即生效' : '当前：${currentSkin.label} · ${currentSkin.desc}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ls.textDim, fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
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
                        childAspectRatio: 0.86,
                        children: [
                          for (final skin in LsSkin.values)
                            _SkinSwatch(
                              skin: skin,
                              selected: currentSkin == skin,
                              ls: ls,
                              onTap: () {
                                context.ref.notifier(lsSkinProvider).set(skin);
                                showLsToast(context, '已切换主题：${skin.label}');
                              },
                            ),
                        ],
                      );
                    },
                  ),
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
          SizedBox(height: Ls.navSpace + MediaQuery.paddingOf(context).bottom),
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
            SizedBox(height: 34, child: Center(child: _preview(palette))),
            const SizedBox(height: 5),
            Text(
              skin.label,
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

  Widget _preview(LsColor palette) {
    switch (skin) {
      case LsSkin.aurora:
        return Container(
          width: 30,
          height: 30,
          padding: const EdgeInsets.all(3.5),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(colors: [Color(0xFF7C6CFF), Color(0xFF4ADEDE), Color(0xFFFFE08A), Color(0xFFFF8FD0), Color(0xFF7C6CFF)]),
          ),
          child: Container(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [Color(0xFF7C6CFF), Color(0xFFFF6FB5)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
          ),
        );
      case LsSkin.neon:
        return Container(
          width: 32,
          height: 24,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFF06070F),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: LsColor.neonCyan.withValues(alpha: 0.8), width: 1.2),
            boxShadow: [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.35), blurRadius: 6)],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(width: 15, height: 3, color: LsColor.neonCyan),
              const SizedBox(height: 3),
              Row(
                children: [
                  Container(width: 8, height: 3, color: LsColor.neonMagenta),
                  const SizedBox(width: 3),
                  Container(width: 3, height: 3, color: LsColor.neonLime),
                ],
              ),
            ],
          ),
        );
      case LsSkin.pixel:
        return Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: LsColor.pixelLight.surface,
            borderRadius: BorderRadius.circular(2),
            border: Border.all(color: LsColor.pixelInk, width: 2),
            boxShadow: const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2, 2))],
          ),
          child: Column(
            children: [
              Container(height: 7, color: LsColor.pixelInk),
              const SizedBox(height: 3),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(width: 5, height: 5, color: LsColor.pixelRed),
                  const SizedBox(width: 2),
                  Container(width: 5, height: 5, color: LsColor.pixelBlue),
                  const SizedBox(width: 2),
                  Container(width: 5, height: 5, color: LsColor.pixelYellow),
                ],
              ),
            ],
          ),
        );
      case LsSkin.holo:
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LsColor.holoGrad2,
                border: Border.all(color: LsColor.holoInk, width: 1.8),
              ),
            ),
            const Positioned(right: -2, top: -3, child: LsSparkle(size: 12, color: Colors.white)),
          ],
        );
      case LsSkin.xuan:
        return Container(
          width: 30,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFFFBF6EC),
            borderRadius: BorderRadius.circular(2),
            border: Border.all(color: const Color(0xFFE0D3BE), width: 1),
          ),
          child: Center(
            child: Container(
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                color: const Color(0xFFB4232A),
                borderRadius: BorderRadius.circular(2),
              ),
              child: const Center(child: Text('L', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800, height: 1))),
            ),
          ),
        );
      case LsSkin.mist:
        return SizedBox(
          width: 32,
          height: 30,
          child: Stack(
            children: [
              Positioned(left: 0, top: 4, child: Container(width: 20, height: 20, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFBBD8E3)))),
              Positioned(right: 0, top: 0, child: Container(width: 16, height: 16, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF8FB6C6)))),
              Positioned(right: 2, bottom: 0, child: Container(width: 11, height: 11, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFDCEAEF)))),
            ],
          ),
        );
      case LsSkin.obsidian:
        return Container(
          width: 30,
          height: 28,
          decoration: BoxDecoration(
            color: const Color(0xFF0B0B0D),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: const Color(0xFFD4AF37).withValues(alpha: 0.65), width: 1.1),
          ),
          child: Center(
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [Color(0xFFFFE58A), Color(0xFFB8902A)]),
                boxShadow: [BoxShadow(color: const Color(0xFFD4AF37).withValues(alpha: 0.6), blurRadius: 6)],
              ),
            ),
          ),
        );
      case LsSkin.abyss:
        return Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF04121B),
            border: Border.all(color: const Color(0xFF35F2C8).withValues(alpha: 0.75), width: 1.4),
            boxShadow: [BoxShadow(color: const Color(0xFF35F2C8).withValues(alpha: 0.45), blurRadius: 8)],
          ),
          child: Center(
            child: Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF35F2C8)),
            ),
          ),
        );
      case LsSkin.m3:
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(width: 30, height: 30, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFE4EBFE))),
            Container(width: 20, height: 20, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF9FB6F2))),
            Container(width: 11, height: 11, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF3E63DD))),
          ],
        );
      default:
        return Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: palette.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
          ),
        );
    }
  }
}
