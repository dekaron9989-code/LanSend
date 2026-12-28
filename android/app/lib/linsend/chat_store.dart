import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

export 'incoming_message_id.dart';

/// LanShare 会话存储：按设备指纹保存聊天消息（文字 / 文件），本地 JSON 落盘。
///
/// 不依赖 refena，页面用 AnimatedBuilder 监听即可。
enum ChatMessageKind { text, file }

enum ChatMessageStatus { sending, done, failed }

class ChatMessage {
  final String id;
  final String peerFingerprint;
  final bool outgoing;
  final ChatMessageKind kind;

  /// 文字内容（kind == text）
  final String? text;

  /// 文件名（kind == file 或 文字降级为 txt 时）
  final String? fileName;
  final int fileSize;

  /// 接收方落盘路径 / 发送方本地路径
  final String? localPath;
  /// Optional local id of the message quoted by this text message. The wire
  /// payload stays plain UTF-8 text, so older peers simply show the text.
  final String? replyToId;

  final DateTime time;
  ChatMessageStatus status;

  ChatMessage({
    required this.id,
    required this.peerFingerprint,
    required this.outgoing,
    required this.kind,
    this.text,
    this.fileName,
    this.fileSize = 0,
    this.localPath,
    this.replyToId,
    required this.time,
    this.status = ChatMessageStatus.done,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'p': peerFingerprint,
        'o': outgoing,
        'k': kind.name,
        't': text,
        'n': fileName,
        's': fileSize,
        'l': localPath,
        if (replyToId != null) 'r': replyToId,
        'ts': time.millisecondsSinceEpoch,
        'st': status.name,
      };

  static ChatMessage fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        peerFingerprint: j['p'] as String,
        outgoing: j['o'] as bool,
        kind: ChatMessageKind.values.firstWhere((e) => e.name == j['k'], orElse: () => ChatMessageKind.text),
        text: j['t'] as String?,
        fileName: j['n'] as String?,
        fileSize: (j['s'] as num?)?.toInt() ?? 0,
        localPath: j['l'] as String?,
        replyToId: j['r'] as String?,
        time: DateTime.fromMillisecondsSinceEpoch((j['ts'] as num).toInt()),
        status: ChatMessageStatus.values.firstWhere((e) => e.name == j['st'], orElse: () => ChatMessageStatus.done),
      );
}

class ChatPeer {
  String fingerprint;
  String alias;
  String? model;
  DateTime lastTime;
  bool unread;

  ChatPeer({
    required this.fingerprint,
    required this.alias,
    this.model,
    required this.lastTime,
    this.unread = false,
  });

  Map<String, dynamic> toJson() => {
        'f': fingerprint,
        'a': alias,
        'm': model,
        'ts': lastTime.millisecondsSinceEpoch,
        'u': unread,
      };

  static ChatPeer fromJson(Map<String, dynamic> j) => ChatPeer(
        fingerprint: j['f'] as String,
        alias: j['a'] as String,
        model: j['m'] as String?,
        lastTime: DateTime.fromMillisecondsSinceEpoch((j['ts'] as num).toInt()),
        unread: (j['u'] as bool?) ?? false,
      );
}

class ChatStore extends ChangeNotifier {
  ChatStore._();

  static final ChatStore instance = ChatStore._();

  /// 单个会话最多保留的消息条数，避免 chat.json 无限膨胀。
  static const int maxMessagesPerPeer = 800;

  final Map<String, ChatPeer> peers = {};
  final Map<String, List<ChatMessage>> _messages = {};

  bool _loaded = false;
  Future<void>? _loading;
  File? _file;

  /// 落盘状态：并发写不再直接丢弃，而是标脏后串行补写。
  bool _saving = false;
  bool _dirty = false;

  bool get loaded => _loaded;

  List<ChatPeer> get sortedPeers {
    final list = peers.values.toList();
    list.sort((a, b) => b.lastTime.compareTo(a.lastTime));
    return list;
  }

  List<ChatMessage> messagesOf(String fingerprint) => List.unmodifiable(_messages[fingerprint] ?? const []);

  ChatMessage? lastMessageOf(String fingerprint) {
    final list = _messages[fingerprint];
    if (list == null || list.isEmpty) return null;
    return list.last;
  }

  /// 有未读消息的会话数（导航红点用）
  int get unreadCount => peers.values.where((p) => p.unread).length;

  bool isUnread(String fingerprint) => peers[fingerprint]?.unread ?? false;

