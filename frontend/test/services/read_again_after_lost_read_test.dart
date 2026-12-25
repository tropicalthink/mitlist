import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/services/live_follows_network.dart';
import 'package:mitlist/services/sse_connection.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/services/token_refresh_coordinator.dart';

import '../support/fakes.dart' show FakeTokenStore;

// A live event is told once. When the read it asks for is lost (one request,
// not enough to call the network gone), the screen kept what it had until
// the next event of its kind. Now the next answer of the server is followed
// by one "read again" for every live screen. And the stream's own failed
// attempts count as evidence that the server is gone, as nothing else may be
// asking: its retries waited up to a minute after the network was back.

class _Wifi implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      [ConnectivityResult.wifi];
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// A stream that opens when [up] and then stays silent.
class _Line implements SseConnection {
  _Line(this._up);
  final bool Function() _up;
  final _body = StreamController<List<int>>();

  @override
  bool get cursorMayBeRefusedUnread => false;

  @override
  Future<SseAnswer> open(Uri uri, Map<String, String> headers) async {
    if (!_up()) throw StateError('no route to host');
    return SseAnswer(
        status: 200,
        mime: 'text/event-stream',
        retryAfter: null,
        body: _body.stream);
  }

  @override
  void close() {
    if (!_body.isClosed) unawaited(_body.close());
  }
}

class _NoAnswer implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<List<int>>? requestStream, Future<void>? cancelFuture) =>
      throw DioException(
          requestOptions: options, type: DioExceptionType.receiveTimeout);

  @override
  void close({bool force = false}) {}
}

ConnectivityService _connectivity({bool Function()? reachable}) =>
    ConnectivityService(
      connectivity: _Wifi(),
      reachabilityProbe: () async => reachable?.call() ?? true,
      recoveryInterval: const Duration(seconds: 1),
      random: Random(1),
    );

