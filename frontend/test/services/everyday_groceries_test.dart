// The words the add line offers first, and what a person sees after a few
// letters, in each language, from the shipped word list.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/memory_db.dart';
import '../support/words.dart';

List<String> _names(String query, String lang) =>
    [for (final e in everydayGroceries(query, lang: lang)) e.name];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every thing has one id, a kind and a name, and no name is empty', () {
    final seen = <String>{};
    for (final thing in Words.shipped.list.things) {
      expect(thing.id, matches(RegExp(r'^[a-z0-9_]+$')));
      expect(seen.add(thing.id), isTrue, reason: '${thing.id} twice');
      expect(thing.category, isNotEmpty, reason: thing.id);
      // Empty where a country does not have the thing, never everywhere.
      final all = [for (final lang in kWordLanguages) ...thing.names(lang)];
      expect(all, isNotEmpty, reason: thing.id);
      for (final word in all) {
        expect(word.trim(), allOf(isNotEmpty, word), reason: thing.id);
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
    expect(_names('crisps', 'en').first, 'Crisps');
    expect(_names('water', 'en').first, 'Water');
    expect(_names('juice', 'en'), containsAll(['Orange juice', 'Apple juice']));
    expect(_names('pa', 'en').toSet().length, _names('pa', 'en').length);
    expect(_names('', 'en'), isEmpty);
    expect(_names('zzz', 'en'), isEmpty);
  });

  test('one slip still finds it, a different word does not', () {
    expect(_names('tomatos', 'en').first, 'Tomatoes');
    expect(_names('yoghu', 'en').first, 'Yoghurt');
    expect(_names('yogu', 'en').first, 'Yogurt');
    expect(_names('bannana', 'en').first, 'Bananas');
    expect(_names('chesee', 'en').first, 'Cheese');
    expect(_names('brocoli', 'en').first, 'Broccoli');
    expect(_names('qqqq', 'en'), isEmpty);
    expect(_names('lamp', 'en'), isNot(contains('Lamb')));
  });

  test('a brand is an answer of its own, after ordinary words', () {
    expect(_names('nut', 'en'), contains('Nutella'));
    expect(_names('nutella', 'de').first, 'Nutella');
    expect(_names('co', 'en').first, isNot('Coca-Cola'));
  });

  test('a missing space, an umlaut as two letters, another language', () {
    expect(_names('icecream', 'en').first, 'Ice cream');
    expect(_names('kaese', 'de').first, 'Käse');
    expect(_names('leche', 'en').first, 'Milk');
    expect(_names('milc', 'en').first, 'Milk');
    expect(_names('fresh basil', 'en').first, 'Basil');
  });

  test('the same thing in other words', () {
    addTearDown(() => setGroceryDisplayLang(null));
    for (final (lang, a, b, same) in [
      ('en', 'tomato', 'Tomatoes', true),
      ('en', 'milk', 'Milch', true),
      ('en', 'courgettes', 'Zucchini', true),
      ('de', 'ei', 'Eier', true),
      ('de', 'Eis', 'Eier', false),
      ('nl', 'broden', 'Brood', true),
      ('en', 'Beans', 'Kidney beans', false),
      ('en', 'red onions', 'Onions', false),
      ('en', 'glass', 'Glue', false),
      ('en', 'light bulb', 'light bulbs', true),
      ('en', 'Filter 3', 'Filter 4', false),
      ('en', 'Berlin', 'Berlin 2', false),
    ]) {
      setGroceryDisplayLang(lang);
      expect(sameEverydayThing(a, b), same, reason: '$a / $b');
      expect(sameEverydayThing(b, a), same, reason: '$b / $a');
    }
  });

  test('held-out everyday words show within a few letters', () async {
    final db = memoryDb();
    addTearDown(db.close);
    addTearDown(() => setGroceryDisplayLang(null));
    attachWords(db);
    final catalog =
        GrocerySuggestionService(db, prior: HouseholdPriorService(db));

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
