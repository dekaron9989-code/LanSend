/// Stable, session-scoped id for an incoming file bubble.
///
/// File ids are only unique inside one LocalSend session: the desktop starts
/// at "1" again for every message. Using the raw fileId as the chat id made
/// the next received file replace the previous bubble.
String incomingFileMessageId(String sessionId, String fileId) {
  return 'in-file-${Uri.encodeComponent(sessionId)}:${Uri.encodeComponent(fileId)}';
}

/// Decodes [incomingFileMessageId]. Legacy ids without a session part are
/// still accepted; the caller can match those against the live session.
(String?, String)? parseIncomingFileMessageId(String id) {
  const prefix = 'in-file-';
  if (!id.startsWith(prefix)) return null;
  final body = id.substring(prefix.length);
  final separator = body.indexOf(':');
  if (separator < 0) {
    if (body.isEmpty) return null;
    return (null, Uri.decodeComponent(body));
  }
  if (separator == 0 || separator == body.length - 1) return null;
  return (
    Uri.decodeComponent(body.substring(0, separator)),
    Uri.decodeComponent(body.substring(separator + 1)),
  );
}