  /// 冷启动时由首页调用；并发调用共用同一个 Future，避免重复解析产生重复消息。
  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final chatDir = Directory('${dir.path}${Platform.pathSeparator}linsend');
      if (!chatDir.existsSync()) chatDir.createSync(recursive: true);
      _file = File('${chatDir.path}${Platform.pathSeparator}chat.json');
      if (_file!.existsSync()) {
        final raw = jsonDecode(await _file!.readAsString());
        final peersJson = (raw['peers'] as List?) ?? const [];
        for (final p in peersJson) {
          final peer = ChatPeer.fromJson(p as Map<String, dynamic>);
          peers[peer.fingerprint] = peer;
        }
        final msgJson = (raw['messages'] as List?) ?? const [];
        for (final m in msgJson) {
          final msg = ChatMessage.fromJson(m as Map<String, dynamic>);
          (_messages[msg.peerFingerprint] ??= []).add(msg);
        }
        for (final list in _messages.values) {
          list.sort((a, b) => a.time.compareTo(b.time));
          for (final m in list) {
            // 上次进程被杀时还停在「发送中」的消息都不可能自动续传：
            // 入站文件、出站文字和出站文件统一恢复为可重试的失败态。
            if (m.status == ChatMessageStatus.sending) {
              m.status = ChatMessageStatus.failed;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('ChatStore.load failed: $e');
      peers.clear();
      _messages.clear();
      // Preserve a corrupt file for recovery instead of overwriting it on the
      // next save.
      final broken = _file;
      if (broken != null && broken.existsSync()) {
        try {
          broken.renameSync('${broken.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}');
        } catch (_) {}
      }
    }
    _loaded = true;
    notifyListeners();
  }

  ChatPeer ensurePeer(String fingerprint, {String? alias, String? model}) {
    final existing = peers[fingerprint];
    if (existing != null) {
      if (alias != null && alias.isNotEmpty) existing.alias = alias;
      if (model != null && model.isNotEmpty) existing.model = model;
      return existing;
    }
    final peer = ChatPeer(
      fingerprint: fingerprint,
      alias: alias?.isNotEmpty == true ? alias! : '未知设备',
      model: model,
      lastTime: DateTime.now(),
    );
    peers[fingerprint] = peer;
    return peer;
  }

  ChatMessage? messageById(String fingerprint, String id) {
    final list = _messages[fingerprint];
    if (list == null) return null;
    for (final m in list) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// 同一个 id 已存在就原地替换（例如「正在接收」占位消息 → 已完成 / 失败），否则追加。
  ChatMessage upsertMessage(ChatMessage message, {bool markUnread = false}) {
    final list = _messages[message.peerFingerprint] ??= [];
    final index = list.indexWhere((m) => m.id == message.id);
    if (index >= 0) {
      list[index] = message;
    } else {
      list.add(message);
    }
    if (list.length > maxMessagesPerPeer) {
      list.removeRange(0, list.length - maxMessagesPerPeer);
    }
    final peer = ensurePeer(message.peerFingerprint);
    peer.lastTime = peer.lastTime.isAfter(message.time) ? peer.lastTime : message.time;
    if (markUnread) peer.unread = true;
    notifyListeners();
    save();
    return message;
  }

  ChatMessage addMessage(ChatMessage message, {bool markUnread = false}) {
    final list = _messages[message.peerFingerprint] ??= [];
    list.add(message);
    if (list.length > maxMessagesPerPeer) {
      list.removeRange(0, list.length - maxMessagesPerPeer);
    }
    final peer = ensurePeer(message.peerFingerprint);
    peer.lastTime = message.time;
    if (markUnread) peer.unread = true;
    notifyListeners();
    save();
    return message;
  }

  void updateMessageStatus(String fingerprint, String messageId, ChatMessageStatus status) {
    final list = _messages[fingerprint];
    if (list == null) return;
    for (final m in list) {
      if (m.id == messageId) {
        m.status = status;
        break;
      }
    }
    notifyListeners();
    save();
  }

  /// 把某条失败消息换成一个新的「待重发」状态（重试时复用同一条气泡）
  void markResending(String fingerprint, String messageId) {
    updateMessageStatus(fingerprint, messageId, ChatMessageStatus.sending);
  }

  void markRead(String fingerprint) {
    final peer = peers[fingerprint];
    if (peer == null || !peer.unread) return;
    peer.unread = false;
    notifyListeners();
    save();
  }

  void markAllRead() {
    var changed = false;
    for (final p in peers.values) {
      if (p.unread) {
        p.unread = false;
        changed = true;
      }
    }
    if (!changed) return;
    notifyListeners();
    save();
  }

  void clearPeer(String fingerprint) {
    _messages.remove(fingerprint);
    peers.remove(fingerprint);
    notifyListeners();
    save();
  }

  /// Deletes only the selected messages of one conversation. Used by chat
  /// multi-select; files already saved by the system are never touched.
  int removeMessages(String fingerprint, Set<String> ids) {
    final list = _messages[fingerprint];
    if (list == null || ids.isEmpty) return 0;
    final before = list.length;
    list.removeWhere((m) => ids.contains(m.id));
    final removed = before - list.length;
    if (removed > 0) {
      notifyListeners();
      save();
    }
    return removed;
  }

  Future<void> save() async {
    // addMessage() is synchronous and can run before the cold-start read has
    // finished (e.g. system share auto-send). Never overwrite chat.json with a
    // partially loaded in-memory map: wait for load, then save the full state.
    if (!_loaded) {
      final pending = _loading;
      if (pending != null) {
        await pending;
      } else {
        await load();
      }
    }
    if (_file == null) return;
    _dirty = true;
    if (_saving) return; // 已有一个写循环在跑，它会补写最新的 dirty 状态
    _saving = true;
    try {
      while (_dirty) {
        _dirty = false;
        final file = _file!;
        final payload = {
          'peers': peers.values.map((p) => p.toJson()).toList(),
          'messages': _messages.values.expand((e) => e.map((m) => m.toJson())).toList(),
        };
        // 先写临时文件再 rename，避免进程被杀时留下半截 JSON
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(payload), flush: true);
        await tmp.rename(file.path);
      }
    } catch (e) {
      debugPrint('ChatStore.save failed: $e');
    } finally {
      _saving = false;
    }
  }
}
