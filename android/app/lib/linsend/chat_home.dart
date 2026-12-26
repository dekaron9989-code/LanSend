import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/chat_page.dart';
import 'package:localsend_app/linsend/chat_store.dart';
import 'package:localsend_app/linsend/ls_connect_sheet.dart';
import 'package:localsend_app/linsend/ls_share_provider.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/scan_facade.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

/// LanSend 会话首页：附近设备 + 最近会话（聊天式入口）
class LinsendChatHome extends StatefulWidget {
  const LinsendChatHome({super.key});

  @override
  State<LinsendChatHome> createState() => _LinsendChatHomeState();
}

class _LinsendChatHomeState extends State<LinsendChatHome> {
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
    final peer = ChatStore.instance.ensurePeer(
      device.fingerprint,
      alias: device.alias,
      model: device.deviceModel,
    );
    await context.push(() => LinsendChatPage(device: device, peer: peer));
  }

  Future<void> _open(ChatPeer peer, Device? device) async {
    final pending = context.ref.read(lsPendingShareProvider);
    if (pending.isNotEmpty) {
      context.ref.notifier(lsPendingShareProvider).setState((_) => const []);
    }
    await context.push(() => LinsendChatPage(device: device, peer: peer, sharedFiles: pending));
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final alias = context.ref.watch(settingsProvider.select((s) => s.alias));
    final devicesState = context.ref.watch(nearbyDevicesProvider);
    final devices = devicesState.allDevices.values
        .where((d) => d.channels.whereType<HttpChannel>().any((c) => c.outbound == ChannelOutbound.reachable))
        .toList()
      ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));

    return AnimatedBuilder(
      animation: ChatStore.instance,
      builder: (context, _) {
        final peers = ChatStore.instance.sortedPeers;
        return Container(
          color: ls.bg,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _header(context, ls, alias),
              _shareBanner(context, ls),
              _nearbySection(context, ls, devices),
              if (peers.isNotEmpty) ...[
                LsSectionHeader(title: '最近会话 · ${peers.length}'),
                ...peers.map((peer) {
                  final device = context
                      .read(nearbyDevicesProvider)
                      .allDevices
                      .values
                      .firstWhereOrNull((d) => d.fingerprint == peer.fingerprint);
                  return _peerTile(ls, peer, device);
                }),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: LsEmpty(
                    icon: Icons.forum_outlined,
                    title: '还没有会话',
                    subtitle: '点上面的设备开始聊天，或用手动连接输入对方 IP。\n收发文件与文字都在同一个会话里。',
                  ),
                ),
              const SizedBox(height: Ls.navSpace),
            ],
          ),
        );
      },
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

  Widget _header(BuildContext context, LsColor ls, String alias) {    return Padding(
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 12,
        left: Ls.pagePad,
        right: Ls.pagePad,
        bottom: 4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: Ls.primaryGradient,
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: [
                    BoxShadow(color: ls.bubbleOut.first.withValues(alpha: 0.32), blurRadius: 16, offset: const Offset(0, 6)),
                  ],
                ),
                child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 23),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'LanSend',
                    style: TextStyle(color: ls.text, fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 0.2, height: 1.1),
                  ),
                  const SizedBox(height: 2),
                  Text('局域网直传 · 无需账号', style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.2)),
                ],
              ),
              const Spacer(),
              LsIconButton(icon: Icons.radar_rounded, busy: _scanning, onPressed: _scan),
              const SizedBox(width: 8),
              LsIconButton(icon: Icons.add_link_rounded, onPressed: _manualConnect),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '我是「$alias」 · 同一局域网即可互传，文字和文件都走同一个会话',
            style: TextStyle(color: ls.textDim, fontSize: 12, height: 1.35),
          ),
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
          title: '正在寻找同一局域网的设备…',
          subtitle: '让对方的 LanSend / LocalSend 保持在前台，或点右上角雷达立即扫描。',
          actionLabel: '立即扫描',
          onAction: _scan,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LsSectionHeader(title: '附近设备 · ${devices.length}', action: '扫描', onAction: _scan),
        // 双列卡片：一屏能看到 4 台，比横滑一排更容易扫视
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 118,
            ),
            itemCount: devices.length,
            itemBuilder: (context, index) {
              final device = devices[index];
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  final peer = ChatStore.instance.ensurePeer(
                    device.fingerprint,
                    alias: device.alias,
                    model: device.deviceModel,
                  );
                  _open(peer, device);
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                  decoration: BoxDecoration(
                    color: ls.surface,
                    borderRadius: BorderRadius.circular(Ls.rLg),
                    border: Border.all(color: ls.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          LsAvatar(name: device.alias, fingerprint: device.fingerprint, size: 38, online: true),
                          const Spacer(),
                          Icon(
                            device.deviceType == DeviceType.mobile ? Icons.smartphone_rounded : Icons.computer_rounded,
                            size: 16,
                            color: ls.textDim,
                          ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        device.alias,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _typeLabel(device),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: ls.textDim, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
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

class _ScanPanelState extends State<_ScanPanel> with Refena {
  bool _running = true;
  int _found = 0;
  int _scanned = 0;
  int _total = 0;
  int _elapsedMs = 0;
  Timer? _ticker;
  final _sw = Stopwatch();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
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
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (!mounted) return;
      setState(() => _elapsedMs = _sw.elapsedMilliseconds);
    });
    context.redux(nearbyDevicesProvider).dispatch(ClearFoundDevicesAction());

    final settings = context.read(settingsProvider);
    final localIp = context.read(localIpProvider).localIps.firstOrNull ?? '';
    final port = settings.port;
    // 组播 + 原生扫描先发出去，下面的 TCP 探测只负责「看得见的进度」
    final native = context.global
        .dispatchAsync(StartSmartScan())
        .catchError((Object e) => debugPrint('LanSend scan failed: $e'));
    final prefix = _prefixOf(localIp);
    await Future.wait([
      native,
      if (prefix != null) _probe(prefix, port),
    ]);
    if (!mounted) return;
    _ticker?.cancel();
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
                _running
                    ? '组播发现 + 本机 /24 逐个 TCP 探测并行进行，扫到的设备会立刻出现在下面。'
                    : '没扫到设备？确认双方在同一 Wi-Fi、且对方的接收服务开着；也可以用手动连接填 IP。',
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
                            Text(d.alias, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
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
