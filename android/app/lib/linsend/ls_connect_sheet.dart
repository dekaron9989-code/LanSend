import 'dart:async';

import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/last_devices.provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/rust/api/model.dart';
import 'package:localsend_isolates/util/rust.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// 手动连接：IP 与端口分开填写（端口默认沿用本机端口，即 53317）。
/// 依次尝试 https / http 两种协议，任一成功即返回 [Device]。
class LsConnectSheet extends StatefulWidget {
  const LsConnectSheet({super.key});

  @override
  State<LsConnectSheet> createState() => _LsConnectSheetState();
}

class _LsConnectSheetState extends State<LsConnectSheet> with Refena {
  final _ip = TextEditingController();
  late final _port = TextEditingController(text: '${ref.read(settingsProvider).port}');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ip.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ip = _ip.text.trim();
    final port = int.tryParse(_port.text.trim());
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
    });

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
        final device = response.toDevice(ip, port, https);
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          const SizedBox(height: 8),
          Text(
            '默认端口 53317。软件会先试加密传输（https），失败再退回 http。',
            style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.4),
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
    );
  }
}
