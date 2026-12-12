import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/services/token_store.dart';

class _MemoryTokenStore implements TokenStore {
  @override
  Future<String?> getAccessToken() async => 'access';

  @override
  Future<String?> getRefreshToken() async => 'refresh';

  @override
  Future<void> save({
    required String accessToken,
    required String refreshToken,
  }) async {}

  @override
  Future<void> clear() async {}
}

Future<void> _waitFor(bool Function() condition,
    {Duration timeout = const Duration(seconds: 2)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late HttpServer server;
  var attempts = 0;

  setUp(() async {
    attempts = 0;
    // Stands in for an API that is down: every attempt fails at once.
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      attempts++;
      request.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..close();
    });
    ApiConfig.setRuntimeBaseUrl('http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    ApiConfig.setRuntimeBaseUrl(null);
    await server.close(force: true);
  });

  test('backs off between failed connects instead of spinning', () async {
    final sse = SseService(_MemoryTokenStore());
    addTearDown(sse.dispose);

    await sse.connect('g1');
    await _waitFor(() => attempts == 1);
    // The first retry waits two seconds; nothing may happen before it.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(attempts, 1);
  });

  test('a household the person no longer belongs to is not asked again',
      () async {
    final refusing = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => refusing.close(force: true));
    var refused = 0;
    refusing.listen((request) {
      refused++;
      request.response
        ..statusCode = HttpStatus.forbidden
        ..headers.contentType = ContentType.json
        ..write('{"error":"permission_denied"}')
        ..close();
    });
    ApiConfig.setRuntimeBaseUrl('http://127.0.0.1:${refusing.port}');
    final sse = SseService(_MemoryTokenStore());
    addTearDown(sse.dispose);

    await sse.connect('g1');
    await _waitFor(() => refused == 1);
    // A failed connect retries within 1-3 s; a refusal waits for a screen
    // to connect again.
    await Future<void>.delayed(const Duration(milliseconds: 3500));
    expect(refused, 1);
  });

  test('a household that refuses the person tells the app it is not theirs',
      () async {
    final refusing = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => refusing.close(force: true));
    refusing.listen((request) {
      request.response
        ..statusCode = HttpStatus.forbidden
        ..headers.contentType = ContentType.json
        ..write('{"error":"permission_denied"}')
        ..close();
    });
    ApiConfig.setRuntimeBaseUrl('http://127.0.0.1:${refusing.port}');
    final sse = SseService(_MemoryTokenStore());
    addTearDown(sse.dispose);
    final told = <SseEvent>[];
    sse.events.listen(told.add);

    await sse.connect('g1');
    await _waitFor(() => told.isNotEmpty);

    expect(told.single.type, SseEvent.notAMemberType);
    expect(told.single.groupId, 'g1');
  });

  group('in the background', () {
    late HttpServer live;
    final lastEventIds = <String?>[];
    final open = <HttpResponse>[];

    Future<void> send(HttpResponse to, int id, String type) async {
      final data = jsonEncode({'type': type, 'group_id': 'g1', 'payload': {}});
      try {
        to.write('id: $id\ndata: $data\n\n');
        await to.flush();
      } catch (_) {
        // The app closed this stream.
      }
    }

    setUp(() async {
      lastEventIds.clear();
      open.clear();
      // A live stream that opens with one durable event and stays open; a
      // reconnect naming that event gets the one that followed it.
      live = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      live.listen((request) async {
        final lastId = request.headers.value('Last-Event-ID');
        lastEventIds.add(lastId);
        final response = request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType('text', 'event-stream')
          ..bufferOutput = false;
        open.add(response);
        unawaited(response.done.catchError((Object _) {}));
        if (lastId == '7') {
          await send(response, 8, 'list:item_created');
        } else {
          await send(response, 7, 'list:item_updated');
        }
      });
      ApiConfig.setRuntimeBaseUrl('http://127.0.0.1:${live.port}');
    });

    tearDown(() async {
      for (final response in open) {
        unawaited(response.close().catchError((Object _) {}));
      }
      await live.close(force: true);
    });

    test('pause closes the stream and resume opens one that replays the gap',
        () async {
      final sse = SseService(_MemoryTokenStore());
      addTearDown(sse.dispose);
      final types = <String>[];
      final sub = sse.events.listen((e) => types.add(e.type));
      addTearDown(sub.cancel);

      await sse.connect('g1');
      await _waitFor(() => types.length == 1);

      sse.suspend();
      // What the old stream still carries never arrives, and nothing
      // reconnects while paused, past the shortest backoff.
      await send(open.single, 9, 'chore:completed');
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      expect(types, ['list:item_updated']);
      expect(lastEventIds, [null]);

      sse.reconnect();
      await _waitFor(() => types.length == 2);

      expect(lastEventIds, [null, '7']);
      expect(types, ['list:item_updated', 'list:item_created']);
    });
  });

  test('wake cuts the backoff short once the network is back', () async {
    final sse = SseService(_MemoryTokenStore());
    addTearDown(sse.dispose);

    await sse.connect('g1');
    await _waitFor(() => attempts == 1);
    sse.wake();
    await _waitFor(() => attempts == 2, timeout: const Duration(seconds: 1));
    // One immediate retry, then the backoff applies again.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(attempts, 2);
  });
}
