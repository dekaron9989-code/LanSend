import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_help_page.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/provider/last_devices.provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// 连接诊断：接收页和设置页原本各自挂了一个「连接诊断」入口，
/// 点进去只是原版那段静态文字说明，没有任何检测能力。
/// 现在统一成这一个页面，逐项真检测：网络、服务、端口、加密、发现、连通性、存储、通知、后台保活。

class _DiagResult {
  final LsStepState state;
  final String detail;
  final String? actionLabel;
  final Future<void> Function()? onAction;

  const _DiagResult(this.state, this.detail, {this.actionLabel, this.onAction});
}

class LsDiagnosePage extends StatefulWidget {
  const LsDiagnosePage({super.key});

  @override
  State<LsDiagnosePage> createState() => _LsDiagnosePageState();
}

class _LsDiagnosePageState extends State<LsDiagnosePage> with Refena {
  static const _order = <(String, String, IconData)>[
    ('net', '本机网络', Icons.wifi_rounded),
    ('server', '接收服务', Icons.dns_rounded),
    ('port', '端口监听', Icons.settings_ethernet_rounded),
    ('https', '加密传输', Icons.lock_outline_rounded),
    ('discover', '设备发现（组播）', Icons.radar_rounded),
    ('peer', '最近设备连通性', Icons.link_rounded),
    ('storage', '保存目录可写', Icons.folder_outlined),
    ('notify', '通知权限', Icons.notifications_none_rounded),
    ('battery', '后台保活', Icons.battery_saver_rounded),
  ];

  final Map<String, _DiagResult> _results = {};
  bool _running = false;
  DateTime? _finishedAt;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  Future<void> _run() async {
    final token = ++_token;
    setState(() {
      _running = true;
      _results.clear();
      _finishedAt = null;
    });
    for (final (id, _, _) in _order) {
      _DiagResult r;
      try {
        r = await _check(id);
      } catch (e) {
        r = _DiagResult(LsStepState.fail, '检测出错：${_short('$e')}');
      }
      if (!mounted || token != _token) return;
      setState(() => _results[id] = r);
      await Future<void>.delayed(const Duration(milliseconds: 130));
    }
    if (!mounted || token != _token) return;
    setState(() {
      _running = false;
      _finishedAt = DateTime.now();
    });
  }

