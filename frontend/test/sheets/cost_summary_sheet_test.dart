import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/sheets/cost_summary_sheet.dart';

void main() {
  testWidgets('Generate expense closes the summary, so it records one expense',
      (tester) async {
    var generated = 0;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => CostSummarySheet.show(
              context,
              listName: 'Groceries',
              totalCents: 847,
              equalShareCents: 424,
              itemCount: 3,
              onGenerateExpense: () => generated++,
              currencyCode: 'EUR',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Generate expense'));
    await tester.pumpAndSettle();

    expect(generated, 1);
    expect(find.text('Generate expense'), findsNothing,
        reason: 'no second press records the same shopping twice');
  });
}
