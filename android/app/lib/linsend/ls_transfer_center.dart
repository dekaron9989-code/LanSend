import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_receive_checkpoints.dart';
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

IconData _fileKindIcon(String name) {
  final lower = name.toLowerCase();
  final ext = lower.contains('.') ? lower.substring(lower.lastIndexOf('.') + 1) : '';
  if (['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp', 'heic'].contains(ext)) return Icons.image_outlined;
  if (['mp4', 'mkv', 'mov', 'avi', 'webm', '3gp'].contains(ext)) return Icons.movie_outlined;
  if (['mp3', 'wav', 'flac', 'aac', 'ogg', 'm4a'].contains(ext)) return Icons.audio_file_outlined;
  if (ext == 'pdf') return Icons.picture_as_pdf_outlined;
  if (['zip', 'rar', '7z', 'tar', 'gz'].contains(ext)) return Icons.folder_zip_outlined;
  if (['apk', 'aab'].contains(ext)) return Icons.android_rounded;
  if (['txt', 'md', 'log', 'csv', 'json', 'xml', 'yaml', 'yml'].contains(ext)) return Icons.description_outlined;
  if (['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx'].contains(ext)) return Icons.article_outlined;
  return Icons.insert_drive_file_outlined;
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
      if (e.code != 'CANCELED' && mounted) {
        showLsToast(context, lsT(context, '没有拿到文件：${e.message ?? e.code}', 'Could not get files: ${e.message ?? e.code}'), error: true);
      }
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
    final devices =
        context.ref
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
        title: Text(
          lsT(context, '一对多发送', 'Send to multiple devices'),
          style: TextStyle(color: ls.text, fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: lsT(context, '任务中心', 'Task center'),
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
                  _sectionTitle(
                    ls,
                    '1',
                    lsT(context, '选择文件', 'Choose files'),
                    _files.isEmpty
                        ? lsT(context, '可以一次选择多个文件，先选文件再选设备', 'Pick one or more files, then choose where to send them')
                        : lsT(
                            context,
                            '已选 ${_files.length} 个 · ${_formatBytes(totalBytes)}',
                            '${_files.length} selected · ${_formatBytes(totalBytes)}',
                          ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ls.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: ls.line),
                    ),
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
                                  Expanded(
                                    child: Text(
                                      file.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: ls.text, fontSize: 13),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(file.size.asReadableFileSize, style: TextStyle(color: ls.textDim, fontSize: 11.5)),
                                ],
                              ),
                            ),
                          if (_files.length > 4)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  lsT(context, '还有 ${_files.length - 4} 个文件…', 'and ${_files.length - 4} more files…'),
                                  style: TextStyle(color: ls.textDim, fontSize: 11.5),
                                ),
                              ),
                            ),
                        ],
                        LsButton(
                          label: _picking
                              ? lsT(context, '正在选择…', 'Choosing…')
                              : (_files.isEmpty ? lsT(context, '选择文件', 'Choose files') : lsT(context, '重新选择文件', 'Choose different files')),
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
                  _sectionTitle(
                    ls,
                    '2',
                    lsT(context, '选择接收设备', 'Choose recipients'),
                    devices.isEmpty
                        ? lsT(context, '附近没有在线设备，请先返回首页手动连接或扫码', 'No online devices nearby. Go back and connect manually or scan a QR code.')
                        : lsT(
                            context,
                            '已选 ${_targets.length} / ${devices.length} 台，可多选',
                            '${_targets.length} of ${devices.length} selected · multiple allowed',
                          ),
                  ),
                  const SizedBox(height: 8),
                  if (devices.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(color: ls.surfaceAlt, borderRadius: BorderRadius.circular(16)),
                      child: Center(
                        child: Text(lsT(context, '暂无可达设备', 'No reachable devices'), style: TextStyle(color: ls.textDim, fontSize: 13)),
                      ),
                    )
                  else
                    for (final device in devices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: ls.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: _targets.contains(device.fingerprint) ? ls.accent : ls.line,
                              width: _targets.contains(device.fingerprint) ? 1.6 : 1,
                            ),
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
                            checkColor: ls.isDark
                                ? ls.isNeon
                                      ? Colors.black
                                      : ls.bubbleOutText
                                : Colors.white,
                            title: Text(
                              device.alias.isEmpty ? lsT(context, '未知设备', 'Unknown device') : device.alias,
                              style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              '${device.ip ?? ''} · ${device.deviceModel ?? lsT(context, '局域网设备', 'LAN device')}',
                              style: TextStyle(color: ls.textDim, fontSize: 11.5),
                            ),
                            secondary: CircleAvatar(
                              backgroundColor: ls.accentSoft,
                              child: Icon(Icons.smartphone_rounded, size: 19, color: ls.accent),
                            ),
                            controlAffinity: ListTileControlAffinity.trailing,
                          ),
                        ),
                      ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.paddingOf(context).bottom),
              decoration: BoxDecoration(
                color: ls.surface,
                border: Border(top: BorderSide(color: ls.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _files.isEmpty
                          ? lsT(context, '先选择要发送的文件', 'Choose files to send first')
                          : _targets.isEmpty
                          ? lsT(context, '再选择至少一台设备', 'Then choose at least one device')
                          : lsT(context, '${_files.length} 个文件 → ${_targets.length} 台设备', '${_files.length} files → ${_targets.length} devices'),
                      style: TextStyle(color: ls.textDim, fontSize: 12),
                    ),
                  ),
                  LsButton(
                    label: _targets.isEmpty ? lsT(context, '发送', 'Send') : lsT(context, '发送到 ${_targets.length} 台', 'Send to ${_targets.length}'),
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
          child: Text(
            step,
            style: TextStyle(color: ls.accent, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w700),
              ),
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
        title: Text(
          lsT(context, '任务中心', 'Task center'),
          style: TextStyle(color: ls.text, fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          PopupMenuButton<int>(
            tooltip: lsT(context, '同时发送数量', 'Concurrent sends'),
            initialValue: MultiSendQueue.instance.maxConcurrency,
            onSelected: MultiSendQueue.instance.setMaxConcurrency,
            icon: Icon(Icons.tune_rounded, color: ls.text),
            itemBuilder: (_) => [
              for (final n in [1, 2, 3])
                PopupMenuItem(
                  value: n,
                  child: Row(
                    children: [
                      Icon(
                        MultiSendQueue.instance.maxConcurrency == n ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        size: 18,
                        color: MultiSendQueue.instance.maxConcurrency == n ? ls.accent : ls.textDim,
                      ),
                      const SizedBox(width: 9),
                      Text(lsT(context, '同时发送到 $n 台', '$n target${n == 1 ? '' : 's'} at once'), style: TextStyle(color: ls.text, fontSize: 13)),
                    ],
                  ),
                ),
            ],
          ),
          AnimatedBuilder(
            animation: MultiSendQueue.instance,
            builder: (_, __) {
              final hasFinished = MultiSendQueue.instance.tasks.any(
                (t) =>
                    t.status == MultiSendStatus.done ||
                    t.status == MultiSendStatus.failed ||
                    t.status == MultiSendStatus.canceled ||
                    t.status == MultiSendStatus.interrupted,
              );
              return IconButton(
                tooltip: lsT(context, '清除已结束任务', 'Clear finished tasks'),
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
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                children: [
                  const ReceiveCheckpointsSection(),
                  const SizedBox(height: 12),
                  LsEmpty(
                    icon: Icons.task_alt_rounded,
                    title: lsT(context, '还没有群发任务', 'No broadcast tasks yet'),
                    subtitle: lsT(
                      context,
                      '首页点「群发文件」，一次选择多台设备后，可在这里查看逐目标进度并重试失败项。',
                      'Tap “Send to multiple devices” on Home, choose files and recipients, then track each target and retry failures here.',
                    ),
                  ),
                ],
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              itemCount: tasks.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) return const ReceiveCheckpointsSection();
                if (index == 1) return _taskSummary(context, ls, tasks);
                final task = tasks[index - 2];
                final progress = _progressOf(task, sessions, transfers);
                final status = _statusOf(context, task, progress, ls);
                final canCancel = task.status == MultiSendStatus.waiting || task.status == MultiSendStatus.sending;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                  decoration: BoxDecoration(
                    color: ls.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ls.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: ls.accentSoft,
                            child: Icon(Icons.smartphone_rounded, size: 19, color: ls.accent),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  task.targetAlias,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: ls.text, fontSize: 14, fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  lsT(
                                    context,
                                    '${task.fileCount} 个文件 · ${_formatBytes(task.totalBytes)}',
                                    '${task.fileCount} files · ${_formatBytes(task.totalBytes)}',
                                  ),
                                  style: TextStyle(color: ls.textDim, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          if (canCancel)
                            TextButton(
                              onPressed: () => MultiSendQueue.instance.cancel(task.id),
                              child: Text(lsT(context, '取消', 'Cancel'), style: TextStyle(color: ls.textDim, fontSize: 12)),
                            )
                          else if (task.status == MultiSendStatus.failed && !task.isHistory)
                            TextButton(
                              onPressed: () => MultiSendQueue.instance.retry(task.id),
                              child: Text(
                                lsT(context, '重试', 'Retry'),
                                style: TextStyle(color: ls.accent, fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                        ],
                      ),
                      if (task.fileNames.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(_fileKindIcon(task.fileNames.first), size: 15, color: ls.accent),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                '${task.fileNames.take(3).join(' · ')}${task.fileCount > 3 ? lsT(context, ' 等 ${task.fileCount} 个文件', ' +${task.fileCount - 3} more') : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.35),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (task.status == MultiSendStatus.sending)
                        Padding(
                          padding: const EdgeInsets.only(right: 6, bottom: 6),
                          child: LsProgress(value: progress, height: 5),
                        ),
                      if (task.status == MultiSendStatus.sending)
                        Padding(
                          padding: const EdgeInsets.only(right: 6, bottom: 6),
                          child: _TaskSpeedChart(task: task, sessions: sessions, transfers: transfers, ls: ls),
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
                          child: Text(
                            task.error!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: ls.textDim, fontSize: 11, height: 1.3),
                          ),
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

  static Widget _taskSummary(BuildContext context, LsColor ls, List<MultiSendTask> tasks) {
    int count(MultiSendStatus s) => tasks.where((t) => t.status == s).length;
    final active = count(MultiSendStatus.waiting) + count(MultiSendStatus.sending);
    final done = count(MultiSendStatus.done);
    final failed = count(MultiSendStatus.failed) + count(MultiSendStatus.interrupted);
    final canceled = count(MultiSendStatus.canceled);
    Widget metric(String value, String label, Color color) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(color: color, fontSize: 17, fontWeight: FontWeight.w800, height: 1.1),
          ),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(color: ls.textDim, fontSize: 10.5)),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: ls.surfaceAlt,
        borderRadius: BorderRadius.circular(ls.isPixel ? 4 : 15),
        border: Border.all(color: ls.line),
      ),
      child: Row(
        children: [
          metric('$active', lsT(context, '进行中', 'Active'), ls.accent),
          metric('$done', lsT(context, '已送达', 'Delivered'), ls.isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D)),
          metric('$failed', lsT(context, '失败/中断', 'Failed / interrupted'), ls.isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309)),
          if (canceled > 0) metric('$canceled', lsT(context, '已取消', 'Canceled'), ls.textDim),
        ],
      ),
    );
  }

  static (String, Color) _statusOf(BuildContext context, MultiSendTask task, double progress, LsColor ls) {
    switch (task.status) {
      case MultiSendStatus.waiting:
        return (lsT(context, '排队中，等待前一个目标完成', 'Queued behind the current recipient'), ls.textDim);
      case MultiSendStatus.sending:
        return (lsT(context, '正在发送 ${(progress * 100).round()}%', 'Sending ${(progress * 100).round()}%'), ls.accent);
      case MultiSendStatus.done:
        return (lsT(context, '已发送', 'Sent'), ls.isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D));
      case MultiSendStatus.failed:
        return (lsT(context, '发送失败', 'Send failed'), ls.isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626));
      case MultiSendStatus.canceled:
        return (lsT(context, '已取消', 'Canceled'), ls.textDim);
      case MultiSendStatus.interrupted:
        return (
          lsT(context, '已中断 · 应用上次退出时未完成', 'Interrupted · app exited before completion'),
          ls.isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
        );
    }
  }
}

/// Recent throughput for one active task. Lives only while the card is mounted
/// and stops its timer as soon as the task leaves the sending state.
class _TaskSpeedChart extends StatefulWidget {
  final MultiSendTask task;
  final Map<String, SendSessionState> sessions;
  final FileTransferNotifier transfers;
  final LsColor ls;
  const _TaskSpeedChart({required this.task, required this.sessions, required this.transfers, required this.ls});

  @override
  State<_TaskSpeedChart> createState() => _TaskSpeedChartState();
}

class _TaskSpeedChartState extends State<_TaskSpeedChart> with WidgetsBindingObserver {
  final List<double> _samples = [];
  Timer? _timer;
  int? _lastBytes;
  int _lastAt = 0;
  double _speed = 0;
  bool _foreground = true;

  static bool _isForeground(AppLifecycleState? state) => state == null || state == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addObserver(this);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _isForeground(state);
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (!mounted) return;
    if (!foreground) {
      // Throughput is only useful to a visible chart. Cancel the periodic
      // wake-up in background; the sender itself continues unaffected.
      _timer?.cancel();
      _timer = null;
    } else {
      _sync();
    }
  }

  @override
  void didUpdateWidget(covariant _TaskSpeedChart old) {
    super.didUpdateWidget(old);
    if (old.task.id != widget.task.id || old.task.status != widget.task.status) _sync();
  }

  void _sync() {
    _timer?.cancel();
    _timer = null;
    _samples.clear();
    _lastBytes = null;
    _speed = 0;
    if (!_foreground || widget.task.status != MultiSendStatus.sending || widget.task.sessionId == null) return;
    _lastAt = DateTime.now().millisecondsSinceEpoch;
    _lastBytes = _bytesDone(widget.task, widget.sessions, widget.transfers);
    _timer = Timer.periodic(const Duration(milliseconds: 350), (_) => _tick());
  }

  void _tick() {
    if (!mounted || widget.task.status != MultiSendStatus.sending) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final bytes = _bytesDone(widget.task, widget.sessions, widget.transfers);
    final dt = now - _lastAt;
    if (dt > 0 && _lastBytes != null) {
      final instant = (bytes - _lastBytes!).clamp(0, 1 << 50) * 1000 / dt;
      _speed = _speed <= 0 ? instant : _speed * 0.55 + instant * 0.45;
      setState(() {
        _samples.add(_speed);
        if (_samples.length > 28) _samples.removeAt(0);
      });
    }
    _lastAt = now;
    _lastBytes = bytes;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ls = widget.ls;
    return Row(
      children: [
        SizedBox(
          width: 92,
          height: 26,
          child: CustomPaint(
            painter: _SparkPainter(samples: _samples, color: ls.accent, grid: ls.line),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          _samples.isEmpty ? lsT(context, '测速中…', 'Measuring…') : '${_formatBytes(_speed.round())}/s',
          style: TextStyle(color: ls.textDim, fontSize: 10.5, fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ],
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> samples;
  final Color color;
  final Color grid;
  const _SparkPainter({required this.samples, required this.color, required this.grid});

  @override
  void paint(Canvas canvas, Size size) {
    final base = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), base);
    if (samples.length < 2) return;
    final maxValue = samples.fold<double>(0, (a, b) => a > b ? a : b);
    if (maxValue <= 0) return;
    final path = Path();
    final fill = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = size.width * i / (samples.length - 1);
      final y = size.height - 3 - (size.height - 6) * (samples[i] / maxValue).clamp(0.0, 1.0);
      if (i == 0) {
        path.moveTo(x, y);
        fill.moveTo(x, size.height - 1);
        fill.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    fill
      ..lineTo(size.width, size.height - 1)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final last = samples.last;
    final lastY = size.height - 3 - (size.height - 6) * (last / maxValue).clamp(0.0, 1.0);
    canvas.drawCircle(Offset(size.width, lastY), 2.3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.samples != samples || old.color != color;
}

int _bytesDone(MultiSendTask task, Map<String, SendSessionState> sessions, FileTransferNotifier transfers) {
  final sid = task.sessionId;
  if (sid == null) return 0;
  final session = sessions[sid];
  if (session == null) return 0;
  var done = 0.0;
  for (final entry in session.files.entries) {
    done += entry.value.file.size * transfers.getProgress(sessionId: sid, fileId: entry.key);
  }
  return done.round();
}
