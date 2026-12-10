import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/widgets/expense_timeline_body.dart';

void main() {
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
    final pinned = tester.getTopLeft(
      find
          .byWidgetPredicate(
            (w) => w is Text && (w.data ?? '').startsWith('Day '),
          )
          .first,
    );
    expect(pinned.dy, lessThan(60));
  });
}
