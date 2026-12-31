import 'dart:async';
import 'dart:convert';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/linsend/chat_store.dart';
import 'package:localsend_app/linsend/ls_receive_card.dart';
import 'package:localsend_app/linsend/ls_ui/ls_ui.dart';
import 'package:localsend_app/linsend/storage_preflight.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/model/state/server/receiving_file.dart';
import 'package:localsend_app/pages/receive_page.dart';
import 'package:localsend_app/provider/app_arguments_provider.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/file_transfer_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/security_provider.dart';
import 'package:localsend_app/provider/selection/selected_receiving_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/tray_helper.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/file_status.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:localsend_isolates/rust/api/server.dart' show SessionEndReasonV2;
import 'package:localsend_isolates/util/rust.dart';
import 'package:localsend_isolates/util/transfer_notification.dart';
import 'package:logging/logging.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:uuid/uuid.dart';
import 'package:window_manager/window_manager.dart';

final _logger = Logger('ReceiveController');

/// Handles all server events for receiving files.
/// The HTTP requests themselves are served by the Rust server which emits
/// the events handled here.
class ReceiveController {
  final ServerUtils server;
  bool _checkingReceiveSpace = false;

  ReceiveController(this.server);

  /// A device registered itself on this server.
  Future<void> onRegister(HttpServerRegisterEvent event) async {
    if (event.info.fingerprint == server.ref.read(securityProvider).certificateHash) {
      // "I talked to myself lol"
      return;
    }

    // Feed the device into the discovery store; it comes back (and is
    // registered) via the [StartDiscoveryListener] stream.
    server.ref.redux(parentIsolateProvider).dispatch(IsolateDiscoveryObserveInboundAction(device: event.info.toDevice(event.ip, withChannel: true)));
    server.ref.notifier(discoveryLoggerProvider).addLog('[DISCOVER/TCP] Received "/register" HTTP request: ${event.info.alias} (${event.ip})');
  }

