import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/premium/premium_pages.dart';

// The premium preview's sample household speaks the reader's language, like
// the feature tour's: "Hafermilch", not "Oat milk".

Future<void> _pump(WidgetTester tester, Widget page) async {
  await tester.binding.setSurfaceSize(const Size(800, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      locale: const Locale('de'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: page)),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the sample list is German', (tester) async {
    await _pump(tester, const PremiumListsPage());

    expect(find.text('Wochenendeinkauf'), findsOneWidget);
    expect(find.text('Hafermilch'), findsOneWidget);
    expect(find.text('Waschpulver'), findsOneWidget);
    for (final english in ['Weekend groceries', 'Oat milk', 'Washing powder']) {
      expect(find.text(english), findsNothing);
    }
  });

  testWidgets('the sample chores are German', (tester) async {
    await _pump(tester, const PremiumChoresPage());

    expect(find.text('Müll rausbringen'), findsOneWidget);
    expect(find.text('Großeinkauf erledigen'), findsOneWidget);
    expect(find.text('Take out bins'), findsNothing);
  });

  testWidgets('the person is "Du" in the sample split', (tester) async {
    await _pump(tester, const PremiumMoneyPage());

    expect(find.text('Du'), findsWidgets);
    expect(find.text('You'), findsNothing);
  });
}
