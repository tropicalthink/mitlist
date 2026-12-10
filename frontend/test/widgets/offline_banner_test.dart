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

void main() {
  testWidgets('the sync sheet says when the app last heard from the server',
      (tester) async {
    await tester.pumpWidget(_harness(
      state: const OutboxState(status: OutboxStatus.syncing, pendingCount: 1),
    ));
    await tester.pump();
    await tester.tap(find.byType(OfflineBanner), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Last updated: 5 min ago'), findsOneWidget);
    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('repeated taps on the syncing banner open a single sheet',
      (tester) async {
    await tester.pumpWidget(_harness(
      state: const OutboxState(status: OutboxStatus.syncing, pendingCount: 2),
    ));
    await tester.pump();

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
      state: const OutboxState(status: OutboxStatus.syncing, pendingCount: 1),
    ));
    await tester.pump();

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
    await tester.pump();
    await tester.pump();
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

  testWidgets('a refresh still running stays out of sight for 5 s',
      (tester) async {
    await tester.pumpWidget(_failedSyncHarness(const SizedBox.expand(),
        status: InitialSyncStatus.syncing));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Refreshing…'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Refreshing…'), findsOneWidget);
  });

  testWidgets(
      'a screen showing its own load error gets no second red bar over it',
      (tester) async {
    await tester.pumpWidget(_failedSyncHarness(
      const ScreenErrorShown(child: Text('Lists did not load')),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Lists did not load'), findsOneWidget);
    expect(find.text('Saved copy · last updated: 5 min ago'), findsNothing);

    // Once the screen recovers the bar may speak again.
    await tester.pumpWidget(_failedSyncHarness(const SizedBox.expand()));
    await tester.pump();
    await tester.pump();
    expect(find.text('Saved copy · last updated: 5 min ago'), findsOneWidget);
  });
}