  /// A sender requests to upload files.
  /// The Rust server already checked the PIN and enforces that only one
  /// session can be active at a time.
  Future<void> onPrepareUpload(HttpServerPrepareUploadEvent event) async {
    if (server.getStateOrNull()?.session != null) {
      // The Rust server is the authority on the single-session invariant:
      // a new request means the old session is over (e.g. finished but still
      // displayed, or aborted while waiting).
      closeSession();
    }

    final settings = server.ref.read(settingsProvider);
    final destinationDir = settings.destination ?? await getDefaultDestinationDirectory();
    final cacheDir = await getCacheDirectory();
    final sessionId = event.sessionId;
    final files = {
      for (final entry in event.files.entries) entry.key: entry.value.toDart(),
    };

    // Never use the self-reported fingerprint in the JSON payload: the server provides
    // the one proven by the sender's mTLS certificate (or, with encryption disabled, the
    // self-reported one). It is null for an anonymous sender (e.g. a browser on the
    // receive-via-link page), which must never be treated as a favorite.
    final senderFingerprint = event.senderFingerprint;
    final senderFavorite = senderFingerprint == null
        ? null
        : server.ref.read(favoritesProvider).firstWhereOrNull((e) => e.fingerprint == senderFingerprint);

    _logger.info('Session Id: $sessionId');
    _logger.info('Destination Directory: $destinationDir');

    server.setState(
      (oldState) => oldState?.copyWith(
        session: ReceiveSessionState(
          sessionId: sessionId,
          status: SessionStatus.waiting,
          sender: event.info.toDevice(event.ip, withChannel: false).copyWith(fingerprint: senderFingerprint ?? ''),
          senderAlias: senderFavorite?.alias ?? event.info.alias,
          files: {
            for (final file in files.values)
              file.id: ReceivingFile(
                file: file,
                token: null,
                desiredName: null,
                path: null,
                savedToGallery: false,
                errorMessage: null,
              ),
          },
          startTime: null,
          endTime: null,
          destinationDirectory: destinationDir,
          cacheDirectory: cacheDir,
          saveToGallery: checkPlatformWithGallery() && settings.saveToGallery && files.values.every((f) => !f.fileName.contains('/')),
          createdDirectories: {},
        ),
      ),
    );

    server.ref
        .notifier(fileTransferProvider)
        .setStatuses(
          sessionId: sessionId,
          statuses: {for (final file in files.values) file.id: FileStatus.queue},
        );

    // LanShare：文字消息直接进会话流并自动收下。
    // 原版会弹一个「收到一条消息」的页面，收件人还得点一次接收；聊天式的产品里
    // 这一步是多余的，而且会让发送方一直卡在 waiting。
    final message = server.getState().session?.message;
    if (message != null && senderFingerprint != null && senderFingerprint.isNotEmpty) {
      await ChatStore.instance.load();
      final senderDevice = event.info.toDevice(event.ip, withChannel: false);
      ChatStore.instance.ensurePeer(
        senderFingerprint,
        alias: event.info.alias,
        model: senderDevice.deviceModel,
      );
      ChatStore.instance.addMessage(
        ChatMessage(
          id: 'in-$sessionId',
          peerFingerprint: senderFingerprint,
          outgoing: false,
          kind: ChatMessageKind.text,
          text: message,
          fileName: files.values.firstOrNull?.fileName,
          fileSize: utf8.encode(message).length,
          time: DateTime.now(),
        ),
        markUnread: true,
      );

      // 仍然写一条接收历史，保持原版的「消息」记录
      await server.ref
          .redux(receiveHistoryProvider)
          .dispatchAsync(
            AddHistoryEntryAction(
              entryId: const Uuid().v4(),
              fileName: message,
              fileType: FileType.text,
              path: null,
              savedToGallery: false,
              isMessage: true,
              fileSize: utf8.encode(message).length,
              senderAlias: senderFavorite?.alias ?? event.info.alias,
              timestamp: DateTime.now().toUtc(),
            ),
          );

      // accept nothing：消息本身已经落到会话里，不需要再传文件
      await server.ref.notifier(serverProvider).acceptFileRequest({});
      return;
    }

    bool quickSave = settings.quickSave && server.getState().session?.isMessageRequest != true;
    final quickSaveFromFavorites = settings.quickSaveFromFavorites && server.getState().session?.isMessageRequest != true;
    if (quickSaveFromFavorites && senderFavorite != null) {
      quickSave = true;
    }
    if (server.getState().webUpload && settings.receiveViaLinkAutoAccept && server.getState().session?.isMessageRequest != true) {
      // The upload page (receive via link) is being served and requests should be accepted automatically.
      quickSave = true;
    }

    if (quickSave) {
      // 静默接收：不再弹出全屏「正在接收文件」进度页，传输进度只在会话里显示。
      // accept all files
      await acceptFileRequest({
        for (final f in files.values) f.id: f.fileName,
      });
      return;
    }

    if (checkPlatform([TargetPlatform.android])) {
      final waiting = server.getState().session;
      if (waiting != null && waiting.status == SessionStatus.waiting && !waiting.isMessageRequest) {
        TransferNotification.showRequest(
          sessionId: waiting.sessionId,
          title: '收到文件请求',
          text: '${waiting.senderAlias} · ${waiting.files.length} 个文件，点击通知可接受或拒绝',
        );
      }
    }

    if (checkPlatformHasTray() && (await windowManager.isMinimized() || !(await windowManager.isVisible()) || !(await windowManager.isFocused()))) {
      await showFromTray();
    }

    // 匿名发送方（没有指纹，例如浏览器网页接收）还能走到这里
    final anonymousMessage = server.getState().session?.message;
    if (anonymousMessage != null) {
      // Message already received
      await server.ref
          .redux(receiveHistoryProvider)
          .dispatchAsync(
            AddHistoryEntryAction(
              entryId: const Uuid().v4(),
              fileName: anonymousMessage,
              fileType: FileType.text,
              path: null,
              savedToGallery: false,
              isMessage: true,
              fileSize: utf8.encode(anonymousMessage).length,
              senderAlias: server.getState().session!.senderAlias,
              timestamp: DateTime.now().toUtc(),
            ),
          );
    }

    final receiveProvider = ViewProvider((ref) {
      // No select: comparing the selected session runs the dart_mappable deep equality
      // over the whole files map on every state change.
      final session = ref.watch(serverProvider)?.session;
      return ReceivePageVm(
        status: session?.status,
        sender: session?.sender ?? Device.empty,
        // An anonymous sender (empty fingerprint) has nothing to verify.
        showSenderInfo: session == null || session.sender.fingerprint.isNotEmpty,
        files: session?.files.values.map((f) => f.file).toList() ?? [],
        message: anonymousMessage,
        onAccept: () async {
          if (anonymousMessage != null) {
            // accept nothing
            await ref.notifier(serverProvider).acceptFileRequest({});
            return;
          }

          final sessionId = ref.read(serverProvider)?.session?.sessionId;
          if (sessionId == null) {
            return;
          }

          final selectedFiles = ref.read(selectedReceivingFilesProvider);

          await ref.notifier(serverProvider).acceptFileRequest(selectedFiles);

          // 不再跳全屏进度页：收起请求卡片回到原页面，进度只在会话里显示
          if (Routerino.navigatorKey.currentContext?.mounted ?? false) {
            final navigator = Navigator.maybeOf(Routerino.context);
            if (navigator != null && navigator.canPop()) {
              navigator.pop();
            }
          }
        },
        onDecline: () {
          ref.notifier(serverProvider).declineFileRequest();
        },
        onClose: () {
          ref.notifier(serverProvider).closeSession();
        },
      );
    });

    server.ref.notifier(selectedReceivingFilesProvider).setFiles(files.values.toList());

    // ignore: use_build_context_synchronously, unawaited_futures
    Routerino.context.push(() => LsReceivePage(receiveProvider));
  }

