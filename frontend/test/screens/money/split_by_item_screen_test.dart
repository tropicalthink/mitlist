import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/screens/money/split_by_item_screen.dart';
import 'package:mitlist/utils/line_split.dart';
import 'package:mitlist/widgets/chip.dart';

// A big household: a line says who it is for and opens a list to pick
// from, instead of a row of every name.
void main() {
  final members = [
    for (var i = 1; i <= 10; i++)
      GroupMemberProfile(userId: 'p$i', displayName: 'P$i', role: 'member'),
  ];
  final everyone = {for (final m in members) m.userId};

  testWidgets('ten people: lines say who, a tap picks', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<Set<String>>? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await SplitByItemScreen.open(
                  context,
                  lines: const [
                    ExpenseLine('Milk', 1000),
                    ExpenseLine('Protein bar', 200),
                  ],
                  members: members,
                  initial: [
                    {...everyone},
                    {'p1'},
                  ],
                  totalCents: 1200,
                  currency: 'EUR',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // No row of ten names per line, and the hint says to tap the line.
    expect(
      find.textContaining('Tap a line to choose who it is for'),
      findsOneWidget,
    );
    expect(find.textContaining('Tap names'), findsNothing);
    expect(find.widgetWithText(AppChip, 'P5'), findsNothing);
    expect(find.widgetWithText(AppChip, 'Everyone'), findsOneWidget);
    expect(find.widgetWithText(AppChip, 'P1'), findsOneWidget);
    // Only the person with a line of their own has a part shown: P1 pays
    // a tenth of the milk and the bar.
    expect(find.byKey(const ValueKey('split-by-item-part-p1')), findsOneWidget);
    expect(find.byKey(const ValueKey('split-by-item-part-p5')), findsNothing);

    await tester.tap(find.widgetWithText(AppChip, 'Everyone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('P3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppChip, 'P1, P2 +7'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result![0], everyone.difference({'p3'}));
    expect(result![1], {'p1'});
  });

  testWidgets('German at 360 wide: each hint fits, with two or ten people', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final people in [members.take(2).toList(), members]) {
      final all = {for (final m in people) m.userId};
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SplitByItemScreen(
            lines: const [
              ExpenseLine('Hafermilch Barista Edition', 289),
              ExpenseLine('Proteinriegel', 450),
            ],
            members: people,
            initial: [
              {...all},
              {'p1'},
            ],
            totalCents: 739,
            currency: 'EUR',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.textContaining(
          people.length > 6 ? 'Tippe auf einen Posten' : 'Tippe auf Namen',
        ),
        findsOneWidget,
      );
    }
  });
}
