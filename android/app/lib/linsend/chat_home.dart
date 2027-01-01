import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/app_info.dart';
import 'package:localsend_app/linsend/chat_page.dart';
import 'package:localsend_app/linsend/chat_store.dart';
import 'package:localsend_app/linsend/ls_bottom_bar.dart';
import 'package:localsend_app/linsend/ls_connect_sheet.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_qr_scan.dart';
import 'package:localsend_app/linsend/ls_share_provider.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_transfer_center.dart';
import 'package:localsend_app/linsend/multi_send_queue.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/scan_facade.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/last_devices.provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

/// LanShare 会话首页：附近设备 + 最近会话（聊天式入口）
class LinsendChatHome extends StatefulWidget {
  const LinsendChatHome({super.key});

  @override
  State<LinsendChatHome> createState() => _LinsendChatHomeState();
}

class _LinsendChatHomeState extends State<LinsendChatHome> {
  bool _addressExpanded = false;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    ChatStore.instance.load();
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    await showLsSheet<void>(
      context,
      title: '扫描设备',
      child: const _ScanPanel(),
    );
    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _manualConnect() async {
    final device = await showLsSheet<Device>(
      context,
      title: '手动连接设备',
      child: const LsConnectSheet(),
    );
    if (device == null || !mounted) return;
    await _openConnected(device);
  }

  /// 首页「扫码连接」：先扫对方二维码，识别出 IP:端口后再走手动连接那套握手流程
  Future<void> _scanConnect() async {
    final target = await Navigator.of(context).push<LsScanTarget>(
      MaterialPageRoute(builder: (_) => const LsQrScanPage()),
    );
    if (target == null || !mounted) return;
    final device = await showLsSheet<Device>(
      context,
      title: '扫码连接',
      child: LsConnectSheet(initialHost: target.host, initialPort: target.port),
    );
    if (device == null || !mounted) return;
    await _openConnected(device);
  }

  Future<void> _openConnected(Device device) async {
    if (!mounted) return;
    final peer = ChatStore.instance.ensurePeer(device.fingerprint, alias: device.alias, model: device.deviceModel);
    final pending = context.ref.read(lsPendingShareProvider);
    if (pending.isNotEmpty) {
      context.ref.notifier(lsPendingShareProvider).setState((_) => const []);
    }
    await context.push(() => LinsendChatPage(device: device, peer: peer, sharedFiles: pending));
  }

