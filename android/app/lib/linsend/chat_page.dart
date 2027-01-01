import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/chat_store.dart';
import 'package:localsend_app/linsend/ls_fx.dart';
import 'package:localsend_app/linsend/ls_l10n.dart';
import 'package:localsend_app/linsend/ls_personalization.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/open_local.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/provider/file_transfer_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/last_devices.provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/scan_facade.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/file_picker.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/widget/file_thumbnail.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// LanShare 会话页：聊天式收发（文字按 txt 走标准协议，与桌面端 / LocalSend 互通）。
class LinsendChatPage extends StatefulWidget {
  final Device? device;
  final ChatPeer peer;

  /// 系统「分享到 LanShare」进来的文件：进来就自动发一次
  final List<CrossFile> sharedFiles;

  const LinsendChatPage({required this.device, required this.peer, this.sharedFiles = const [], super.key});

  @override
  State<LinsendChatPage> createState() => _LinsendChatPageState();
}

class _LinsendChatPageState extends State<LinsendChatPage> {
  final _controller = TextEditingController();
  final _searchController = TextEditingController();
  final _scroll = ScrollController();
  late ChatPeer _peer;
  Device? _fallbackDevice;
  bool _sending = false;
  String? _activeSendSessionId;
  bool _reconnecting = false;
  bool _searching = false;
  bool _selecting = false;
  String _query = '';
  final Set<String> _selected = {};
  DateTime _lastToggleAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _showCompletion = false;
  Timer? _completionTimer;
  ChatMessage? _replyingTo;
  // 新消息只跟随“正在看最新消息”的用户；上滑阅读历史或多选时绝不强行拉回底部。
  bool _followTail = true;
  bool _programmaticScroll = false;
  int _scrollRequest = 0;

  String get _fp => _peer.fingerprint;

  /// 附近设备里同一台设备的最新快照：从「最近会话」进来时带的是历史 Device，
  /// 它的通道状态可能早就过期（显示「离线」但对方其实在线），这里优先用实时快照。
  Device? _live;

  Device? get _device {
    final live = _live;
    if (live != null) return live;
    return _fallbackDevice;
  }