void main() {
  test('a lost read is followed by one "read again"', () {
    fakeAsync((async) {
      final connectivity = _connectivity();
      var told = 0;
      connectivity.onReadsMissed.listen((_) => told++);

      connectivity
        ..reportReadMissed()
        ..reportRequestOutcome(reachable: false);
      expect(told, 0);
      async.elapse(const Duration(seconds: 3));
      expect(told, 1);

      async.elapse(const Duration(minutes: 5));
      expect(told, 1, reason: 'once per lost read');
      connectivity.dispose();
    });
  });

  test('reads that keep getting lost are asked for again ever more slowly', () {
    fakeAsync((async) {
      final connectivity = _connectivity();
      var told = 0;
      connectivity.onReadsMissed.listen((_) => told++);
      // Every second a read is lost and another request answered, for five
      // minutes.
      for (var second = 0; second < 300; second++) {
        connectivity
          ..reportReadMissed()
          ..reportRequestOutcome(reachable: true);
        async.elapse(const Duration(seconds: 1));
      }
      expect(told, inInclusiveRange(4, 30));
      connectivity.dispose();
    });
  });

  test('known offline nothing is asked again: coming back does that', () {
    fakeAsync((async) {
      final connectivity = _connectivity(reachable: () => false);
      var told = 0;
      connectivity.onReadsMissed.listen((_) => told++);
      connectivity
        ..reportReadMissed()
        ..reportRequestOutcome(reachable: false)
        ..reportRequestOutcome(reachable: false)
        ..reportRequestOutcome(reachable: false);
      expect(connectivity.isKnownOffline, isTrue);
      async.elapse(const Duration(minutes: 5));
      expect(told, 0);
      connectivity.dispose();
    });
  });

  test('the interceptor counts a GET without an answer, not a write', () async {
    var missed = 0;
    final dio = Dio(BaseOptions(baseUrl: 'http://server.test'))
      ..httpClientAdapter = _NoAnswer()
      ..interceptors.add(ReachabilityInterceptor(({required bool reachable}) {},
          onReadMissed: () => missed++));
    await expectLater(dio.get<void>('/chores/current'), throwsA(anything));
    expect(missed, 1);
    await expectLater(dio.post<void>('/chores'), throwsA(anything));
    final cancelled = CancelToken()..cancel();
    await expectLater(dio.get<void>('/chores/current', cancelToken: cancelled),
        throwsA(anything));
    expect(missed, 1);
  });

  test('every live screen is told to read again, on the open stream', () {
    fakeAsync((async) {
      final connectivity = _connectivity();
      final tokens = FakeTokenStore();
      unawaited(tokens.save(accessToken: 'a', refreshToken: 'r'));
      final sse = SseService(
          tokens,
          TokenRefreshCoordinator(tokens, Dio()),
          () => connectivity.isKnownOffline,
          Random(1),
          (_) => _Line(() => true));
      LiveFollowsNetwork(connectivity, () => sse);
      final heard = <SseEvent>[];
      sse.events.listen(heard.add);
      unawaited(sse.connect('g1'));
      async.elapse(const Duration(seconds: 1));
      expect(heard.where((e) => e.isResync), isEmpty);

      connectivity
        ..reportReadMissed()
        ..reportRequestOutcome(reachable: true);
      async.elapse(const Duration(seconds: 3));

      expect(
          [for (final e in heard.where((e) => e.isResync)) e.groupId], ['g1']);
      sse.dispose();
      connectivity.dispose();
    });
  });

  test(
      'an app that found the network gone before it began to follow it still '
      'has every screen read again once it is back', () {
    fakeAsync((async) {
      var up = false;
      final connectivity = _connectivity(reachable: () => up);
      // What it read at its start failed.
      for (var i = 0; i < 5; i++) {
        connectivity.reportRequestOutcome(reachable: false);
      }
      async.elapse(const Duration(seconds: 1));
      expect(connectivity.isKnownOffline, isTrue);

      final tokens = FakeTokenStore();
      unawaited(tokens.save(accessToken: 'a', refreshToken: 'r'));
      final sse = SseService(tokens, TokenRefreshCoordinator(tokens, Dio()),
          () => connectivity.isKnownOffline, Random(1), (_) => _Line(() => up));
      LiveFollowsNetwork(connectivity, () => sse);
      final heard = <SseEvent>[];
      sse.events.listen(heard.add);
      unawaited(sse.connect('g1'));
      async.elapse(const Duration(seconds: 1));

      up = true;
      // (Not the minute after which a silent stream is replaced, which has
      // the screens read again by itself.)
      async.elapse(const Duration(seconds: 10));
      expect(connectivity.isKnownOffline, isFalse);
      expect(
          [for (final e in heard.where((e) => e.isResync)) e.groupId], ['g1']);
      sse.dispose();
      connectivity.dispose();
    });
  });

  test(
      'with nothing else asking, the stream notices that the server is gone '
      'and is back within moments of its return', () {
    fakeAsync((async) {
      var up = true;
      final connectivity = _connectivity(reachable: () => up);
      final tokens = FakeTokenStore();
      unawaited(tokens.save(accessToken: 'a', refreshToken: 'r'));
      final lines = <_Line>[];
      var opened = 0;
      final sse = SseService(tokens, TokenRefreshCoordinator(tokens, Dio()),
          () => connectivity.isKnownOffline, Random(1), (_) {
        final line = _Line(() {
          if (up) opened++;
          return up;
        });
        lines.add(line);
        return line;
      },
          (reachable) =>
              connectivity.reportRequestOutcome(reachable: reachable));
      LiveFollowsNetwork(connectivity, () => sse);
      unawaited(sse.connect('g1'));
      async.elapse(const Duration(seconds: 1));
      expect(opened, 1);

      // The server goes, with the wifi still up, for ten minutes.
      up = false;
      lines.last.close();
      async.elapse(const Duration(minutes: 10));
      expect(connectivity.isKnownOffline, isTrue);

      up = true;
      // The recovery probe is at most two minutes apart.
      async.elapse(const Duration(minutes: 2, seconds: 5));
      expect(connectivity.isKnownOffline, isFalse);
      // Once for coming back; once more when that was the stream's own doing
      // and the app then starts it over so every screen reads again.
      expect(opened, inInclusiveRange(2, 3));
      final settled = opened;
      // (A silent stream is replaced after 65 s; this one says nothing.)
      async.elapse(const Duration(seconds: 20));
      expect(opened, settled, reason: 'and it stays open');
      sse.dispose();
      connectivity.dispose();
    });
  });
}
