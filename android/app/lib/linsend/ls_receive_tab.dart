import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/open_local.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/pages/changelog_page.dart';
import 'package:localsend_app/pages/receive_history_page.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/pages/troubleshoot_page.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

/// LanSend 接收页：本机接收状态 + 最近收到的内容 + 常用开关
class LsReceiveTab extends StatefulWidget {
  const LsReceiveTab({super.key});

  @override
  State<LsReceiveTab> createState() => _LsReceiveTabState();
}

class _LsReceiveTabState extends State<LsReceiveTab> {
  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final server = context.ref.watch(serverProvider);
    final localIps = context.ref.watch(localIpProvider.select((s) => s.localIps));
    final settings = context.ref.watch(settingsProvider);
    final history = context.ref.watch(receiveHistoryProvider);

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
                Text('接收', style: TextStyle(color: ls.text, fontSize: 24, fontWeight: FontWeight.w700, height: 1.15)),
                const SizedBox(height: 4),
                Text('别人发来的文件和消息会出现在这里', style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.3)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: _statusCard(context, ls, server, localIps, settings.https),
          ),
          LsSectionHeader(title: '接收开关'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  LsSwitchRow(
                    title: '自动接收',
                    subtitle: '对方一发就直接收下，不再逐次确认',
                    icon: Icons.bolt_rounded,
                    value: settings.quickSave,
                    onChanged: (v) => context.ref.notifier(settingsProvider).setQuickSave(v),
                  ),
                  if (checkPlatformWithGallery())
                    LsSwitchRow(
                      title: '保存到相册',
                      subtitle: '收到的图片和视频同时进相册',
                      icon: Icons.photo_library_outlined,
                      value: settings.saveToGallery,
                      onChanged: (v) => context.ref.notifier(settingsProvider).setSaveToGallery(v),
                    ),
                  LsSwitchRow(
                    title: '记录接收历史',
                    subtitle: '在下方列表里保留最近收到的内容',
                    icon: Icons.history_rounded,
                    value: settings.saveToHistory,
                    onChanged: (v) => context.ref.notifier(settingsProvider).setSaveToHistory(v),
                  ),
                ],
              ),
            ),
          ),
          LsSectionHeader(
            title: '最近收到 · ${history.length}',
            action: history.isEmpty ? null : '全部',
            onAction: () => context.push(() => const ReceiveHistoryPage()),
          ),
          if (history.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
              child: LsEmpty(
                icon: Icons.inbox_rounded,
                title: '还没有收到内容',
                subtitle: '让对方在 LanSend 里点你的设备，或手动输入你的 IP:${server?.port ?? 53317}。',
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
              child: LsCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(
                  children: [
                    for (final entry in history.take(6)) _historyTile(context, ls, entry),
                  ],
                ),
              ),
            ),
          LsSectionHeader(title: '更多'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
            child: LsCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  LsListTile(
                    icon: Icons.qr_code_2_rounded,
                    title: '接收设置与二维码',
                    subtitle: '存储目录、接收 PIN、网页接收等',
                    onTap: () => context.push(() => const _RawTabPage(title: '接收设置', child: ReceiveTab())),
                  ),
                  LsListTile(
                    icon: Icons.health_and_safety_outlined,
                    title: '连接诊断',
                    subtitle: '收不到文件时逐项排查网络与权限',
                    onTap: () => context.push(() => const TroubleshootPage()),
                  ),
                  LsListTile(
                    icon: Icons.campaign_outlined,
                    title: '版本更新记录',
                    onTap: () => context.push(() => const ChangelogPage()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Ls.navSpace),
        ],
      ),
    );
  }

  Widget _statusCard(
    BuildContext context,
    LsColor ls,
    dynamic server,
    List<String> localIps,
    bool https,
  ) {
    final running = server != null;
    final port = server?.port ?? 53317;
    return LsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(gradient: Ls.primaryGradient, borderRadius: BorderRadius.circular(15)),
                child: const Icon(Icons.download_rounded, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      running ? '接收服务已开启' : '接收服务未启动',
                      style: TextStyle(color: ls.text, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      running ? '端口 $port · ${https ? "加密传输 https" : "明文传输 http"}' : '下拉重开应用或检查端口占用',
                      style: TextStyle(color: ls.textDim, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              LsChip(
                label: running ? '在线' : '离线',
                color: running ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: ls.surfaceAlt, borderRadius: BorderRadius.circular(Ls.rSm)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本机地址（对方手动连接时填这个）', style: TextStyle(color: ls.textDim, fontSize: 11)),
                const SizedBox(height: 6),
                if (localIps.isEmpty)
                  Text('暂时没拿到局域网 IP，检查 Wi-Fi 是否连上', style: TextStyle(color: ls.text, fontSize: 12.5))
                else
                  ...localIps.map(
                    (ip) => GestureDetector(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: '$ip:$port'));
                        showLsToast(context, '已复制 $ip:$port');
                      },
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Icon(Icons.lan_outlined, size: 14, color: ls.accent),
                            const SizedBox(width: 6),
                            Text(
                              '$ip:$port',
                              style: TextStyle(color: ls.text, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.2),
                            ),
                            const Spacer(),
                            Icon(Icons.copy_rounded, size: 13, color: ls.textDim),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyTile(BuildContext context, LsColor ls, ReceiveHistoryEntry entry) {
    final icon = switch (entry.fileType.name) {
      'image' => Icons.image_outlined,
      'video' => Icons.videocam_outlined,
      'pdf' => Icons.picture_as_pdf_outlined,
      'text' => Icons.notes_rounded,
      'apk' => Icons.android_rounded,
      _ => Icons.insert_drive_file_outlined,
    };
    final subtitle = entry.isMessage
        ? '来自 ${entry.senderAlias}'
        : '来自 ${entry.senderAlias} · ${entry.fileSize.asReadableFileSize}';
    return LsListTile(
      icon: icon,
      title: entry.fileName,
      subtitle: subtitle,
      onTap: entry.path == null
          ? null
          : () async {
              final resolved = await resolveOpenablePath(
                entry.path,
                fileName: entry.fileName,
                searchDirs: [
                  context.ref.read(settingsProvider).destination,
                  await getDefaultDestinationDirectory(),
                ],
              );
              if (resolved == null) {
                if (context.mounted) {
                  showLsToast(context, '文件已不在这个位置（可能被移动或删除）', error: true);
                }
                return;
              }
              if (!context.mounted) return;
              await openFile(context, entry.fileType, resolved);
            },
    );
  }
}

/// 把原版 Tab 塞进一个带标题的页面里（保留全部高级选项）
class _RawTabPage extends StatelessWidget {
  final String title;
  final Widget child;

  const _RawTabPage({required this.title, required this.child});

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
        title: Text(title, style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      body: child,
    );
  }
}