  Future<_DiagResult> _check(String id) async {
    switch (id) {
      case 'net':
        final ips = ref.read(localIpProvider).localIps;
        if (ips.isEmpty) {
          return const _DiagResult(
            LsStepState.fail,
            '没拿到局域网地址：确认已连上 Wi-Fi / 热点，并在系统设置里允许 LanShare 使用「本地网络 / 附近的设备」',
          );
        }
        var kind = '';
        try {
          final c = await Connectivity().checkConnectivity();
          if (c.contains(ConnectivityResult.wifi)) {
            kind = 'Wi-Fi';
          } else if (c.contains(ConnectivityResult.ethernet)) {
            kind = '有线';
          } else if (c.contains(ConnectivityResult.vpn)) {
            kind = 'VPN';
          } else if (c.contains(ConnectivityResult.mobile)) {
            kind = '移动网络';
          }
        } catch (_) {}
        final more = ips.length > 1 ? ' 等 ${ips.length} 个地址' : '';
        return _DiagResult(
          kind == '移动网络' ? LsStepState.warn : LsStepState.ok,
          kind == '移动网络'
              ? '当前像是移动网络（${ips.first}$more）：和对方不在同一个局域网时搜不到设备，请连同一个 Wi-Fi 或开热点'
              : '${kind.isEmpty ? '' : '$kind · '}${ips.first}$more',
        );

      case 'server':
        final s = ref.read(serverProvider);
        if (s == null) {
          return _DiagResult(
            LsStepState.fail,
            '接收服务没在运行：点右边重新拉起；仍失败就重启 App，或检查端口是否被占用',
            actionLabel: '重新启动',
            onAction: () async {
              await ref.notifier(serverProvider).ensureRunning();
            },
          );
        }
        return _DiagResult(LsStepState.ok, '${s.alias} · 端口 ${s.port} · ${s.https ? 'HTTPS' : 'HTTP'}');

      case 'port':
        final port = ref.read(serverProvider)?.port ?? ref.read(settingsProvider).port;
        try {
          final sock = await Socket.connect(
            InternetAddress.loopbackIPv4,
            port,
            timeout: const Duration(milliseconds: 800),
          );
          sock.destroy();
          return _DiagResult(LsStepState.ok, '127.0.0.1:$port 可以连通');
        } catch (_) {
          return _DiagResult(LsStepState.fail, '127.0.0.1:$port 连不上：服务可能刚重启，或端口被别的 App 占用');
        }

      case 'https':
        final https = ref.read(settingsProvider).https;
        return https
            ? const _DiagResult(LsStepState.ok, '已开启：连接时互换证书并校验指纹')
            : const _DiagResult(LsStepState.warn, '当前是 HTTP 明文：同一个 Wi-Fi 下能用，公共网络建议到设置里打开「加密传输（HTTPS）」');

      case 'discover':
        final devices = ref.read(nearbyDevicesProvider).allDevices.values.toList();
        final reachable = devices
            .where((d) => d.channels.whereType<HttpChannel>().any((c) => c.outbound == ChannelOutbound.reachable))
            .length;
        if (devices.isEmpty) {
          return const _DiagResult(
            LsStepState.warn,
            '暂时没发现同一局域网的设备：多为路由器开了 AP 隔离 / 访客网络；可改用手机热点，或让对方用「手动连接 / 扫码」连你',
          );
        }
        return _DiagResult(
          LsStepState.ok,
          '已发现 ${devices.length} 台设备${reachable > 0 ? '，其中 $reachable 台可直接收发' : ''}',
        );

      case 'peer':
        Device? dev;
        HttpChannel? ch;
        for (final d in ref.read(lastDevicesProvider)) {
          final c = d.channels.whereType<HttpChannel>().firstOrNull;
          if (c != null) {
            dev = d;
            ch = c;
            break;
          }
        }
        if (dev == null || ch == null) {
          return const _DiagResult(LsStepState.idle, '还没有连接过的设备：用「手动连接 / 扫码」连一台后，这里会抽检对方的连通性');
        }
        try {
          final sock = await Socket.connect(ch.host, ch.port, timeout: const Duration(milliseconds: 900));
          sock.destroy();
          return _DiagResult(LsStepState.ok, '「${dev.alias}」${ch.host}:${ch.port} 可以连上');
        } catch (_) {
          return _DiagResult(
            LsStepState.warn,
            '「${dev.alias}」${ch.host}:${ch.port} 现在连不上：对方可能已离线、换了网络，或没打开接收',
          );
        }

      case 'storage':
        final dest = ref.read(settingsProvider).destination;
        if (dest != null && dest.startsWith('content://')) {
          return const _DiagResult(LsStepState.ok, '自定义目录已通过系统文件选择器授权，接收时会直接写入');
        }
        final dir = dest ?? await getDefaultDestinationDirectory();
        try {
          final d = Directory(dir);
          if (!await d.exists()) await d.create(recursive: true);
          final probe = File('$dir/.lanshare_probe');
          await probe.writeAsString('ok', flush: true);
          await probe.delete();
          return _DiagResult(LsStepState.ok, '${dest == null ? '默认' : '自定义'}目录可写：$dir');
        } catch (_) {
          return _DiagResult(
            LsStepState.fail,
            '目录不可写：$dir —— 到「设置 → 存储位置」重新选一个可用的文件夹',
          );
        }

      case 'notify':
        final st = await Permission.notification.status;
        if (st.isGranted || st.isLimited) {
          return const _DiagResult(LsStepState.ok, '已允许通知：收到内容或后台接收时有提醒');
        }
        if (st.isPermanentlyDenied) {
          return _DiagResult(
            LsStepState.warn,
            '通知权限被永久拒绝：只能到系统设置里手动打开',
            actionLabel: '去系统设置',
            onAction: () async {
              await openAppSettings();
            },
          );
        }
        return _DiagResult(
          LsStepState.warn,
          '未允许通知：可能错过对方发来的接收确认',
          actionLabel: '允许通知',
          onAction: () async {
            await Permission.notification.request();
          },
        );

      case 'battery':
        final st = await Permission.ignoreBatteryOptimizations.status;
        if (st.isGranted) {
          return const _DiagResult(LsStepState.ok, '已忽略电池优化：切到后台也能稳定接收');
        }
        return _DiagResult(
          LsStepState.warn,
          '系统可能在后台限制 LanShare：把电池优化设为「不限制」后，锁屏 / 后台接收更稳',
          actionLabel: '设为不限制',
          onAction: () async {
            await Permission.ignoreBatteryOptimizations.request();
          },
        );

      default:
        return const _DiagResult(LsStepState.idle, '');
    }
  }

