import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/moments/pieces/ink_flow.dart';
import 'package:mitlist/moments/pieces/rolling_figure.dart';
import 'package:mitlist/screens/money/widgets/expense_balance_card.dart';
import '../../support/semantics_audit.dart';

// A balance that changes (a payment confirmed, an expense added) rolls to its
// new figure on a spring (plan 072); with reduced motion it shows the new
// value at once. Reaching zero, the two inks meet in a bar under it.
void main() {
  Widget card(
    double balance, {
    bool reduceMotion = false,
    VoidCallback? onRolled,
    BalanceEvenLine? even,
    bool uncounted = false,
    Brightness brightness = Brightness.light,
  }) =>
      MaterialApp(
        theme: ThemeData(brightness: brightness),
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
              onRolled: onRolled,
              even: even,
              uncounted: uncounted,
            ),
          ),
        ),
      );

  String amount(WidgetTester tester) => tester
      .widget<RollingFigure>(
          find.byKey(const ValueKey('expense-balance-amount')))
      .text;

  Finder rolling() => find.descendant(
      of: find.byKey(const ValueKey('expense-balance-amount')),
      matching: find.byType(CustomPaint));

  // Offline the row below said "You lent €6.20" under "All square".
  testWidgets('a change that waits to sync is never called all square',
      (tester) async {
    await tester.pumpWidget(card(0, uncounted: true));
    expect(find.text('All square'), findsNothing);
    expect(find.text('No one needs to pay anyone right now'), findsNothing);
    expect(find.text('Your latest changes are counted once they sync'),
        findsOneWidget);

    await tester.pumpWidget(card(0));
    expect(find.text('All square'), findsOneWidget);
    expect(find.byKey(const ValueKey('balance-uncounted')), findsNothing);
  });

  // At 130 % on a small phone the sum beside "Settle up" lost its currency.
  testWidgets('a big sum beside the button is written smaller, never cut',
      (tester) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('de'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: const MediaQueryData(
            size: Size(360, 800), textScaler: TextScaler.linear(1.3)),
        child: Scaffold(
          body: ExpenseBalanceCard(
            balance: 21496.36,
            currency: 'EUR',
            balanceColor: Colors.black,
            isLoading: false,
            openBalanceCount: 0,
            suggestionCount: 0,
            onSettleUp: () {},
          ),
        ),
      ),
    ));
    expect(cutSums(tester), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settling up rolls the balance down to zero', (tester) async {
    var rolled = 0;
    await tester.pumpWidget(card(-16.09, onRolled: () => rolled++));
    expect(amount(tester), contains('16.09'));

    await tester.pumpWidget(card(0, onRolled: () => rolled++));
    await tester.pump(const Duration(milliseconds: 100));
    expect(rolling(), findsOneWidget, reason: 'still rolling');
    expect(rolled, 0);

    await tester.pumpAndSettle();
    expect(amount(tester), contains('0.00'));
    expect(find.text('All square'), findsOneWidget);
    expect(rolled, 1, reason: 'one contact frame as it locks');
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
  });

  testWidgets('with reduced motion the new balance shows at once',
      (tester) async {
    var rolled = 0;
    await tester.pumpWidget(card(-30, reduceMotion: true));
    await tester
        .pumpWidget(card(0, reduceMotion: true, onRolled: () => rolled++));
    await tester.pump();
    expect(amount(tester), contains('0.00'));
    expect(rolling(), findsNothing);
    expect(rolled, 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'even: two inks meet and the card says who (${brightness.name})',
        (tester) async {
      const even = BalanceEvenLine(
        inkA: Color(0xFF2F6F4E),
        inkB: Color(0xFF7A3E9D),
        words: 'You and Sam are even.',
      );
      await tester.pumpWidget(card(0, even: even, brightness: brightness));
      await tester.pump();
      expect(find.byType(InkFlow), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('You and Sam are even.'), findsOneWidget);
      expect(find.text('All square'), findsOneWidget);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('even with everyone: no bar, the words alone', (tester) async {
    const even = BalanceEvenLine(
      inkA: Color(0xFF2F6F4E),
      words: 'You’re even with everyone.',
    );
    await tester.pumpWidget(card(0, even: even));
    await tester.pumpAndSettle();
    expect(find.byType(InkFlow), findsNothing);
    expect(find.text('You’re even with everyone.'), findsOneWidget);
  });
}
