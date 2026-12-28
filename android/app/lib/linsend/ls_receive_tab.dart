import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_bottom_bar.dart';
import 'package:localsend_app/linsend/ls_help_page.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/open_local.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/pages/changelog_page.dart';
import 'package:localsend_app/pages/receive_history_page.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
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

/// LanShare 接收页：本机接收状态 + 最近收到的内容 + 常用开关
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
                      '接收',
                      style: TextStyle(
                        color: ls.text,
                        fontSize: ls.isPixel ? 22 : 24,
                        fontWeight: ls.isHolo ? FontWeight.w900 : FontWeight.w700,
                        height: 1.15,
                        letterSpacing: ls.isNeon ? 2 : ls.isPixel ? 1 : 0,
                      ),
                    ),
                    if (ls.isPixel) Padding(padding: const EdgeInsets.only(left: 7, top: 3), child: PixelCursor(height: 18, color: LsColor.pixelBlue)),
                    if (ls.isNeon) Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text('// RX', style: TextStyle(color: LsColor.neonCyan.withValues(alpha: 0.85), fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                    ),
                    if (ls.isHolo) const Padding(padding: EdgeInsets.only(left: 7, top: 3), child: LsSparkle(size: 16, color: Color(0xFF9BEBFF))),
                  ],
                ),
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
                subtitle: '让对方在 LanShare 里点你的设备，或手动输入你的 IP:${server?.port ?? 53317}。',
              ),
            )
          else if (ls.isPixel)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
              child: Column(
                children: [
                  for (final entry in history.take(6))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: PixelStamp(
                        stamp: entry.isMessage ? '新消息' : '已收到',
                        accent: entry.isMessage ? LsColor.pixelBlue : LsColor.pixelRed,
                        child: _historyTile(context, ls, entry),
                      ),
                    ),
                ],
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
                    subtitle: '对方扫码就能连你 · 存储目录、接收 PIN、网页接收',
                    onTap: () => context.push(() => const _RawTabPage(title: '接收设置', child: ReceiveTab())),
                  ),
                  LsListTile(
                    icon: Icons.menu_book_rounded,
                    title: '帮助与关于',
                    subtitle: '使用说明、保存位置与常见问题',
                    onTap: () => context.push(() => const LsHelpPage()),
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
          SizedBox(
            height: LsBottomInset.of(context, fallback: Ls.navSpace + MediaQuery.paddingOf(context).bottom) + 12,
          ),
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
    final motion = LsMotion.of(context);
    final statusChip = LsChip(label: running ? '在线' : '离线', color: running ? const Color(0xFF22C55E) : const Color(0xFFEF4444));

    if (ls.isAurora) {
      return LsCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: LsLiquidOrb(
                size: 140,
                motion: motion,
                centerLabel: running ? '监听中' : '已停止',
                subLabel: 'LAN · $port',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(running ? '接收站 · 接收中' : '接收站 · 已停止', style: TextStyle(color: ls.text, fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(
                        running ? '端口 $port · ${https ? "加密传输 https" : "明文传输 http"}' : '下拉重开应用或检查端口占用',
                        style: TextStyle(color: ls.textDim, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                statusChip,
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0x99FFFFFF), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _addressCaption(ls),
                  const SizedBox(height: 6),
                  _ipRows(context, ls, localIps, port),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (ls.isNeon) {
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xE60A1124),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: LsColor.neonCyan.withValues(alpha: 0.45), width: 1.2),
          boxShadow: [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.14), blurRadius: 20, offset: const Offset(0, 8))],
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('RECEIVER // STATUS', style: TextStyle(color: LsColor.neonCyan, fontSize: 9.5, fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1.4)),
                      const Spacer(),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: running ? LsColor.neonLime : const Color(0xFFFF4D6D),
                          borderRadius: BorderRadius.circular(1.5),
                          boxShadow: [BoxShadow(color: (running ? LsColor.neonLime : const Color(0xFFFF4D6D)).withValues(alpha: 0.7), blurRadius: 6)],
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        running ? 'ONLINE' : 'OFFLINE',
                        style: TextStyle(color: running ? LsColor.neonLime : const Color(0xFFFF4D6D), fontSize: 9, fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1.0),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      LsRadar(size: 104, motion: motion),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(running ? '接收站 · 接收中' : '接收站 · 已停止', style: TextStyle(color: ls.text, fontSize: 15, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text('PORT $port · ${https ? "HTTPS" : "HTTP"}', style: TextStyle(color: ls.textDim, fontSize: 10.5, fontFamily: 'monospace', letterSpacing: 0.6)),
                            const SizedBox(height: 9),
                            statusChip,
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF081120),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: LsColor.neonCyan.withValues(alpha: 0.30), width: 1),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _addressCaption(ls),
                        const SizedBox(height: 6),
                        _ipRows(context, ls, localIps, port, ipColor: LsColor.neonCyan, iconColor: LsColor.neonCyan, fontFamily: 'monospace'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _HudFramePainter(LsColor.neonCyan.withValues(alpha: 0.85))))),
          ],
        ),
      );
    }

    if (ls.isPixel) {
      return PixelWindow(
        title: 'INBOX.EXE',
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const PixelEnvelope(size: 54),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        running ? '接收中' : '已停止',
                        style: const TextStyle(color: LsColor.pixelInk, fontSize: 16, fontWeight: FontWeight.w800, fontFamily: kLsPixelFont, letterSpacing: 0.6),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${running ? "ONLINE" : "OFFLINE"} · PORT $port · ${https ? "HTTPS" : "HTTP"}',
                        style: const TextStyle(color: LsColor.pixelInk, fontSize: 8.5, fontFamily: kLsPixelLatin, fontWeight: FontWeight.w700, letterSpacing: 0.4),
                      ),
                    ],
                  ),
                ),
                statusChip,
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: LsColor.pixelLight.surfaceAlt, border: Border.all(color: LsColor.pixelInk, width: 2)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _addressCaption(ls),
                  const SizedBox(height: 6),
                  _ipRows(context, ls, localIps, port, ipColor: LsColor.pixelBlue, iconColor: LsColor.pixelInk, fontFamily: kLsPixelFont),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (ls.isHolo) {
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: LsColor.holoInk, width: 2),
          boxShadow: const [BoxShadow(color: LsColor.holoInk, offset: Offset(4, 4))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const HoloStripe(height: 13),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: LsHoloOrb(
                      size: 146,
                      motion: motion,
                      pct: running ? 1.0 : 0.0,
                      centerLabel: running ? '接收就绪' : '已停止',
                      subLabel: 'PORT $port',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          running ? '接收站 · 接收中' : '接收站 · 已停止',
                          style: const TextStyle(color: LsColor.holoInk, fontSize: 15, fontWeight: FontWeight.w900),
                        ),
                      ),
                      statusChip,
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: LsColor.holoInk, width: 2),
                      boxShadow: const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _addressCaption(ls),
                        const SizedBox(height: 6),
                        _ipRows(context, ls, localIps, port),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 老主题：原样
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
                decoration: BoxDecoration(gradient: ls.grad, borderRadius: BorderRadius.circular(15)),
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
              statusChip,
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: ls.surfaceAlt, borderRadius: BorderRadius.circular(Ls.rSm)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _addressCaption(ls),
                const SizedBox(height: 6),
                _ipRows(context, ls, localIps, port),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _addressCaption(LsColor ls, {Color? color}) => Text(
        '本机地址（对方手动连接时填这个）',
        style: TextStyle(color: color ?? ls.textDim, fontSize: 11),
      );

  Widget _ipRows(
    BuildContext context,
    LsColor ls,
    List<String> localIps,
    int port, {
    Color? ipColor,
    Color? iconColor,
    String? fontFamily,
  }) {
    if (localIps.isEmpty) {
      return Text('暂时没拿到局域网 IP，检查 Wi-Fi 是否连上', style: TextStyle(color: ls.text, fontSize: 12.5));
    }
    return Column(
      children: [
        for (final ip in localIps)
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: '$ip:$port'));
              showLsToast(context, '已复制 $ip:$port');
            },
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(Icons.lan_outlined, size: 14, color: iconColor ?? ls.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$ip:$port',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ipColor ?? ls.text,
                        fontSize: ls.isPixel ? 12.5 : 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                        fontFamily: fontFamily,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Icon(Icons.copy_rounded, size: 13, color: iconColor ?? ls.textDim),
                ],
              ),
            ),
          ),
      ],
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


/// 霓虹 HUD 面板四角括号
class _HudFramePainter extends CustomPainter {
  final Color color;

  const _HudFramePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.square;
    const l = 12.0;
    canvas.drawPath(Path()..moveTo(0, l)..lineTo(0, 0)..lineTo(l, 0), p);
    canvas.drawPath(Path()..moveTo(size.width - l, 0)..lineTo(size.width, 0)..lineTo(size.width, l), p);
    canvas.drawPath(Path()..moveTo(0, size.height - l)..lineTo(0, size.height)..lineTo(l, size.height), p);
    canvas.drawPath(Path()..moveTo(size.width - l, size.height)..lineTo(size.width, size.height)..lineTo(size.width, size.height - l), p);
  }

  @override
  bool shouldRepaint(covariant _HudFramePainter oldDelegate) => oldDelegate.color != color;
}