  static String _short(String raw) {
    final s = raw.replaceAll('\n', ' ');
    return s.length > 100 ? '${s.substring(0, 100)}…' : s;
  }

  int _count(LsStepState s) => _results.values.where((r) => r.state == s).length;

  String _summaryTitle() {
    if (_results.isEmpty) return '准备检测';
    if (_running) return '正在检测…';
    final fail = _count(LsStepState.fail);
    final warn = _count(LsStepState.warn);
    final ok = _count(LsStepState.ok);
    if (fail > 0) return '发现 $fail 个问题需要处理';
    if (warn > 0) return '基本正常，有 $warn 条建议';
    return '全部通过 · $ok 项正常';
  }

  Color _summaryColor(LsColor ls) {
    if (_running || _results.isEmpty) return ls.textDim;
    if (_count(LsStepState.fail) > 0) return const Color(0xFFEF4444);
    if (_count(LsStepState.warn) > 0) return const Color(0xFFF59E0B);
    return const Color(0xFF22C55E);
  }

  IconData _summaryIcon() {
    if (_running || _results.isEmpty) return Icons.health_and_safety_outlined;
    if (_count(LsStepState.fail) > 0) return Icons.error_outline_rounded;
    if (_count(LsStepState.warn) > 0) return Icons.info_outline_rounded;
    return Icons.verified_rounded;
  }

  String _reportText() {
    final settings = ref.read(settingsProvider);
    final now = _finishedAt ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final b = StringBuffer()
      ..writeln('LanShare 连接诊断报告')
      ..writeln('时间：${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}:${two(now.second)}')
      ..writeln('版本：${LsHelpPage.appVersion} · 本机：${settings.alias} · 端口：${settings.port} · ${settings.https ? 'HTTPS' : 'HTTP'}');
    var i = 0;
    for (final (id, title, _) in _order) {
      final r = _results[id];
      final flag = switch (r?.state) {
        LsStepState.ok => '通过',
        LsStepState.warn => '建议',
        LsStepState.fail => '异常',
        LsStepState.idle => '跳过',
        null => '未检',
      };
      b.writeln('${++i}. $title：$flag — ${r?.detail ?? '—'}');
    }
    return b.toString();
  }

  Future<void> _copyReport() async {
    await Clipboard.setData(ClipboardData(text: _reportText()));
    if (mounted) showLsToast(context, '诊断报告已复制');
  }

