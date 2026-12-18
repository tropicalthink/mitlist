import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/router.dart';
import 'package:mitlist/widgets/offline_banner.dart';

// The sync bar's Retry is a button a thumb can hit and a screen reader
// announces as one: at least 44 dp tall.

void main() {
  testWidgets('Retry on the sync bar is a 44 dp button', (tester) async {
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
          return Column(
            children: [
              const OfflineBanner(),
              Expanded(child: child!),
            ],
          );
        },
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ));
    await tester.pump();
    await tester.pump(kSyncBarSettle);
    await tester.pumpAndSettle();

    final retry = find.ancestor(
      of: find.text(l10n.offlineBannerRetry),
      matching: find.byWidgetPredicate(
          (w) => w is Semantics && (w.properties.button ?? false)),
    );
    expect(retry, findsOneWidget);
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(44));
  });
}
