import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/app_running.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/router.dart';
import 'package:mitlist/widgets/offline_banner.dart' show kSyncBarSettle;

// The sync bar sits above the routed pages (AppFrame, as the app builds it).
// Every route's modal barrier blocks the semantics of what was painted before
// it, and the bar was painted before the pages: a screen reader never heard
// that changes had failed, nor found Retry.

void main() {
  testWidgets('a screen reader finds the sync bar and its Retry',
      (tester) async {
    final semantics = tester.ensureSemantics();
    late AppLocalizations l10n;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        outboxStateProvider.overrideWith((ref) => Stream.value(
            const OutboxState(status: OutboxStatus.error, failedCount: 2))),
      ],
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) {
          l10n = AppLocalizations.of(context)!;
          return AppFrame(child: child!);
        },
        home: const Scaffold(body: Text('Lists')),
      ),
    ));
    await tester.pump();
    await tester.pump(kSyncBarSettle);
    await tester.pumpAndSettle();

    expect(find.text(l10n.offlineBannerRetry), findsOneWidget,
        reason: 'the bar is on screen');
    expect(find.bySemanticsLabel(l10n.offlineBannerRetry), findsOneWidget);
    // Its own button, no larger than the bar: merged upwards it covered the
    // whole screen, and pressing its middle opened the page below.
    final bar = tester.getSemantics(
        find.text(l10n.offlineBannerFailedCount(2), skipOffstage: false));
    expect(bar.rect.height, lessThan(80));
    // The page under it is still read.
    expect(find.bySemanticsLabel('Lists'), findsOneWidget);
    semantics.dispose();
  });
}
