import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/widgets/expense_timeline_body.dart';

List<ExpenseGroupDisplay> _days(int days, {int each = 3}) => [
      for (var d = 0; d < days; d++)
        ExpenseGroupDisplay(
          label: 'Day $d',
          date: DateTime(2026, 12, 20).subtract(Duration(days: d)),
          expenses: [
            for (var i = 0; i < each; i++)
              ExpenseDisplay(
                id: '$d-$i',
                description: 'Expense $d.$i',
                amount: 10,
                baseAmount: 10,
                fxRate: 1,
                baseCurrency: 'EUR',
                payer: 'Jonas',
                payerId: 'jonas',
                currency: 'EUR',
                category: 'other',
                date: DateTime(2026, 12, 20).subtract(Duration(days: d)),
                createdAt: DateTime(2026, 12, 20).subtract(Duration(days: d)),
              ),
          ],
        ),
    ];

Future<void> _show(WidgetTester tester, List<ExpenseGroupDisplay> groups,
    ScrollController controller) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ExpenseTimelineBody(
            groups: groups,
            controller: controller,
            isLoadingMore: false,
            hasPageError: false,
            onLoadMore: () {},
            onRefresh: () async {},
            onAddExpense: () {},
            onOpenExpense: (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _dayLabels() => find.byWidgetPredicate(
    (w) => w is Text && (w.data ?? '').startsWith('Day '),
    skipOffstage: false);

void main() {
  testWidgets('two years of days build only the days near the screen',
      (tester) async {
    final controller = ScrollController();
    await _show(tester, _days(600, each: 1), controller);

    expect(_dayLabels().evaluate().length, lessThan(40));

    controller.jumpTo(30000);
    await tester.pumpAndSettle();
    expect(_dayLabels().evaluate().length, lessThan(40));
  });

  testWidgets('deep in the history the pinned day is the day on screen',
      (tester) async {
    final controller = ScrollController();
    await _show(tester, _days(300), controller);
    // Every day is a header and three rows of the same height.
    final block = tester.getTopLeft(find.text('Day 1')).dy -
        tester.getTopLeft(find.text('Day 0')).dy;

    for (final offset in [12000.0, 30333.0, 51001.0]) {
      controller.jumpTo(offset);
      await tester.pumpAndSettle();
      // The top day label still (partly) on screen is the pinned one.
      final shown = [
        for (final element in _dayLabels().evaluate())
          if (element.renderObject case final RenderBox box
              when box.localToGlobal(Offset(0, box.size.height)).dy > 0)
            (
              label: (element.widget as Text).data!,
              top: box.localToGlobal(Offset.zero).dy,
            ),
      ]..sort((a, b) => a.top.compareTo(b.top));
      expect(shown.first.top, lessThan(60), reason: 'at $offset');
      expect(shown.first.label, 'Day ${(offset / block).floor()}',
          reason: 'at $offset');
    }
  });

  testWidgets('a month longer than any screen keeps its header pinned',
      (tester) async {
    final controller = ScrollController();
    await _show(tester, _days(2, each: 200), controller);
    controller.jumpTo(5000);
    await tester.pumpAndSettle();
    expect(find.text('Day 0'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Day 0')).dy, lessThan(60));
  });

  testWidgets('a day header leaves the screen with its day', (tester) async {
    final groups = [
      for (var d = 0; d < 8; d++)
        ExpenseGroupDisplay(
          label: 'Day $d',
          date: DateTime(2026, 12, 20 - d),
          expenses: [
            for (var i = 0; i < 3; i++)
              ExpenseDisplay(
                id: '$d-$i',
                description: 'Expense $d.$i',
                amount: 10,
                baseAmount: 10,
                fxRate: 1,
                baseCurrency: 'EUR',
                payer: 'Jonas',
                payerId: 'jonas',
                currency: 'EUR',
                category: 'other',
                date: DateTime(2026, 12, 20 - d),
                createdAt: DateTime(2026, 12, 20 - d),
              ),
          ],
        ),
    ];
    final controller = ScrollController();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ExpenseTimelineBody(
              groups: groups,
              controller: controller,
              isLoadingMore: false,
              hasPageError: false,
              onLoadMore: () {},
              onRefresh: () async {},
              onAddExpense: () {},
              onOpenExpense: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    controller.jumpTo(800);
    await tester.pumpAndSettle();

    // Days scrolled past are gone, header included; the day on screen keeps
    // its header pinned at the top.
    expect(find.text('Day 0'), findsNothing);
    expect(find.text('Day 1'), findsNothing);
    final tops = [
      for (final label in _dayLabels().evaluate())
        (label.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
    ];
    expect(tops.reduce((a, b) => a < b ? a : b), lessThan(60));
  });
}