  Future<void> _runAction(_DiagResult r) async {
    final fn = r.onAction;
    if (fn == null) return;
    try {
      await fn();
    } catch (_) {}
    if (!mounted) return;
    await _run();
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final total = _order.length;
    final done = _results.length;
    final color = _summaryColor(ls);
    return Scaffold(
      backgroundColor: ls.isFx ? Colors.transparent : ls.bg,
      body: LsBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Ls.pagePad, 8, Ls.pagePad, 4),
                child: Row(
                  children: [
                    LsIconButton(icon: Icons.arrow_back_rounded, semanticLabel: '返回', onPressed: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('连接诊断', style: TextStyle(color: ls.text, fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                    LsChip(label: _running ? '检测中 $done/$total' : '本机检测', color: ls.accent),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 28),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Ls.pagePad, 8, Ls.pagePad, 0),
                      child: LsCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(ls.isPixel ? 3 : 13),
                                  ),
                                  child: Icon(_summaryIcon(), color: color, size: 23),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(_summaryTitle(), style: TextStyle(color: ls.text, fontSize: 15, fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 3),
                                      Text(
                                        _finishedAt == null
                                            ? '只在本机检测，不联网、不上传任何数据'
                                            : '检测完成 · ${_finishedAt!.hour.toString().padLeft(2, '0')}:${_finishedAt!.minute.toString().padLeft(2, '0')}:${_finishedAt!.second.toString().padLeft(2, '0')} · 仅本机检测',
                                        style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.35),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            LsProgress(value: total == 0 ? 0 : done / total),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                _statDot(const Color(0xFF22C55E), '通过 ${_count(LsStepState.ok)}'),
                                const SizedBox(width: 12),
                                _statDot(const Color(0xFFF59E0B), '建议 ${_count(LsStepState.warn)}'),
                                const SizedBox(width: 12),
                                _statDot(const Color(0xFFEF4444), '异常 ${_count(LsStepState.fail)}'),
                                const Spacer(),
                                Text('共 $total 项', style: TextStyle(color: ls.textDim, fontSize: 11)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const LsSectionHeader(title: '检测项'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
                      child: LsCard(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          children: [
                            for (final (i, item) in _order.indexed) ...[
                              if (i > 0) Divider(height: 1, color: ls.line.withValues(alpha: 0.6)),
                              _row(ls, item.$1, item.$2, item.$3),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const LsSectionHeader(title: '操作'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Ls.pagePad),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: LsButton(
                                  label: _results.isEmpty ? '开始检测' : '重新检测',
                                  icon: Icons.refresh_rounded,
                                  loading: _running,
                                  expand: true,
                                  onPressed: _running ? null : _run,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: LsButton(
                                  label: '复制报告',
                                  icon: Icons.copy_rounded,
                                  variant: LsButtonVariant.ghost,
                                  expand: true,
                                  onPressed: _results.isEmpty ? null : _copyReport,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '诊断项说明：收到不到文件时，优先看「异常」与带橙色的建议项；点击建议右侧按钮可直接处理权限或后台保活。',
                            style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.45),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statDot(Color color, String label) {
    final ls = LsColor.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(color: ls.textDim, fontSize: 11.5)),
      ],
    );
  }

  Widget _row(LsColor ls, String id, String title, IconData icon) {
    final r = _results[id];
    final state = r?.state ?? LsStepState.idle;
    final pending = r == null && _running;
    final stateColor = switch (state) {
      LsStepState.ok => const Color(0xFF22C55E),
      LsStepState.warn => const Color(0xFFF59E0B),
      LsStepState.fail => const Color(0xFFEF4444),
      LsStepState.idle => ls.textDim,
    };
    final stateIcon = switch (state) {
      LsStepState.ok => Icons.check_circle_rounded,
      LsStepState.warn => Icons.error_rounded,
      LsStepState.fail => Icons.cancel_rounded,
      LsStepState.idle => Icons.circle_outlined,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: ls.accentSoft,
              borderRadius: BorderRadius.circular(ls.isPixel ? 2 : 9),
            ),
            child: Icon(icon, size: 16, color: state == LsStepState.idle ? ls.textDim : ls.accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: TextStyle(color: ls.text, fontSize: 13, fontWeight: FontWeight.w600))),
                    if (pending)
                      SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: ls.accent))
                    else
                      Icon(stateIcon, size: 16, color: stateColor),
                  ],
                ),
                if (r != null) ...[
                  const SizedBox(height: 3),
                  Text(r.detail, style: TextStyle(color: state == LsStepState.idle ? ls.textDim : ls.textDim, fontSize: 11.5, height: 1.4)),
                  if (r.actionLabel != null && r.onAction != null) ...[
                    const SizedBox(height: 6),
                    GestureDetector(
                      onTap: _running ? null : () => _runAction(r),
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: ls.accentSoft,
                          borderRadius: BorderRadius.circular(ls.isPixel ? 2 : 999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.build_circle_outlined, size: 13, color: ls.accent),
                            const SizedBox(width: 5),
                            Text(r.actionLabel!, style: TextStyle(color: ls.accent, fontSize: 11.5, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
