import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/linsend/incoming_message_id.dart';

void main() {
  group('incoming file message id', () {
    test('same fileId in consecutive sessions does not collide', () {
      final first = incomingFileMessageId('session-a', '1');
      final second = incomingFileMessageId('session-b', '1');
      expect(first, isNot(second));
      expect(parseIncomingFileMessageId(first), ('session-a', '1'));
      expect(parseIncomingFileMessageId(second), ('session-b', '1'));
    });

    test('same session and file are stable for progress and completion updates', () {
      final sending = incomingFileMessageId('s-123', 'file-9');
      final done = incomingFileMessageId('s-123', 'file-9');
      expect(done, sending);
      expect(parseIncomingFileMessageId(done), ('s-123', 'file-9'));
    });

    test('round-trips reserved characters in session and file ids', () {
      final id = incomingFileMessageId('peer:one/a%b', 'file:2?x=1');
      expect(parseIncomingFileMessageId(id), ('peer:one/a%b', 'file:2?x=1'));
    });

    test('keeps legacy completed ids readable', () {
      expect(parseIncomingFileMessageId('in-file-1'), (null, '1'));
      expect(parseIncomingFileMessageId('out-123'), isNull);
      expect(parseIncomingFileMessageId('in-file-'), isNull);
    });
  });
}
