import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_bottom_bar.dart';
import 'package:localsend_app/linsend/ls_qr_scan.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/open_local.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/pages/receive_history_page.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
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
                Text(
                  ls.isPixel
                      ? 'LANSHARE_'
                      : ls.isNeon
                      ? '// LANSHARE'
                      : 'LANSHARE',
                  style: TextStyle(
                    color: ls.accent,
                    fontSize: ls.isPixel ? 8.5 : 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: ls.isNeon ? 1.5 : 1.8,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    Text(
                      '接收',
                      style: TextStyle(
                        color: ls.text,
                        fontSize: ls.isPixel ? 22 : 30,
                        fontWeight: ls.isHolo ? FontWeight.w900 : FontWeight.w800,
                        height: 1.15,
                        letterSpacing: ls.isNeon
                            ? 2
                            : ls.isPixel
                            ? 1
                            : ls.isXuan
                            ? 1.4
                            : -0.4,
                      ),
                    ),
                    if (ls.isPixel)
                      Padding(
                        padding: const EdgeInsets.only(left: 7, top: 3),
                        child: PixelCursor(height: 18, color: LsColor.pixelBlue),
                      ),
                    if (ls.isNeon)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '// RX',
                          style: TextStyle(
                            color: LsColor.neonCyan.withValues(alpha: 0.85),
                            fontSize: 10,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    if (ls.isHolo)
                      const Padding(
                        padding: EdgeInsets.only(left: 7, top: 3),
                        child: LsSparkle(size: 16, color: Color(0xFF9BEBFF)),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('别人发来的文件和消息会出现在这里', style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.3)),
              ],
            ),
          ),
          const SizedBox(height: 8),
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
              child: LsCard(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.inbox_rounded, size: 18, color: ls.textDim),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text('还没有收到内容 · 对方连接后发来的文件会显示在这里', style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.35)),
                    ),
                  ],
                ),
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
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 3),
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
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 3),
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
    final statusChip = LsChip(label: running ? '在线' : '离线', color: running ? const Color(0xFF22C55E) : const Color(0xFFEF4444));
    return LsCard(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: ls.accentSoft, borderRadius: BorderRadius.circular(ls.isPixel ? 3 : 11)),
                child: Icon(running ? Icons.wifi_tethering_rounded : Icons.wifi_tethering_off_rounded, size: 18, color: ls.accent),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      running ? '接收服务 · 接收中' : '接收服务 · 已停止',
                      style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      running ? '端口 $port · ${https ? "HTTPS 加密" : "HTTP 明文"}' : '下拉重开应用或检查端口占用',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              statusChip,
              const SizedBox(width: 4),
              Tooltip(
                message: '我的连接二维码',
                child: IconButton(
                  onPressed: running && localIps.isNotEmpty ? () => _showOwnQr(context, localIps, port) : null,
                  icon: Icon(Icons.qr_code_2_rounded, size: 21, color: ls.accent, semanticLabel: '我的连接二维码'),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Divider(height: 1, color: ls.line),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: _addressCaption(ls),
              ),
              const SizedBox(width: 8),
              Expanded(child: _ipRows(context, ls, localIps, port)),
            ],
          ),
        ],
      ),
    );
  }

  /// 本机主动展示二维码，让另一台手机或电脑的相机扫一扫即可拿到地址。
  /// 与电脑端使用同一个 linsend://connect 格式；不暴露 PIN/连接码。
  Future<void> _showOwnQr(BuildContext context, List<String> localIps, int port) async {
    if (localIps.isEmpty) return;
    var activeIp = localIps.first;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final p = LsColor.of(context);
          final payload = buildLsOwnQrPayload(activeIp, port);
          return AlertDialog(
            backgroundColor: p.surface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: p.line),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 16, 10, 4),
            contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            title: Row(
              children: [
                Icon(Icons.qr_code_2_rounded, color: p.accent, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '我的连接二维码',
                    style: TextStyle(color: p.text, fontSize: 16.5, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  tooltip: '关闭',
                  icon: Icon(Icons.close_rounded, color: p.textDim, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0x16000000)),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final side = constraints.maxWidth.clamp(140.0, 236.0).toDouble();
                        return Semantics(
                          label: '本机连接二维码',
                          image: true,
                          child: SizedBox.square(
                            dimension: side,
                            child: PrettyQrView.data(
                              data: payload,
                              errorCorrectLevel: QrErrorCorrectLevel.M,
                              decoration: const PrettyQrDecoration(
                                background: Colors.white,
                                shape: PrettyQrSquaresSymbol(color: Colors.black),
                                quietZone: PrettyQrQuietZone.standard,
                              ),
                              errorBuilder: (context, error, stackTrace) => Center(
                                child: Text(
                                  '二维码生成失败，请复制上方地址连接',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: p.textDim, fontSize: 11.5),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    '$activeIp:$port',
                    style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 0.3, fontFamily: 'monospace'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '用另一台设备的 LanSend 扫一扫，即可连接本机',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.textDim, fontSize: 11.5, height: 1.4),
                  ),
                  if (localIps.length > 1) ...[
                    const SizedBox(height: 10),
                    Text('选择对方能访问到的本机网卡', style: TextStyle(color: p.textDim, fontSize: 10.5)),
                    const SizedBox(height: 5),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final ip in localIps)
                          InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => setDialogState(() => activeIp = ip),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                              decoration: BoxDecoration(
                                color: ip == activeIp ? p.accentSoft : p.field,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: ip == activeIp ? p.accent : p.line),
                              ),
                              child: Text(
                                ip,
                                style: TextStyle(
                                  color: ip == activeIp ? p.accent : p.textDim,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    '二维码只包含当前地址和端口，不含连接码、PIN 或文件',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.textDim, fontSize: 10, height: 1.35),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _addressCaption(LsColor ls, {Color? color}) => Text(
    '本机地址 · 点按复制',
    style: TextStyle(color: color ?? ls.textDim, fontSize: 10.5),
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
    final subtitle = entry.isMessage ? '来自 ${entry.senderAlias}' : '来自 ${entry.senderAlias} · ${entry.fileSize.asReadableFileSize}';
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
