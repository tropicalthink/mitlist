import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_composer_bar.dart';

// The quiet word at the end of a suggestion names the item's aisle in the
// reader's language: the catalog's codes ("dairy", "personal care") are
// English whatever the app speaks.

Future<void> _pump(WidgetTester tester, List<HouseholdSuggestion> suggestions,
    {String locale = 'de'}) async {
  await tester.pumpWidget(MaterialApp(
    theme: MitlistTheme.light,
    locale: Locale(locale),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: ListComposerSuggestions(
        controller: TextEditingController(),
        onAdd: () {},
        suggestions: suggestions,
      ),
    ),
  ));
  await tester.pump();
}

HouseholdSuggestion _suggestion(String name, String category) =>
    HouseholdSuggestion(
      name: name,
      canonicalItemId: name.toLowerCase(),
      category: category,
      sources: const {HouseholdSuggestionSource.catalog},
    );

void main() {
  testWidgets('a suggestion names its aisle in German', (tester) async {
    await _pump(tester, [
      _suggestion('Milch', 'dairy'),
      _suggestion('Zahnpasta', 'personal care'),
      _suggestion('Erdbeere', 'produce'),
    ]);

    expect(find.text('Milchprodukte'), findsOneWidget);
    expect(find.text('Körperpflege'), findsOneWidget);
    expect(find.text('Obst und Gemüse'), findsOneWidget);
    expect(find.text('dairy'), findsNothing);
    expect(find.text('personal care'), findsNothing);
    expect(find.text('produce'), findsNothing);
  });

  testWidgets('a category the app has no word for shows nothing',
      (tester) async {
    await _pump(tester, [_suggestion('Kerze', 'candles')]);

    expect(find.text('Kerze'), findsOneWidget);
    expect(find.text('candles'), findsNothing);
  });
}
