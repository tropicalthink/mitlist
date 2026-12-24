import 'sse_connection_io.dart'
    if (dart.library.js_interop) 'sse_connection_web.dart' as platform;

/// The server's answer to opening the live stream, whatever carried it.
class SseAnswer {
  const SseAnswer({
    required this.status,
    required this.mime,
    required this.retryAfter,
    required this.body,
  });

  final int status;

  /// The content type without its parameters, null when none was sent.
  final String? mime;

  /// The `Retry-After` header as sent.
  final String? retryAfter;

  /// The stream itself, as it arrives; ends or fails when the connection
  /// does, or when [SseConnection.close] is called.
  final Stream<List<int>> body;
}

/// One attempt at the live stream: `dart:io` on phones and desktop, `fetch`
/// in a browser, where `dart:io` compiles and then throws on first use.
abstract class SseConnection {
  factory SseConnection({required Duration connectTimeout}) =>
      platform.createSseConnection(connectTimeout);

  /// Whether a request that never got an answer may have been refused for
  /// carrying a cursor: a browser asks a server on another origin first, and
  /// one that does not list `Last-Event-ID` fails the request unread.
  bool get cursorMayBeRefusedUnread;

  Future<SseAnswer> open(Uri uri, Map<String, String> headers);

  /// Ends the attempt, open or not. Safe to call twice.
  void close();
}
