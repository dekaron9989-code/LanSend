import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_skin_provider.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/pages/language_page.dart';
import 'package:localsend_app/pages/tabs/settings_tab.dart';
import 'package:localsend_app/pages/troubleshoot_page.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

/// LanSend 设置页：三张卡片，把最常用的几项直接放在首屏，
/// 其余高级选项收进「全部设置（原版）」。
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
    if (!_aliasInited) {
      _alias.text = settings.alias;
      _aliasInited = true;
    }
    if (!_portInited) {
      _port.text = '${settings.port}';
      _portInited = true;
    }

    return Container(
      color: ls.bg,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Padding(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 16, left: Ls.pagePad, right: Ls.pagePad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('设置', style: TextStyle(color: ls.text, fontSize: 24, fontWeight: FontWeight.w700, height: 1.15)),
                const SizedBox(height: 4),
                Text('本机名称、端口与高级选项', style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.3)),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 卡片一：本机身份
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

          // 卡片二：本机地址（大号，照着念给对方就能连）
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

          // 卡片三：外观（主题三选一）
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
                        settings.theme == ThemeMode.system ? '跟随系统' : (settings.theme == ThemeMode.dark ? '深色' : '浅色'),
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
                      Text('配色', style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      Text('切换后立即生效', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final skin in LsSkin.values) ...[
                        Expanded(
                          child: _SkinSwatch(
                            skin: skin,
                            selected: currentSkin == skin,
                            ls: ls,
                            onTap: () => context.ref.notifier(lsSkinProvider).set(skin),
                          ),
                        ),
                        if (skin != LsSkin.values.last) const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),

          // 卡片四：传输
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
                    onChanged: (v) {
                      context.ref.notifier(settingsProvider).setCreateChecksums(v);
                      context.ref.notifier(settingsProvider).setVerifyChecksums(v);
                      showLsToast(context, v ? '已开启文件校验' : '已关闭文件校验');
                    },
                  ),
                  LsSwitchRow(
                    title: '加密传输（HTTPS）',
                    subtitle: '与对方互换证书，逐次校验指纹；关闭后退回 http',
                    icon: Icons.lock_outline_rounded,
                    value: settings.https,
                    onChanged: (v) => context.ref.notifier(settingsProvider).setHttps(v),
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

          // 卡片三：端口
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

          // 卡片四：入口
          LsSectionHeader(title: '更多'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  LsListTile(
                    icon: Icons.tune_rounded,
                    title: '全部设置（原版）',
                    subtitle: '存储目录、语言、发送模式、校验等全部选项',
                    onTap: () => context.push(() => const _SettingsHostPage()),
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
                    subtitle: '对方搜不到 / 发不出去时逐项检查',
                    onTap: () => context.push(() => const TroubleshootPage()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Text(
              'LanSend 1.4.0 · 与 LocalSend 协议互通',
              style: TextStyle(color: ls.textDim, fontSize: 11),
            ),
          ),
          const SizedBox(height: Ls.navSpace),
        ],
      ),
    );
  }

  void _saveAlias(String value) {
    final v = value.trim();
    if (v.isEmpty) {
      showLsToast(context, '名称不能为空', error: true);
      return;
    }
    context.ref.notifier(settingsProvider).setAlias(v);
    showLsToast(context, '已保存，对方刷新后可见');
  }

  void _savePort(String value) {
    final p = int.tryParse(value.trim());
    if (p == null || p < 1024 || p > 65535) {
      showLsToast(context, '端口范围 1024 - 65535', error: true);
      return;
    }
    context.ref.notifier(settingsProvider).setPort(p);
    showLsToast(context, '端口已改为 $p，接收服务已重启');
  }
}

class _SettingsHostPage extends StatelessWidget {
  const _SettingsHostPage();

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return Scaffold(
      backgroundColor: ls.bg,
      appBar: AppBar(
        backgroundColor: ls.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: ls.text,
        title: Text('全部设置', style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      body: const SettingsTab(),
    );
  }
}

/// 主题包色卡：一个渐变圆点 + 名称，选中的加一圈强调色描边
class _SkinSwatch extends StatelessWidget {
  final LsSkin skin;
  final bool selected;
  final LsColor ls;
  final VoidCallback onTap;

  const _SkinSwatch({required this.skin, required this.selected, required this.ls, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = LsColor.paletteOf(skin, ls.brightness);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? ls.accentSoft : ls.surfaceAlt,
          borderRadius: BorderRadius.circular(Ls.rMd),
          border: Border.all(color: selected ? ls.accent : ls.line, width: selected ? 1.4 : 1),
        ),
        child: Column(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: palette.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              skin.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? ls.accent : ls.textDim,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
