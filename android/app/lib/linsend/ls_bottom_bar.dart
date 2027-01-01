import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/ls_nav_dock.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/provider/file_transfer_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_isolates/model/file_status.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Measured height of the real bottom navigation / transfer dock. Pages use
/// this instead of a fixed estimate, so large fonts and tall task docks never
/// cover the last list item.
class LsBottomInset extends InheritedWidget {
  final double? height;

  const LsBottomInset({required this.height, required super.child, super.key});

  static double of(BuildContext context, {required double fallback}) {
    return context.dependOnInheritedWidgetOfExactType<LsBottomInset>()?.height ?? fallback;
  }

  @override
  bool updateShouldNotify(LsBottomInset oldWidget) => oldWidget.height != height;
}

/// 底部栏的「智能态」：
/// - 空闲 → 普通导航（抬起式选中）
/// - 有发送任务在进行 → 整条换成任务坞（进度环 + 文件名 + 速度/剩余 + 取消）
///
/// 数据直接来自 LocalSend 的 sendProvider / fileTransferProvider，不另造一套状态。
class LsBottomBar extends StatefulWidget {
  final int index;
  final int unread;
  final ValueChanged<int> onChange;
  final ValueChanged<double>? onHeightChanged;

  const LsBottomBar({
    required this.index,
    required this.unread,
    required this.onChange,
    this.onHeightChanged,
    super.key,
  });

  @override
  State<LsBottomBar> createState() => _LsBottomBarState();
}

class _LsBottomBarState extends State<LsBottomBar> with WidgetsBindingObserver {
  String? _sessionId;
  int _doneBytes = 0;
  DateTime _sampleAt = DateTime.now();
  double _speed = 0; // bytes / s

  /// 速度是「两次采样之间的增量」，所以传输时需要一个低频心跳兜底：进度停住时也能把速度归零。
  /// 以前这个 Timer 不管有没有任务、App 在不在前台都每 900ms 唤醒一次 setState，
  /// 待机时白耗电；现在只在「有活动传输 且 App 在前台」时才跑。
  Timer? _heartbeat;
  bool _foreground = true;
  final GlobalKey _measureKey = GlobalKey();
  double? _lastHeight;

  static bool _isForeground(AppLifecycleState? s) => s == null || s == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeat?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = _isForeground(state);
    if (fg == _foreground) return;
    _foreground = fg;
    if (!fg) {
      // 进后台：停心跳，不再唤醒 UI 线程
      _heartbeat?.cancel();
      _heartbeat = null;
    } else if (mounted) {
      // 回前台：重新 build 一次，由 _syncHeartbeat 按是否有任务决定是否重启
      // 丢弃后台期间的时间跨度，避免第一帧用旧采样算出失真的低速度。
      _sessionId = null;
      setState(() {});
    }
  }

  void _syncHeartbeat(bool needed) {
    if (needed && _foreground) {
      _heartbeat ??= Timer.periodic(const Duration(milliseconds: 900), (_) {
        if (mounted) setState(() {});
      });
    } else if (!needed) {
      _heartbeat?.cancel();
      _heartbeat = null;
    }
  }

  Widget _measured(Widget child) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _measureKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final height = box.size.height;
      if (_lastHeight == null || (height - _lastHeight!).abs() > 0.5) {
        _lastHeight = height;
        widget.onHeightChanged?.call(height);
      }
    });
    return KeyedSubtree(key: _measureKey, child: child);
  }

  static SendSessionState? _activeSession(Map<String, SendSessionState> sessions) {
    return sessions.values.firstWhereOrNull((s) => s.status == SessionStatus.sending) ??
        sessions.values.firstWhereOrNull((s) => s.status == SessionStatus.waiting);
  }

  static (int done, int total) _bytesOf(SendSessionState session, FileTransferNotifier notifier) {
    var done = 0;
    var total = 0;
    for (final entry in session.files.entries) {
      // A file the receiver declined has no token and stays at 0% forever.
      // Exclude it from both sides so a partial receive can reach 100%.
      if (notifier.getStatus(sessionId: session.sessionId, fileId: entry.key) == FileStatus.skipped) {
        continue;
      }
      final size = entry.value.file.size;
      total += size;
      done += (size * notifier.getProgress(sessionId: session.sessionId, fileId: entry.key)).round();
    }
    return (done, total);
  }

  static String _fmtBytes(double bytes) {
    if (bytes >= 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
    if (bytes >= 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${bytes.toStringAsFixed(0)} B';
  }

  static String _fmtRemaining(BuildContext context, int total, int done, double speed) {
    if (speed <= 1024) return lsT(context, '等待数据…', 'Waiting for data…');
    final secs = ((total - done) / speed).ceil();
    if (secs <= 0) return lsT(context, '即将完成', 'Almost done');
    if (secs >= 60) return lsT(context, '剩余 ${(secs / 60).floor()} 分 ${secs % 60} 秒', '${(secs / 60).floor()}m ${secs % 60}s left');
    return lsT(context, '剩余 $secs 秒', '${secs}s left');
  }

  @override
  Widget build(BuildContext context) {
    final transfers = context.ref.watch(fileTransferProvider);
    final sessions = context.ref.watch(sendProvider);
    final session = _activeSession(sessions);
    _syncHeartbeat(session != null);
    if (session == null) {
      _sessionId = null;
      _speed = 0;
      return _measured(
        LsNavDock(
          index: widget.index,
          unread: widget.unread,
          onChange: widget.onChange,
        ),
      );
    }

    final (done, total) = _bytesOf(session, transfers);
    final now = DateTime.now();
    if (_sessionId != session.sessionId) {
      _sessionId = session.sessionId;
      _doneBytes = done;
      _sampleAt = now;
      _speed = 0;
    } else {
      final dt = now.difference(_sampleAt).inMilliseconds;
      if (dt >= 400) {
        final delta = done - _doneBytes;
        if (delta >= 0) {
          final inst = delta * 1000 / dt;
          _speed = _speed <= 0 ? inst : _speed * 0.6 + inst * 0.4;
        }
        _doneBytes = done;
        _sampleAt = now;
      }
    }

    final progress = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final waiting = session.status == SessionStatus.waiting;
    final first = session.files.values.firstOrNull;
    final name = first?.file.fileName ?? lsT(context, '正在发送', 'Sending');
    final title = session.files.length > 1 ? lsT(context, '$name 等 ${session.files.length} 个文件', '$name and ${session.files.length - 1} more') : name;
    final subtitle = waiting
        ? lsT(context, '等待对方接收…', 'Waiting for the recipient…')
        : _speed > 1024
        ? '${_fmtBytes(_speed)}/s · ${_fmtRemaining(context, total, done, _speed)}'
        : lsT(context, '正在建立连接…', 'Connecting…');

    // 第二版稿子的形态：任务坞浮在导航行上方，导航行本身收缩成一条文字行
    final bottom = MediaQuery.paddingOf(context).bottom;
    return _measured(
      Container(
        padding: EdgeInsets.fromLTRB(Ls.pagePad, 6, Ls.pagePad, bottom + (bottom > 0 ? 8 : 14)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LsTaskDock(
              title: title,
              subtitle: subtitle,
              progress: waiting ? 0 : progress,
              onCancel: () => context.ref.notifier(sendProvider).cancelSession(session.sessionId),
            ),
            const SizedBox(height: 8),
            LsNavDock(
              index: widget.index,
              unread: widget.unread,
              onChange: widget.onChange,
              padding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
    );
  }
}