  /// 写入 / 更新会话流里某台设备发来的文件消息。
  /// fileId 只在单个 session 内唯一，必须连同 sessionId 一起作为气泡 id。
  Future<void> _putIncomingChatMessage({
    required String fingerprint,
    required String alias,
    required String? model,
    required String sessionId,
    required String fileId,
    required String fileName,
    required int fileSize,
    required ChatMessageStatus status,
    String? localPath,
    bool markUnread = false,
  }) async {
    try {
      await ChatStore.instance.load();
      final id = incomingFileMessageId(sessionId, fileId);
      final existing = ChatStore.instance.messageById(fingerprint, id);
      // A late "sending" notification must never downgrade a completed/failed
      // bubble because the result callback finished first.
      if (existing != null && existing.status != ChatMessageStatus.sending && status == ChatMessageStatus.sending) {
        return;
      }
      ChatStore.instance.ensurePeer(fingerprint, alias: alias, model: model);
      ChatStore.instance.upsertMessage(
        ChatMessage(
          id: id,
          peerFingerprint: fingerprint,
          outgoing: false,
          kind: ChatMessageKind.file,
          fileName: fileName,
          fileSize: fileSize,
          localPath: localPath,
          time: existing?.time ?? DateTime.now(),
          status: status,
        ),
        markUnread: markUnread,
      );
    } catch (e, st) {
      _logger.warning('Failed to update incoming chat message for $fileId', e, st);
    }
  }

