import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/shopping_trip_announcer.dart';

const _a = '22222222-2222-2222-2222-222222222222';
const _b = '33333333-3333-3333-3333-333333333333';

/// Runs [body] with timers on the test's fake clock; [later] moves both.
void _trip(
  String description,
  Future<void> Function(WidgetTester tester, ShoppingTripAnnouncer trip,
          List<String> said, Future<void> Function(Duration) later)
      body,
) {
  testWidgets(description, (tester) async {
    final said = <String>[];
    var now = DateTime.utc(2026);
    final trip = ShoppingTripAnnouncer(
      send: (ids) async => said.add('shop ${ids.join(',')}'),
      end: () async => said.add('done'),
      clock: () => now,
    );
    Future<void> later(Duration d) async {
      now = now.add(d);
      await tester.pump(d);
    }

    await body(tester, trip, said, later);
    trip.stop();
  });
}

void main() {
  _trip('says it once on start, again when its lists change',
      (tester, trip, said, later) async {
    trip.lists([_b, _a, 'local-offline-list']);
    trip.start();
    trip.start();
    await tester.pump();
    expect(said, ['shop $_a,$_b'], reason: 'offline-made lists are left out');
    trip.lists([_a, _b]);
    trip.lists([_a]);
    await tester.pump();
    expect(said, ['shop $_a,$_b', 'shop $_a']);
  });

  _trip('keeps it up: ticks at most once a minute, then every five',
      (tester, trip, said, later) async {
    trip.lists([_a]);
    trip.start();
    trip.ticked();
    await later(const Duration(seconds: 30));
    trip.ticked();
    expect(said, hasLength(1));
    await later(const Duration(seconds: 31));
    trip.ticked();
    expect(said, hasLength(2));
    await later(const Duration(minutes: 5));
    expect(said, hasLength(3), reason: 'the five-minute word');
    trip.resumed();
    await tester.pump();
    expect(said, hasLength(4));
  });

  _trip('finishing says done once and stops talking; a tick starts again',
      (tester, trip, said, later) async {
    trip.lists([_a]);
    trip.start();
    trip.stop();
    trip.stop();
    await later(const Duration(minutes: 20));
    trip.resumed();
    await tester.pump();
    expect(said, ['shop $_a', 'done']);
    trip.ticked();
    await tester.pump();
    expect(said.last, 'shop $_a');
  });

  testWidgets('a failed word is dropped, never thrown or queued',
      (tester) async {
    var calls = 0;
    final t = ShoppingTripAnnouncer(
      send: (_) async {
        calls++;
        throw Exception('offline');
      },
      end: () async => throw Exception('offline'),
    );
    t.lists([_a]);
    t.start();
    await tester.pump();
    t.stop();
    await tester.pump();
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });

  group('a trip that ends without a connection', () {
    late StreamController<bool> online;
    late OwedTripEnd owed;
    late List<String> said;
    Object? trouble;

    setUp(() {
      online = StreamController<bool>.broadcast(sync: true);
      owed = OwedTripEnd(online.stream);
      said = [];
      trouble = const SocketException('no network');
    });

    ShoppingTripAnnouncer trip() => ShoppingTripAnnouncer(
          send: (_) async {
            if (trouble case final error?) throw error;
            said.add('shop');
          },
          end: () async {
            if (trouble case final error?) throw error;
            said.add('done');
          },
          owedEnd: owed,
        )..lists([_a]);

    testWidgets('says so once, as soon as there is one again', (tester) async {
      trip()
        ..start()
        ..stop();
      await tester.pump(const Duration(minutes: 3));
      expect(said, isEmpty);
      trouble = null;
      online.add(true);
      await tester.pump();
      expect(said, ['done']);
      await tester.pump(const Duration(minutes: 30));
      expect(said, ['done']);
    });

    testWidgets('and without a word that it is back', (tester) async {
      trip()
        ..start()
        ..stop();
      await tester.pump();
      trouble = null;
      await tester.pump(OwedTripEnd.retryEvery);
      expect(said, ['done']);
    });

    testWidgets('but not over a trip started meanwhile', (tester) async {
      trip()
        ..start()
        ..stop();
      await tester.pump();
      final next = trip()..start();
      trouble = null;
      online.add(true);
      await tester.pump(OwedTripEnd.retryEvery);
      expect(said, isEmpty);
      next.stop();
      await tester.pump();
      expect(said, ['done']);
    });

    testWidgets('and leaves nothing running once the app is closed',
        (tester) async {
      trip()
        ..start()
        ..stop();
      owed.dispose();
      await tester.pump();
      expect(online.hasListener, isFalse);
    });

    testWidgets('nor once the server forgot it by itself', (tester) async {
      trip()
        ..start()
        ..stop();
      await tester.pump(OwedTripEnd.staleAfter);
      trouble = null;
      online.add(true);
      await tester.pump(OwedTripEnd.retryEvery);
      expect(said, isEmpty);
    });
  });
}
