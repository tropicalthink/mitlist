import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/money/expense_format.dart';
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/widgets/expense_timeline_body.dart';

ExpenseDisplay _expense(String id, String description, int? net) =>
    ExpenseDisplay(
      id: id,
      description: description,
      amount: 40,
      baseAmount: 40,
      fxRate: 1,
      baseCurrency: 'EUR',
      payer: 'Sam',
      currency: 'EUR',
      category: 'food',
      date: DateTime(2026, 1, 2),
      createdAt: DateTime(2026, 1, 2),
      myNetMinor: net,
    );

void main() {
  testWidgets('each row says what it means for me, or nothing', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ExpenseTimelineBody(
            groups: [
              ExpenseGroupDisplay(
                label: 'Today',
                date: DateTime(2026, 1, 2),
                expenses: [
                  _expense('a', 'Pizza', -1200),
                  _expense('b', 'Groceries', 3000),
                  _expense('c', 'Taxi', 0),
                  _expense('d', 'Cinema', null),
                ],
              ),
            ],
            controller: scroll,
            isLoadingMore: false,
            hasPageError: false,
            onLoadMore: () {},
            onRefresh: () async {},
            onAddExpense: () {},
            onOpenExpense: (_) {},
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(
      find.text(
          l10n.expenseRowYouOwe(formatExpenseCurrency(12, currency: 'EUR')),
          findRichText: true),
      findsOneWidget,
    );
    expect(
      find.text(
          l10n.expenseRowYouLent(formatExpenseCurrency(30, currency: 'EUR')),
          findRichText: true),
      findsOneWidget,
    );
    // Not involved, even, or splits not known yet: nothing.
    expect(find.byKey(const ValueKey('expense-row-share')), findsNWidgets(2));
  });
}
