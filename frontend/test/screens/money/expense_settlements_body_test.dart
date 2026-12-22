import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/money/expenses_controller.dart';
import 'package:mitlist/screens/money/widgets/expense_settlements_body.dart';
import 'package:mitlist/widgets/app_button.dart';

// Only the payer or the receiver may record a payment (the server refuses
// anyone else), so a suggested payment between two housemates offers no
// Record button to a third.

const _me = 'me';

void main() {
  testWidgets('Record is offered only on payments the viewer is part of',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ExpenseSettlementsBody(
          suggestions: const [
            SettlementSuggestionDisplay(
              from: 'theo',
              to: 'aylin',
              fromLabel: 'Theo',
              toLabel: 'Aylin',
              amount: 12,
            ),
            SettlementSuggestionDisplay(
              from: _me,
              to: 'jonas',
              fromLabel: 'You',
              toLabel: 'Jonas',
              amount: 30,
            ),
          ],
          needsMyResponse: const [],
          awaitingOthers: const [],
          recentSettlements: const [],
          balances: const [],
          currency: 'EUR',
          currentUserId: _me,
          hasMoneyActivity: true,
          isSettling: false,
          isResponding: false,
          onRefresh: () async {},
          onAddExpense: () {},
          onRecordSettlement: (_) {},
          onRespondSettlement: (_, __) {},
          onCancelSettlement: (_) {},
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Theo pays Aylin'), findsOneWidget);
    expect(find.text('You pay Jonas'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is AppButton && w.text == 'Record'),
        findsOneWidget);
  });

  testWidgets('"All settled up" only when nobody owes anything',
      (tester) async {
    Widget body(double open) => MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ExpenseSettlementsBody(
              suggestions: const [],
              needsMyResponse: const [],
              awaitingOthers: const [],
              recentSettlements: const [],
              balances: [
                BalanceDisplayEntry(userId: _me, name: 'You', amount: -open),
                BalanceDisplayEntry(
                    userId: 'jonas', name: 'Jonas', amount: open),
              ],
              currency: 'EUR',
              currentUserId: _me,
              hasMoneyActivity: true,
              isSettling: false,
              isResponding: false,
              onRefresh: () async {},
              onAddExpense: () {},
              onRecordSettlement: (_) {},
              onRespondSettlement: (_, __) {},
              onCancelSettlement: (_) {},
            ),
          ),
        );

    // A payment waits for its answer: nothing to suggest, not settled.
    await tester.pumpWidget(body(21.25));
    await tester.pump();
    expect(find.text('All settled up'), findsNothing);

    await tester.pumpWidget(body(0));
    await tester.pump();
    expect(find.text('All settled up'), findsOneWidget);
  });
}
