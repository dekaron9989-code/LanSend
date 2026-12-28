import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/multi_send_queue.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/provider/file_transfer_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return '${(bytes / 1073741824).toStringAsFixed(1)} GB';
  if (bytes >= 1024 * 1024) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}

/// Pick files once, choose multiple reachable devices, then hand each target
/// to the existing local-send engine through [MultiSendQueue].
class MultiSendPage extends StatefulWidget {
  const MultiSendPage({super.key});

  @override
  State<MultiSendPage> createState() => _MultiSendPageState();
}

class _MultiSendPageState extends State<MultiSendPage> with Refena {
  List<CrossFile> _files = const [];
  final Set<String> _targets = {};
  bool _picking = false;

  Future<void> _pickFiles() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      // Pick directly instead of PickFileAction: that legacy action cleans up
      // with Routerino.popUntilRoot(), which also dismissed this new page.
      final picked = await android_channel.pickFilesAndroid();
      if (picked == null || picked.isEmpty || !mounted) return;
      final converted = await Future.wait(picked.map(CrossFileConverters.convertFileInfo));
      if (mounted && converted.isNotEmpty) setState(() => _files = converted);
    } on PlatformException catch (e) {
      if (e.code != 'CANCELED' && mounted) showLsToast(context, '没有拿到文件：${e.message ?? e.code}', error: true);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _start(List<Device> devices) {
    final targets = devices.where((d) => _targets.contains(d.fingerprint)).toList();
    if (_files.isEmpty || targets.isEmpty) return;
    final sender = context.ref.notifier(sendProvider);
    unawaited(MultiSendQueue.instance.enqueue(sender: sender, targets: targets, files: _files));
    setState(() {
      _targets.clear();
      _files = const [];
    });
    context.push(() => const TaskCenterPage());
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final devices = context.ref
        .watch(nearbyDevicesProvider)
        .allDevices
        .values
        .where((d) => d.channels.whereType<HttpChannel>().any((c) => c.outbound == ChannelOutbound.reachable))
        .toList()
      ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));
    // Drop selections for devices that went offline.
    _targets.removeWhere((fp) => !devices.any((d) => d.fingerprint == fp));
    final totalBytes = _files.fold<int>(0, (sum, f) => sum + f.size);

    return Scaffold(
      backgroundColor: ls.bg,
      appBar: AppBar(
        backgroundColor: ls.bg,
        foregroundColor: ls.text,
        title: Text('一对多发送', style: TextStyle(color: ls.text, fontSize: 17, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: '任务中心',
            onPressed: () => context.push(() => const TaskCenterPage()),
            icon: Icon(Icons.list_alt_rounded, color: ls.text),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  _sectionTitle(ls, '1', '选择文件', _files.isEmpty ? '可以一次选择多个文件，先选文件再选设备' : '已选 ${_files.length} 个 · ${_formatBytes(totalBytes)}'),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: ls.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: ls.line)),
                    child: Column(
                      children: [
                        if (_files.isNotEmpty) ...[
                          for (final file in _files.take(4))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Icon(Icons.insert_drive_file_rounded, size: 18, color: ls.accent),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.text, fontSize: 13))),
                                  const SizedBox(width: 8),
                                  Text(file.size.asReadableFileSize, style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                                ],
                              ),
                            ),
                          if (_files.length > 4)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Align(alignment: Alignment.centerLeft, child: Text('还有 ${_files.length - 4} 个文件…', style: TextStyle(color: ls.textDim, fontSize: 11.5))),
                            ),
                        ],
                        LsButton(
                          label: _picking ? '正在选择…' : (_files.isEmpty ? '选择文件' : '重新选择文件'),
                          icon: Icons.attach_file_rounded,
                          variant: LsButtonVariant.soft,
                          expand: true,
                          loading: _picking,
                          onPressed: _picking ? null : _pickFiles,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _sectionTitle(ls, '2', '选择接收设备', devices.isEmpty ? '附近没有在线设备，请先返回首页手动连接或扫码' : '已选 ${_targets.length} / ${devices.length} 台，可多选'),
                  const SizedBox(height: 8),
                  if (devices.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(color: ls.surfaceAlt, borderRadius: BorderRadius.circular(16)),
                      child: Center(child: Text('暂无可达设备', style: TextStyle(color: ls.textDim, fontSize: 13))),
                    )
                  else
                    for (final device in devices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: ls.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: _targets.contains(device.fingerprint) ? ls.accent : ls.line, width: _targets.contains(device.fingerprint) ? 1.6 : 1),
                          ),
                          child: CheckboxListTile(
                            value: _targets.contains(device.fingerprint),
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _targets.add(device.fingerprint);
                              } else {
                                _targets.remove(device.fingerprint);
                              }
                            }),
                            activeColor: ls.accent,
                            checkColor: ls.isDark ? ls.isNeon ? Colors.black : ls.bubbleOutText : Colors.white,
                            title: Text(device.alias.isEmpty ? '未知设备' : device.alias, style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w600)),
                            subtitle: Text('${device.ip ?? ''} · ${device.deviceModel ?? '局域网设备'}', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                            secondary: CircleAvatar(backgroundColor: ls.accentSoft, child: Icon(Icons.smartphone_rounded, size: 19, color: ls.accent)),
                            controlAffinity: ListTileControlAffinity.trailing,
                          ),
                        ),
                      ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.paddingOf(context).bottom),
              decoration: BoxDecoration(color: ls.surface, border: Border(top: BorderSide(color: ls.line))),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _files.isEmpty ? '先选择要发送的文件' : _targets.isEmpty ? '再选择至少一台设备' : '${_files.length} 个文件 → ${_targets.length} 台设备',
                      style: TextStyle(color: ls.textDim, fontSize: 12),
                    ),
                  ),
                  LsButton(
                    label: _targets.isEmpty ? '发送' : '发送到 ${_targets.length} 台',
                    icon: Icons.send_rounded,
                    onPressed: _files.isEmpty || _targets.isEmpty ? null : () => _start(devices),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(LsColor ls, String step, String title, String hint) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: ls.accentSoft, shape: BoxShape.circle),
          child: Text(step, style: TextStyle(color: ls.accent, fontSize: 12, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(hint, style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.35)),
            ],
          ),
        ),
      ],
    );
  }
}

