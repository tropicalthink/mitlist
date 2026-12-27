import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/widgets/expense_timeline_body.dart';

ExpenseDisplay _expense(String id, String description) => ExpenseDisplay(
      id: id,
      description: description,
      amount: 12,
      baseAmount: 12,
      fxRate: 1,
      baseCurrency: 'EUR',
      payer: 'Sam',
      currency: 'EUR',
      category: 'food',
      date: DateTime(2026, 1, 2),
      createdAt: DateTime(2026, 1, 2),
    );

void main() {
  testWidgets('an expense the server refused says it failed to save',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        failedEntityIdsProvider.overrideWithValue({'refused'}),
      ],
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
                  _expense('refused', 'Pizza'),
                  _expense('ok', 'Taxi')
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
    expect(find.text(l10n.listItemFailedSave), findsOneWidget);
    expect(find.text('Taxi'), findsOneWidget);
  });
}
