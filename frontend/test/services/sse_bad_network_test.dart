import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/services/token_refresh_coordinator.dart';
import 'package:mitlist/services/token_store.dart';

import '../support/fake_sse_server.dart';

class _Tokens implements TokenStore {
  String? access = 'first';

  @override
  Future<String?> getAccessToken() async => access;

  @override
  Future<String?> getRefreshToken() async => 'refresh';

  @override
  Future<void> save({
    required String accessToken,
    required String refreshToken,
  }) async =>
      access = accessToken;

  @override
  Future<void> clear() async => access = null;
}

/// Hands out a new access token without the network.
class _Refresher extends TokenRefreshCoordinator {
  _Refresher(this.tokens) : super(tokens, Dio());

  final _Tokens tokens;
  var refreshes = 0;

  @override
  Future<TokenRefreshOutcome> refreshDetailed() async {
    refreshes++;
    tokens.access = 'fresh';
    return const TokenRefreshOutcome.success(
        TokenPairResult(accessToken: 'fresh', refreshToken: 'refresh2'));
  }
}

SseService _sse(_Tokens tokens, {bool Function()? offline}) =>
    SseService(tokens, null, offline, Random(58));

/// Advances the fake clock one second at a time, so every timer and the
/// async work it starts runs in order.
Future<void> _elapse(WidgetTester tester, Duration duration) async {
  for (var s = 0; s < duration.inSeconds; s++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

/// Seconds until [done] holds, at most [max]; null when it never did.
Future<int?> _secondsUntil(
    WidgetTester tester, bool Function() done, Duration max) async {
  for (var s = 0; s <= max.inSeconds; s++) {
    if (done()) return s;
    await tester.pump(const Duration(seconds: 1));
  }
  return null;
}

/// Runs [body] with the app's `HttpClient` talking to [server], then shuts
/// both down so no timer outlives the test.
Future<void> _withServer(
  WidgetTester tester,
  FakeSseServer server,
  Future<SseService> Function() body,
) async {
  late SseService sse;
  await HttpOverrides.runWithHttpOverrides(() async {
    sse = await body();
    sse.dispose();
    server.shutDown();
    await _elapse(tester, const Duration(seconds: 2));
  }, server);
}

void main() {
  testWidgets('a two-minute drop loses no events: the reconnect replays them',
      (tester) async {
    // A server without head ids: the cursor comes from the first event.
    final server = FakeSseServer(sendsHeadId: false);
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final got = <String>{};
      sse.events.listen((e) => got.add('${e.payload['n']}'));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      server.publish('list:item_updated', 'g1', {'n': 0});
      await _elapse(tester, const Duration(seconds: 1));

      // The supermarket: the stream ends and nothing connects for 2 minutes
      // while a housemate keeps editing the list.
      server.link = SseLink.down;
      server.endOpenStreams();
      for (var n = 1; n <= 12; n++) {
        await _elapse(tester, const Duration(seconds: 10));
        server.publish('list:item_updated', 'g1', {'n': n});
      }
      server.link = SseLink.up;
      sse.wake(); // app.dart, on the connectivity flip to online
      await _elapse(tester, const Duration(seconds: 3));

      final lost = [
        for (var n = 1; n <= 12; n++)
          if (!got.contains('$n')) n
      ];
      debugPrint('METRIC drop_2min_lost=${lost.length}/12');
      expect(lost, isEmpty);
      expect(server.requests.last.lastEventId, '1');
      return sse;
    });
  });

  testWidgets(
      'a replay that starts before the cursor brings what never came, and '
      'nothing twice', (tester) async {
    final server = FakeSseServer()..replaysBefore = 3;
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final got = <String>[];
      sse.events.listen((e) => got.add('${e.payload['n']}'));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      server.publish('member:joined', 'g1', {'n': 1});
      server.publish('list:item_created', 'g1', {'n': 2}, true);
      server.publish('settlement:created', 'g1', {'n': 3});
      await _elapse(tester, const Duration(seconds: 1));
      expect(got, ['1', '3']);

      server.endOpenStreams();
      server.publish('member:left', 'g1', {'n': 4});
      await _elapse(tester, const Duration(seconds: 5));
      expect(got, ['1', '3', '2', '4']);
      return sse;
    });
  });

  testWidgets('a half-open connection is dropped after 65 s of silence',
      (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final got = <String>{};
      sse.events.listen((e) => got.add('${e.payload['n']}'));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));

      // Wifi to mobile: the old connection still looks open, but nothing
      // will ever arrive on it.
      server.strandOpenStreams();
      for (var n = 1; n <= 3; n++) {
        await _elapse(tester, const Duration(seconds: 10));
        server.publish('chore:completed', 'g1', {'n': n});
      }
      final reconnectedAfter = await _secondsUntil(
          tester, () => server.requests.length > 1, const Duration(minutes: 5));
      await _elapse(tester, const Duration(seconds: 1));
      final lost = [
        for (var n = 1; n <= 3; n++)
          if (!got.contains('$n')) n
      ];
      debugPrint('METRIC halfopen_lost=${lost.length}/3 '
          'reconnect_s=${reconnectedAfter == null ? 'never' : 31 + reconnectedAfter}');
      // The last byte was the ping at 0 s; the server's keep-alive is 25 s.
      expect(reconnectedAfter, isNotNull);
      expect(31 + reconnectedAfter!, inInclusiveRange(65, 70));
      expect(lost, isEmpty);
      return sse;
    });
  });

  testWidgets('known offline: no connect attempts until the network is back',
      (tester) async {
    final server = FakeSseServer()..link = SseLink.down;
    await _withServer(tester, server, () async {
      var offline = true;
      final sse = _sse(_Tokens(), offline: () => offline);
      await sse.connect('g1');
      await _elapse(tester, const Duration(minutes: 10));
      debugPrint('METRIC offline_10min_attempts=${server.requests.length}');
      expect(server.requests, isEmpty);

      offline = false;
      server.link = SseLink.up;
      sse.wake();
      await _elapse(tester, const Duration(seconds: 1));
      expect(server.requests, hasLength(1));
      expect(server.liveStreams, 1);

      // Offline, nobody is shown as here.
      server.publishTransient('presence:state', 'g1', {
        'user_ids': ['me', 'jonas']
      });
      await _elapse(tester, const Duration(seconds: 1));
      List<Object?> here() =>
          sse.lastEvent('presence:state', 'g1')!.payload['user_ids'] as List;
      expect(here(), ['me', 'jonas']);
      offline = true;
      server.link = SseLink.down;
      server.endOpenStreams();
      await _elapse(tester, const Duration(minutes: 1));
      expect(here(), isEmpty);
      return sse;
    });
  });

  testWidgets('a stream that outlived the outage makes every screen read again',
      (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final types = <String>[];
      sse.events.listen((e) => types.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      expect(server.liveStreams, 1);

      sse.backOnline();
      await _elapse(tester, const Duration(seconds: 2));
      expect(server.requests, hasLength(2));
      expect(server.liveStreams, 1);
      expect(types.where((t) => t == SseEvent.resyncType), hasLength(1));
      return sse;
    });
  });

  testWidgets(
      'a stream that ended in the outage is replayed, and the screens read '
      'again all the same', (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final types = <String>[];
      sse.events.listen((e) => types.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      // The network goes; the last event it brought could not be read on.
      server.link = SseLink.down;
      server.endOpenStreams();
      await _elapse(tester, const Duration(seconds: 1));
      expect(types, isNot(contains(SseEvent.resyncType)));

      server.link = SseLink.up;
      sse.backOnline();
      await _elapse(tester, const Duration(seconds: 2));
      expect(server.liveStreams, 1);
      expect(server.requests.last.lastEventId, isNotNull);
      expect(types.where((t) => t == SseEvent.resyncType), hasLength(1));
      return sse;
    });
  });

  testWidgets(
      'a first stream that could not open: when it does, the screens that '
      'read in vain meanwhile read again', (tester) async {
    final server = FakeSseServer()..link = SseLink.down;
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final types = <String>[];
      sse.events.listen((e) => types.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      expect(server.liveStreams, 0);

      server.link = SseLink.up;
      sse.wake();
      await _elapse(tester, const Duration(seconds: 2));
      expect(server.liveStreams, 1);
      expect(types.where((t) => t == SseEvent.resyncType), hasLength(1));
      return sse;
    });
  });

  testWidgets('a dead network the app has not noticed keeps the old pace',
      (tester) async {
    final server = FakeSseServer()..link = SseLink.down;
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      await sse.connect('g1');
      await _elapse(tester, const Duration(minutes: 10));
      debugPrint(
          'METRIC down_unnoticed_10min_attempts=${server.requests.length}');
      expect(server.requests.length, inInclusiveRange(10, 18));
      return sse;
    });
  });

  testWidgets('a captive portal page is a failed connect, not a stream',
      (tester) async {
    final server = FakeSseServer()..link = SseLink.captivePortal;
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      await sse.connect('g1');
      await _elapse(tester, const Duration(minutes: 10));
      debugPrint('METRIC captive_10min_attempts=${server.requests.length}');
      expect(server.requests.length, lessThanOrEqualTo(18));
      return sse;
    });
  });

  testWidgets('a server that never answers is given up and tried again',
      (tester) async {
    final server = FakeSseServer()..link = SseLink.hang;
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      await sse.connect('g1');
      await _elapse(tester, const Duration(minutes: 1));
      server.link = SseLink.up;
      final liveAfter = await _secondsUntil(
          tester, () => server.liveStreams == 1, const Duration(minutes: 5));
      debugPrint('METRIC hang_then_up_live_s=${liveAfter ?? 'never'}');
      expect(liveAfter, isNotNull);
      expect(liveAfter, lessThanOrEqualTo(30));
      return sse;
    });
  });

  testWidgets('429 waits as long as Retry-After asks', (tester) async {
    final server = FakeSseServer()
      ..refuseWith = (
        status: 429,
        headers: {'retry-after': '30', 'content-type': 'application/json'},
        body: '{"error":"too many active event streams"}',
      );
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      final retryAfter = await _secondsUntil(
          tester, () => server.requests.length > 1, const Duration(minutes: 2));
      debugPrint('METRIC retry_after_30_next_attempt_s=$retryAfter');
      expect(retryAfter, isNotNull);
      expect(1 + retryAfter!, inInclusiveRange(30, 40));
      return sse;
    });
  });

  testWidgets('an expired cursor resyncs once and starts over', (tester) async {
    final server = FakeSseServer(sendsHeadId: false);
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final types = <String>[];
      sse.events.listen((e) => types.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      server.publish('expense:created', 'g1');
      await _elapse(tester, const Duration(seconds: 1));
      // A month away: the server no longer has what came after event 1.
      server.endOpenStreams();
      for (var i = 0; i < 8; i++) {
        server.publish('expense:created', 'g1');
      }
      server.cursorFloor = 5;
      sse.wake();
      await _elapse(tester, const Duration(seconds: 3));

      expect(server.requests.map((r) => r.lastEventId), [null, '1', null]);
      expect(types.where((t) => t == SseEvent.resyncType), hasLength(1));
      expect(types.where((t) => t == 'expense:created'), hasLength(1),
          reason: 'nothing replayed past the expired cursor');
      return sse;
    });
  });

  testWidgets('a quiet household reconnects without a refetch', (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final types = <String>[];
      sse.events.listen((e) => types.add(e.type));
      server.publish('list:item_created', 'other-group');
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      server.endOpenStreams();
      await _elapse(tester, const Duration(seconds: 4));

      expect(server.requests.map((r) => r.lastEventId), [null, '1']);
      expect(types, isNot(contains(SseEvent.resyncType)),
          reason: 'the head id is a cursor even before the first event');
      return sse;
    });
  });

  testWidgets('without a cursor to replay from, a reconnect resyncs once',
      (tester) async {
    // An older server: no head id, so a quiet stream has no cursor.
    final server = FakeSseServer(sendsHeadId: false);
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final types = <String>[];
      sse.events.listen((e) => types.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      expect(types, isEmpty, reason: 'the first connect has nothing to miss');
      server.endOpenStreams();
      server.publish('pinwall:post_created', 'g1');
      await _elapse(tester, const Duration(seconds: 4));

      expect(server.requests, hasLength(2));
      expect(types, [SseEvent.resyncType]);
      return sse;
    });
  });

  testWidgets(
      'a first stream that took long to open makes every screen read again',
      (tester) async {
    // The server starts a new stream with what the household did in its
    // last moments, which covers the time between an opening app's reads
    // and its stream. Not when the stream took this long.
    final server = FakeSseServer()..answersAfter = const Duration(seconds: 12);
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final types = <String>[];
      sse.events.listen((e) => types.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 14));

      expect(server.requests, hasLength(1));
      expect(types, [SseEvent.resyncType]);
      return sse;
    });
  });

  testWidgets('a 401 refreshes the token and reconnects with the new one',
      (tester) async {
    final server = FakeSseServer()
      ..nextAnswers.add((status: 401, headers: const {}, body: ''));
    await _withServer(tester, server, () async {
      final tokens = _Tokens();
      final refresher = _Refresher(tokens);
      final sse = SseService(tokens, refresher);
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      expect(refresher.refreshes, 1);
      expect(server.requests.map((r) => r.authorization),
          ['Bearer first', 'Bearer fresh']);
      expect(server.liveStreams, 1);
      return sse;
    });
  });

  testWidgets('resume reconnects at once and replays what the OS swallowed',
      (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final got = <String>[];
      sse.events.listen((e) => got.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      server.strandOpenStreams(); // backgrounded: the OS cut the socket
      server.publish('meal_plan:updated', 'g1');
      sse.reconnect(); // app.dart on resume
      await _elapse(tester, const Duration(seconds: 1));
      expect(server.requests, hasLength(2));
      expect(got, ['meal_plan:updated']);
      return sse;
    });
  });

  testWidgets('a changed network replaces a stream that died in silence',
      (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      final got = <String>[];
      sse.events.listen((e) => got.add(e.type));
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      server.strandOpenStreams(); // wifi to mobile: half-open
      server.publish('meal_plan:updated', 'g1');
      sse.renew(); // app.dart, once the new network answers
      await _elapse(tester, const Duration(seconds: 1));
      expect(got, ['meal_plan:updated']);

      // In the background it stays closed.
      sse.suspend();
      final asked = server.requests.length;
      sse.renew();
      await _elapse(tester, const Duration(seconds: 5));
      expect(server.requests, hasLength(asked));
      return sse;
    });
  });

  testWidgets('signed out it waits; a sign-in connect picks it up',
      (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final tokens = _Tokens()..access = null;
      final sse = _sse(tokens);
      await sse.connect('g1');
      await _elapse(tester, const Duration(minutes: 10));
      expect(server.requests, isEmpty);
      tokens.access = 'signed-in';
      await sse.connect('g1'); // a screen of the signed-in app attaches
      await _elapse(tester, const Duration(seconds: 1));
      expect(server.liveStreams, 1);
      return sse;
    });
  });

  testWidgets('presence: the app asks for changes and keeps the full set',
      (tester) async {
    final server = FakeSseServer();
    await _withServer(tester, server, () async {
      final sse = _sse(_Tokens());
      await sse.connect('g1');
      await _elapse(tester, const Duration(seconds: 1));
      expect(server.requests.last.uri.queryParameters['presence'], 'delta',
          reason: 'a server that knows deltas sends only who came or went');

      server.publishTransient('presence:state', 'g1', {
        'user_ids': ['a', 'b']
      });
      await _elapse(tester, const Duration(seconds: 1));
      server.publishTransient('presence:delta', 'g1', {
        'joined': ['c'],
        'left': ['a'],
      });
      await _elapse(tester, const Duration(seconds: 1));
      final state = sse.lastEvent('presence:state', 'g1');
      expect((state!.payload['user_ids'] as List).toSet(), {'b', 'c'});

      // An older server ignores the ask and keeps sending the whole list.
      server.publishTransient('presence:state', 'g1', {
        'user_ids': ['d']
      });
      await _elapse(tester, const Duration(seconds: 1));
      expect(
          (sse.lastEvent('presence:state', 'g1')!.payload['user_ids'] as List)
              .toSet(),
          {'d'});
      return sse;
    });
  });
}
