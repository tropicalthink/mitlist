import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/initial_sync_provider.dart';
import 'package:mitlist/providers/last_sync_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/router.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/offline_banner.dart';
import 'package:mitlist/widgets/load_error_state.dart';

import '../support/fakes.dart' show FakeConnectivityService;

class _FailedSync extends InitialSyncNotifier {
  _FailedSync(super.ref) {
    state = InitialSyncStatus.failed;
  }
}

class _RunningSync extends InitialSyncNotifier {
  _RunningSync(super.ref) {
    state = InitialSyncStatus.syncing;
  }
}

/// The app last heard from the server five minutes ago.
final _fiveMinutesAgo = lastServerContactProvider.overrideWith(
    (ref) => Stream.value(DateTime.now().subtract(const Duration(minutes: 5))));

/// A cold-start refresh in [status] under [home].
Widget _failedSyncHarness(Widget home,
    {InitialSyncStatus status = InitialSyncStatus.failed}) {
  return ProviderScope(
    overrides: [
      _fiveMinutesAgo,
      outboxStateProvider.overrideWith((ref) =>
          Stream.value(const OutboxState(status: OutboxStatus.online))),
      connectivityServiceProvider
          .overrideWithValue(FakeConnectivityService(initiallyOnline: true)),
      initialSyncProvider.overrideWith((ref) =>
          status == InitialSyncStatus.failed
              ? _FailedSync(ref)
              : _RunningSync(ref)),
    ],
    child: MaterialApp(
      navigatorKey: rootNavigatorKey,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => Column(
        children: [
          const OfflineBanner(),
          Expanded(child: child!),
        ],
      ),
      home: Scaffold(body: home),
    ),
  );
}

/// The banner is mounted above the Navigator, exactly as in `app.dart`, so a
/// modal barrier never covers it and the guard in the banner itself is the
/// only thing keeping repeated taps from stacking sheets.
Widget _harness({required OutboxState state}) {
  return ProviderScope(
    overrides: [
      outboxStateProvider.overrideWith((ref) => Stream.value(state)),
      connectivityServiceProvider
          .overrideWithValue(FakeConnectivityService(initiallyOnline: false)),
      pendingOutboxOpsProvider
          .overrideWith((ref) => Stream.value(const <OutboxOp>[])),
      _fiveMinutesAgo,
    ],
    child: MaterialApp(
      navigatorKey: rootNavigatorKey,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => Column(
        children: [
          const OfflineBanner(),
          Expanded(child: child!),
        ],
      ),
      home: const Scaffold(body: SizedBox.expand()),
    ),
  );
}

/// Waits out the settle time and lets the bar grow in.
Future<void> _settleIn(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(kSyncBarSettle);
  await tester.pumpAndSettle();
}

double _barHeight(WidgetTester tester) =>
    tester.getSize(find.byType(OfflineBanner)).height -
    (tester.any(find.byKey(const ValueKey('frame-page')))
        ? tester.getSize(find.byKey(const ValueKey('frame-page'))).height
        : 0);

/// The app's frame (the bar over the pages, as AppFrame builds it) with a
/// list's first row on the page, and the outbox state the test sets.
Widget _frame(Stream<OutboxState> states, {bool reducedMotion = false}) {
  return ProviderScope(
    overrides: [
      outboxStateProvider.overrideWith((ref) => states),
      connectivityServiceProvider
          .overrideWithValue(FakeConnectivityService(initiallyOnline: true)),
      pendingOutboxOpsProvider
          .overrideWith((ref) => Stream.value(const <OutboxOp>[])),
      _fiveMinutesAgo,
    ],
    child: MaterialApp(
      navigatorKey: rootNavigatorKey,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 24),
          viewPadding: const EdgeInsets.only(top: 24),
          disableAnimations: reducedMotion,
        ),
        child: OfflineBanner(
          child: KeyedSubtree(key: const ValueKey('frame-page'), child: child!),
        ),
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('Groceries')),
        body: const Column(children: [Text('Milk')]),
      ),
    ),
  );
}