  /// An accepted file started being uploaded.
  /// The server isolate receives and saves the file on its own
  /// ([HttpServerReceiveConfig] was sent with the accept decision);
  /// only the session state is updated here.
  void onFileUpload(HttpServerFileUploadEvent event) {
    final receiveState = server.getStateOrNull()?.session;
    const allowedStates = {SessionStatus.sending, SessionStatus.finishedWithErrors};
    if (receiveState == null || receiveState.sessionId != event.sessionId || !allowedStates.contains(receiveState.status)) {
      _logger.warning('Failing upload of file ${event.fileId}: no matching active session');
      // Fail the upload (and any further ones) by cancelling the session on the Rust side.
      server.ref.redux(parentIsolateProvider).dispatch(IsolateHttpServerCancelSessionAction(sessionId: event.sessionId));
      return;
    }

    final fileId = event.fileId;
    final receivingFile = receiveState.files[fileId];
    if (receivingFile == null || receivingFile.desiredName == null) {
      _logger.warning('Unexpected fileId: $fileId');
      server.ref.redux(parentIsolateProvider).dispatch(IsolateHttpServerCancelSessionAction(sessionId: event.sessionId));
      return;
    }

    // begin of actual file transfer
    server.ref.notifier(fileTransferProvider).setStatus(sessionId: event.sessionId, fileId: fileId, status: FileStatus.sending);
    // 会话里先放一条「正在接收」的文件消息：进度条在会话页实时刷新，传完原地变已完成
    final uploadSender = receiveState.sender;
    if (uploadSender.fingerprint.isNotEmpty) {
      unawaited(
        _putIncomingChatMessage(
          fingerprint: uploadSender.fingerprint,
          alias: receiveState.senderAlias,
          model: uploadSender.deviceModel,
          sessionId: event.sessionId,
          fileId: fileId,
          fileName: receivingFile.desiredName ?? receivingFile.file.fileName,
          fileSize: receivingFile.file.size,
          status: ChatMessageStatus.sending,
          markUnread: true,
        ),
      );
    }
    if (receiveState.startTime == null || receiveState.status != SessionStatus.sending) {
      server.setState(
        (oldState) => oldState?.copyWith(
          session: receiveState.copyWith(
            startTime: receiveState.startTime ?? DateTime.now().millisecondsSinceEpoch,
            status: SessionStatus.sending, // in case it was finishedWithErrors and user retries a failed file
          ),
        ),
      );
    }
  }

  /// The receive progress of a file reported by the server isolate.
  void onFileUploadProgress(HttpServerFileUploadProgressEvent event) {
    final receiveState = server.getStateOrNull()?.session;
    if (receiveState == null || receiveState.sessionId != event.sessionId) {
      return;
    }

    server.ref
        .notifier(fileTransferProvider)
        .setProgress(
          sessionId: event.sessionId,
          fileId: event.fileId,
          progress: event.progress,
        );

    _updateForegroundServiceProgress(receiveState);
  }

  /// Reports the total session progress to the foreground service notification,
  /// so that it stays up to date while the app is minimized.
  void _updateForegroundServiceProgress(ReceiveSessionState session) {
    if (!TransferNotification.shouldUpdate) {
      // Checked before the sum below because progress events arrive several times per second per file.
      return;
    }

    final transferNotifier = server.ref.read(fileTransferProvider);
    int currentBytes = 0;
    int totalBytes = 0;
    for (final receivingFile in session.files.values) {
      if (receivingFile.desiredName == null) {
        // not accepted by the user
        continue;
      }
      final size = receivingFile.file.size;
      totalBytes += size;
      currentBytes += (transferNotifier.getProgress(sessionId: session.sessionId, fileId: receivingFile.file.id) * size).round();
    }

    TransferNotification.update(
      sessionId: session.sessionId,
      currentBytes: currentBytes,
      totalBytes: totalBytes,
      startTime: session.startTime,
      endTime: session.endTime,
    );
  }