  @override
  void initState() {
    super.initState();
    _peer = widget.peer;
    _fallbackDevice = widget.device;
    ChatStore.instance.load();
    ChatStore.instance.markRead(_fp);
    ChatStore.instance.addListener(_onStoreChanged);
    _scroll.addListener(_onManualScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToBottom();
      if (widget.sharedFiles.isNotEmpty) _sendShared(widget.sharedFiles);
    });
  }

  /// 分享进来的文件：直接按「选好的文件」走一次发送
  Future<void> _sendShared(List<CrossFile> files) async {
    if (_device == null || !_online) {
      showLsToast(context, '设备不在线，先重新连接再发这些文件', error: true);
      return;
    }
    final now = DateTime.now();
    final bubbles = <ChatMessage>[];
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      final bubble = ChatMessage(
        id: '${now.microsecondsSinceEpoch}-s$i',
        peerFingerprint: _fp,
        outgoing: true,
        kind: ChatMessageKind.file,
        fileName: f.name,
        fileSize: f.size,
        localPath: f.path,
        time: now.add(Duration(milliseconds: i)),
        status: ChatMessageStatus.sending,
      );
      ChatStore.instance.addMessage(bubble);
      bubbles.add(bubble);
    }
    _afterAdd();
    await _send(files, bubbles);
  }

  @override
  void dispose() {
    ChatStore.instance.removeListener(_onStoreChanged);
    _scroll.removeListener(_onManualScroll);
    _completionTimer?.cancel();
    _controller.dispose();
    _searchController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _startSearch() {
    final viewport = _captureViewport();
    setState(() {
      _searching = true;
      _selecting = false;
      _selected.clear();
    });
    _restoreViewport(viewport);
  }

  void _stopSearch() {
    _searchController.clear();
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  void _startSelecting() {
    _enterSelecting();
  }

  ({double offset, bool follow})? _captureViewport() => _scroll.hasClients ? (offset: _scroll.offset, follow: _followTail) : null;

  void _restoreViewport(({double offset, bool follow})? viewport) {
    if (viewport == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _programmaticScroll = true;
      final position = _scroll.position;
      final target = viewport.offset.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
      if ((position.pixels - target).abs() > 0.5) _scroll.jumpTo(target);
      _programmaticScroll = false;
      _followTail = viewport.follow && position.maxScrollExtent - position.pixels <= 96;
    });
  }

  /// 进入多选只切换交互态，不改变用户正在阅读的位置。Composer 与多选条的
  /// 高度不同，所以布局后还要显式恢复像素位置，不能依赖 ScrollPosition 的夹取。
  void _enterSelecting({String? id}) {
    final viewport = _captureViewport();
    _searchController.clear();
    setState(() {
      _searching = false;
      _query = '';
      _selecting = true;
      _selected
        ..clear()
        ..addAll(id == null ? const [] : [id]);
    });
    if (id != null) _lastToggleAt = DateTime.now();
    _restoreViewport(viewport);
  }

  void _stopSelecting() {
    final viewport = _captureViewport();
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    _restoreViewport(viewport);
  }

  void _toggleSelected(String id) {
    if (!_selecting) {
      _enterSelecting(id: id);
      return;
    }
    // A file/image bubble has its own tap recognizer, so both it and the outer
    // bubble recognizer can report the same physical tap. Coalesce that pair.
    final now = DateTime.now();
    if (now.difference(_lastToggleAt).inMilliseconds < 80) return;
    _lastToggleAt = now;
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _selectWidePeer(ChatPeer peer) {
    if (peer.fingerprint == _fp) return;
    if (_sending) {
      showLsToast(context, lsT(context, '当前还有内容在发送，请稍候再切换会话', 'Something is still sending. Wait before switching chats.'));
      return;
    }
    final device =
        context.read(nearbyDevicesProvider).allDevices.values.firstWhereOrNull((d) => d.fingerprint == peer.fingerprint) ??
        context.read(lastDevicesProvider).firstWhereOrNull((d) => d.fingerprint == peer.fingerprint);
    _searchController.clear();
    setState(() {
      _peer = peer;
      _fallbackDevice = device;
      _activeSendSessionId = null;
      _reconnecting = false;
      _searching = false;
      _query = '';
      _selecting = false;
      _selected.clear();
    });
    ChatStore.instance.markRead(peer.fingerprint);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _toggleTrusted() async {
    final favorites = context.ref.read(favoritesProvider);
    final existing = favorites.where((f) => f.fingerprint == _peer.fingerprint).firstOrNull;
    if (existing != null) {
      await context.ref.redux(favoritesProvider).dispatchAsync(RemoveFavoriteAction(deviceFingerprint: existing.fingerprint));
      if (mounted) showLsToast(context, lsT(context, '已移出可信设备', 'Removed from trusted devices'));
      return;
    }
    final live = _live;
    if (live == null || live.fingerprint.isEmpty) {
      if (mounted) showLsToast(context, lsT(context, '设备当前不在线，无法确认身份', 'Device is offline; identity cannot be confirmed'), error: true);
      return;
    }
    final channel = live.channels.whereType<HttpChannel>().firstOrNull;
    final host = channel?.host ?? live.ip ?? '';
    if (host.isEmpty) {
      if (mounted) showLsToast(context, lsT(context, '缺少设备地址，无法收藏', 'Device address unavailable'), error: true);
      return;
    }
    await context.ref
        .redux(favoritesProvider)
        .dispatchAsync(
          AddFavoriteAction(
            FavoriteDevice.fromValues(
              fingerprint: _peer.fingerprint,
              ip: host,
              port: live.port,
              alias: _peer.alias,
            ),
          ),
        );
    if (mounted) showLsToast(context, lsT(context, '已信任此设备，可按收藏规则自动接收', 'Device trusted for favorite auto-accept rules'));
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) return;
    final count = _selected.length;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: LsColor.of(ctx).surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ls.rLg)),
        title: Text(
          lsT(ctx, '删除 $count 条消息？', 'Delete $count messages?'),
          style: TextStyle(color: LsColor.of(ctx).text, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          lsT(ctx, '只删除本机聊天记录，不会删除已经保存的文件。', 'Only removes these messages from this device. Saved files are not deleted.'),
          style: TextStyle(color: LsColor.of(ctx).textDim, fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(lsT(ctx, '取消', 'Cancel'), style: TextStyle(color: LsColor.of(ctx).textDim)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(lsT(ctx, '删除', 'Delete'), style: const TextStyle(color: Color(0xFFEF4444))),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final removed = ChatStore.instance.removeMessages(_fp, Set.of(_selected));
    _stopSelecting();
    if (removed > 0) showLsToast(context, lsT(context, '已删除 $removed 条消息', 'Deleted $removed messages'));
  }

  void _onStoreChanged() {
    if (!mounted) return;
    ChatStore.instance.markRead(_fp);
    final shouldFollow = _followTail && !_selecting;
    setState(() {});
    if (shouldFollow) WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _onManualScroll() {
    if (_programmaticScroll || !_scroll.hasClients) return;
    final position = _scroll.position;
    _followTail = position.maxScrollExtent - position.pixels <= 96;
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients || !_followTail || _selecting) return;
    _programmaticScroll = true;
    final request = ++_scrollRequest;
    _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut).whenComplete(() {
      if (!mounted || request != _scrollRequest) return;
      _programmaticScroll = false;
      if (_scroll.hasClients) {
        final position = _scroll.position;
        _followTail = position.maxScrollExtent - position.pixels <= 96;
      }
    });
  }

  /// 在线判定：必须有可达的 HTTP 通道；刚手动连接成功的设备可能还没带 channel 信息，视为在线。
  bool get _online {
    final d = _device;
    if (d == null) return false;
    final channels = d.channels.whereType<HttpChannel>().toList();
    if (channels.isEmpty) return true;
    return channels.any((c) => c.outbound == ChannelOutbound.reachable);
  }

  String get _subtitle {
    final device = _device;
    if (device == null) return lsT(context, '离线 · 从首页重新连接后可发送', 'Offline · reconnect from Home to send');
    if (!_online) return lsT(context, '离线 · 点下方重新连接', 'Offline · reconnect below');
    final channel = device.channels.whereType<HttpChannel>().firstOrNull;
    final host = channel?.host ?? device.ip ?? '';
    final port = channel?.port ?? device.port;
    final proto = (channel?.https ?? device.https) ? 'https' : 'http';
    return lsT(context, '在线 · $host:$port · $proto', 'Online · $host:$port · $proto');
  }

  Future<void> _reconnect() async {
    if (_reconnecting) return;
    setState(() => _reconnecting = true);
    try {
      await context.global.dispatchAsync(StartSmartScan());
    } catch (_) {}
    if (!mounted) return;
    setState(() => _reconnecting = false);
    if (!_online)
      showLsToast(
        context,
        lsT(context, '还没找到该设备，确认对方打开了 LanShare', 'Device not found yet. Make sure LanShare is open on the other device.'),
        error: true,
      );
  }

  Future<void> _sendText() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending || !_online) return;
    _controller.clear();
    final now = DateTime.now();
    final name =
        'LanShare-消息-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}.txt';
    final bytes = utf8.encode(text);
    final quoted = _replyingTo;
    _replyingTo = null;
    final bubble = ChatMessage(
      id: '${now.microsecondsSinceEpoch}',
      peerFingerprint: _fp,
      outgoing: true,
      kind: ChatMessageKind.text,
      text: text,
      fileName: name,
      fileSize: bytes.length,
      time: now,
      status: ChatMessageStatus.sending,
      replyToId: quoted?.id,
    );
    ChatStore.instance.addMessage(bubble);
    _afterAdd();
    await _send([_textFile(name, bytes)], [bubble]);
  }

  static CrossFile _textFile(String name, List<int> bytes) => CrossFile(
    name: name,
    fileType: FileType.text,
    size: bytes.length,
    thumbnail: null,
    asset: null,
    path: null,
    bytes: bytes,
    lastModified: null,
    lastAccessed: null,
  );

  Future<void> _sendFiles() async {
    if (_device == null || !_online) {
      showLsToast(context, '设备不在线，先重新连接', error: true);
      return;
    }
    if (_sending) {
      showLsToast(context, '当前还有文件在发送，请稍候');
      return;
    }
    await context.ref.global.dispatchAsync(PickFileAction(option: FilePickerOption.file, context: context));
    if (!mounted) return;
    final files = context.ref.read(selectedSendingFilesProvider);
    if (files.isEmpty) return;
    context.redux(selectedSendingFilesProvider).dispatch(ClearSelectionAction());
    final now = DateTime.now();
    final bubbles = <ChatMessage>[];
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      final bubble = ChatMessage(
        id: '${now.microsecondsSinceEpoch}-$i',
        peerFingerprint: _fp,
        outgoing: true,
        kind: ChatMessageKind.file,
        fileName: f.name,
        fileSize: f.size,
        localPath: f.path,
        time: now.add(Duration(milliseconds: i)),
        status: ChatMessageStatus.sending,
      );
      ChatStore.instance.addMessage(bubble);
      bubbles.add(bubble);
    }
    _afterAdd();
    await _send(files, bubbles);
  }

  Future<void> _resend(ChatMessage message) async {
    if (_sending || message.outgoing != true) return;
    if (!_online) {
      showLsToast(context, '设备不在线，先重新连接', error: true);
      return;
    }
    if (message.kind == ChatMessageKind.text) {
      final bytes = utf8.encode(message.text ?? '');
      ChatStore.instance.markResending(_fp, message.id);
      await _send([_textFile(message.fileName ?? 'LanShare-消息.txt', bytes)], [message]);
      return;
    }
    final path = message.localPath;
    final name = message.fileName ?? (path == null ? '' : path.split(RegExp(r'[/\\]')).last);
    final isContentUri = path != null && path.startsWith('content://');
    if (path == null || (!isContentUri && !File(path).existsSync())) {
      showLsToast(context, '本地文件已不存在，无法重发', error: true);
      return;
    }
    final f = isContentUri ? null : File(path);
    final cross = CrossFile(
      name: name,
      fileType: _fileTypeOf(name),
      size: message.fileSize > 0 ? message.fileSize : (f?.lengthSync() ?? 0),
      thumbnail: null,
      asset: null,
      path: path,
      bytes: null,
      lastModified: null,
      lastAccessed: null,
    );
    ChatStore.instance.markResending(_fp, message.id);
    await _send([cross], [message]);
  }

  static FileType _fileTypeOf(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png') || n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.gif') || n.endsWith('.webp') || n.endsWith('.heic')) {
      return FileType.image;
    }
    if (n.endsWith('.mp4') || n.endsWith('.mov') || n.endsWith('.mkv') || n.endsWith('.avi') || n.endsWith('.webm')) {
      return FileType.video;
    }
    if (n.endsWith('.pdf')) return FileType.pdf;
    if (n.endsWith('.txt') || n.endsWith('.md') || n.endsWith('.json') || n.endsWith('.log') || n.endsWith('.csv')) {
      return FileType.text;
    }
    if (n.endsWith('.apk')) return FileType.apk;
    return FileType.other;
  }

  Future<void> _send(List<CrossFile> files, List<ChatMessage> bubbles) async {
    final device = _device;
    if (device == null) {
      for (final b in bubbles) {
        ChatStore.instance.updateMessageStatus(_fp, b.id, ChatMessageStatus.failed);
      }
      return;
    }
    final sessionId = 'chat-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _sending = true;
      _activeSendSessionId = sessionId;
    });
    var ok = true;
    try {
      await context.ref.notifier(sendProvider).startSession(target: device, files: files, background: true, requestedSessionId: sessionId);
      final outcome = context.ref.notifier(sendProvider).outcomeFor(sessionId);
      ok = outcome.success;
      for (var i = 0; i < bubbles.length; i++) {
        final fileOk = i < outcome.fileSuccess.length ? outcome.fileSuccess[i] : outcome.success;
        ChatStore.instance.updateMessageStatus(_fp, bubbles[i].id, fileOk ? ChatMessageStatus.done : ChatMessageStatus.failed);
      }
    } catch (e) {
      ok = false;
      debugPrint('LanShare send failed: $e');
      for (final b in bubbles) {
        ChatStore.instance.updateMessageStatus(_fp, b.id, ChatMessageStatus.failed);
      }
    }
    _activeSendSessionId = null;
    if (!mounted) return;
    setState(() => _sending = false);
    if (LsPersonalizationScope.of(context).haptics) {
      if (ok) {
        HapticFeedback.lightImpact();
      } else {
        HapticFeedback.mediumImpact();
      }
    }
    if (ok) {
      _completionTimer?.cancel();
      setState(() => _showCompletion = true);
      _completionTimer = Timer(const Duration(milliseconds: 720), () {
        if (mounted) setState(() => _showCompletion = false);
      });
    }
    if (!ok) showLsToast(context, '发送失败，点消息右侧红色感叹号可重发', error: true);
    _afterAdd(follow: false);
  }

  void _afterAdd({bool follow = true}) {
    if (!mounted) return;
    if (follow) _followTail = true;
    setState(() {});
    if (_followTail && !_selecting) WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  Future<void> _openReceived(ChatMessage message) async {
    var resolved = await resolveOpenablePath(
      message.localPath,
      fileName: message.fileName,
      searchDirs: [
        context.ref.read(settingsProvider).destination,
        await getDefaultDestinationDirectory(),
      ],
    );
    // 目标目录是 SAF（content://…/tree/…）时，旧路径会失效：
    // 直接按文件名在目录里把当前的 document URI 找回来再打开。
    if ((resolved == null || !resolved.startsWith('content://')) && checkPlatform([TargetPlatform.android])) {
      final dest = context.ref.read(settingsProvider).destination ?? '';
      final name = message.fileName;
      if (dest.startsWith('content://') && name != null && resolved == null) {
        final uri = await android_channel.findSafFileUri(directoryUri: dest, fileName: name);
        if (uri != null) resolved = uri;
      }
    }
    if (resolved == null) {
      if (mounted) {
        showLsToast(context, '文件已不在这个位置（可能被移动或删除）', error: true);
      }
      return;
    }
    if (!mounted) return;
    await openFile(context, _fileTypeOf(message.fileName ?? ''), resolved);
  }

  void _copyText(ChatMessage message) {
    final text = message.text;
    if (text == null) return;
    Clipboard.setData(ClipboardData(text: text));
    showLsToast(context, '已复制');
  }

  /// 收到的文件消息此刻是否正在接收，以及实时进度 0..1。
  (bool, double) _liveIncoming(ChatMessage m, FileTransferNotifier transfers, ServerState? serverState) {
    if (m.outgoing || m.kind != ChatMessageKind.file || m.status != ChatMessageStatus.sending) {
      return (false, 0);
    }
    final parsed = parseIncomingFileMessageId(m.id);
    if (parsed == null) return (false, 0);
    final messageSessionId = parsed.$1;
    final fileId = parsed.$2;
    final session = serverState?.session;
    if (session == null || !session.files.containsKey(fileId)) return (false, 0);
    if (messageSessionId != null && messageSessionId != session.sessionId) return (false, 0);
    final progress = transfers.getProgress(sessionId: session.sessionId, fileId: fileId);
    return (true, progress.clamp(0.0, 1.0));
  }

  /// Outgoing chat bubbles follow the same per-file progress as the task dock.
  /// Bubbles stay in creation order, matching session.files insertion order.
  (bool, double) _liveOutgoing(
    ChatMessage m,
    Map<String, SendSessionState> sessions,
    FileTransferNotifier transfers,
    List<ChatMessage> messages,
  ) {
    if (!m.outgoing || m.kind != ChatMessageKind.file || m.status != ChatMessageStatus.sending) {
      return (false, 0);
    }
    final sessionId = _activeSendSessionId;
    final session = sessionId == null ? null : sessions[sessionId];
    if (session == null) return (false, 0);
    final sendingIds = [
      for (final item in messages)
        if (item.outgoing && item.kind == ChatMessageKind.file && item.status == ChatMessageStatus.sending) item.id,
    ];
    final index = sendingIds.indexOf(m.id);
    final files = session.files.values.toList();
    if (index < 0 || index >= files.length) return (false, 0);
    final progress = transfers.getProgress(sessionId: session.sessionId, fileId: files[index].file.id);
    return (true, progress.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    // 会话里实时显示「正在接收」进度：监听接收会话与逐文件进度
    final transfers = context.ref.watch(fileTransferProvider);
    final serverState = context.ref.watch(serverProvider);
    final sendSessions = context.ref.watch(sendProvider);
    _live = context.ref.watch(nearbyDevicesProvider).allDevices.values.firstWhereOrNull((d) => d.fingerprint == _fp);
    return AnimatedBuilder(
      animation: ChatStore.instance,
      builder: (context, _) {
        final messages = ChatStore.instance.messagesOf(_fp);
        final query = _query.trim().toLowerCase();
        final visibleMessages = query.isEmpty
            ? messages
            : messages
                  .where(
                    (m) => (m.text ?? '').toLowerCase().contains(query) || (m.fileName ?? '').toLowerCase().contains(query),
                  )
                  .toList();
        final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0).toDouble();
        final headerHeight = 64.0 + (textScale - 1.0) * 24.0;
        final personal = LsPersonalizationScope.of(context);
        final trusted = context.ref.watch(favoritesProvider).any((f) => f.fingerprint == _peer.fingerprint);
        final wallpaper = personal.wallpaperPath == null ? null : File(personal.wallpaperPath!);
        final hasWallpaper = wallpaper != null && wallpaper.existsSync();
        final Widget scaffold = Scaffold(
          backgroundColor: hasWallpaper || ls.isFx ? Colors.transparent : ls.bg,
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(headerHeight),
            child: _Header(
              peer: _peer,
              subtitle: _subtitle,
              online: _online,
              ls: ls,
              onSearch: _startSearch,
              onSelect: _startSelecting,
              trusted: trusted,
              canTrust: _online,
              onTrust: _toggleTrusted,
              onClear: () async {
                final yes = await _confirmClear(context, ls);
                if (yes == true) {
                  ChatStore.instance.clearPeer(_fp);
                  if (context.mounted) Navigator.of(context).maybePop();
                }
              },
            ),
          ),
          body: DecoratedBox(
            decoration: hasWallpaper
                ? BoxDecoration(
                    image: DecorationImage(
                      image: ResizeImage(FileImage(wallpaper), width: 1080),
                      fit: BoxFit.cover,
                      opacity: personal.wallpaperOpacity.clamp(0.0, 1.0),
                    ),
                  )
                : const BoxDecoration(),
            child: Column(
              children: [
                if (!_online)
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(Ls.rSm),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.wifi_off_rounded, size: 16, color: Color(0xFFF59E0B)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            lsT(context, '对方当前不可达，消息会一发出就失败', 'This device is unreachable. New messages will fail immediately.'),
                            style: TextStyle(color: ls.isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309), fontSize: 11.5),
                          ),
                        ),
                        GestureDetector(
                          onTap: _reconnecting ? null : _reconnect,
                          child: Text(
                            _reconnecting ? lsT(context, '搜索中…', 'Searching…') : lsT(context, '重新连接', 'Reconnect'),
                            style: TextStyle(color: ls.accent, fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_searching)
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: ls.surfaceAlt,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: ls.line),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search_rounded, size: 19, color: ls.textDim),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            autofocus: true,
                            onChanged: (v) => setState(() => _query = v),
                            textInputAction: TextInputAction.search,
                            style: TextStyle(color: ls.text, fontSize: 13.5),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: lsT(context, '搜索文字或文件名', 'Search messages or file names'),
                              hintStyle: TextStyle(color: ls.textDim, fontSize: 13),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        if (_query.isNotEmpty)
                          IconButton(
                            tooltip: lsT(context, '清除搜索', 'Clear search'),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: Icon(Icons.close_rounded, size: 18, color: ls.textDim),
                          ),
                        IconButton(
                          tooltip: lsT(context, '关闭搜索', 'Close search'),
                          onPressed: _stopSearch,
                          icon: Icon(Icons.done_rounded, size: 19, color: ls.accent),
                        ),
                      ],
                    ),
                  ),
                if (_searching && query.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 7, 18, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        visibleMessages.isEmpty
                            ? lsT(context, '没有匹配的消息', 'No matching messages')
                            : lsT(context, '找到 ${visibleMessages.length} 条消息', '${visibleMessages.length} messages found'),
                        style: TextStyle(color: ls.textDim, fontSize: 11.5),
                      ),
                    ),
                  ),
                if (_selecting)
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                    decoration: BoxDecoration(
                      color: ls.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: ls.accent.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _selected.isEmpty
                                ? lsT(context, '轻点消息即可选择', 'Tap a message to select')
                                : lsT(context, '已选 ${_selected.length} / ${messages.length} 条', '${_selected.length} of ${messages.length} selected'),
                            style: TextStyle(color: ls.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton(
                          onPressed: messages.isEmpty
                              ? null
                              : () => setState(() {
                                  if (_selected.length == messages.length) {
                                    _selected.clear();
                                  } else {
                                    _selected
                                      ..clear()
                                      ..addAll(messages.map((m) => m.id));
                                  }
                                }),
                          child: Text(
                            _selected.length == messages.length && messages.isNotEmpty
                                ? lsT(context, '取消全选', 'Clear')
                                : lsT(context, '全选', 'Select all'),
                            style: TextStyle(color: ls.accent, fontSize: 12.5),
                          ),
                        ),
                        TextButton(
                          onPressed: _selected.isEmpty ? null : _deleteSelected,
                          child: Text(
                            lsT(context, '删除', 'Delete'),
                            style: TextStyle(
                              color: _selected.isEmpty ? ls.textDim : const Color(0xFFEF4444),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: lsT(context, '退出多选', 'Exit selection'),
                          onPressed: _stopSelecting,
                          icon: Icon(Icons.close_rounded, size: 19, color: ls.textDim),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: messages.isEmpty
                      ? _EmptyHint(ls: ls, alias: _peer.alias)
                      : visibleMessages.isEmpty
                      ? Center(
                          child: Text(
                            lsT(context, '没有找到匹配的消息', 'No matching messages'),
                            style: TextStyle(color: ls.textDim, fontSize: 13),
                          ),
                        )
                      : ListView.builder(
                          key: const ValueKey('chat-message-viewport'),
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          itemCount: visibleMessages.length,
                          itemBuilder: (context, index) {
                            final m = visibleMessages[index];
                            // ④ 会话页细节：间隔超过 5 分钟就插一条时间分隔
                            final prev = index == 0 ? null : visibleMessages[index - 1];
                            final showTime = prev == null || m.time.difference(prev.time).inMinutes >= 5;
                            return Column(
                              children: [
                                if (showTime) _TimeDivider(time: m.time, ls: ls),
                                Builder(
                                  builder: (_) {
                                    final live = _liveIncoming(m, transfers, serverState);
                                    final outgoing = _liveOutgoing(m, sendSessions, transfers, messages);
                                    final quoted = m.replyToId == null ? null : messages.where((item) => item.id == m.replyToId).firstOrNull;
                                    return _Bubble(
                                      message: m,
                                      ls: ls,
                                      replyPreview: quoted == null ? null : (quoted.kind == ChatMessageKind.text ? quoted.text : quoted.fileName),
                                      replyIsMine: quoted?.outgoing,
                                      onReply: _selecting ? null : () => setState(() => _replyingTo = m),
                                      selecting: _selecting,
                                      selected: _selected.contains(m.id),
                                      onToggleSelect: () => _toggleSelected(m.id),
                                      onRetry: _selecting ? () => _toggleSelected(m.id) : () => _resend(m),
                                      onOpen: _selecting ? () => _toggleSelected(m.id) : () => _openReceived(m),
                                      onCopy: _selecting ? () => _toggleSelected(m.id) : () => _copyText(m),
                                      incomingActive: live.$1,
                                      incomingProgress: live.$2,
                                      outgoingActive: outgoing.$1,
                                      outgoingProgress: outgoing.$2,
                                    );
                                  },
                                ),
                              ],
                            );
                          },
                        ),
                ),
                if (!_selecting)
                  _Composer(
                    controller: _controller,
                    enabled: _online,
                    sending: _sending,
                    ls: ls,
                    onSend: _sendText,
                    onAttach: _sendFiles,
                    replyingTo: _replyingTo,
                    onCancelReply: () => setState(() => _replyingTo = null),
                  ),
              ],
            ),
          ),
        );
        final wide = MediaQuery.sizeOf(context).width >= 900;
        final Widget workspace = wide
            ? Row(
                children: [
                  SizedBox(width: 300, child: _wideSidebar(context, ls)),
                  VerticalDivider(width: 1, thickness: 1, color: ls.line),
                  Expanded(child: scaffold),
                ],
              )
            : scaffold;
        final base = ls.isFx ? LsBackdrop(child: workspace) : workspace;
        final motion = LsPersonalizationScope.of(context).motionLevel;
        if (!_showCompletion || motion == LsMotionLevel.off) return base;
        return Stack(
          children: [
            base,
            Positioned.fill(
              child: IgnorePointer(
                child: _CompletionBurst(ls: ls, full: motion == LsMotionLevel.full, label: lsT(context, '已送达', 'Delivered')),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Tablet / unfolded foldable layout: persistent conversation list on the
  /// left, active chat on the right. Phones keep the single-column page.
  Widget _wideSidebar(BuildContext context, LsColor ls) {
    final peers = ChatStore.instance.sortedPeers;
    return Container(
      color: ls.surface,
      child: SafeArea(
        right: false,
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 14, 12),
              child: Row(
                children: [
                  Icon(Icons.forum_rounded, size: 21, color: ls.accent),
                  const SizedBox(width: 8),
                  Text(
                    lsT(context, '最近会话', 'Recent chats'),
                    style: TextStyle(color: ls.text, fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: ls.accentSoft, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      '${peers.length}',
                      style: TextStyle(color: ls.accent, fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: ls.line),
            const SizedBox(height: 6),
            Expanded(
              child: peers.isEmpty
                  ? Center(
                      child: Text(lsT(context, '还没有会话', 'No chats yet'), style: TextStyle(color: ls.textDim, fontSize: 12.5)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      itemCount: peers.length,
                      itemBuilder: (context, index) {
                        final peer = peers[index];
                        final selected = peer.fingerprint == _fp;
                        final last = ChatStore.instance.lastMessageOf(peer.fingerprint);
                        final preview = last == null
                            ? lsT(context, '暂无消息', 'No messages yet')
                            : last.kind == ChatMessageKind.file
                            ? (last.fileName ?? lsT(context, '文件', 'File'))
                            : (last.text ?? '').replaceAll('\n', ' ');
                        final time = last == null
                            ? ''
                            : last.time.year == DateTime.now().year && last.time.month == DateTime.now().month && last.time.day == DateTime.now().day
                            ? '${last.time.hour.toString().padLeft(2, '0')}:${last.time.minute.toString().padLeft(2, '0')}'
                            : '${last.time.month}/${last.time.day}';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: peer.unread
                                ? lsT(context, '会话 ${peer.alias}，有未读消息', 'Chat with ${peer.alias}, unread messages')
                                : lsT(context, '会话 ${peer.alias}', 'Chat with ${peer.alias}'),
                            child: Material(
                              color: selected ? ls.accentSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(13),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(13),
                                onTap: () => _selectWidePeer(peer),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  child: Row(
                                    children: [
                                      Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          CircleAvatar(
                                            radius: 20,
                                            backgroundColor: selected ? ls.accent : ls.accentSoft,
                                            child: Text(
                                              peer.alias.isNotEmpty ? peer.alias.substring(0, 1) : '?',
                                              style: TextStyle(
                                                color: selected ? ls.bubbleOutText : ls.accent,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          if (peer.unread)
                                            Positioned(
                                              right: -1,
                                              top: -1,
                                              child: Container(
                                                width: 9,
                                                height: 9,
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFEF4444),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(color: ls.surface, width: 1.5),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(width: 10),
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
                                                    style: TextStyle(
                                                      color: ls.text,
                                                      fontSize: 13.5,
                                                      fontWeight: selected || peer.unread ? FontWeight.w700 : FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                                if (time.isNotEmpty) ...[
                                                  const SizedBox(width: 4),
                                                  Text(time, style: TextStyle(color: ls.textDim, fontSize: 10)),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              preview.isEmpty ? lsT(context, '空消息', 'Empty message') : preview,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: peer.unread ? ls.text : ls.textDim,
                                                fontSize: 11.5,
                                                fontWeight: peer.unread ? FontWeight.w600 : FontWeight.w400,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 16, 12),
              child: Row(
                children: [
                  Icon(Icons.touch_app_rounded, size: 14, color: ls.textDim),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      lsT(context, '选择会话，在右侧继续查看与发送', 'Choose a chat to view and send on the right'),
                      style: TextStyle(color: ls.textDim, fontSize: 10.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<bool?> _confirmClear(BuildContext context, LsColor ls) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ls.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ls.rLg)),
        title: Text(
          lsT(ctx, '清空会话', 'Clear chat'),
          style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          lsT(ctx, '将删除本设备在本机的所有聊天记录，且不可恢复。', 'All messages in this chat will be permanently removed from this device.'),
          style: TextStyle(color: ls.textDim, fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(lsT(ctx, '取消', 'Cancel'), style: TextStyle(color: ls.textDim)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(lsT(ctx, '清空', 'Clear'), style: const TextStyle(color: Color(0xFFEF4444))),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final ChatPeer peer;
  final String subtitle;
  final bool online;
  final LsColor ls;
  final VoidCallback onSearch;
  final VoidCallback onSelect;
  final VoidCallback onClear;
  final bool trusted;
  final bool canTrust;
  final VoidCallback onTrust;

  const _Header({
    required this.peer,
    required this.subtitle,
    required this.online,
    required this.ls,
    required this.onSearch,
    required this.onSelect,
    required this.onClear,
    required this.trusted,
    required this.canTrust,
    required this.onTrust,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = ls.isPixel
        ? LsColor.pixelInk
        : ls.isNeon
        ? LsColor.neonCyan.withValues(alpha: 0.28)
        : ls.isHolo
        ? LsColor.holoInk
        : ls.isAurora
        ? Colors.white.withValues(alpha: 0.75)
        : null;
    final borderWidth = ls.isPixel || ls.isHolo ? 2.0 : 1.2;
    return Container(
      decoration: BoxDecoration(
        color: ls.isFx ? Colors.transparent : ls.bg,
        border: borderColor == null
            ? null
            : Border(
                bottom: BorderSide(color: borderColor, width: borderWidth),
              ),
      ),
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 8, left: 6, right: 10, bottom: 10),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: ls.text),
          ),
          LsAvatar(name: peer.alias, fingerprint: peer.fingerprint, size: 38, online: online),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  peer.alias,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ls.text,
                    fontSize: ls.isPixel ? 15 : 16,
                    fontWeight: ls.isHolo ? FontWeight.w900 : FontWeight.w600,
                    height: 1.2,
                    fontFamily: ls.isPixel ? kLsPixelFont : null,
                    letterSpacing: ls.isNeon ? 0.8 : 0,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ls.textDim,
                    fontSize: ls.isPixel ? 10.5 : 11.5,
                    height: 1.2,
                    fontFamily: ls.isPixel
                        ? kLsPixelFont
                        : ls.isNeon
                        ? 'monospace'
                        : null,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: lsT(context, '搜索聊天', 'Search chat'),
            onPressed: onSearch,
            icon: Icon(Icons.search_rounded, color: ls.isNeon ? ls.accent : ls.textDim),
          ),
          PopupMenuButton<String>(
            tooltip: lsT(context, '聊天操作', 'Chat actions'),
            icon: Icon(Icons.more_horiz_rounded, color: ls.isNeon ? ls.accent : ls.textDim),
            color: ls.isNeon ? const Color(0xFF0A1122) : ls.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                ls.isPixel
                    ? 3
                    : ls.isNeon
                    ? 8
                    : ls.isHolo
                    ? 14
                    : Ls.rMd,
              ),
              side: ls.isPixel || ls.isHolo
                  ? BorderSide(color: ls.line, width: 2)
                  : ls.isNeon
                  ? BorderSide(color: ls.accent.withValues(alpha: 0.4), width: 1.2)
                  : BorderSide.none,
            ),
            onSelected: (v) {
              if (v == 'search') onSearch();
              if (v == 'select') onSelect();
              if (v == 'trust') onTrust();
              if (v == 'clear') onClear();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'search',
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, size: 18, color: ls.textDim),
                    const SizedBox(width: 10),
                    Text(lsT(context, '搜索聊天', 'Search chat'), style: TextStyle(color: ls.text, fontSize: 13.5)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'select',
                child: Row(
                  children: [
                    Icon(Icons.checklist_rounded, size: 18, color: ls.textDim),
                    const SizedBox(width: 10),
                    Text(lsT(context, '多选消息', 'Select messages'), style: TextStyle(color: ls.text, fontSize: 13.5)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'trust',
                enabled: trusted || canTrust,
                child: Row(
                  children: [
                    Icon(trusted ? Icons.verified_user_rounded : Icons.add_moderator_outlined, size: 18, color: trusted ? ls.accent : ls.textDim),
                    const SizedBox(width: 10),
                    Text(
                      trusted ? lsT(context, '移出可信设备', 'Remove trusted device') : lsT(context, '信任此设备', 'Trust this device'),
                      style: TextStyle(color: trusted || canTrust ? ls.text : ls.textDim, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(height: 8),
              PopupMenuItem(
                value: 'clear',
                child: Text(lsT(context, '清空会话', 'Clear chat'), style: TextStyle(color: ls.text, fontSize: 13.5)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final LsColor ls;
  final String alias;

  const _EmptyHint({required this.ls, required this.alias});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                color: ls.isPixel
                    ? LsColor.pixelYellow
                    : ls.isNeon
                    ? ls.accent.withValues(alpha: 0.10)
                    : ls.isAurora
                    ? const Color(0xD9FFFFFF)
                    : ls.isHolo
                    ? null
                    : ls.accentSoft,
                gradient: ls.isHolo ? LsColor.holoGrad2 : null,
                borderRadius: BorderRadius.circular(
                  ls.isPixel
                      ? 3
                      : ls.isNeon
                      ? 8
                      : 20,
                ),
                border: ls.isPixel
                    ? Border.all(color: LsColor.pixelInk, width: 2)
                    : ls.isHolo
                    ? Border.all(color: LsColor.holoInk, width: 2)
                    : ls.isNeon
                    ? Border.all(color: ls.accent.withValues(alpha: 0.45))
                    : ls.isAurora
                    ? Border.all(color: Colors.white, width: 1.2)
                    : null,
                boxShadow: ls.isPixel
                    ? const [BoxShadow(color: LsColor.pixelInk, offset: Offset(3, 3))]
                    : ls.isHolo
                    ? const [BoxShadow(color: LsColor.holoInk, offset: Offset(3, 3))]
                    : null,
              ),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                color: ls.isPixel || ls.isHolo ? LsColor.holoInk : ls.accent,
                size: 28,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              lsT(context, '和 $alias 的会话', 'Chat with $alias'),
              style: TextStyle(color: ls.text, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              lsT(
                context,
                '文字会以 txt 经局域网直传，对方用 LanShare / LocalSend 都能收到。',
                'Messages are sent directly over the LAN. LanShare and LocalSend on the other device can receive them.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: ls.textDim, fontSize: 12.5, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeDivider extends StatelessWidget {
  final DateTime time;
  final LsColor ls;

  const _TimeDivider({required this.time, required this.ls});

  String get _label {
    final now = DateTime.now();
    final hm = '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(time.year, time.month, time.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return hm;
    if (diff == 1) return '昨天 $hm';
    if (time.year == now.year) return '${time.month}月${time.day}日 $hm';
    return '${time.year}/${time.month}/${time.day} $hm';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: ls.isPixel ? 8 : 10, vertical: ls.isPixel ? 3 : 4),
          decoration: BoxDecoration(
            color: ls.isPixel
                ? ls.surface
                : ls.isNeon
                ? const Color(0xFF0A1322)
                : ls.isHolo
                ? Colors.white
                : ls.isAurora
                ? const Color(0xB8FFFFFF)
                : ls.surfaceAlt,
            borderRadius: BorderRadius.circular(
              ls.isPixel
                  ? 2
                  : ls.isNeon
                  ? 4
                  : 999,
            ),
            border: ls.isPixel
                ? Border.all(color: LsColor.pixelInk, width: 1.8)
                : ls.isHolo
                ? Border.all(color: LsColor.holoInk, width: 1.6)
                : ls.isNeon
                ? Border.all(color: ls.accent.withValues(alpha: 0.35))
                : null,
            boxShadow: ls.isHolo ? const [BoxShadow(color: LsColor.holoInk, offset: Offset(1.5, 1.5))] : null,
          ),
          child: Text(
            _label,
            style: TextStyle(
              color: ls.isPixel || ls.isHolo
                  ? LsColor.holoInk
                  : ls.isNeon
                  ? ls.accent.withValues(alpha: 0.85)
                  : ls.textDim,
              fontSize: ls.isPixel ? 10 : 10.5,
              fontWeight: ls.isNeon || ls.isPixel ? FontWeight.w700 : FontWeight.w500,
              fontFamily: ls.isPixel
                  ? kLsPixelFont
                  : ls.isNeon
                  ? 'monospace'
                  : null,
              letterSpacing: ls.isNeon ? 0.5 : 0,
            ),
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;
  final LsColor ls;
  final VoidCallback onRetry;
  final VoidCallback onOpen;
  final VoidCallback onCopy;
  final VoidCallback onToggleSelect;
  final bool selecting;
  final bool selected;
  final String? replyPreview;
  final bool? replyIsMine;
  final VoidCallback? onReply;

  /// 来件正在接收中，以及实时进度 0..1
  final bool incomingActive;
  final double incomingProgress;
  final bool outgoingActive;
  final double outgoingProgress;

  const _Bubble({
    required this.message,
    required this.ls,
    required this.onRetry,
    required this.onOpen,
    required this.onCopy,
    required this.onToggleSelect,
    this.selecting = false,
    this.selected = false,
    this.replyPreview,
    this.replyIsMine,
    this.onReply,
    this.incomingActive = false,
    this.incomingProgress = 0,
    this.outgoingActive = false,
    this.outgoingProgress = 0,
  });

  @override
  Widget build(BuildContext context) {
    final out = message.outgoing;
    final outFg = ls.isHolo ? LsColor.holoInk : ls.bubbleOutText;
    final metaColor = out ? outFg.withValues(alpha: 0.88) : ls.textDim;

    // 气泡材质（按主题包切换）
    Color? bubbleBg;
    Gradient? bubbleGradient;
    Color? borderColor;
    double borderWidth = 1;
    List<BoxShadow>? shadow;
    Radius rMain = const Radius.circular(16);
    Radius rTail = const Radius.circular(5);

    if (ls.isAurora) {
      rMain = const Radius.circular(20);
      rTail = const Radius.circular(6);
      if (out) {
        bubbleGradient = LinearGradient(colors: ls.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight);
        borderColor = Colors.white.withValues(alpha: 0.38);
        shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 6))];
      } else {
        bubbleBg = const Color(0xD9FFFFFF);
        borderColor = Colors.white;
        borderWidth = 1.2;
        shadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, 4))];
      }
    } else if (ls.isNeon) {
      rMain = const Radius.circular(4);
      rTail = const Radius.circular(4);
      if (out) {
        bubbleGradient = LinearGradient(colors: ls.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight);
        borderColor = ls.accent.withValues(alpha: 0.75);
        borderWidth = 1.2;
        shadow = [BoxShadow(color: const Color(0xFFFF3D9A).withValues(alpha: 0.30), blurRadius: 14, offset: const Offset(0, 4))];
      } else {
        bubbleBg = const Color(0xFF0D1526);
        borderColor = ls.accent.withValues(alpha: 0.30);
        borderWidth = 1;
      }
    } else if (ls.isPixel) {
      rMain = const Radius.circular(3);
      rTail = const Radius.circular(3);
      borderColor = LsColor.pixelInk;
      borderWidth = 2.2;
      shadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(3, 3))];
      bubbleBg = out ? LsColor.pixelBlue : ls.bubbleIn;
    } else if (ls.isHolo) {
      rMain = const Radius.circular(18);
      rTail = const Radius.circular(5);
      borderColor = LsColor.holoInk;
      borderWidth = 2;
      shadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(3, 3))];
      if (out) {
        bubbleGradient = const LinearGradient(colors: LsColor.holoColors, begin: Alignment.topLeft, end: Alignment.bottomRight);
      } else {
        bubbleBg = Colors.white;
      }
    } else {
      if (out) {
        bubbleGradient = LinearGradient(colors: ls.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight);
        shadow = [BoxShadow(color: ls.bubbleOut.first.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 4))];
      } else {
        bubbleBg = ls.bubbleIn;
        borderColor = ls.line;
      }
    }

    final bubbleStyle = LsPersonalizationScope.of(context).bubbleStyle;
    final radius = switch (bubbleStyle) {
      LsBubbleStyle.theme => BorderRadius.only(
        topLeft: rMain,
        topRight: rMain,
        bottomLeft: out ? rMain : rTail,
        bottomRight: out ? rTail : rMain,
      ),
      LsBubbleStyle.rounded => BorderRadius.circular(22),
      LsBubbleStyle.compact => BorderRadius.circular(10),
      LsBubbleStyle.classic => BorderRadius.circular(3),
    };
    if (bubbleStyle != LsBubbleStyle.theme) {
      borderColor = ls.line;
      borderWidth = 1;
    }

    final isHardInk = ls.isPixel || ls.isHolo;
    final fileFg = out ? outFg : (isHardInk ? const Color(0xFF17142B) : ls.accent);
    final fileBoxBg = out
        ? (ls.isHolo ? Colors.white.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.18))
        : (ls.isPixel
              ? LsColor.pixelYellow
              : ls.isHolo
              ? const Color(0xFFF1EEFF)
              : ls.accentSoft);
    final fileRadius = ls.isPixel
        ? 2.0
        : ls.isNeon
        ? 4.0
        : 10.0;

    final content = message.kind == ChatMessageKind.text
        ? GestureDetector(
            onLongPress: onCopy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (replyPreview != null)
                  Container(
                    constraints: const BoxConstraints(maxWidth: 240),
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.fromLTRB(8, 5, 9, 5),
                    decoration: BoxDecoration(
                      color: (out ? outFg : ls.accent).withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(ls.isPixel ? 2 : 8),
                      border: Border(left: BorderSide(color: out ? outFg : ls.accent, width: 2.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          replyIsMine == true ? lsT(context, '引用我的消息', 'Quoted from you') : lsT(context, '引用对方的消息', 'Quoted from peer'),
                          style: TextStyle(color: out ? outFg : ls.accent, fontSize: 10, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          replyPreview!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: out ? outFg.withValues(alpha: 0.9) : ls.textDim, fontSize: 11.5, height: 1.3),
                        ),
                      ],
                    ),
                  ),
                Text(
                  message.text ?? '',
                  style: TextStyle(
                    color: out ? outFg : ls.text,
                    fontSize: ls.isPixel ? 13.5 : 14.5,
                    height: 1.45,
                    fontFamily: ls.isPixel ? kLsPixelFont : null,
                  ),
                ),
              ],
            ),
          )
        : GestureDetector(
            // Outgoing originals and completed incoming files can be opened.
            // Never open an in-progress/failed incoming partial file.
            onTap: message.localPath != null && (out || message.status == ChatMessageStatus.done) ? onOpen : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isImage) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      ls.isPixel
                          ? 2
                          : ls.isNeon
                          ? 3
                          : 12,
                    ),
                    child: message.localPath!.startsWith('content://')
                        ? Image(
                            image: ResizeImage.resizeIfNeeded(640, null, ContentUriImage(Uri.parse(message.localPath!))),
                            width: 190,
                            height: 190 * 0.72,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          )
                        : Image.file(
                            File(message.localPath!),
                            width: 190,
                            height: 190 * 0.72,
                            fit: BoxFit.cover,
                            cacheWidth: 640,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: fileBoxBg,
                        borderRadius: BorderRadius.circular(fileRadius),
                        border: !out && isHardInk ? Border.all(color: const Color(0xFF17142B), width: 1.6) : null,
                      ),
                      child: Icon(
                        Icons.insert_drive_file_rounded,
                        size: 18,
                        color: fileFg,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            message.fileName ?? '文件',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: out ? outFg : ls.text,
                              fontSize: ls.isPixel ? 12.5 : 13.5,
                              fontWeight: isHardInk ? FontWeight.w700 : FontWeight.w500,
                              height: 1.3,
                              fontFamily: ls.isPixel ? kLsPixelFont : null,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                message.fileSize.asReadableFileSize,
                                style: TextStyle(
                                  color: out ? outFg.withValues(alpha: 0.9) : ls.textDim,
                                  fontSize: 11.5,
                                  height: 1.2,
                                ),
                              ),
                              if (!out && message.localPath != null) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.open_in_new_rounded, size: 11, color: isHardInk ? const Color(0xFF17142B) : ls.accent),
                              ],
                            ],
                          ),
                          if (message.status == ChatMessageStatus.sending) ...[
                            const SizedBox(height: 6),
                            if (incomingActive) ...[
                              LsProgress(value: incomingProgress, height: 5),
                              const SizedBox(height: 3),
                              Text(
                                incomingProgress <= 0
                                    ? lsT(context, '正在接收…', 'Receiving…')
                                    : lsT(
                                        context,
                                        '正在接收 ${(incomingProgress * 100).clamp(0, 100).round()}%',
                                        'Receiving ${(incomingProgress * 100).clamp(0, 100).round()}%',
                                      ),
                                style: TextStyle(
                                  color: out ? outFg.withValues(alpha: 0.9) : ls.textDim,
                                  fontSize: 10.5,
                                  height: 1.2,
                                ),
                              ),
                            ] else if (outgoingActive) ...[
                              LsProgress(value: outgoingProgress, height: 5),
                              const SizedBox(height: 3),
                              Text(
                                outgoingProgress <= 0
                                    ? lsT(context, '正在发送…', 'Sending…')
                                    : lsT(
                                        context,
                                        '正在发送 ${(outgoingProgress * 100).clamp(0, 100).round()}%',
                                        'Sending ${(outgoingProgress * 100).clamp(0, 100).round()}%',
                                      ),
                                style: TextStyle(
                                  color: out ? outFg.withValues(alpha: 0.9) : ls.textDim,
                                  fontSize: 10.5,
                                  height: 1.2,
                                ),
                              ),
                            ] else ...[
                              LsProgress(value: 0, height: 5, animated: true),
                            ],
                          ],
                          if (!out && message.status == ChatMessageStatus.failed) ...[
                            const SizedBox(height: 4),
                            Text(
                              lsT(context, '未完成（对方取消了发送或连接中断）', 'Incomplete (sender canceled or connection was interrupted)'),
                              style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.2),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onToggleSelect,
      onTap: selecting ? onToggleSelect : null,
      child: Align(
        alignment: out ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * 0.74).clamp(220.0, 560.0)),
          padding: EdgeInsets.fromLTRB(ls.isPixel ? 12 : 14, ls.isPixel ? 9 : 10, ls.isPixel ? 12 : 14, 8),
          decoration: BoxDecoration(
            gradient: bubbleGradient,
            color: bubbleBg,
            borderRadius: radius,
            border: borderColor == null ? null : Border.all(color: borderColor, width: borderWidth),
            boxShadow: shadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              content,
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selecting) ...[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onToggleSelect,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          size: 17,
                          color: out ? outFg : ls.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                  ],
                  Text(
                    _hhmm(message.time),
                    style: TextStyle(
                      color: metaColor,
                      fontSize: 10.5,
                      height: 1.2,
                      fontFamily: ls.isNeon ? 'monospace' : null,
                    ),
                  ),
                  if (onReply != null && message.status == ChatMessageStatus.done) ...[
                    const SizedBox(width: 6),
                    _MetaAction(
                      label: lsT(context, '回复', 'Reply'),
                      icon: Icons.reply_rounded,
                      color: out ? outFg : ls.accent,
                      radius: _metaRadius,
                      onTap: onReply!,
                    ),
                  ],
                  if (out) ...[
                    const SizedBox(width: 5),
                    if (message.status == ChatMessageStatus.failed)
                      _MetaAction(label: lsT(context, '重试', 'Retry'), icon: Icons.refresh_rounded, color: outFg, radius: _metaRadius, onTap: onRetry)
                    else ...[
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: _statusIcon(message.status, outFg)),
                      const SizedBox(width: 3),
                      Text(
                        message.status == ChatMessageStatus.done ? lsT(context, '已发送', 'Sent') : lsT(context, '发送中', 'Sending'),
                        style: TextStyle(color: outFg.withValues(alpha: 0.9), fontSize: 10.5, height: 1.2),
                      ),
                    ],
                  ],
                  if (message.status == ChatMessageStatus.done && message.kind == ChatMessageKind.file && message.localPath != null) ...[
                    const SizedBox(width: 6),
                    _MetaAction(
                      label: lsT(context, '打开', 'Open'),
                      icon: Icons.open_in_new_rounded,
                      color: out ? outFg : ls.accent,
                      radius: _metaRadius,
                      onTap: onOpen,
                    ),
                  ] else if (!out && message.status == ChatMessageStatus.done && message.kind == ChatMessageKind.file) ...[
                    const SizedBox(width: 6),
                    Text(
                      lsT(context, '已保存', 'Saved'),
                      style: TextStyle(color: ls.textDim, fontSize: 10.5, height: 1.2),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusIcon(ChatMessageStatus status, Color fg) {
    switch (status) {
      case ChatMessageStatus.sending:
        return SizedBox(
          width: 9,
          height: 9,
          child: CircularProgressIndicator(strokeWidth: 1.4, color: fg.withValues(alpha: 0.8)),
        );
      case ChatMessageStatus.done:
        return Icon(Icons.check_rounded, size: 12, color: fg.withValues(alpha: 0.85));
      case ChatMessageStatus.failed:
        return Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: fg.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(6)),
          child: Icon(Icons.priority_high_rounded, size: 11, color: fg),
        );
    }
  }

  double get _metaRadius => ls.isPixel
      ? 3
      : ls.isNeon
      ? 6
      : ls.isHolo
      ? 10
      : 999;

  /// 本地已经落盘的图片才做缩略图，其余仍走文件气泡
  bool get _isImage {
    if (message.kind != ChatMessageKind.file || message.localPath == null) return false;
    final name = (message.fileName ?? message.localPath ?? '').toLowerCase();
    return name.endsWith('.png') ||
        name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        name.endsWith('.webp') ||
        name.endsWith('.gif') ||
        name.endsWith('.bmp');
  }

  static String _hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _CompletionBurst extends StatefulWidget {
  final LsColor ls;
  final bool full;
  final String label;
  const _CompletionBurst({required this.ls, required this.full, required this.label});
  @override
  State<_CompletionBurst> createState() => _CompletionBurstState();
}

class _CompletionBurstState extends State<_CompletionBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 680))..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ls = widget.ls;
    final colors = [
      ls.accent,
      ...ls.bubbleOut,
      if (ls.isPixel) LsColor.pixelYellow,
      if (ls.isNeon) LsColor.neonMagenta,
      if (ls.isHolo) const Color(0xFFFF8FD0),
    ];
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_controller.value);
        final fade = (1 - _controller.value).clamp(0.0, 1.0);
        return Center(
          child: Opacity(
            opacity: fade,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 128,
                  height: 128,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _BurstPainter(progress: t, colors: colors, full: widget.full, pixel: ls.isPixel, dark: ls.isDark),
                        ),
                      ),
                      Transform.scale(
                        scale: 0.72 + 0.28 * t,
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: ls.surface,
                            shape: ls.isPixel || ls.isNeon ? BoxShape.rectangle : BoxShape.circle,
                            borderRadius: ls.isPixel || ls.isNeon ? BorderRadius.circular(ls.isPixel ? 5 : 12) : null,
                            border: Border.all(color: ls.accent, width: ls.isPixel ? 2.2 : 1.8),
                            boxShadow: [BoxShadow(color: ls.accent.withValues(alpha: 0.26), blurRadius: 20, offset: const Offset(0, 6))],
                          ),
                          child: Icon(Icons.done_rounded, size: 30, color: ls.accent),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: ls.surface,
                    borderRadius: BorderRadius.circular(ls.isPixel ? 3 : 14),
                    border: Border.all(color: ls.accent.withValues(alpha: 0.55)),
                  ),
                  child: Text(
                    widget.label,
                    style: TextStyle(color: ls.text, fontSize: 13.5, fontWeight: FontWeight.w800, fontFamily: ls.isPixel ? kLsPixelFont : null),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BurstPainter extends CustomPainter {
  final double progress;
  final List<Color> colors;
  final bool full;
  final bool pixel;
  final bool dark;
  const _BurstPainter({required this.progress, required this.colors, required this.full, required this.pixel, required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = pixel ? 3 : 2
      ..color = colors.first.withValues(alpha: (1 - progress) * 0.75);
    canvas.drawCircle(c, 22 + 38 * progress, ring);
    if (!full) return;
    final count = pixel ? 8 : 12;
    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + i * math.pi * 2 / count;
      final distance = 24 + 38 * progress + (i.isEven ? 4 : 0);
      final pos = c + Offset(math.cos(angle), math.sin(angle)) * distance;
      final color = colors[i % colors.length].withValues(alpha: (1 - progress) * 0.95);
      final paint = Paint()..color = color;
      if (pixel) {
        canvas.drawRect(Rect.fromCenter(center: pos, width: 5, height: 5), paint);
      } else {
        canvas.drawCircle(pos, (i % 3 == 0 ? 3.2 : 2.1) * (1 - progress * 0.4), paint);
        if (i % 4 == 0) {
          final cross = Paint()
            ..color = color
            ..strokeWidth = 1.4;
          canvas.drawLine(pos - const Offset(4, 0), pos + const Offset(4, 0), cross);
          canvas.drawLine(pos - const Offset(0, 4), pos + const Offset(0, 4), cross);
        }
      }
    }
    if (dark) canvas.drawCircle(c, 30 + 10 * progress, Paint()..color = colors.first.withValues(alpha: (1 - progress) * 0.10));
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.progress != progress || old.colors != colors || old.full != full;
}

/// Text-labelled action inside a bubble's metadata row. The old failure affordance
/// was a tiny icon-only tap target with no visible action name.
class _MetaAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final double radius;
  final VoidCallback onTap;

  const _MetaAction({required this.label, required this.icon, required this.color, this.radius = 999, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32, minWidth: 44),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: color.withValues(alpha: 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700, height: 1.1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final bool sending;
  final LsColor ls;
  final VoidCallback onSend;
  final VoidCallback onAttach;
  final ChatMessage? replyingTo;
  final VoidCallback onCancelReply;

  const _Composer({
    required this.controller,
    required this.enabled,
    required this.sending,
    required this.ls,
    required this.onSend,
    required this.onAttach,
    required this.replyingTo,
    required this.onCancelReply,
  });

  @override
  Widget build(BuildContext context) {
    // ---- 左侧加号按钮 ----
    Color attachBg;
    Color attachBorder;
    double attachBorderW = 1;
    double attachRadius = 14;
    List<BoxShadow>? attachShadow;
    Color attachFg = enabled ? ls.accent : ls.textDim;
    if (ls.isAurora) {
      attachBg = const Color(0xD9FFFFFF);
      attachBorder = Colors.white;
      attachBorderW = 1.2;
      attachRadius = 999;
      attachShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.12), blurRadius: 10, offset: const Offset(0, 3))];
      attachFg = enabled ? ls.accent : ls.textDim;
    } else if (ls.isNeon) {
      attachBg = const Color(0xFF0A1322);
      attachBorder = ls.accent.withValues(alpha: 0.40);
      attachBorderW = 1.2;
      attachRadius = 6;
      attachFg = enabled ? LsColor.neonCyan : ls.textDim;
    } else if (ls.isPixel) {
      attachBg = ls.surface;
      attachBorder = LsColor.pixelInk;
      attachBorderW = 2;
      attachRadius = 3;
      attachShadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2, 2))];
      attachFg = enabled ? LsColor.pixelInk : ls.textDim;
    } else if (ls.isHolo) {
      attachBg = Colors.white;
      attachBorder = LsColor.holoInk;
      attachBorderW = 2;
      attachRadius = 999;
      attachShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))];
      attachFg = enabled ? LsColor.holoInk : ls.textDim;
    } else {
      attachBg = ls.surface;
      attachBorder = ls.line;
    }

    // ---- 中间输入框 ----
    Color fieldBg = ls.field;
    Color fieldBorder = ls.line;
    double fieldBorderW = 1;
    double fieldRadius = 14;
    List<BoxShadow>? fieldShadow;
    if (ls.isAurora) {
      fieldBg = const Color(0xD9FFFFFF);
      fieldBorder = const Color(0xF2FFFFFF);
      fieldBorderW = 1.2;
      fieldRadius = 22;
      fieldShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 3))];
    } else if (ls.isNeon) {
      fieldBg = const Color(0xFF0A1322);
      fieldBorder = ls.accent.withValues(alpha: 0.36);
      fieldBorderW = 1.2;
      fieldRadius = 8;
    } else if (ls.isPixel) {
      fieldBg = ls.surface;
      fieldBorder = LsColor.pixelInk;
      fieldBorderW = 2;
      fieldRadius = 3;
      fieldShadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2.5, 2.5))];
    } else if (ls.isHolo) {
      fieldBg = Colors.white;
      fieldBorder = LsColor.holoInk;
      fieldBorderW = 2;
      fieldRadius = 999;
      fieldShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2.5, 2.5))];
    }

    // ---- 右侧发送按钮 ----
    Color? sendBg;
    Gradient? sendGradient;
    Color sendBorder = Colors.transparent;
    double sendBorderW = 1;
    double sendRadius = 14;
    List<BoxShadow>? sendShadow;
    Color sendFg = Colors.white;
    if (ls.isAurora) {
      sendRadius = 999;
      sendGradient = enabled ? ls.grad : LinearGradient(colors: [ls.surfaceAlt, ls.surfaceAlt]);
      sendBorder = Colors.white.withValues(alpha: 0.4);
      sendFg = enabled ? Colors.white : ls.textDim;
      if (enabled) sendShadow = [BoxShadow(color: ls.accent.withValues(alpha: 0.32), blurRadius: 12, offset: const Offset(0, 4))];
    } else if (ls.isNeon) {
      sendRadius = 6;
      sendBg = enabled ? LsColor.neonCyan : ls.surfaceAlt;
      sendBorder = enabled ? LsColor.neonCyan : ls.line;
      sendBorderW = 1.2;
      sendFg = enabled ? const Color(0xFF04121A) : ls.textDim;
      if (enabled) sendShadow = [BoxShadow(color: LsColor.neonCyan.withValues(alpha: 0.42), blurRadius: 12, offset: const Offset(0, 3))];
    } else if (ls.isPixel) {
      sendRadius = 3;
      sendBg = enabled ? LsColor.pixelBlue : ls.surfaceAlt;
      sendBorder = LsColor.pixelInk;
      sendBorderW = 2;
      sendFg = enabled ? Colors.white : ls.textDim;
      if (enabled) sendShadow = const [BoxShadow(color: LsColor.pixelInk, offset: Offset(2, 2))];
    } else if (ls.isHolo) {
      sendRadius = 999;
      sendGradient = enabled ? LsColor.holoGrad2 : LinearGradient(colors: [ls.surfaceAlt, ls.surfaceAlt]);
      sendBorder = LsColor.holoInk;
      sendBorderW = 2;
      sendFg = enabled ? LsColor.holoInk : ls.textDim;
      if (enabled) sendShadow = const [BoxShadow(color: LsColor.holoInk, offset: Offset(2, 2))];
    } else {
      sendGradient = LinearGradient(
        colors: enabled ? ls.bubbleOut : [ls.surfaceAlt, ls.surfaceAlt],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
      sendFg = enabled ? Colors.white : ls.textDim;
    }

    final composer = Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, MediaQuery.paddingOf(context).bottom + 8),
      color: ls.isFx ? Colors.transparent : ls.bg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GestureDetector(
            onTap: enabled && !sending ? onAttach : null,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: attachBg,
                borderRadius: BorderRadius.circular(attachRadius),
                border: Border.all(color: attachBorder, width: attachBorderW),
                boxShadow: attachShadow,
              ),
              child: Icon(Icons.add_rounded, size: 22, color: attachFg),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 42, maxHeight: 122),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: fieldBg,
                borderRadius: BorderRadius.circular(fieldRadius),
                border: Border.all(color: fieldBorder, width: fieldBorderW),
                boxShadow: fieldShadow,
              ),
              child: TextField(
                controller: controller,
                enabled: enabled,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                style: TextStyle(
                  color: ls.text,
                  fontSize: ls.isPixel ? 13 : 14.5,
                  height: 1.4,
                  fontFamily: ls.isPixel ? kLsPixelFont : null,
                ),
                cursorColor: ls.isPixel ? LsColor.pixelBlue : ls.accent,
                cursorWidth: ls.isPixel ? 2.4 : 1.6,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintText: enabled ? lsT(context, '发送消息…', 'Send a message…') : lsT(context, '设备不在线', 'Device offline'),
                  hintStyle: TextStyle(color: ls.textDim, fontSize: ls.isPixel ? 12.5 : 14),
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: enabled && !sending ? onSend : null,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: sendBg,
                gradient: sendGradient,
                borderRadius: BorderRadius.circular(sendRadius),
                border: Border.all(color: sendBorder, width: sendBorderW),
                boxShadow: sendShadow,
              ),
              child: sending
                  ? Padding(
                      padding: const EdgeInsets.all(13),
                      child: CircularProgressIndicator(strokeWidth: 2, color: sendFg),
                    )
                  : Icon(Icons.arrow_upward_rounded, color: sendFg, size: 20),
            ),
          ),
        ],
      ),
    );
    final quoted = replyingTo;
    if (quoted == null) return composer;
    final quoteText = quoted.kind == ChatMessageKind.text
        ? (quoted.text ?? '').replaceAll('\n', ' ')
        : (quoted.fileName ?? lsT(context, '文件', 'File'));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          decoration: BoxDecoration(
            color: ls.accentSoft.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(ls.isPixel ? 3 : 11),
            border: Border(left: BorderSide(color: ls.accent, width: 2.5)),
          ),
          child: Row(
            children: [
              Icon(Icons.reply_rounded, size: 16, color: ls.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      quoted.outgoing ? lsT(context, '回复我', 'Replying to yourself') : lsT(context, '回复对方', 'Replying to peer'),
                      style: TextStyle(color: ls.accent, fontSize: 10.5, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      quoteText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ls.text, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: lsT(context, '取消回复', 'Cancel reply'),
                onPressed: onCancelReply,
                icon: Icon(Icons.close_rounded, size: 17, color: ls.textDim),
              ),
            ],
          ),
        ),
        composer,
      ],
    );
  }
}
