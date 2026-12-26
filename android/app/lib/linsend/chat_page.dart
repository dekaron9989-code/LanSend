import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/linsend/chat_store.dart';
import 'package:localsend_app/linsend/ls_style.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/open_local.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/scan_facade.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/file_picker.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// LanSend 会话页：聊天式收发（文字按 txt 走标准协议，与桌面端 / LocalSend 互通）。
class LinsendChatPage extends StatefulWidget {
  final Device? device;
  final ChatPeer peer;

  /// 系统「分享到 LanSend」进来的文件：进来就自动发一次
  final List<CrossFile> sharedFiles;

  const LinsendChatPage({required this.device, required this.peer, this.sharedFiles = const [], super.key});

  @override
  State<LinsendChatPage> createState() => _LinsendChatPageState();
}

class _LinsendChatPageState extends State<LinsendChatPage> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  bool _reconnecting = false;

  String get _fp => widget.peer.fingerprint;

  @override
  void initState() {
    super.initState();
    ChatStore.instance.load();
    ChatStore.instance.markRead(_fp);
    ChatStore.instance.addListener(_onStoreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToBottom();
      if (widget.sharedFiles.isNotEmpty) _sendShared(widget.sharedFiles);
    });
  }

  /// 分享进来的文件：直接按「选好的文件」走一次发送
  Future<void> _sendShared(List<CrossFile> files) async {
    if (widget.device == null || !_online) {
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
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (!mounted) return;
    ChatStore.instance.markRead(_fp);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  /// 在线判定：必须有可达的 HTTP 通道；刚手动连接成功的设备可能还没带 channel 信息，视为在线。
  bool get _online {
    final d = widget.device;
    if (d == null) return false;
    final channels = d.channels.whereType<HttpChannel>().toList();
    if (channels.isEmpty) return true;
    return channels.any((c) => c.outbound == ChannelOutbound.reachable);
  }

  String get _subtitle {
    final device = widget.device;
    if (device == null) return '离线 · 从首页重新连接后可发送';
    if (!_online) return '离线 · 点下方重新连接';
    final channel = device.channels.whereType<HttpChannel>().firstOrNull;
    final host = channel?.host ?? device.ip ?? '';
    final port = channel?.port ?? device.port;
    final proto = (channel?.https ?? device.https) ? 'https' : 'http';
    return '在线 · $host:$port · $proto';
  }

  Future<void> _reconnect() async {
    if (_reconnecting) return;
    setState(() => _reconnecting = true);
    try {
      await context.global.dispatchAsync(StartSmartScan());
    } catch (_) {}
    if (!mounted) return;
    setState(() => _reconnecting = false);
    if (!_online) showLsToast(context, '还没找到该设备，确认对方打开了 LanSend', error: true);
  }

  Future<void> _sendText() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending || !_online) return;
    _controller.clear();
    final now = DateTime.now();
    final name = 'LanSend-消息-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}.txt';
    final bytes = utf8.encode(text);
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
    if (widget.device == null || !_online) {
      showLsToast(context, '设备不在线，先重新连接', error: true);
      return;
    }
    await context.ref.global.dispatchAsync(
      PickFileAction(option: FilePickerOption.file, context: context),
    );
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
      await _send([_textFile(message.fileName ?? 'LanSend-消息.txt', bytes)], [message]);
      return;
    }
    final path = message.localPath;
    final f = File(path ?? '');
    if (path == null || !f.existsSync()) {
      showLsToast(context, '本地文件已不存在，无法重发', error: true);
      return;
    }
    final name = path.split(Platform.pathSeparator).last;
    final cross = CrossFile(
      name: name,
      fileType: _fileTypeOf(name),
      size: f.lengthSync(),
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
    final device = widget.device;
    if (device == null) {
      for (final b in bubbles) {
        ChatStore.instance.updateMessageStatus(_fp, b.id, ChatMessageStatus.failed);
      }
      return;
    }
    setState(() => _sending = true);
    // 只按「本次新产生的会话」判定成败，历史失败记录不再影响后续每一条消息
    final before = context.ref.read(sendProvider).keys.toSet();
    var ok = true;
    try {
      await context.ref.notifier(sendProvider).startSession(
            target: device,
            files: files,
            background: true,
          );
      final added = context.ref
          .read(sendProvider)
          .entries
          .where((e) => !before.contains(e.key))
          .map((e) => e.value)
          .toList();
      ok = added.every(_isSuccess);
    } catch (e) {
      ok = false;
      debugPrint('LanSend send failed: $e');
    }
    for (final b in bubbles) {
      ChatStore.instance.updateMessageStatus(_fp, b.id, ok ? ChatMessageStatus.done : ChatMessageStatus.failed);
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) showLsToast(context, '发送失败，点消息右侧红色感叹号可重发', error: true);
    _afterAdd();
  }

  static bool _isSuccess(dynamic session) {
    switch (session.status as SessionStatus) {
      case SessionStatus.finished:
        return true;
      case SessionStatus.waiting:
      case SessionStatus.recipientBusy:
      case SessionStatus.sending:
        // startSession 已 await 完成，仍停留在进行中说明没有真正完成
        return false;
      case SessionStatus.declined:
      case SessionStatus.tooManyAttempts:
      case SessionStatus.finishedWithErrors:
      case SessionStatus.canceledBySender:
      case SessionStatus.canceledByReceiver:
        return false;
    }
  }

  void _afterAdd() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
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

  @override
  Widget build(BuildContext context) {
    final ls = LsColor.of(context);
    return AnimatedBuilder(
      animation: ChatStore.instance,
      builder: (context, _) {
        final messages = ChatStore.instance.messagesOf(_fp);
        return Scaffold(
          backgroundColor: ls.bg,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(64),
            child: _Header(
              peer: widget.peer,
              subtitle: _subtitle,
              online: _online,
              ls: ls,
              onClear: () async {
                final yes = await _confirmClear(context, ls);
                if (yes == true) {
                  ChatStore.instance.clearPeer(_fp);
                  if (context.mounted) Navigator.of(context).maybePop();
                }
              },
            ),
          ),
          body: Column(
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
                          '对方当前不可达，消息会一发出就失败',
                          style: TextStyle(color: ls.isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309), fontSize: 11.5),
                        ),
                      ),
                      GestureDetector(
                        onTap: _reconnecting ? null : _reconnect,
                        child: Text(
                          _reconnecting ? '搜索中…' : '重新连接',
                          style: TextStyle(color: ls.accent, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: messages.isEmpty
                    ? _EmptyHint(ls: ls, alias: widget.peer.alias)
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final m = messages[index];
                          // ④ 会话页细节：间隔超过 5 分钟就插一条时间分隔
                          final prev = index == 0 ? null : messages[index - 1];
                          final showTime = prev == null || m.time.difference(prev.time).inMinutes >= 5;
                          return Column(
                            children: [
                              if (showTime) _TimeDivider(time: m.time, ls: ls),
                              _Bubble(
                                message: m,
                                ls: ls,
                                onRetry: () => _resend(m),
                                onOpen: () => _openReceived(m),
                                onCopy: () => _copyText(m),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              _Composer(
                controller: _controller,
                enabled: _online,
                sending: _sending,
                ls: ls,
                onSend: _sendText,
                onAttach: _sendFiles,
              ),
            ],
          ),
        );
      },
    );
  }

  static Future<bool?> _confirmClear(BuildContext context, LsColor ls) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ls.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ls.rLg)),
        title: Text('清空会话', style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w700)),
        content: Text('将删除本设备在本机的所有聊天记录，且不可恢复。', style: TextStyle(color: ls.textDim, fontSize: 13, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('取消', style: TextStyle(color: ls.textDim))),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('清空', style: TextStyle(color: Color(0xFFEF4444)))),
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
  final VoidCallback onClear;

  const _Header({required this.peer, required this.subtitle, required this.online, required this.ls, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: ls.bg,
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
                  style: TextStyle(color: ls.text, fontSize: 16, fontWeight: FontWeight.w600, height: 1.2),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ls.textDim, fontSize: 11.5, height: 1.2),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '',
            icon: Icon(Icons.more_horiz_rounded, color: ls.textDim),
            color: ls.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ls.rMd)),
            onSelected: (v) {
              if (v == 'clear') onClear();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'clear', child: Text('清空会话', style: TextStyle(color: ls.text, fontSize: 13.5))),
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
              decoration: BoxDecoration(color: ls.accentSoft, borderRadius: BorderRadius.circular(20)),
              child: Icon(Icons.chat_bubble_outline_rounded, color: ls.accent, size: 28),
            ),
            const SizedBox(height: 14),
            Text('和 $alias 的会话', style: TextStyle(color: ls.text, fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              '文字会以 txt 经局域网直传，对方用 LanSend / LocalSend 都能收到。',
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: ls.surfaceAlt, borderRadius: BorderRadius.circular(999)),
          child: Text(_label, style: TextStyle(color: ls.textDim, fontSize: 10.5, fontWeight: FontWeight.w500)),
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

  const _Bubble({
    required this.message,
    required this.ls,
    required this.onRetry,
    required this.onOpen,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final out = message.outgoing;
    final radius = BorderRadius.only(      topLeft: const Radius.circular(16),
      topRight: const Radius.circular(16),
      bottomLeft: Radius.circular(out ? 16 : 5),
      bottomRight: Radius.circular(out ? 5 : 16),
    );

    final content = message.kind == ChatMessageKind.text
        ? GestureDetector(
            onLongPress: onCopy,
            child: Text(
              message.text ?? '',
              style: TextStyle(color: out ? ls.bubbleOutText : ls.text, fontSize: 14.5, height: 1.45),
            ),
          )
        : GestureDetector(
            onTap: out ? null : onOpen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isImage) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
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
                    color: out ? Colors.white.withValues(alpha: 0.18) : ls.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.insert_drive_file_rounded,
                    size: 18,
                    color: out ? Colors.white : ls.accent,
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
                          color: out ? ls.bubbleOutText : ls.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            message.fileSize.asReadableFileSize,
                            style: TextStyle(
                              color: out ? Colors.white.withValues(alpha: 0.8) : ls.textDim,
                              fontSize: 11.5,
                              height: 1.2,
                            ),
                          ),
                          if (!out && message.localPath != null) ...[
                            const SizedBox(width: 6),
                            Icon(Icons.open_in_new_rounded, size: 11, color: ls.accent),
                          ],
                        ],
                      ),
                      if (message.status == ChatMessageStatus.sending) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            backgroundColor: out ? Colors.white.withValues(alpha: 0.25) : ls.surfaceAlt,
                            valueColor: AlwaysStoppedAnimation<Color>(out ? Colors.white : ls.accent),
                          ),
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

    return Align(
      alignment: out ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.74),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          gradient: out ? LinearGradient(colors: ls.bubbleOut, begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
          color: out ? null : ls.bubbleIn,
          borderRadius: radius,
          border: out ? null : Border.all(color: ls.line),
          boxShadow: out
              ? [BoxShadow(color: ls.bubbleOut.first.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 4))]
              : null,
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
                Text(
                  _hhmm(message.time),
                  style: TextStyle(
                    color: out ? Colors.white.withValues(alpha: 0.72) : ls.textDim,
                    fontSize: 10.5,
                    height: 1.2,
                  ),
                ),
                if (out) ...[
                  const SizedBox(width: 5),
                  GestureDetector(onTap: message.status == ChatMessageStatus.failed ? onRetry : null, child: _statusIcon(message.status)),
                  if (message.status == ChatMessageStatus.done) ...[
                    const SizedBox(width: 3),
                    Text(
                      message.kind == ChatMessageKind.file ? '已接收' : '已送达',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 10.5, height: 1.2),
                    ),
                  ],
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusIcon(ChatMessageStatus status) {
    switch (status) {
      case ChatMessageStatus.sending:
        return SizedBox(
          width: 9,
          height: 9,
          child: CircularProgressIndicator(strokeWidth: 1.4, color: Colors.white.withValues(alpha: 0.8)),
        );
      case ChatMessageStatus.done:
        return Icon(Icons.check_rounded, size: 12, color: Colors.white.withValues(alpha: 0.85));
      case ChatMessageStatus.failed:
        return Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(6)),
          child: const Icon(Icons.priority_high_rounded, size: 11, color: Colors.white),
        );
    }
  }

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

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final bool sending;
  final LsColor ls;
  final VoidCallback onSend;
  final VoidCallback onAttach;

  const _Composer({
    required this.controller,
    required this.enabled,
    required this.sending,
    required this.ls,
    required this.onSend,
    required this.onAttach,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, MediaQuery.paddingOf(context).bottom + 8),
      color: ls.bg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GestureDetector(
            onTap: enabled ? onAttach : null,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: ls.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ls.line),
              ),
              child: Icon(Icons.add_rounded, size: 22, color: enabled ? ls.accent : ls.textDim),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 42, maxHeight: 122),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: ls.field,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ls.line),
              ),
              child: TextField(
                controller: controller,
                enabled: enabled,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                style: TextStyle(color: ls.text, fontSize: 14.5, height: 1.4),
                cursorColor: ls.accent,
                cursorWidth: 1.6,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintText: enabled ? '发送消息…' : '设备不在线',
                  hintStyle: TextStyle(color: ls.textDim, fontSize: 14),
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
                gradient: LinearGradient(
                  colors: enabled ? ls.bubbleOut : [ls.surfaceAlt, ls.surfaceAlt],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: sending
                  ? const Padding(
                      padding: EdgeInsets.all(13),
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
    );
  }
}