class TaskCenterPage extends StatelessWidget {
  const TaskCenterPage({super.key});

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    final sessions = context.ref.watch(sendProvider);
    final transfers = context.ref.watch(fileTransferProvider);
    return Scaffold(
      backgroundColor: ls.bg,
      appBar: AppBar(
        backgroundColor: ls.bg,
        foregroundColor: ls.text,
        title: Text('任务中心', style: TextStyle(color: ls.text, fontSize: 17, fontWeight: FontWeight.w700)),
        actions: [
          AnimatedBuilder(
            animation: MultiSendQueue.instance,
            builder: (_, __) {
              final hasFinished = MultiSendQueue.instance.tasks.any((t) => t.status == MultiSendStatus.done || t.status == MultiSendStatus.failed || t.status == MultiSendStatus.canceled);
              return IconButton(
                tooltip: '清除已结束任务',
                onPressed: hasFinished ? MultiSendQueue.instance.clearFinished : null,
                icon: Icon(Icons.cleaning_services_outlined, color: hasFinished ? ls.text : ls.textDim.withValues(alpha: 0.4)),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AnimatedBuilder(
          animation: MultiSendQueue.instance,
          builder: (context, _) {
            final tasks = MultiSendQueue.instance.tasks.reversed.toList();
            if (tasks.isEmpty) {
              return LsEmpty(
                icon: Icons.task_alt_rounded,
                title: '还没有群发任务',
                subtitle: '首页点「群发文件」，一次选择多台设备后，可在这里查看逐目标进度并重试失败项。',
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              itemCount: tasks.length,
              itemBuilder: (context, index) {
                final task = tasks[index];
                final progress = _progressOf(task, sessions, transfers);
                final status = _statusOf(task, progress, ls);
                final canCancel = task.status == MultiSendStatus.waiting || task.status == MultiSendStatus.sending;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                  decoration: BoxDecoration(color: ls.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: ls.line)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(backgroundColor: ls.accentSoft, child: Icon(Icons.smartphone_rounded, size: 19, color: ls.accent)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(task.targetAlias, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 2),
                                Text('${task.files.length} 个文件 · ${_formatBytes(task.totalBytes)}', style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                              ],
                            ),
                          ),
                          if (canCancel)
                            TextButton(onPressed: () => MultiSendQueue.instance.cancel(task.id), child: Text('取消', style: TextStyle(color: ls.textDim, fontSize: 12)))
                          else if (task.status == MultiSendStatus.failed)
                            TextButton(onPressed: () => MultiSendQueue.instance.retry(task.id), child: Text('重试', style: TextStyle(color: ls.accent, fontSize: 12, fontWeight: FontWeight.w700))),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (task.status == MultiSendStatus.sending)
                        Padding(
                          padding: const EdgeInsets.only(right: 6, bottom: 6),
                          child: LsProgress(value: progress, height: 5),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text(
                          status.$1,
                          style: TextStyle(color: status.$2, fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.35),
                        ),
                      ),
                      if (task.error != null && task.error!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(task.error!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.3)),
                        ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  static double _progressOf(MultiSendTask task, Map<String, SendSessionState> sessions, FileTransferNotifier transfers) {
    final sid = task.sessionId;
    if (sid == null) return 0;
    final session = sessions[sid];
    if (session == null) return task.status == MultiSendStatus.done ? 1 : 0;
    var total = 0;
    var done = 0.0;
    for (final entry in session.files.entries) {
      final size = entry.value.file.size;
      total += size;
      done += size * transfers.getProgress(sessionId: sid, fileId: entry.key);
    }
    if (total == 0) return 0;
    return (done / total).clamp(0.0, 1.0);
  }

  static (String, Color) _statusOf(MultiSendTask task, double progress, LsColor ls) {
    switch (task.status) {
      case MultiSendStatus.waiting:
        return ('排队中，等待前一个目标完成', ls.textDim);
      case MultiSendStatus.sending:
        return ('正在发送 ${(progress * 100).round()}%', ls.accent);
      case MultiSendStatus.done:
        return ('已发送', ls.isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D));
      case MultiSendStatus.failed:
        return ('发送失败', ls.isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626));
      case MultiSendStatus.canceled:
        return ('已取消', ls.textDim);
    }
  }
}
