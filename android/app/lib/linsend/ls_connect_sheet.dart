import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_qr_scan.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/last_devices.provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/rust/api/model.dart';
import 'package:localsend_isolates/util/rust.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// 手动连接：IP 与端口分开填写（端口默认沿用本机端口，即 53317）。
/// 依次尝试 https / http 两种协议，任一成功即返回 [Device]。
class LsConnectSheet extends StatefulWidget {
  /// 扫码识别出来的地址：预填后自动开始连接
  final String? initialHost;
  final int? initialPort;

  const LsConnectSheet({super.key, this.initialHost, this.initialPort});

  @override
  State<LsConnectSheet> createState() => _LsConnectSheetState();
}

class _LsConnectSheetState extends State<LsConnectSheet> with Refena {
  late final _ip = TextEditingController(text: widget.initialHost ?? '');
  late final _port = TextEditingController(text: '${widget.initialPort ?? ref.read(settingsProvider).port}');
  bool _busy = false;
  String? _error;
  String? _hint;

  // 四步诊断：本机网络 → 端口可达 → 协议握手 → 设备识别
  LsStepState _sLocal = LsStepState.idle;
  String? _dLocal;
  LsStepState _sTcp = LsStepState.idle;
  String? _dTcp;
  LsStepState _sHandshake = LsStepState.idle;
  String? _dHandshake;
  LsStepState _sDevice = LsStepState.idle;
  String? _dDevice;

