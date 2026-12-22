// The words the add line offers first, and what a person sees after a few
// letters, in each language, from the shipped table, names and catalog.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/bundled_grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/grocery_reference_database.dart';

import '../support/grocery_seed_test_helper.dart';

List<String> _names(String query, String lang) =>
    [for (final e in everydayGroceries(query, lang: lang)) e.name];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every id is in the catalog, and no row or word is empty', () {
    final items =
        (jsonDecode(File('assets/grocery/seed.json').readAsStringSync())
            as Map)['items'];
    final ids = {for (final item in items as List) (item as Map)['id']};
    final seen = <String>{};
    for (final (id, en, de, fr, es, nl) in kEverydayGroceries) {
      if (id.isNotEmpty) {
        expect(ids, contains(id));
        expect(seen.add(id), isTrue, reason: '$id twice');
      }
      for (final words in [en, de, fr, es, nl]) {
        for (final word in words.split('/')) {
          expect(word.trim(), allOf(isNotEmpty, word), reason: en);
        }
      }
    }
  });

  test('a letter or two finds the common thing in the reader\'s language', () {
    expect(_names('m', 'en').first, 'Milk');
    expect(_names('che', 'en').first, 'Cheese');
    expect(_names('bro', 'de').first, 'Brot');
    expect(_names('kas', 'de').first, 'Käse');
    expect(_names('fro', 'fr').first, 'Fromage');
    expect(_names('oeu', 'fr').first, 'Œufs');
    expect(_names('le', 'es').first, 'Leche');
    expect(_names('ka', 'nl').first, 'Kaas');
  });

  test('a word typed in full comes first, another name counts, one line each',
      () {
    expect(_names('ham', 'en').first, 'Ham');
    expect(_names('crisps', 'en'), ['Crisps']);
    expect(_names('water', 'en').first, 'Water');
    expect(_names('juice', 'en'), containsAll(['Orange juice', 'Apple juice']));
    expect(_names('pa', 'en').toSet().length, _names('pa', 'en').length);
    expect(_names('', 'en'), isEmpty);
    expect(_names('zzz', 'en'), isEmpty);
  });

  test('one slip still finds it, a different word does not', () {
    expect(_names('tomatos', 'en').first, 'Tomatoes');
    expect(_names('yoghu', 'en').first, 'Yogurt');
    expect(_names('bannana', 'en').first, 'Bananas');
    expect(_names('chesee', 'en').first, 'Cheese');
    expect(_names('brocoli', 'en').first, 'Broccoli');
    expect(_names('qqqq', 'en'), isEmpty);
    expect(_names('lamp', 'en'), isEmpty);
  });

  test('held-out everyday words show within a few letters', () async {
    final db = memoryDb();
    addTearDown(db.close);
    addTearDown(() => setGroceryDisplayLang(null));
    final dir = Directory.systemTemp.createTempSync('everyday-ref');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/ref.sqlite').writeAsBytesSync(gzip.decode(
        File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync()));
    db.attachReference(GroceryReferenceDatabase.open('${dir.path}/ref.sqlite'));
    final catalog =
        GrocerySuggestionService(db, prior: HouseholdPriorService(db));
    final bundled = BundledGrocerySuggestionService();

    // Not the words the table was written from: the resolution gold set's
    // held-out rows, each typed to its third letter.
    var total = 0;
    final missed = <String>[];
    for (final line in File('test/fixtures/resolution_gold_intl.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty && !l.startsWith('#'))) {
      final row = jsonDecode(line) as Map<String, dynamic>;
      final accept = (row['accept'] as List).cast<String>();
      final text = row['text'] as String;
      if (row['split'] != 'holdout' || accept.isEmpty || text.length < 5) {
        continue;
      }
      final lang = row['lang'] as String;
      setGroceryDisplayLang(lang);
      final query = text.substring(0, 3);
      total++;
      final engine = HouseholdSuggestionEngine()
        ..beginQuery(query)
        ..setEveryday(everydayGroceries(query, lang: lang))
        ..setGrocerySuggestions(
            HouseholdSuggestionSource.bundled, await bundled.suggest(query))
        ..setGrocerySuggestions(
            HouseholdSuggestionSource.catalog,
            await catalog.suggest(query, kGlobalGroupId,
                suggestionContext: GrocerySuggestionContext.shoppingList));
      final shown = engine.suggestions.take(4).toList();
      if (!shown.any((s) => accept.contains(s.canonicalItemId))) {
        missed.add('$lang $text: ${shown.map((s) => s.name).join(', ')}');
      }
    }
    final rate = 1 - missed.length / total;
    printOnFailure(missed.join('\n'));
    // 88% when written; it only goes up.
    expect(rate, greaterThanOrEqualTo(0.87));
  });
}
