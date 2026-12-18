import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/sheets/list_plan_review_sheet.dart';
import 'package:mitlist/utils/grocery_merge.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/widgets/item_icon.dart';

// The week's review shows what each "Probably have" line is, by its grocery
// item when it is linked, else by its name.

void main() {
  testWidgets('each Probably have line starts with its picture',
      (tester) async {
    final milk = itemGlyphFor(canonicalItemId: 'milk');
    expect(milk, isNotNull);
    expect(itemGlyphFor(name: 'Hausmarke Frisch'), isNull);
    final now = DateTime(2026, 12, 11, 18);
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('de'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ListPlanReviewSheet(
            listName: 'Einkauf',
            now: now,
            plan: ListPlan(
              toAdd: const [
                ListLine(name: 'Rote Linsen', amount: 200, unit: 'g')
              ],
              probablyHave: [
                ProbablyHave(
                  const ListLine(
                      name: 'Hausmarke Frisch', canonicalItemId: 'milk'),
                  BoughtRecently(now.subtract(const Duration(days: 1))),
                ),
                const ProbablyHave(ListLine(name: 'Salz'), PantryStaple()),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(ItemIcon), findsNWidgets(2));
    expect(find.byKey(ItemIcon.keyFor(milk!.glyph.emoji)), findsOneWidget);
  });

  testWidgets(
      'a staple the household buys starts ticked, still saying why, and '
      'unticking leaves it off', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: Text('week')),
    ));
    Future<Set<int>?> review() {
      final result = nav.currentState!.push(MaterialPageRoute<Set<int>>(
        builder: (_) => Scaffold(
          body: SingleChildScrollView(
            child: ListPlanReviewSheet(
              listName: 'Groceries',
              now: DateTime(2026, 12, 11, 18),
              plan: const ListPlan(
                toAdd: [ListLine(name: 'Pasta', amount: 200, unit: 'g')],
                probablyHave: [
                  ProbablyHave(ListLine(name: 'Salt'), PantryStaple(),
                      learned: true),
                  ProbablyHave(ListLine(name: 'Pepper'), PantryStaple()),
                ],
              ),
            ),
          ),
        ),
      ));
      return result;
    }

    var popped = review();
    await tester.pumpAndSettle();
    expect(find.text('Usually in the cupboard'), findsNWidgets(2));
    await tester.tap(find.text('Add 2 items'));
    await tester.pumpAndSettle();
    expect(await popped, {0});

    popped = review();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Leave Salt off'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 item'));
    await tester.pumpAndSettle();
    expect(await popped, isEmpty);
  });
}
