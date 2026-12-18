import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/last_sync_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/router.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/accent.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/offline_banner.dart';

/// WCAG 2.x contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// The sync bar reads in every state, in light and dark, in every accent:
/// its words reach 4.5:1 on the bar and its icons 3:1.
void main() {
  const states = {
    'offline': OutboxState(status: OutboxStatus.offline),
    'failed': OutboxState(status: OutboxStatus.error, failedCount: 1),
    'conflict': OutboxState(status: OutboxStatus.conflict, conflictCount: 1),
  };

  for (final accent in MitlistAccent.values) {
    for (final dark in [false, true]) {
      for (final entry in states.entries) {
        final mode = '${accent.name} ${dark ? 'dark' : 'light'}';
        testWidgets('${entry.key} bar is readable in $mode', (tester) async {
          await tester.pumpWidget(ProviderScope(
            overrides: [
              outboxStateProvider
                  .overrideWith((ref) => Stream.value(entry.value)),
              pendingOutboxOpsProvider
                  .overrideWith((ref) => Stream.value(const <OutboxOp>[])),
              lastServerContactProvider
                  .overrideWith((ref) => Stream.value(DateTime.now())),
            ],
            child: MaterialApp(
              navigatorKey: rootNavigatorKey,
              theme: dark
                  ? MitlistTheme.darkWith(accent)
                  : MitlistTheme.lightWith(accent),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => Column(
                children: [const OfflineBanner(), Expanded(child: child!)],
              ),
              home: const Scaffold(body: SizedBox.expand()),
            ),
          ));
          await tester.pump();
          await tester.pump(kSyncBarSettle);
          await tester.pumpAndSettle();

          final inBar = find.descendant(
              of: find.byType(OfflineBanner), matching: find.byType(Material));
          final bar = tester.widget<Material>(inBar.first).color!;

          final texts = tester.widgetList<Text>(find.descendant(
              of: find.byType(OfflineBanner), matching: find.byType(Text)));
          expect(texts, isNotEmpty);
          for (final text in texts) {
            final ink = text.style!.color!;
            expect(_contrast(ink, bar), greaterThanOrEqualTo(4.5),
                reason: '"${text.data}" on the ${entry.key} bar');
          }
          final icons = tester.widgetList<Icon>(find.descendant(
              of: find.byType(OfflineBanner), matching: find.byType(Icon)));
          for (final icon in icons) {
            expect(_contrast(icon.color!, bar), greaterThanOrEqualTo(3.0),
                reason: '${icon.icon} on the ${entry.key} bar');
          }
        });
      }
    }
  }
}
