import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_isolates/model/device.dart';

enum MultiSendStatus { waiting, sending, done, failed, canceled }

class MultiSendTask {
  final String id;
  final Device target;
  final List<CrossFile> files;
  final DateTime createdAt;
  MultiSendStatus status = MultiSendStatus.waiting;
  String? error;
  String? sessionId;

  MultiSendTask({required this.id, required this.target, required this.files, required this.createdAt});

  String get targetAlias => target.alias.isNotEmpty ? target.alias : (target.deviceModel ?? '未知设备');

  int get totalBytes => files.fold(0, (sum, f) => sum + f.size);
}

/// Lightweight sequential fan-out queue on top of the existing local-send
/// engine. Each target gets its own session and explicit terminal result.
class MultiSendQueue extends ChangeNotifier {
  MultiSendQueue._();

  static final MultiSendQueue instance = MultiSendQueue._();

  final List<MultiSendTask> tasks = [];
  SendNotifier? _sender;
  bool _running = false;

  bool get hasActive => tasks.any((t) => t.status == MultiSendStatus.waiting || t.status == MultiSendStatus.sending);

  int get activeCount => tasks.where((t) => t.status == MultiSendStatus.waiting || t.status == MultiSendStatus.sending).length;

  Future<void> enqueue({
    required SendNotifier sender,
    required List<Device> targets,
    required List<CrossFile> files,
  }) async {
    if (targets.isEmpty || files.isEmpty) return;
    _sender = sender;
    final now = DateTime.now();
    for (var i = 0; i < targets.length; i++) {
      final target = targets[i];
      tasks.add(
        MultiSendTask(
          id: '${now.microsecondsSinceEpoch}-$i-${target.fingerprint.hashCode}',
          target: target,
          files: List.unmodifiable(files),
          createdAt: now.add(Duration(milliseconds: i)),
        ),
      );
    }
    notifyListeners();
    await _drain();
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        MultiSendTask? next;
        for (final task in tasks) {
          if (task.status == MultiSendStatus.waiting) {
            next = task;
            break;
          }
        }
        if (next == null) break;
        await _run(next);
      }
    } finally {
      _running = false;
      notifyListeners();
    }
  }

  Future<void> _run(MultiSendTask task) async {
    final sender = _sender;
    if (sender == null || task.status != MultiSendStatus.waiting) return;
    task.status = MultiSendStatus.sending;
    task.sessionId = 'multi-${DateTime.now().microsecondsSinceEpoch}-${task.id}';
    notifyListeners();
    try {
      await sender.startSession(
        target: task.target,
        files: task.files,
        background: true,
        requestedSessionId: task.sessionId,
      );
      final outcome = sender.outcomeFor(task.sessionId!);
      if (task.status == MultiSendStatus.canceled) return;
      if (outcome.success) {
        task.status = MultiSendStatus.done;
      } else {
        task.status = MultiSendStatus.failed;
        task.error = outcome.message.isEmpty ? '传输未完成' : outcome.message;
      }
    } catch (e) {
      if (task.status != MultiSendStatus.canceled) {
        task.status = MultiSendStatus.failed;
        task.error = '$e';
      }
    }
    notifyListeners();
  }

  void cancel(String id) {
    for (final task in tasks) {
      if (task.id != id) continue;
      if (task.status == MultiSendStatus.waiting) {
        task.status = MultiSendStatus.canceled;
      } else if (task.status == MultiSendStatus.sending && task.sessionId != null) {
        task.status = MultiSendStatus.canceled;
        _sender?.cancelSession(task.sessionId!);
      } else {
        return;
      }
      notifyListeners();
      return;
    }
  }

  void retry(String id) {
    for (final task in tasks) {
      if (task.id != id) continue;
      if (task.status != MultiSendStatus.failed) return;
      task.status = MultiSendStatus.waiting;
      task.error = null;
      task.sessionId = null;
      notifyListeners();
      unawaited(_drain());
      return;
    }
  }

  void clearFinished() {
    tasks.removeWhere((t) => t.status == MultiSendStatus.done || t.status == MultiSendStatus.failed || t.status == MultiSendStatus.canceled);
    notifyListeners();
  }
}
