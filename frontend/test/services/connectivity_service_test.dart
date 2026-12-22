import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/connectivity_service.dart';

class _FakeConnectivity implements Connectivity {
  List<ConnectivityResult> result;
  _FakeConnectivity(this.result);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => result;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

void main() {
  // Plan 006. The outbox coordinator drains on `onStatusChange`, but that only
  // ever fired on OS *interface* changes. A self-hosted server coming back
  // while wifi stayed up therefore emitted nothing, and queued writes sat
  // unsynced until app resume or the user's next edit — the "sync is
  // unreliable" symptom. Probe verdicts now drive the stream too.
  group('ConnectivityService.onStatusChange', () {
    test('emits when the server recovers with the interface still up',
        () async {
      var reachable = true;
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async => reachable,
        cacheTtl: Duration.zero,
      );
      addTearDown(svc.dispose);

      final events = <bool>[];
      svc.onStatusChange.listen(events.add);

      await svc.isOnline(); // establish an online verdict
      reachable = false;
      await svc.isOnline(); // damped by hysteresis — still reported online
      await svc.isOnline(); // second failure flips the verdict
      await pumpEventQueue();

      expect(events, equals([false]),
          reason: 'the offline flip is announced exactly once');

      reachable = true;
      await svc.isOnline();
      await pumpEventQueue();

      expect(events, equals([false, true]),
          reason: 'recovery must emit so the outbox coordinator drains');
    });

    test('does not emit while the verdict is unchanged', () async {
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async => true,
        cacheTtl: Duration.zero,
      );
      addTearDown(svc.dispose);

      final events = <bool>[];
      svc.onStatusChange.listen(events.add);

      await svc.isOnline();
      await svc.isOnline();
      await svc.isOnline();
      await pumpEventQueue();

      expect(events, isEmpty,
          reason: 'a steady connection must not spam drains');
    });
  });

  group('without a network interface', () {
    test('a request that fails does not read as back online', () async {
      final os = _FakeConnectivity([ConnectivityResult.none]);
      final svc = ConnectivityService(
          connectivity: os, reachabilityProbe: () async => false);
      addTearDown(svc.dispose);
      final events = <bool>[];
      svc.onStatusChange.listen(events.add);

      expect(await svc.isOnline(), isFalse);
      svc.reportRequestOutcome(reachable: false);
      expect(svc.isKnownOffline, isTrue);
      await pumpEventQueue();
      expect(events, [false], reason: 'the offline bar must stay');
    });

    test('coming back after a resume is announced', () async {
      final os = _FakeConnectivity([ConnectivityResult.none]);
      final svc = ConnectivityService(
          connectivity: os, reachabilityProbe: () async => true);
      addTearDown(svc.dispose);
      final events = <bool>[];
      svc.onStatusChange.listen(events.add);

      await svc.isOnline();
      svc.reset();
      os.result = [ConnectivityResult.wifi];
      await svc.isOnline();
      await pumpEventQueue();
      expect(events, [false, true]);
    });
  });

  group('ConnectivityService.isOnline', () {
    test('offline when no interface, without probing', () async {
      var probed = false;
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.none]),
        reachabilityProbe: () async {
          probed = true;
          return true;
        },
      );
      addTearDown(svc.dispose);

      expect(await svc.isOnline(), isFalse);
      expect(probed, isFalse,
          reason: 'no point probing when the interface is down');
    });

    test(
        'interface up but server unreachable reads as offline '
        '(captive portal)', () async {
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async => false,
        cacheTtl: Duration.zero,
      );
      addTearDown(svc.dispose);

      await svc.isOnline();
      expect(await svc.isOnline(), isFalse);
    });

    test('a single probe failure does not flip to offline', () async {
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async => false,
        cacheTtl: Duration.zero,
      );
      addTearDown(svc.dispose);

      expect(await svc.isOnline(), isTrue,
          reason: 'one failed probe is soft evidence — a cold radio or a '
              'backgrounded app fails it just as readily as a dead uplink');
    });

    test('one success clears a pending failure streak', () async {
      var reachable = false;
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async => reachable,
        cacheTtl: Duration.zero,
      );
      addTearDown(svc.dispose);

      await svc.isOnline(); // failure 1 of 2
      reachable = true;
      expect(await svc.isOnline(), isTrue);

      // Streak was cleared, so the next failure starts counting from zero.
      reachable = false;
      expect(await svc.isOnline(), isTrue);
    });

    test('reset() clears a verdict reached while backgrounded', () async {
      var reachable = false;
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async => reachable,
        cacheTtl: const Duration(seconds: 60),
        failureThreshold: 1,
      );
      addTearDown(svc.dispose);

      expect(await svc.isOnline(), isFalse);

      // The network is fine again. This is the resume case: without reset()
      // the cached false is replayed for the rest of the TTL, which is what
      // painted a stale offline bar over a working app.
      reachable = true;
      svc.reset();
      expect(await svc.isOnline(), isTrue);
    });

    test('no interface reads as offline immediately, without damping',
        () async {
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.none]),
        reachabilityProbe: () async => true,
      );
      addTearDown(svc.dispose);

      expect(await svc.isOnline(), isFalse,
          reason: 'interface state is hard evidence from the OS — airplane '
              'mode should show the banner on the first observation');
    });

    test('interface up and server reachable reads as online', () async {
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async => true,
      );
      addTearDown(svc.dispose);

      expect(await svc.isOnline(), isTrue);
    });

    test('callers that arrive while a probe runs share it', () async {
      var probeCount = 0;
      final answer = Completer<bool>();
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () {
          probeCount++;
          return answer.future;
        },
        cacheTtl: Duration.zero,
      );
      addTearDown(svc.dispose);

      final calls = [for (var i = 0; i < 5; i++) svc.isOnline()];
      await pumpEventQueue();
      answer.complete(true);
      expect(await Future.wait(calls), everyElement(isTrue));
      expect(probeCount, 1);
    });

    test('a real response stands in for a probe', () async {
      var probeCount = 0;
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async {
          probeCount++;
          return true;
        },
      );
      addTearDown(svc.dispose);

      svc.reportRequestOutcome(reachable: true);
      expect(await svc.isOnline(), isTrue);
      expect(probeCount, 0);
    });

    test(
        'requests that cannot connect flip it offline, and a recovery probe '
        'brings it back', () async {
      var reachable = false;
      var probeCount = 0;
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async {
          probeCount++;
          return reachable;
        },
        recoveryInterval: const Duration(milliseconds: 20),
      );
      addTearDown(svc.dispose);
      final events = <bool>[];
      svc.onStatusChange.listen(events.add);

      svc.reportRequestOutcome(reachable: true);
      svc.reportRequestOutcome(reachable: false);
      svc.reportRequestOutcome(reachable: false);
      await pumpEventQueue();
      expect(events, [false]);
      expect(svc.isKnownOffline, isTrue);

      reachable = true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(events, [false, true],
          reason: 'with the interface up nothing else would notice the '
              'server coming back');
      expect(svc.isKnownOffline, isFalse);

      final probesWhileOnline = probeCount;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(probeCount, probesWhileOnline,
          reason: 'no probing while the server is reachable');
    });

    test('probe result is cached within the TTL (one ping for rapid callers)',
        () async {
      var probeCount = 0;
      final svc = ConnectivityService(
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
        reachabilityProbe: () async {
          probeCount++;
          return true;
        },
        cacheTtl: const Duration(seconds: 60),
      );
      addTearDown(svc.dispose);

      await svc.isOnline();
      await svc.isOnline();
      await svc.isOnline();
      expect(probeCount, 1);

      await svc.isOnline(forceProbe: true);
      expect(probeCount, 2);
    });
  });
}