void main() {
  test('changes going out are never a state of the bar', () {
    // Queued, and a drain running or not: the bar has nothing to say.
    final state =
        outboxStateFor((pending: 3, failed: 0, conflicts: 0), online: true);
    expect(state.status, OutboxStatus.online);
    expect(state.pendingCount, 3, reason: 'the sync sheet still counts them');
  });

  testWidgets(
      'offline for half a second, as in a network handover, shows '
      'nothing and moves nothing', (tester) async {
    final states = StreamController<OutboxState>();
    addTearDown(states.close);
    await tester.pumpWidget(_frame(states.stream));
    states.add(const OutboxState(status: OutboxStatus.online));
    await tester.pump();
    final rowAt = tester.getTopLeft(find.text('Milk')).dy;

    states.add(const OutboxState(status: OutboxStatus.offline));
    // The state arrives, then the bar hears of it.
    await tester.pump();
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getTopLeft(find.text('Milk')).dy, rowAt);
    }
    states.add(const OutboxState(status: OutboxStatus.online));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Milk')).dy, rowAt);
    expect(find.textContaining('Offline'), findsNothing);
  });

  testWidgets(
      'a bar that stays eases the page down, with no jump, and '
      'leaves quicker than it came', (tester) async {
    final states = StreamController<OutboxState>();
    addTearDown(states.close);
    await tester.pumpWidget(_frame(states.stream));
    states.add(const OutboxState(status: OutboxStatus.online));
    await tester.pump();
    double rowY() => tester.getTopLeft(find.text('Milk')).dy;
    double appBarY() => tester.getTopLeft(find.text('Groceries')).dy;
    final rowAt = rowY();
    final titleAt = appBarY();

    states.add(const OutboxState(status: OutboxStatus.offline));
    // The state arrives, then the bar hears of it.
    await tester.pump();
    await tester.pump();
    await tester.pump(kSyncBarSettle);
    expect(rowY(), rowAt, reason: 'nothing moves before the settle time');

    // Frame by frame: the row only ever moves down, a little at a time.
    final ys = <double>[rowY()];
    var frames = 0;
    while (tester.binding.hasScheduledFrame && frames < 100) {
      await tester.pump(const Duration(milliseconds: 16));
      ys.add(rowY());
      frames++;
    }
    final moved = ys.last - rowAt;
    expect(moved, greaterThan(0));
    // The page moves by the bar's own height: the status-bar strip it gave
    // up is the bar's top padding.
    expect(appBarY() - titleAt, closeTo(moved, 0.5));
    for (var i = 1; i < ys.length; i++) {
      final step = ys[i] - ys[i - 1];
      expect(step, greaterThanOrEqualTo(0), reason: 'frame $i moved up');
      expect(step, lessThan(moved / 2), reason: 'frame $i jumped');
    }
    final enterFrames = frames;
    expect(enterFrames, greaterThan(5));

    states.add(const OutboxState(status: OutboxStatus.online));
    await tester.pump();
    await tester.pump();
    final out = <double>[rowY()];
    var exitFrames = 0;
    while (tester.binding.hasScheduledFrame && exitFrames < 100) {
      await tester.pump(const Duration(milliseconds: 16));
      out.add(rowY());
      exitFrames++;
    }
    expect(out.last, rowAt);
    for (var i = 1; i < out.length; i++) {
      expect(out[i - 1] - out[i], lessThan(moved / 2 + 0.5),
          reason: 'exit frame $i jumped');
    }
    expect(exitFrames, lessThan(enterFrames));
  });

  testWidgets('with reduced motion the bar comes and goes without motion',
      (tester) async {
    final states = StreamController<OutboxState>();
    addTearDown(states.close);
    await tester.pumpWidget(_frame(states.stream, reducedMotion: true));
    states.add(const OutboxState(status: OutboxStatus.offline));
    // The state arrives, then the bar hears of it.
    await tester.pump();
    await tester.pump();
    await tester.pump(kSyncBarSettle);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.textContaining('Offline'), findsOneWidget);
  });

  testWidgets('the sync sheet says when the app last heard from the server',
      (tester) async {
    await tester.pumpWidget(_harness(
      state: const OutboxState(status: OutboxStatus.offline, pendingCount: 1),
    ));
    await _settleIn(tester);
    await tester.tap(find.byType(OfflineBanner), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Last updated: 5 min ago'), findsOneWidget);
    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('repeated taps on the offline banner open a single sheet',
      (tester) async {
    await tester.pumpWidget(_harness(
      state: const OutboxState(status: OutboxStatus.offline, pendingCount: 2),
    ));
    await _settleIn(tester);

    final banner = find.byType(OfflineBanner);
    expect(banner, findsOneWidget);

    // Three quick taps, as a user drumming on the bar while a sheet animates
    // in. None of them is covered by the sheet's barrier.
    await tester.tap(banner, warnIfMissed: false);
    await tester.pump();
    await tester.tap(banner, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(banner, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(find.text('Sync status'), findsOneWidget);
    expect(find.text('Waiting to sync'), findsOneWidget);

    // Release the guard for the next test: it is app-wide state, and an open
    // sheet at the end of a test would otherwise carry over.
    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Sync status'), findsNothing);
  });

  testWidgets('the banner opens the sheet again once it has been dismissed',
      (tester) async {
    await tester.pumpWidget(_harness(
      state: const OutboxState(status: OutboxStatus.offline, pendingCount: 1),
    ));
    await _settleIn(tester);

    await tester.tap(find.byType(OfflineBanner), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Sync status'), findsOneWidget);

    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Sync status'), findsNothing);

    await tester.tap(find.byType(OfflineBanner), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Sync status'), findsOneWidget);
  });

  testWidgets(
      'a failed refresh says how old the saved copy is, quietly, and retries',
      (tester) async {
    await tester.pumpWidget(_failedSyncHarness(const SizedBox.expand()));
    await _settleIn(tester);
    final bar = find.text('Saved copy · last updated: 5 min ago');
    expect(bar, findsOneWidget);
    // A weak signal is a normal moment: no error colour on the bar.
    final scheme = Theme.of(tester.element(bar)).colorScheme;
    final fill = tester
        .widget<Material>(
            find.ancestor(of: bar, matching: find.byType(Material)).first)
        .color;
    expect(fill, isNot(scheme.error));
    expect(fill, scheme.surfaceContainerHighest);
  });

  testWidgets('a refresh still running says nothing, however long it takes',
      (tester) async {
    await tester.pumpWidget(_failedSyncHarness(const SizedBox.expand(),
        status: InitialSyncStatus.syncing));
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Refreshing…'), findsNothing);
    expect(_barHeight(tester), 0);
  });

  testWidgets(
      'a screen showing its own load error gets no second red bar over it',
      (tester) async {
    await tester.pumpWidget(_failedSyncHarness(
      const ScreenErrorShown(child: Text('Lists did not load')),
    ));
    await _settleIn(tester);
    expect(find.text('Lists did not load'), findsOneWidget);
    expect(find.text('Saved copy · last updated: 5 min ago'), findsNothing);

    // Once the screen recovers the bar may speak again.
    await tester.pumpWidget(_failedSyncHarness(const SizedBox.expand()));
    await _settleIn(tester);
    expect(find.text('Saved copy · last updated: 5 min ago'), findsOneWidget);
  });
}
