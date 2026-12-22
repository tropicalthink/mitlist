import 'dart:io';

import 'sse_connection.dart';

SseConnection createSseConnection(Duration connectTimeout) =>
    _IoSseConnection(connectTimeout);

class _IoSseConnection implements SseConnection {
  _IoSseConnection(Duration connectTimeout)
      : _client = HttpClient()..connectionTimeout = connectTimeout;

  final HttpClient _client;

  @override
  bool get cursorMayBeRefusedUnread => false;

  @override
  Future<SseAnswer> open(Uri uri, Map<String, String> headers) async {
    final request = await _client.getUrl(uri);
    headers.forEach(request.headers.set);
    final response = await request.close();
    return SseAnswer(
      status: response.statusCode,
      mime: response.headers.contentType?.mimeType,
      retryAfter: response.headers.value(HttpHeaders.retryAfterHeader),
      body: response,
    );
  }

  @override
  void close() => _client.close(force: true);
}
