import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:localsend_isolates/util/foreground_service.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Routes the foreground notification's action button to the same cancellation
/// APIs used by the in-app controls. Registered once from main().
class TransferNotificationActions {
  TransferNotificationActions._();

  static void init(RefenaContainer container) {
    ForegroundService.listenForActions((action) {
      if (action != cancelTransferActionId) return;
      _cancelActiveTransfers(container);
    });
  }

  static void _cancelActiveTransfers(RefenaContainer container) {
    final sends = container.read(sendProvider);
    for (final session in sends.values.toList()) {
      if (session.status == SessionStatus.sending) {
        container.notifier(sendProvider).cancelSession(session.sessionId);
      }
    }
    final receive = container.read(serverProvider)?.session;
    if (receive != null && receive.status == SessionStatus.sending) {
      container.notifier(serverProvider).cancelSession();
    }
  }
}
