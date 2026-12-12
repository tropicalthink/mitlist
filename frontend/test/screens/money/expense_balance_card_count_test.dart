import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/money/widgets/expense_balance_card.dart';

// A balance that changes (a payment confirmed, an expense added) counts over
// to its new value; with reduced motion it shows the new value at once.
void main() {
  Widget card(double balance, {bool reduceMotion = false}) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(
            body: ExpenseBalanceCard(
              balance: balance,
              currency: 'EUR',
              balanceColor: Colors.black,
              isLoading: false,
              openBalanceCount: 0,
              suggestionCount: 0,
            ),
          ),
        ),
      );

  String amount(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('expense-balance-amount')))
      .data!;

  testWidgets('settling up counts the balance down to zero', (tester) async {
    await tester.pumpWidget(card(-30));
    expect(amount(tester), contains('30.00'));

    await tester.pumpWidget(card(0));
    await tester.pump(const Duration(milliseconds: 100));
    final midway = amount(tester);
    expect(midway, isNot(contains('30.00')));
    expect(midway, isNot(contains('0.00')), reason: 'still counting');

    await tester.pumpAndSettle();
    expect(amount(tester), contains('0.00'));
    expect(find.text('All square'), findsOneWidget);
  });

  testWidgets('with reduced motion the new balance shows at once',
      (tester) async {
    await tester.pumpWidget(card(-30, reduceMotion: true));
    await tester.pumpWidget(card(0, reduceMotion: true));
    await tester.pump();
    expect(amount(tester), contains('0.00'));
  });
}