  @override
  void initState() {
    super.initState();
    _checkLocal();
    if (widget.initialHost != null) {
      // 扫码进来的：等首帧布局完成就直接开始握手
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
  }

  @override
  void dispose() {
    _ip.dispose();
    _port.dispose();
    super.dispose();
  }

  /// 扫码：对准对方 App 里的二维码，识别出 IP 与端口后直接开始连接
  Future<void> _scan() async {
    final target = await Navigator.of(context).push<LsScanTarget>(
      MaterialPageRoute(builder: (_) => const LsQrScanPage()),
    );
    if (target == null || !mounted) return;
    setState(() {
      _ip.text = target.host;
      if (target.port != null) _port.text = '${target.port}';
      _error = null;
      _hint = '已从二维码识别：${target.display}';
    });
    await _submit();
  }

  void _checkLocal() {
    final ip = ref.read(localIpProvider).localIps.firstOrNull;
    if (!mounted) return;
    setState(() {
      _sLocal = ip == null ? LsStepState.warn : LsStepState.ok;
      _dLocal = ip == null ? '未取到本机 IP，确认已连上 Wi-Fi' : '本机 $ip';
    });
  }

  void _resetSteps() {
    _sTcp = LsStepState.idle;
    _dTcp = null;
    _sHandshake = LsStepState.idle;
    _dHandshake = null;
    _sDevice = LsStepState.idle;
    _dDevice = null;
  }

  Future<void> _submit() async {
    var ip = _ip.text.trim();
    var port = int.tryParse(_port.text.trim());
    // 兼容直接粘贴整段二维码内容：http://192.168.4.8:53317 / 192.168.4.8:53317
    if (ip.contains('://') || ip.contains('/') || ip.contains(':')) {
      final parsed = parseLsScanTarget(ip);
      if (parsed != null) {
        ip = parsed.host;
        if (parsed.port != null) port = parsed.port;
        _ip.text = ip;
        _port.text = '$port';
      }
    }
    if (ip.isEmpty) {
      setState(() => _error = '请先填写 IP 地址');
      return;
    }
    if (port == null || port <= 0 || port > 65535) {
      setState(() => _error = '端口需为 1 - 65535');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _resetSteps();
    });

    // 第二步：纯 TCP 探活，能把「网络不通」和「协议不对」分开
    try {
      final socket = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 900));
      socket.destroy();
      if (mounted) {
        setState(() {
          _sTcp = LsStepState.ok;
          _dTcp = '$ip:$port 端口已开放';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _sTcp = LsStepState.fail;
          _dTcp = '$ip:$port 连不上：不在同一网络 / 端口不对 / 对方没开接收';
        });
      }
      if (mounted) setState(() => _busy = false);
      return;
    }

    // 第三步：注册握手，https 失败自动退回 http
    final payload = ref.read(deviceFullInfoProvider).toRegisterDto();
    final http = ref.read(httpProvider);
    String? lastError;
    for (final https in [true, false]) {
      try {
        final response = await http.discovery.register(
          protocol: https ? ProtocolType.https : ProtocolType.http,
          ip: ip,
          port: port,
          payload: payload,
        );
        if (!mounted) return;
        // register() just succeeded over this exact channel, so it is reachable
        // outbound. The default `untested` made a valid manual connection look offline.
        final device = response.toDevice(ip, port, https).copyWith(
          channels: [
            HttpChannel(
              host: ip,
              port: port,
              https: https,
              outbound: ChannelOutbound.reachable,
              inbound: DateTime.now(),
            ),
          ],
        );
        setState(() {
          _sHandshake = https ? LsStepState.ok : LsStepState.warn;
          _dHandshake = https ? 'HTTPS 加密通道建立成功' : 'HTTPS 失败，已退回 HTTP（明文）';
          _sDevice = LsStepState.ok;
          _dDevice = '识别为「${device.alias}」· ${device.deviceModel}';
        });
        ref.redux(lastDevicesProvider).dispatch(AddLastDeviceAction(device));
        Navigator.of(context).pop(device);
        return;
      } catch (e) {
        lastError = e.toString();
      }
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _sHandshake = LsStepState.fail;
      _dHandshake = '两种协议都没握手成功：${_short(lastError)}';
      _sDevice = LsStepState.idle;
      _error = '连接失败：${_short(lastError)}';
    });
  }

  static String _short(String? raw) {
    if (raw == null) return '未知错误';
    final s = raw.replaceAll('\n', ' ');
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    // The shared bottom sheet already applies the keyboard inset. Adding it a
    // second time pushed the connect button off-screen; allow scrolling instead.
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LsButton(
            label: '扫码连接 · 对准对方二维码',
            icon: Icons.qr_code_scanner_rounded,
            variant: LsButtonVariant.soft,
            expand: true,
            height: 44,
            onPressed: _busy ? null : _scan,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Container(height: 1, color: ls.line)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('或手动填写', style: TextStyle(color: ls.textDim, fontSize: 11)),
              ),
              Expanded(child: Container(height: 1, color: ls.line)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('目标 IP 地址', style: TextStyle(color: ls.textDim, fontSize: 12, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 6),
                    LsField(
                      controller: _ip,
                      hint: '192.168.1.23',
                      icon: Icons.lan_outlined,
                      keyboardType: TextInputType.text,
                      enabled: !_busy,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 110,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('端口', style: TextStyle(color: ls.textDim, fontSize: 12, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 6),
                    LsField(
                      controller: _port,
                      hint: '53317',
                      keyboardType: TextInputType.number,
                      enabled: !_busy,
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_hint != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.qr_code_2_rounded, size: 14, color: ls.accent),
                const SizedBox(width: 6),
                Expanded(child: Text(_hint!, style: TextStyle(color: ls.accent, fontSize: 11.5, fontWeight: FontWeight.w600))),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            '默认端口 53317。软件会先试加密传输（https），失败再退回 http。',
            style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: ls.surfaceAlt,
              borderRadius: BorderRadius.circular(Ls.rMd),
              border: Border.all(color: ls.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LsStepRow(label: '本机网络', detail: _dLocal, state: _sLocal),
                LsStepRow(label: '目标端口可达', detail: _dTcp, state: _sTcp),
                LsStepRow(label: '协议握手（HTTPS 优先）', detail: _dHandshake, state: _sHandshake),
                LsStepRow(label: '设备识别', detail: _dDevice, state: _sDevice),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFFF4D4F).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(Ls.rSm),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 16, color: Color(0xFFFF4D4F)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFFF4D4F), fontSize: 11.5, height: 1.4)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: LsButton(
                  label: '取消',
                  variant: LsButtonVariant.ghost,
                  onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LsButton(
                  label: '连接',
                  icon: Icons.bolt_rounded,
                  loading: _busy,
                  onPressed: _busy ? null : _submit,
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
