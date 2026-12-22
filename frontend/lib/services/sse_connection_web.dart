import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'sse_connection.dart';

SseConnection createSseConnection(Duration connectTimeout) =>
    _FetchSseConnection();

/// `fetch` rather than `EventSource`, which cannot send the access token.
class _FetchSseConnection implements SseConnection {
  final _abort = web.AbortController();

  @override
  bool get cursorMayBeRefusedUnread => true;

  @override
  Future<SseAnswer> open(Uri uri, Map<String, String> headers) async {
    final sent = web.Headers();
    headers.forEach((name, value) {
      // `cache` below says it, without another header to be allowed.
      if (name.toLowerCase() != 'cache-control') sent.set(name, value);
    });
    final response = await web.window
        .fetch(
          uri.toString().toJS,
          web.RequestInit(
            headers: sent,
            cache: 'no-store',
            credentials: 'omit',
            signal: _abort.signal,
          ),
        )
        .toDart;
    return SseAnswer(
      status: response.status,
      mime: response.headers
          .get('content-type')
          ?.split(';')
          .first
          .trim()
          .toLowerCase(),
      retryAfter: response.headers.get('retry-after'),
      body: _read(response),
    );
  }

  Stream<List<int>> _read(web.Response response) async* {
    final body = response.body;
    if (body == null) return;
    final reader = body.getReader() as web.ReadableStreamDefaultReader;
    while (true) {
      final chunk = await reader.read().toDart;
      if (chunk.done) return;
      yield (chunk.value! as JSUint8Array).toDart;
    }
  }

  @override
  void close() => _abort.abort();
}