  /// A file has been received completely (or failed) by the server isolate.
  Future<void> onFileUploadResult(HttpServerFileUploadResultEvent event) async {
    final receiveState = server.getStateOrNull()?.session;
    const allowedStates = {SessionStatus.sending, SessionStatus.finishedWithErrors};
    if (receiveState == null || receiveState.sessionId != event.sessionId || !allowedStates.contains(receiveState.status)) {
      return;
    }

    final fileId = event.fileId;
    final receivingFile = receiveState.files[fileId];
    if (receivingFile == null || receivingFile.desiredName == null) {
      _logger.warning('Unexpected fileId: $fileId');
      return;
    }

    final fileType = receivingFile.file.fileType;
    final filePath = event.path;
    final error = event.error;

    if (error == null) {
      server.ref.notifier(fileTransferProvider).setStatus(sessionId: event.sessionId, fileId: fileId, status: FileStatus.finished);
      server.setState(
        (oldState) => oldState?.copyWith(
          session: oldState.session?.fileFinished(
            fileId: fileId,
            path: filePath,
            savedToGallery: event.savedToGallery,
            errorMessage: null,
          ),
        ),
      );

      // 记录历史 / 写进会话流：即使这里出错（磁盘、序列化等）也不能拦住下面的
      // 「会话结束 → 界面收尾」，否则接收界面会停在「正在接收文件」。
      try {
        // Track it in history
        await server.ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: '${event.sessionId}/$fileId',
                fileName: receivingFile.desiredName!,
                fileType: fileType,
                path: filePath,
                savedToGallery: event.savedToGallery,
                isMessage: false,
                fileSize: receivingFile.file.size,
                senderAlias: receiveState.senderAlias,
                timestamp: DateTime.now().toUtc(),
              ),
            );
      } catch (e, st) {
        _logger.warning('Failed to add receive history entry for $fileId', e, st);
      }