  Future<void> _open(ChatPeer peer, Device? device) async {
    final pending = context.ref.read(lsPendingShareProvider);
    final canSendPending =
        pending.isNotEmpty && device != null && device.channels.whereType<HttpChannel>().any((c) => c.outbound == ChannelOutbound.reachable);
    if (canSendPending) {
      context.ref.notifier(lsPendingShareProvider).setState((_) => const []);
    }
    await context.push(() => LinsendChatPage(device: device, peer: peer, sharedFiles: canSendPending ? pending : const []));
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final alias = context.ref.watch(settingsProvider.select((s) => s.alias));
    final devicesState = context.ref.watch(nearbyDevicesProvider);
    final devices =
        devicesState.allDevices.values.where((d) => d.channels.whereType<HttpChannel>().any((c) => c.outbound == ChannelOutbound.reachable)).toList()
          ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));

    return AnimatedBuilder(
      animation: ChatStore.instance,
      builder: (context, _) {
        final peers = ChatStore.instance.sortedPeers;
        return Container(
          color: ls.isFx ? Colors.transparent : ls.bg,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _header(context, ls, alias, devices.length),
              _quickActions(context, ls),
              _heroCard(context, ls, devices.length, peers.length, ChatStore.instance.unreadCount),
              _shareBanner(context, ls),
              _nearbySection(context, ls, devices),
              if (peers.isNotEmpty) ...[
                LsSectionHeader(title: lsT(context, '最近会话 · ${peers.length}', 'Recent chats · ${peers.length}')),
                ...peers.map((peer) {
                  final device =
                      context.read(nearbyDevicesProvider).allDevices.values.firstWhereOrNull((d) => d.fingerprint == peer.fingerprint) ??
                      context.read(lastDevicesProvider).firstWhereOrNull((d) => d.fingerprint == peer.fingerprint);
                  return _peerTile(ls, peer, device);
                }),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: LsEmpty(
                    icon: Icons.forum_outlined,
                    title: lsT(context, '还没有会话', 'No chats yet'),
                    subtitle: lsT(
                      context,
                      '点上面的设备开始聊天，或用手动连接输入对方 IP。\n收发文件与文字都在同一个会话里。',
                      'Tap a device above to start chatting, or connect manually with its IP.\nSend files and messages in the same conversation.',
                    ),
                  ),
                ),
              SizedBox(
                height: LsBottomInset.of(context, fallback: Ls.navSpace + MediaQuery.paddingOf(context).bottom) + 12,
              ),
            ],
          ),
        );
      },
    );
  }

  /// 快捷操作：一张主推的渐变「群发」入口，加两张并排的连接卡。
  Widget _quickActions(BuildContext context, LsColor ls) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ls.pagePad, 10, Ls.pagePad, 0),
      child: Column(
        children: [
          _primarySend(context, ls),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _quickTile(
                  context,
                  ls,
                  icon: Icons.add_link_rounded,
                  title: lsT(context, '手动连接', 'Manual connect'),
                  subtitle: lsT(context, '输入 IP 或端口', 'Enter IP or port'),
                  onTap: _manualConnect,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _quickTile(
                  context,
                  ls,
                  icon: Icons.qr_code_scanner_rounded,
                  title: lsT(context, '扫码连接', 'Scan QR'),
                  subtitle: lsT(context, '对准对方的二维码', 'Point at the other device’s QR'),
                  onTap: _scanConnect,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _primarySend(BuildContext context, LsColor ls) {
    final fg = ls.bubbleOutText;
    final hard = ls.isPixel || ls.isHolo;
    final radius = ls.cardRadius;
    final title = lsT(context, '群发文件', 'Send to multiple');
    final subtitle = lsT(context, '选好文件，再一次发给多台设备', 'Pick files, then choose nearby devices');
    return Semantics(
      button: true,
      label: '$title，$subtitle',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => context.push(() => const MultiSendPage()),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: ls.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(radius),
            border: hard
                ? Border.all(color: ls.line, width: ls.cardBorderWidth)
                : ls.isAurora
                ? Border.all(color: Colors.white.withValues(alpha: 0.46), width: 1.2)
                : null,
            boxShadow: hard
                ? ls.cardShadow
                : [
                    BoxShadow(
                      color: ls.bubbleOut.first.withValues(alpha: ls.isDark ? 0.30 : 0.24),
                      blurRadius: 22,
                      offset: const Offset(0, 9),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Stack(
              children: [
                Positioned(
                  right: -26,
                  top: -42,
                  child: Container(
                    width: 130,
                    height: 130,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: fg.withValues(alpha: 0.07)),
                  ),
                ),
                Positioned(
                  right: 46,
                  bottom: -48,
                  child: Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: fg.withValues(alpha: 0.05)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              lsT(context, '快速分享', 'QUICK SHARE').toUpperCase(),
                              style: TextStyle(
                                color: fg.withValues(alpha: 0.76),
                                fontSize: ls.isPixel ? 8.5 : 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: ls.isNeon ? 1.6 : 1.1,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              title,
                              style: TextStyle(
                                color: fg,
                                fontSize: ls.isPixel ? 17 : 19,
                                fontWeight: FontWeight.w800,
                                letterSpacing: ls.isNeon
                                    ? 1
                                    : ls.isXuan
                                    ? 1.2
                                    : -0.25,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: fg.withValues(alpha: 0.82), fontSize: ls.isPixel ? 10 : 11.5, height: 1.25),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: 0.16),
                          shape: hard ? BoxShape.rectangle : BoxShape.circle,
                          borderRadius: hard ? BorderRadius.circular(ls.isPixel ? 3 : 14) : null,
                          border: Border.all(color: fg.withValues(alpha: 0.28)),
                        ),
                        child: Icon(Icons.send_rounded, size: 21, color: fg),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickTile(
    BuildContext context,
    LsColor ls, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final iconBg = ls.isPixel
        ? LsColor.pixelYellow
        : ls.isHolo
        ? Colors.white
        : ls.isNeon
        ? ls.accent.withValues(alpha: 0.12)
        : ls.accentSoft;
    final iconFg = ls.isPixel
        ? LsColor.pixelInk
        : ls.isHolo
        ? LsColor.holoInk
        : ls.isNeon
        ? ls.accent
        : ls.accent;
    return LsCard(
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(
                ls.isPixel
                    ? 2
                    : ls.isNeon
                    ? 6
                    : ls.isHolo
                    ? 10
                    : 12,
              ),
              border: ls.isPixel
                  ? Border.all(color: LsColor.pixelInk, width: 1.8)
                  : ls.isHolo
                  ? Border.all(color: LsColor.holoInk, width: 1.6)
                  : ls.isNeon
                  ? Border.all(color: ls.accent.withValues(alpha: 0.45), width: 1)
                  : null,
            ),
            child: Icon(icon, size: 19, color: iconFg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.2),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 系统分享进来的文件：这里提示「点一台设备就发出去」
  Widget _shareBanner(BuildContext context, LsColor ls) {
    final pending = context.ref.watch(lsPendingShareProvider);
    if (pending.isEmpty) return const SizedBox.shrink();
    final total = pending.fold<int>(0, (sum, f) => sum + f.size);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ls.pagePad, 6, Ls.pagePad, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [ls.accent.withValues(alpha: 0.16), ls.accent.withValues(alpha: 0.06)]),
          borderRadius: BorderRadius.circular(Ls.rLg),
          border: Border.all(color: ls.accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(Icons.ios_share_rounded, size: 18, color: ls.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '待发送 ${pending.length} 个文件 · ${total.asReadableFileSize}',
                    style: TextStyle(color: ls.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '点下面任意一台在线设备，就会在会话里发出去',
                    style: TextStyle(color: ls.textDim, fontSize: 11),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => context.ref.notifier(lsPendingShareProvider).setState((_) => const []),
              child: Text('取消', style: TextStyle(color: ls.textDim, fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, LsColor ls, String alias, int onlineCount) {
    return Padding(
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 10,
        left: Ls.pagePad,
        right: Ls.pagePad,
        bottom: 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
                      fontFamily: ls.isPixel
                          ? kLsPixelFont
                          : ls.isNeon
                          ? 'monospace'
                          : null,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        lsT(context, '会话', 'Chats'),
                        style: TextStyle(
                          color: ls.text,
                          fontSize: ls.isPixel ? 24 : 27,
                          fontWeight: ls.isHolo ? FontWeight.w900 : FontWeight.w800,
                          letterSpacing: ls.isNeon
                              ? 2
                              : ls.isPixel
                              ? 1
                              : -0.4,
                          height: 1.1,
                        ),
                      ),
                      if (ls.isPixel) Padding(padding: const EdgeInsets.only(left: 7, bottom: 1), child: PixelCursor(height: 19)),
                      if (ls.isNeon)
                        Padding(
                          padding: const EdgeInsets.only(left: 8, bottom: 2),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: LsColor.neonCyan.withValues(alpha: 0.10),
                              border: Border.all(color: LsColor.neonCyan.withValues(alpha: 0.45)),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              'v${AppBuildInfo.version}',
                              style: const TextStyle(color: LsColor.neonCyan, fontSize: 9, fontFamily: 'monospace', fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      if (ls.isHolo)
                        const Padding(
                          padding: EdgeInsets.only(left: 7, bottom: 1),
                          child: LsSparkle(size: 16, color: Color(0xFFEDB83D)),
                        ),
                    ],
                  ),
                ],
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: MultiSendQueue.instance,
                builder: (_, __) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    LsIconButton(
                      icon: Icons.list_alt_rounded,
                      semanticLabel: MultiSendQueue.instance.activeCount > 0
                          ? lsT(
                              context,
                              '任务中心，${MultiSendQueue.instance.activeCount} 个活动任务',
                              'Task center, ${MultiSendQueue.instance.activeCount} active tasks',
                            )
                          : lsT(context, '任务中心', 'Task center'),
                      onPressed: () => context.push(() => const TaskCenterPage()),
                    ),
                    if (MultiSendQueue.instance.activeCount > 0)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: ls.accent, borderRadius: BorderRadius.circular(8)),
                          child: Text(
                            '${MultiSendQueue.instance.activeCount}',
                            style: TextStyle(color: ls.bubbleOutText, fontSize: 9, fontWeight: FontWeight.w800, height: 1.1),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              LsIconButton(
                icon: Icons.radar_rounded,
                semanticLabel: _scanning
                    ? lsT(context, '正在搜索附近设备', 'Searching for nearby devices')
                    : lsT(context, '搜索附近设备', 'Search for nearby devices'),
                busy: _scanning,
                onPressed: _scan,
              ),
              const SizedBox(width: 8),
              LsIconButton(icon: Icons.qr_code_scanner_rounded, semanticLabel: lsT(context, '扫码连接', 'Scan QR to connect'), onPressed: _scanConnect),
            ],
          ),
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: ls.surfaceAlt.withValues(alpha: ls.isDark ? 0.74 : 0.82),
              borderRadius: BorderRadius.circular(
                ls.isPixel
                    ? 3
                    : ls.isNeon
                    ? 5
                    : 999,
              ),
              border: Border.all(color: ls.line.withValues(alpha: 0.8), width: ls.isPixel || ls.isHolo ? 1.4 : 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: ls.isNeon ? ls.accent : const Color(0xFF22C55E),
                    shape: ls.isPixel ? BoxShape.rectangle : BoxShape.circle,
                    boxShadow: ls.isNeon ? [BoxShadow(color: ls.accent.withValues(alpha: 0.55), blurRadius: 5)] : null,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    lsT(context, '我是「$alias」 · $onlineCount 台设备在线', 'I’m “$alias” · $onlineCount devices online'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ls.textDim, fontSize: 11.3, fontWeight: FontWeight.w500, height: 1.2),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 主卡：本机地址放大，对方照着填就能连；四个特效主题各自一套外观
  Widget _heroCard(BuildContext context, LsColor ls, int onlineCount, int peerCount, int unread) {
    final settings = context.ref.watch(settingsProvider);
    final ip = context.ref.watch(localIpProvider).localIps.firstOrNull ?? '—';
    final address = '$ip:${settings.port}';
    final Widget card;
    if (ls.isAurora) {
      card = _heroAurora(ls, settings.https, address);
    } else if (ls.isNeon) {
      card = _heroNeon(context, ls, settings.https, address);
    } else if (ls.isPixel) {
      card = _heroPixel(ls, settings.https, address);
    } else if (ls.isHolo) {
      card = _heroHolo(ls, address);
    } else if (ls.isXuan || ls.isMist || ls.isObsidian || ls.isAbyss || ls.isM3) {
      card = _heroCalm(ls, settings.https, address);
    } else {
      card = _heroLegacy(ls, settings.https, address);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ls.pagePad, 10, Ls.pagePad, 0),
      child: Column(
        children: [
          _addressSummary(
            context,
            ls,
            address,
            settings.https,
          ),
          if (_addressExpanded) ...[
            const SizedBox(height: 8),
            card,
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _statCell(ls, '$onlineCount', lsT(context, '在线设备', 'Online'))),
                const SizedBox(width: 8),
                Expanded(child: _statCell(ls, '$peerCount', lsT(context, '最近会话', 'Recent chats'))),
                const SizedBox(width: 8),
                Expanded(child: _statCell(ls, '$unread', lsT(context, '未读消息', 'Unread'), highlight: unread > 0)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Compact one-line address card shown by default. Expanding reveals the
  /// full themed address artwork and statistics; nearby devices stay above the fold.
  Widget _addressSummary(BuildContext context, LsColor ls, String address, bool https) {
    return Semantics(
      container: true,
      label: _addressExpanded
          ? lsT(context, '本机地址 $address，已展开', 'This device address $address, expanded')
          : lsT(context, '本机地址 $address，已收起', 'This device address $address, collapsed'),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        decoration: BoxDecoration(
          color: ls.surfaceAlt.withValues(alpha: ls.isDark ? 0.78 : 0.9),
          borderRadius: BorderRadius.circular(
            ls.isPixel
                ? 4
                : ls.isNeon
                ? 10
                : 18,
          ),
          border: Border.all(color: ls.line, width: ls.isPixel || ls.isHolo ? 1.6 : 1),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: ls.accentSoft, shape: BoxShape.circle),
              child: Icon(Icons.lan_rounded, size: 18, color: ls.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lsT(context, '本机地址 · ${https ? 'HTTPS' : 'HTTP'}', 'This device · ${https ? 'HTTPS' : 'HTTP'}'),
                    style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.2),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ls.text,
                      fontSize: ls.isPixel ? 14 : 15.5,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: lsT(context, '复制本机地址', 'Copy this device address'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: address));
                if (context.mounted) showLsToast(context, lsT(context, '已复制本机地址', 'Device address copied'));
              },
              icon: Icon(Icons.copy_rounded, size: 18, color: ls.textDim),
            ),
            IconButton(
              tooltip: _addressExpanded
                  ? lsT(context, '收起本机地址与统计', 'Collapse address and stats')
                  : lsT(context, '展开本机地址与统计', 'Expand address and stats'),
              onPressed: () => setState(() => _addressExpanded = !_addressExpanded),
              icon: Icon(_addressExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 21, color: ls.textDim),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroLegacy(LsColor ls, bool https, String address) {
    return _heroPanel(
      https: https,
      address: address,
      gradient: ls.grad,
      shadow: [BoxShadow(color: ls.bubbleOut.first.withValues(alpha: 0.28), blurRadius: 20, offset: const Offset(0, 8))],
      radius: Ls.rXl,
      btnBg: Colors.white,
      btnFg: ls.accent,
    );
  }

  Widget _heroAurora(LsColor ls, bool https, String address) {
    return _heroPanel(
      https: https,
      address: address,
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF5B4FE0), Color(0xFF7C6CFF), Color(0xFF18BFD4), Color(0xFFFF6FB5)],
        stops: [0.0, 0.36, 0.72, 1.0],
      ),
      shadow: [BoxShadow(color: const Color(0xFF6C5CE7).withValues(alpha: 0.36), blurRadius: 26, offset: const Offset(0, 12))],
      radius: 26,
      borderColor: Colors.white.withValues(alpha: 0.45),
      borderWidth: 1.2,
      btnBg: Colors.white,
      btnFg: const Color(0xFF5B4FE0),
      iconColor: Colors.white.withValues(alpha: 0.82),
      hintColor: Colors.white.withValues(alpha: 0.80),
    );
  }

  /// H-L 五套新主题的地址卡：纸面/雾面底，细边 + 一枚主题色发光点，
  /// 地址用正文墨色而不是白字，浅色皮肤才不会发糊。
  Widget _heroCalm(LsColor ls, bool https, String address) {
    final accent = ls.accent;
    final onAccent = (ls.isObsidian || ls.isAbyss) ? const Color(0xFF0B0B0D) : Colors.white;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: ls.isXuan
              ? const [Color(0xFFFFFDF8), Color(0xFFF3EADC)]
              : ls.isObsidian
              ? const [Color(0xFF17171B), Color(0xFF0C0C0F)]
              : ls.isAbyss
              ? const [Color(0xFF0B2A38), Color(0xFF061B26)]
              : ls.isMist
              ? const [Color(0xFFFFFFFF), Color(0xFFEAF2F6)]
              : const [Color(0xFFFFFFFF), Color(0xFFEDF1FA)],
        ),
        borderRadius: BorderRadius.circular(ls.cardRadius),
        border: Border.all(color: ls.line, width: ls.cardBorderWidth),
        boxShadow: ls.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent,
                  boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.55), blurRadius: 8)],
                ),
              ),
              const SizedBox(width: 7),
              Text(
                '本机地址',
                style: TextStyle(color: ls.textDim, fontSize: 11.5, fontWeight: FontWeight.w500),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ls.accentSoft,
                  borderRadius: BorderRadius.circular(ls.isXuan ? 3 : 999),
                ),
                child: Text(
                  https ? 'HTTPS' : 'HTTP',
                  style: TextStyle(color: accent, fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ls.text,
                    fontSize: 23,
                    fontWeight: ls.isObsidian ? FontWeight.w600 : FontWeight.w700,
                    letterSpacing: ls.isXuan ? 0.6 : 0.2,
                    height: 1.15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _scan,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(ls.isXuan ? 4 : 999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.radar_rounded, size: 15, color: onAccent),
                      const SizedBox(width: 6),
                      Text(
                        '扫描',
                        style: TextStyle(color: onAccent, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: ls.line.withValues(alpha: 0.7)),
          const SizedBox(height: 8),
          Text('对方搜不到你时，让他在「手动连接 / 扫码连接」里连你', style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.3)),
        ],
      ),
    );
  }

  Widget _heroPanel({
    required bool https,
    required String address,
    required Gradient gradient,
    required List<BoxShadow> shadow,
    required double radius,
    Color? borderColor,
    double borderWidth = 1,
    required Color btnBg,
    required Color btnFg,
    Color iconColor = Colors.white70,
    Color hintColor = Colors.white70,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: borderColor == null ? null : Border.all(color: borderColor, width: borderWidth),
        boxShadow: shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lan_outlined, size: 14, color: iconColor),
              const SizedBox(width: 6),
              Text(
                '本机地址',
                style: TextStyle(color: iconColor, fontSize: 11.5, fontWeight: FontWeight.w500),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  https ? 'HTTPS' : 'HTTP',
                  style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 0.4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    height: 1.15,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _scan,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(color: btnBg, borderRadius: BorderRadius.circular(999)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.radar_rounded, size: 15, color: btnFg),
                      const SizedBox(width: 6),
                      Text(
                        '扫描',
                        style: TextStyle(color: btnFg, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('对方搜不到你时，让他在「手动连接 / 扫码连接」里连你', style: TextStyle(color: hintColor, fontSize: 10.5, height: 1.3)),
        ],
      ),
    );
  }

  Widget _heroNeon(BuildContext context, LsColor ls, bool https, String address) {
    final motion = LsMotion.of(context);
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xF20A1124),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: LsColor.neonCyan.withValues(alpha: 0.50), width: 1.2),
        boxShadow: [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.16), blurRadius: 22, offset: const Offset(0, 8))],
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'LANSEND // NODE',
                      style: TextStyle(
                        color: LsColor.neonCyan,
                        fontSize: 9.5,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: LsColor.neonLime,
                        borderRadius: BorderRadius.circular(1.5),
                        boxShadow: [BoxShadow(color: LsColor.neonLime.withValues(alpha: 0.7), blurRadius: 6)],
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Text(
                      'ONLINE',
                      style: TextStyle(
                        color: LsColor.neonLime,
                        fontSize: 9,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('本机地址 · ${https ? 'HTTPS' : 'HTTP'}', style: TextStyle(color: ls.textDim, fontSize: 10.5, letterSpacing: 0.6)),
                          const SizedBox(height: 5),
                          Text(
                            address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: LsColor.neonCyan,
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              fontFamily: 'monospace',
                              letterSpacing: -0.4,
                              height: 1.1,
                              shadows: [Shadow(color: LsColor.neonCyan.withValues(alpha: 0.55), blurRadius: 14)],
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    LsRadar(size: 82, motion: motion),
                  ],
                ),
                const SizedBox(height: 12),
                LsButton(label: '扫描设备', icon: Icons.radar_rounded, onPressed: _scan, height: 40, expand: true),
                const SizedBox(height: 9),
                Text('对方搜不到你时，让他在「手动连接 / 扫码连接」里连你', style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.3)),
              ],
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _HudCornerPainter(LsColor.neonCyan.withValues(alpha: 0.85)))),
          ),
        ],
      ),
    );
  }

  Widget _heroPixel(LsColor ls, bool https, String address) {
    return PixelWindow(
      title: 'ADDRESS.DAT',
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '本机地址',
                style: TextStyle(color: LsColor.pixelInk, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.6),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: https ? LsColor.pixelYellow : LsColor.pixelLight.surfaceAlt,
                  border: Border.all(color: LsColor.pixelInk, width: 1.6),
                ),
                child: Text(
                  https ? 'HTTPS ON' : 'HTTP ON',
                  style: const TextStyle(
                    color: LsColor.pixelInk,
                    fontSize: 7.5,
                    fontFamily: kLsPixelLatin,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              address,
              style: const TextStyle(
                color: LsColor.pixelBlue,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                fontFamily: kLsPixelFont,
                letterSpacing: 1.0,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 12),
          LsButton(label: '扫描设备', icon: Icons.radar_rounded, onPressed: _scan, height: 40, expand: true),
          const SizedBox(height: 10),
          Text('对方搜不到你时，让他在「手动连接 / 扫码连接」里连你', style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.35)),
        ],
      ),
    );
  }

  Widget _heroHolo(LsColor ls, String address) {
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '本机地址',
                      style: TextStyle(color: Color(0xB317142B), fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.7),
                    ),
                    const Spacer(),
                    Transform.rotate(
                      angle: 0.06,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFE066),
                          border: Border.all(color: LsColor.holoInk, width: 1.6),
                          boxShadow: const [BoxShadow(color: LsColor.holoInk, offset: Offset(1.5, 1.5))],
                        ),
                        child: const Text(
                          'HOLO LINK',
                          style: TextStyle(
                            color: LsColor.holoInk,
                            fontSize: 7.5,
                            fontFamily: kLsPixelLatin,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    address,
                    style: const TextStyle(color: LsColor.holoInk, fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: -0.3, height: 1.15),
                  ),
                ),
                const SizedBox(height: 12),
                LsButton(label: '扫描设备', icon: Icons.radar_rounded, onPressed: _scan, height: 42, expand: true),
                const SizedBox(height: 10),
                Text('对方搜不到你时，让他在「手动连接 / 扫码连接」里连你', style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCell(LsColor ls, String value, String label, {bool highlight = false}) {
    Color bg = ls.surface;
    Color borderColor = ls.line;
    double borderWidth = 1;
    double radius = Ls.rMd;
    List<BoxShadow>? shadow;
    if (ls.isAurora) {
      bg = const Color(0xB8FFFFFF);
      borderColor = const Color(0xE6FFFFFF);
      borderWidth = 1.2;
      radius = 18;
      shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.10), blurRadius: 14, offset: const Offset(0, 4))];
    } else if (ls.isNeon) {
      bg = const Color(0xE60A1124);
      borderColor = ls.accent.withValues(alpha: 0.30);
      borderWidth = 1.2;
      radius = 8;
      shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, 4))];
    } else if (ls.isPixel) {
      bg = ls.surface;
      borderColor = LsColor.pixelInk;
      borderWidth = 2;
      radius = 3;
      shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(3, 3))];
    } else if (ls.isHolo) {
      bg = Colors.white;
      borderColor = LsColor.holoInk;
      borderWidth = 2;
      radius = 18;
      shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(3, 3))];
    }
    final Color valueColor;
    if (ls.isNeon) {
      valueColor = highlight ? LsColor.neonMagenta : LsColor.neonCyan;
    } else if (ls.isPixel) {
      valueColor = highlight ? LsColor.pixelRed : LsColor.pixelInk;
    } else if (ls.isHolo) {
      valueColor = highlight ? const Color(0xFFFF2E9A) : LsColor.holoInk;
    } else {
      valueColor = highlight ? ls.accent : ls.text;
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: shadow,
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: ls.isPixel ? 17 : 18,
              fontWeight: ls.isHolo ? FontWeight.w900 : FontWeight.w700,
              height: 1.15,
              fontFamily: ls.isNeon
                  ? 'monospace'
                  : ls.isPixel
                  ? kLsPixelFont
                  : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(color: ls.textDim, fontSize: 10.5)),
        ],
      ),
    );
  }

  Widget _nearbySection(BuildContext context, LsColor ls, List<Device> devices) {
    if (devices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: LsEmpty(
          icon: Icons.wifi_find_rounded,
          title: lsT(context, '正在寻找同一局域网的设备…', 'Looking for devices on your LAN…'),
          subtitle: lsT(
            context,
            '让对方的 LanShare 保持在前台；还搜不到，就用下面的「手动连接」或「扫码连接」。',
            'Keep LanShare open on the other device. If it still does not appear, use Manual connect or Scan QR.',
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LsSectionHeader(
          title: lsT(context, '附近设备 · ${devices.length}', 'Nearby devices · ${devices.length}'),
          action: lsT(context, '扫描', 'Scan'),
          onAction: _scan,
        ),
        ...devices.map((device) => _deviceRow(context, ls, device)),
      ],
    );
  }

  /// 单列宽卡：头像 + 名称/型号 + IP，右侧一个「发消息」小按钮
  Widget _deviceRow(BuildContext context, LsColor ls, Device device) {
    final channel = device.channels.whereType<HttpChannel>().firstOrNull;
    final host = channel?.host ?? device.ip ?? '';
    final subtitle = [
      _typeLabel(device),
      if (host.isNotEmpty) host,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(Ls.pagePad, 0, Ls.pagePad, 8),
      child: LsCard(
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        onTap: () {
          final peer = ChatStore.instance.ensurePeer(
            device.fingerprint,
            alias: device.alias,
            model: device.deviceModel,
          );
          _open(peer, device);
        },
        child: Row(
          children: [
            LsAvatar(name: device.alias, fingerprint: device.fingerprint, size: 44, online: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          device.alias,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ls.text, fontSize: 14.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        device.deviceType == DeviceType.mobile ? Icons.smartphone_rounded : Icons.computer_rounded,
                        size: 14,
                        color: ls.textDim,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ls.textDim, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () {
                final peer = ChatStore.instance.ensurePeer(
                  device.fingerprint,
                  alias: device.alias,
                  model: device.deviceModel,
                );
                _open(peer, device);
              },
              behavior: HitTestBehavior.opaque,
              child: _msgButton(ls),
            ),
          ],
        ),
      ),
    );
  }

  Widget _msgButton(LsColor ls) {
    Color bg = ls.accentSoft;
    Color fg = ls.accent;
    double radius = 999;
    Color? borderColor;
    double borderWidth = 1;
    List<BoxShadow>? shadow;
    if (ls.isAurora) {
      bg = const Color(0xD9FFFFFF);
      borderColor = Colors.white;
      radius = 999;
    } else if (ls.isNeon) {
      bg = LsColor.neonCyan.withValues(alpha: 0.10);
      fg = LsColor.neonCyan;
      borderColor = LsColor.neonCyan.withValues(alpha: 0.50);
      borderWidth = 1.2;
      radius = 4;
    } else if (ls.isPixel) {
      bg = LsColor.pixelBlue;
      fg = Colors.white;
      borderColor = LsColor.pixelInk;
      borderWidth = 2;
      radius = 2;
      shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2, 2))];
    } else if (ls.isHolo) {
      bg = Colors.white;
      fg = LsColor.holoInk;
      borderColor = LsColor.holoInk;
      borderWidth = 1.8;
      shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(1.5, 1.5))];
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: borderColor == null ? null : Border.all(color: borderColor, width: borderWidth),
        boxShadow: shadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.chat_bubble_outline_rounded, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            lsT(context, '发消息', 'Message'),
            style: TextStyle(color: fg, fontSize: ls.isPixel ? 11 : 11.5, fontWeight: ls.isPixel || ls.isHolo ? FontWeight.w800 : FontWeight.w600),
          ),
        ],
      ),
    );
  }

  String _typeLabel(Device device) {
    switch (device.deviceType) {
      case DeviceType.mobile:
        return device.deviceModel ?? '手机';
      case DeviceType.desktop:
        return device.deviceModel ?? '电脑';
      case DeviceType.web:
        return '网页';
      case DeviceType.headless:
        return '无界面';
      case DeviceType.server:
        return '服务器';
    }
  }

  Widget _peerTile(LsColor ls, ChatPeer peer, Device? device) {
    final last = ChatStore.instance.lastMessageOf(peer.fingerprint);
    final preview = last == null
        ? '还没有消息'
        : last.kind == ChatMessageKind.text
        ? (last.text ?? '')
        : last.outgoing
        ? '📄 ${last.fileName ?? '文件'}'
        : last.status == ChatMessageStatus.sending
        ? '📥 正在接收 ${last.fileName ?? '文件'}'
        : last.status == ChatMessageStatus.failed
        ? '⚠️ 未接收 ${last.fileName ?? '文件'}'
        : '📄 ${last.fileName ?? '文件'}';
    final online = device?.channels.whereType<HttpChannel>().any((c) => c.outbound == ChannelOutbound.reachable) ?? false;

    return Padding(
      padding: const EdgeInsets.fromLTRB(Ls.pagePad, 0, Ls.pagePad, 8),
      child: LsCard(
        padding: const EdgeInsets.all(12),
        onTap: () => _open(peer, device),
        child: Row(
          children: [
            LsAvatar(name: peer.alias, fingerprint: peer.fingerprint, size: 42, online: online),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          peer.alias,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ls.text, fontSize: 14.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(_relTime(peer.lastTime), style: TextStyle(color: ls.textDim, fontSize: 10.5)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ls.textDim, fontSize: 12.5),
                        ),
                      ),
                      if (peer.unread)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _relTime(DateTime t) {
    final now = DateTime.now();
    final diff = now.difference(t);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
    if (now.year == t.year && now.month == t.month && now.day == t.day) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    return '${t.month}/${t.day}';
  }
}

/// 扫描面板：打开即开始扫描，实时显示进度与新发现的设备
class _ScanPanel extends StatefulWidget {
  const _ScanPanel();

  @override
  State<_ScanPanel> createState() => _ScanPanelState();
}

class _ScanPanelState extends State<_ScanPanel> with Refena, WidgetsBindingObserver {
  bool _running = true;
  int _found = 0;
  int _scanned = 0;
  int _total = 0;
  int _elapsedMs = 0;
  Timer? _ticker;
  final _sw = Stopwatch();
  bool _foreground = true;

  static bool _isForeground(AppLifecycleState? state) => state == null || state == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _isForeground(state);
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (!foreground) {
      _ticker?.cancel();
      _ticker = null;
    } else if (mounted && _running) {
      _armTicker();
    }
  }

  void _armTicker() {
    _ticker?.cancel();
    if (!_foreground || !mounted || !_running) return;
    _ticker = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (mounted && _foreground) setState(() => _elapsedMs = _sw.elapsedMilliseconds);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (!mounted) return;
    setState(() {
      _running = true;
      _scanned = 0;
      _total = 0;
      _elapsedMs = 0;
    });
    _sw
      ..reset()
      ..start();
    _armTicker();
    context.redux(nearbyDevicesProvider).dispatch(ClearFoundDevicesAction());

    final settings = context.read(settingsProvider);
    final localIp = context.read(localIpProvider).localIps.firstOrNull ?? '';
    final port = settings.port;
    // 组播 + 原生扫描先发出去，下面的 TCP 探测只负责「看得见的进度」
    final native = context.global.dispatchAsync(StartSmartScan()).catchError((Object e) => debugPrint('LanShare scan failed: $e'));
    final prefix = _prefixOf(localIp);
    await Future.wait([
      native,
      if (prefix != null) _probe(prefix, port),
    ]);
    if (!mounted) return;
    _ticker?.cancel();
    _ticker = null;
    setState(() {
      _running = false;
      _elapsedMs = _sw.elapsedMilliseconds;
    });
  }

  /// 192.168.1.7 -> 192.168.1.
  String? _prefixOf(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}.';
  }

  /// Dart 侧对自己的 /24 做 TCP 连接探测：只为了给出「已探测 N/254 + 百分比」，
  /// 真正的设备登记还是走原生的组播/register。
  Future<void> _probe(String prefix, int port) async {
    const hosts = 254;
    if (mounted) setState(() => _total += hosts);
    var next = 1;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i > hosts) return;
        try {
          final socket = await Socket.connect(
            '$prefix$i',
            port,
            timeout: const Duration(milliseconds: 400),
          );
          socket.destroy();
        } catch (_) {
          // 大多数地址本来就没人，超时属于正常结果
        }
        if (!mounted) return;
        setState(() => _scanned++);
      }
    }

    await Future.wait(List.generate(32, (_) => worker()));
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final state = context.watch(nearbyDevicesProvider);
    final devices = state.allDevices.values
        .where((d) => d.channels.whereType<HttpChannel>().any((c) => c.outbound == ChannelOutbound.reachable))
        .toList();
    if (devices.length != _found) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _found = devices.length);
      });
    }

    final pct = _total == 0 ? 0.0 : (_scanned / _total).clamp(0.0, 1.0);
    final secs = (_elapsedMs / 1000).toStringAsFixed(1);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(_running ? Icons.radar_rounded : Icons.check_circle_rounded, size: 18, color: _running ? ls.accent : const Color(0xFF22C55E)),
                  const SizedBox(width: 8),
                  Text(
                    _running ? '正在扫描局域网…' : '扫描完成',
                    style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  LsChip(label: '${devices.length} 台', color: devices.isEmpty ? ls.textDim : const Color(0xFF22C55E)),
                ],
              ),
              const SizedBox(height: 12),
              // 大号百分比：跨网段扫描的等待感全在这个数字上
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(
                    width: 152,
                    child: LsBigValue(
                      value: '${(pct * 100).round()}%',
                      caption: '已探测 $_scanned / ${_total == 0 ? 254 : _total}',
                      fontSize: 30,
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '已用时 $secs s',
                      style: TextStyle(color: ls.textDim, fontSize: 11.5, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LsProgress(value: _running ? pct : 1, height: 6),
              const SizedBox(height: 10),
              Text(
                _running ? '组播发现 + 本机 /24 逐个 TCP 探测并行进行，扫到的设备会立刻出现在下面。' : '没扫到设备？确认双方在同一 Wi-Fi、且对方的接收服务开着；也可以用手动连接填 IP。',
                style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (devices.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: devices.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final d = devices[i];
                return LsCard(
                  padding: const EdgeInsets.all(12),
                  onTap: () {
                    final peer = ChatStore.instance.ensurePeer(d.fingerprint, alias: d.alias, model: d.deviceModel);
                    Navigator.of(context).pop();
                    context.push(() => LinsendChatPage(device: d, peer: peer));
                  },
                  child: Row(
                    children: [
                      LsAvatar(name: d.alias, fingerprint: d.fingerprint, size: 36),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              d.alias,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${d.channels.whereType<HttpChannel>().firstOrNull?.host ?? d.ip ?? ''}:${d.port}',
                              style: TextStyle(color: ls.textDim, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      const LsChip(label: '在线', color: Color(0xFF22C55E)),
                    ],
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: LsButton(
                label: '重新扫描',
                variant: LsButtonVariant.ghost,
                icon: Icons.refresh_rounded,
                onPressed: _running ? null : _start,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LsButton(
                label: '完成',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 霓虹 HUD 面板四角括号
class _HudCornerPainter extends CustomPainter {
  final Color color;

  const _HudCornerPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.square;
    const l = 12.0;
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
  bool shouldRepaint(covariant _HudCornerPainter oldDelegate) => oldDelegate.color != color;
}
