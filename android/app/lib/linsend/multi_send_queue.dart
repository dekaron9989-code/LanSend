import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MultiSendStatus { waiting, sending, done, failed, canceled, interrupted }

class MultiSendTask {
  final String id;
  final Device? target;
  final List<CrossFile> files;
  final DateTime createdAt;
  final String? _aliasOverride;
  final int? _fileCountOverride;
  final int? _totalBytesOverride;
  final List<String>? _fileNamesOverride;
  MultiSendStatus status = MultiSendStatus.waiting;
  String? error;
  String? sessionId;

  MultiSendTask({required this.id, required Device this.target, required this.files, required this.createdAt})
      : _aliasOverride = null,
        _fileCountOverride = null,
        _totalBytesOverride = null,
        _fileNamesOverride = null;

  MultiSendTask.history({
    required this.id,
    required String alias,
    required int fileCount,
    required int totalBytes,
    List<String> fileNames = const [],
    required this.createdAt,
    required this.status,
    this.error,
    this.sessionId,
  })  : target = null,
        files = const [],
        _aliasOverride = alias,
        _fileCountOverride = fileCount,
        _totalBytesOverride = totalBytes,
        _fileNamesOverride = fileNames;

  bool get isHistory => target == null;

  String get targetAlias => _aliasOverride ?? (target!.alias.isNotEmpty ? target!.alias : (target!.deviceModel ?? '未知设备'));

  int get fileCount => _fileCountOverride ?? files.length;

  int get totalBytes => _totalBytesOverride ?? files.fold(0, (sum, f) => sum + f.size);

  List<String> get fileNames => _fileNamesOverride ?? files.map((f) => f.name).toList(growable: false);

  Map<String, dynamic> toJson() => {
        'id': id,
        'alias': targetAlias,
        'fileCount': fileCount,
        'totalBytes': totalBytes,
        'fileNames': fileNames.take(12).toList(growable: false),
        'createdAt': createdAt.millisecondsSinceEpoch,
        'status': status.name,
        'error': error,
        'sessionId': sessionId,
      };
}

/// Lightweight sequential fan-out queue on top of the existing local-send
/// engine. Each target gets its own session and explicit terminal result.
class MultiSendQueue extends ChangeNotifier {
  MultiSendQueue._();

  static final MultiSendQueue instance = MultiSendQueue._();

  final List<MultiSendTask> tasks = [];
  static const _historyKey = 'lanshare.multiSendHistory.v1';
  SendNotifier? _sender;
  bool _running = false;
  int _active = 0;

  /// How many targets may upload at the same time. Each target still owns a
  /// separate session, so pausing/canceling one never touches another.
  int maxConcurrency = 2;

  void setMaxConcurrency(int value) {
    maxConcurrency = value.clamp(1, 3);
    notifyListeners();
    unawaited(_persist());
    unawaited(_drain());
  }

  bool get hasActive => tasks.any((t) => t.status == MultiSendStatus.waiting || t.status == MultiSendStatus.sending);

  int get activeCount => tasks.where((t) => t.status == MultiSendStatus.waiting || t.status == MultiSendStatus.sending).length;

  /// Restores task receipts from the previous process. Tasks that were still
  /// queued/sending when the process died are never shown as running or
  /// silently restarted: they become explicit `interrupted` receipts.
  Future<void> restoreHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_historyKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      maxConcurrency = ((decoded['concurrency'] as num?)?.toInt() ?? 2).clamp(1, 3);
      final saved = (decoded['tasks'] as List? ?? const []).whereType<Map>();
      for (final item in saved) {
        var status = MultiSendStatus.values.firstWhere(
          (s) => s.name == item['status'],
          orElse: () => MultiSendStatus.failed,
        );
        var error = item['error'] as String?;
        if (status == MultiSendStatus.waiting || status == MultiSendStatus.sending) {
          status = MultiSendStatus.interrupted;
          error = '应用上次退出时任务尚未完成';
        }
        tasks.add(
          MultiSendTask.history(
            id: item['id'] as String,
            alias: item['alias'] as String? ?? '未知设备',
            fileCount: (item['fileCount'] as num?)?.toInt() ?? 0,
            totalBytes: (item['totalBytes'] as num?)?.toInt() ?? 0,
            fileNames: (item['fileNames'] as List? ?? const []).whereType<String>().toList(growable: false),
            createdAt: DateTime.fromMillisecondsSinceEpoch((item['createdAt'] as num?)?.toInt() ?? 0),
            status: status,
            error: error,
            sessionId: item['sessionId'] as String?,
          ),
        );
      }
      notifyListeners();
    } catch (_) {
      // Corrupt history must never block app startup or new transfers.
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = {
        'concurrency': maxConcurrency,
        'tasks': tasks.map((t) => t.toJson()).toList(growable: false),
      };
      await prefs.setString(_historyKey, jsonEncode(data));
    } catch (_) {
      // Task history is diagnostic; delivery state stays authoritative in memory.
    }
  }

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
    unawaited(_persist());
    await _drain();
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        while (_active < maxConcurrency) {
          MultiSendTask? next;
          for (final task in tasks) {
            if (task.status == MultiSendStatus.waiting) {
              next = task;
              break;
            }
          }
          if (next == null) break;
          _active++;
          unawaited(
            _run(next).whenComplete(() {
              _active--;
              notifyListeners();
            }),
          );
        }
        if (_active == 0) {
          if (tasks.any((t) => t.status == MultiSendStatus.waiting)) continue;
          break;
        }
        // Wake periodically so retries and changed concurrency are picked up
        // without polling UI frames or spawning a worker per target.
        await Future<void>.delayed(const Duration(milliseconds: 25));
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
        target: task.target!,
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
    unawaited(_persist());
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
      unawaited(_persist());
      return;
    }
  }

  void retry(String id) {
    for (final task in tasks) {
      if (task.id != id) continue;
      if (task.status != MultiSendStatus.failed || task.isHistory) return;
      task.status = MultiSendStatus.waiting;
      task.error = null;
      task.sessionId = null;
      notifyListeners();
      unawaited(_persist());
      unawaited(_drain());
      return;
    }
  }

  void clearFinished() {
    tasks.removeWhere((t) => t.status == MultiSendStatus.done || t.status == MultiSendStatus.failed || t.status == MultiSendStatus.canceled || t.status == MultiSendStatus.interrupted);
    notifyListeners();
    unawaited(_persist());
  }
}