      // LanShare：收到的文件也进会话流（原地把「正在接收」占位消息更新为已完成）
      final senderFingerprint = receiveState.sender.fingerprint;
      if (senderFingerprint.isNotEmpty) {
        await _putIncomingChatMessage(
          fingerprint: senderFingerprint,
          alias: receiveState.senderAlias,
          model: receiveState.sender.deviceModel,
          sessionId: event.sessionId,
          fileId: fileId,
          fileName: receivingFile.desiredName!,
          fileSize: receivingFile.file.size,
          localPath: filePath,
          status: ChatMessageStatus.done,
          markUnread: true,
        );
      }
    } else {
      server.ref.notifier(fileTransferProvider).setStatus(sessionId: event.sessionId, fileId: fileId, status: FileStatus.failed);
      server.setState(
        (oldState) => oldState?.copyWith(
          session: oldState.session?.fileFinished(
            fileId: fileId,
            path: null,
            savedToGallery: false,
            errorMessage: error,
          ),
        ),
      );
      final failedSender = receiveState.sender.fingerprint;
      if (failedSender.isNotEmpty) {
        unawaited(
          _putIncomingChatMessage(
            fingerprint: failedSender,
            alias: receiveState.senderAlias,
            model: receiveState.sender.deviceModel,
            sessionId: event.sessionId,
            fileId: fileId,
            fileName: receivingFile.desiredName!,
            fileSize: receivingFile.file.size,
            status: ChatMessageStatus.failed,
          ),
        );
      }
    }

    server.ref
        .notifier(fileTransferProvider)
        .setProgress(
          sessionId: receiveState.sessionId,
          fileId: fileId,
          progress: 1,
        );

    final session = server.getStateOrNull()?.session;
    if (session == null) {
      return;
    }

    _updateForegroundServiceProgress(session);

    final statuses = server.ref.read(fileTransferProvider).getStatuses(session.sessionId);
    if (allowedStates.contains(session.status) && statuses.isFinishedOrError) {
      // The transfer is over, the process no longer needs to be kept alive for it.
      TransferNotification.stop(session.sessionId);

      final hasError = statuses.any((status) => status == FileStatus.failed);
      server.setState(
        (oldState) => oldState?.copyWith(
          session: oldState.session!.copyWith(
            status: hasError ? SessionStatus.finishedWithErrors : SessionStatus.finished,
            endTime: DateTime.now().millisecondsSinceEpoch,
          ),
        ),
      );
      final settings = server.ref.read(settingsProvider);
      // Only auto-close fully successful sessions: a failed file may still be
      // retried by the sender (e.g. after a checksum mismatch), which requires
      // the session to stay open.
      bool quickSave = settings.quickSave && !hasError && server.getState().session?.isMessageRequest != true;
      final quickSaveFromFavorites = settings.quickSaveFromFavorites && !hasError && server.getState().session?.isMessageRequest != true;
      if (quickSaveFromFavorites && session.sender.fingerprint.isNotEmpty) {
        final bool isFavorite = server.ref.read(favoritesProvider).any((e) => e.fingerprint == session.sender.fingerprint);
        if (isFavorite) {
          quickSave = true;
        }
      }
      if (quickSave) {
        // close the session **after** the response has been sent
        // 不跳页、不弹「打开文件」：收到的文件已经在会话里显示，点气泡即可打开
        Future.delayed(Duration.zero, () {
          closeSession();
          _logger.info('Closing session');
        });
      }
      _logger.info('Received all files.');
    }
  }

  /// An upload session ended on the Rust server.
  void onSessionEnd(HttpServerSessionEndEvent event) {
    final receiveSession = server.getStateOrNull()?.session;
    if (receiveSession == null || receiveSession.sessionId != event.sessionId) {
      return;
    }

    switch (event.reason) {
      case SessionEndReasonV2.finished:
        // Already handled when the last file finished.
        break;
      case SessionEndReasonV2.cancelled:
        _cancelBySender(server);
    }
  }

  /// The sender aborted the request while the user was still deciding.
  void onPrepareUploadAborted(HttpServerPrepareUploadAbortedEvent event) {
    final receiveSession = server.getStateOrNull()?.session;
    if (receiveSession == null || receiveSession.sessionId != event.sessionId || receiveSession.status != SessionStatus.waiting) {
      return;
    }

    _cancelBySender(server);
  }

  /// A remote device cancels a transfer this application is currently
  /// *sending* to it.
  void onCancelReceived(HttpServerCancelReceivedEvent event) {
    final sendSessions = server.ref.read(sendProvider);
    final selectedSession = sendSessions.values.firstWhereOrNull((s) => s.remoteSessionId == event.sessionId);
    if (selectedSession == null) {
      return;
    }

    if (selectedSession.target.ip != event.ip) {
      return;
    }

    if (selectedSession.status != SessionStatus.sending) {
      return;
    }

    server.ref
        .notifier(sendProvider)
        .cancelSessionByReceiver(
          selectedSession.sessionId,
        );
  }

  /// Another application instance requested the running application to show itself.
  /// The show token has already been checked by the Rust server.
  void onShow(HttpServerShowEvent event) {
    if (!checkPlatformIsDesktop()) {
      return;
    }

    // ignore: discarded_futures
    showFromTray().catchError((e) {
      // don't wait for it
      _logger.severe('Failed to show from tray', e);
    });

    final args = event.args;
    if (args.isEmpty) {
      return;
    }

    unawaited(server.ref.global.dispatchAsync(HandleAppStartArgumentsAction(args: args)));
  }

  /// Accepts the file request with the given [fileNameMap] (file id -> desired file name).
  Future<void> acceptFileRequest(Map<String, String> fileNameMap) async {
    final session = server.getStateOrNull()?.session;
    if (session == null || session.status != SessionStatus.waiting) {
      return;
    }

    if (fileNameMap.isEmpty) {
      // nothing selected, the Rust server responds with 204 and creates no session
      // This usually happens for message transfers
      server.ref.redux(parentIsolateProvider).dispatch(IsolateHttpServerPrepareUploadDecisionAction(config: _buildReceiveConfig(session, {})));
      closeSession();
      return;
    }

    if (_checkingReceiveSpace) {
      return;
    }
    _checkingReceiveSpace = true;
    try {
      final shortfall = await _receiveStorageShortfall(session, fileNameMap);
      if (shortfall != null) {
        final current = server.getStateOrNull()?.session;
        if (current?.sessionId == session.sessionId && current?.status == SessionStatus.waiting) {
          _showStorageRefusal(shortfall);
          cancelSession();
        }
        return;
      }
    } finally {
      _checkingReceiveSpace = false;
    }

    // A sender can cancel while StatFs is running. Never start writing into a
    // stale session or resurrect a request the receiver already closed.
    final current = server.getStateOrNull()?.session;
    if (current == null || current.sessionId != session.sessionId || current.status != SessionStatus.waiting) {
      return;
    }

    server.setState(
      (oldState) {
        final receiveState = oldState!.session!;
        return oldState.copyWith(
          session: receiveState.copyWith(
            status: SessionStatus.sending,
            files: Map.fromEntries(
              receiveState.files.values.map((entry) {
                final desiredName = fileNameMap[entry.file.id];
                return MapEntry(
                  entry.file.id,
                  ReceivingFile(
                    file: entry.file,
                    token: null,
                    desiredName: desiredName,
                    path: null,
                    savedToGallery: false,
                    errorMessage: null,
                  ),
                );
              }),
            ),
          ),
        );
      },
    );

    server.ref
        .notifier(fileTransferProvider)
        .setStatuses(
          sessionId: session.sessionId,
          statuses: {
            for (final file in session.files.values) file.file.id: fileNameMap.containsKey(file.file.id) ? FileStatus.queue : FileStatus.skipped,
          },
        );

    // The storage permission only exists below Android 13 (scoped storage): newer versions
    // auto-deny the request, but the round trip through the system permission activity
    // still blocks the UI noticeably.
    final androidSdkInt = server.ref.read(deviceInfoProvider).androidSdkInt;
    if (checkPlatform([TargetPlatform.android]) && androidSdkInt != null && androidSdkInt < 33) {
      try {
        final result = await Permission.storage.request();
        _logger.info('storage permission: $result');
      } catch (e) {
        _logger.warning('Could not request storage permission', e);
      }
    }

    // Keep the process alive for the whole transfer. Started here because:
    // - the app is still in the foreground, and Android 12+ rejects starting a foreground service
    //   from the background,
    // - the service may ask for the notification permission, which Android cancels when it overlaps
    //   with the storage permission requests above.
    TransferNotification.start(sessionId: session.sessionId, receiving: true);

    // From here on, the server isolate receives all accepted files on its own
    // and reports back via upload progress/result events.
    final updatedSession = server.getStateOrNull()?.session;
    if (updatedSession == null) {
      return;
    }
    server.ref
        .redux(parentIsolateProvider)
        .dispatch(IsolateHttpServerPrepareUploadDecisionAction(config: _buildReceiveConfig(updatedSession, fileNameMap)));
  }

  Future<StorageShortfall?> _receiveStorageShortfall(ReceiveSessionState session, Map<String, String> fileNameMap) async {
    if (!checkPlatform([TargetPlatform.android])) return null;
    // Gallery imports are written to the cache first. Ordinary deliveries use
    // the chosen directory. A SAF document URI is not a filesystem path: the
    // native probe returns null and the existing write-error path still applies.
    final target = session.saveToGallery ? session.cacheDirectory : session.destinationDirectory;
    final available = await getAvailableStorageBytesAndroid(path: target);
    final required = selectedTransferBytes(
      session.files.values.map((entry) => (id: entry.file.id, size: entry.file.size)),
      fileNameMap.keys.toSet(),
    );
    return storageShortfall(requiredBytes: required, availableBytes: available);
  }

  void _showStorageRefusal(StorageShortfall shortfall) {
    final message =
        '存储空间不足：需要 ${_storageSize(shortfall.requiredBytes)}，可用 ${_storageSize(shortfall.availableBytes)}。'
        '未开始接收，请清理空间或减少所选文件后重试。';
    _logger.warning(message);
    final context = Routerino.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      showLsToast(context, message, error: true);
    }
  }

  HttpServerReceiveConfig _buildReceiveConfig(ReceiveSessionState session, Map<String, String> fileNameMap) {
    return HttpServerReceiveConfig(
      sessionId: session.sessionId,
      fileNameMap: fileNameMap,
      destinationDirectory: session.destinationDirectory,
      cacheDirectory: session.cacheDirectory,
      saveToGallery: session.saveToGallery,
      androidSdkInt: server.ref.read(deviceInfoProvider).androidSdkInt,
    );
  }

  void declineFileRequest() {
    final session = server.getStateOrNull()?.session;
    if (session == null || session.status != SessionStatus.waiting) {
      return;
    }

    server.ref.redux(parentIsolateProvider).dispatch(IsolateHttpServerPrepareUploadDecisionAction(config: null));
    closeSession();
  }

  /// Updates the destination directory for the current session.
  void setSessionDestinationDir(String destinationDirectory) {
    server.setState(
      (oldState) => oldState?.copyWith(
        session: oldState.session?.copyWith(
          destinationDirectory: destinationDirectory.replaceAll('\\', '/'),
        ),
      ),
    );
  }

  /// Updates the "saveToGallery" setting for the current session.
  void setSessionSaveToGallery(bool saveToGallery) {
    server.setState(
      (oldState) => oldState?.copyWith(
        session: oldState.session?.copyWith(
          saveToGallery: saveToGallery,
        ),
      ),
    );
  }

  /// In addition to [closeSession], this method also
  /// - cancels the session on the Rust server so that further uploads fail
  /// - notifies the sender that the session has been canceled
  void cancelSession() async {
    final session = server.getStateOrNull()?.session;
    if (session == null) {
      // the server is not running
      return;
    }

    // fail further uploads
    server.ref.redux(parentIsolateProvider).dispatch(IsolateHttpServerCancelSessionAction(sessionId: session.sessionId));

    // notify sender
    final target = session.sender;
    try {
      server.ref
          .read(httpProvider)
          .pinnedTo(target.fingerprint)
          // ignore: unawaited_futures
          .cancel(
            protocol: target.getProtocolType(),
            ip: target.ip!,
            port: target.port,
            sessionId: session.sessionId,
          );
    } catch (e) {
      _logger.warning('Failed to notify sender', e);
    }

    closeSession();
  }

  void closeSession() {
    final sessionId = server.getStateOrNull()?.session?.sessionId;
    if (sessionId == null) {
      return;
    }

    TransferNotification.stop(sessionId);

    server.setState(
      (oldState) => oldState?.copyWith(
        session: null,
      ),
    );
    server.ref.notifier(fileTransferProvider).removeSession(sessionId);
  }
}

void _cancelBySender(ServerUtils server) {
  final receiveSession = server.getStateOrNull()?.session;
  if (receiveSession == null) {
    return;
  }

  TransferNotification.stop(receiveSession.sessionId);

  if (receiveSession.status == SessionStatus.waiting) {
    // received cancel during accept/decline
    // pop just in case if user is in [ReceiveOptionsPage]
    Routerino.context.popUntil(ReceivePage);
  }

  server.setState(
    (oldState) => oldState?.copyWith(
      session: oldState.session?.copyWith(
        status: SessionStatus.canceledBySender,
        endTime: DateTime.now().millisecondsSinceEpoch,
      ),
    ),
  );
}

extension on ReceiveSessionState {
  ReceiveSessionState fileFinished({
    required String fileId,
    required String? path,
    required bool savedToGallery,
    required String? errorMessage,
  }) {
    return copyWith(
      files: {...files}
        ..update(
          fileId,
          (file) => file.copyWith(
            path: path,
            savedToGallery: savedToGallery,
            errorMessage: errorMessage,
          ),
        ),
    );
  }
}

String _storageSize(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${unit == 0 ? value.toInt() : value.toStringAsFixed(value >= 10 ? 1 : 2)} ${units[unit]}';
}
