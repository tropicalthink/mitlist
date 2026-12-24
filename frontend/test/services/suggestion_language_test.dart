// The add line speaks the app's language: a word typed in any of the five
// languages, or its beginning, offers the thing under the app's word for it.
// Nothing is offered under another language's word or twice, and nothing
// far-fetched stands beside a close match.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/item_glyph.dart' show foldItemWords;

import '../support/memory_db.dart';
import '../support/words.dart';

/// Typed in an app of that language: beginnings, slips, and words of the
/// others. The first line expected, null where only the language is checked.
const _typed = <String, Map<String, String?>>{
  'en': {
    'mil': 'Milk', 'milc': 'Milk', 'mlik': 'Milk', 'chese': 'Cheese', //
    'tomatos': 'Tomatoes', 'brea': 'Bread', 'yoghu': 'Yoghurt', 'pota': null,
    'milch': 'Milk', 'kartoffeln': 'Potatoes', 'leche': 'Milk',
    'fromage': 'Cheese', 'aardappelen': 'Potatoes', 'haf': null, 'bro': null,
    'pom': null, 'zwie': null, 'hue': null,
  },
  'de': {
    'mil': 'Milch', 'milc': 'Milch', 'mihl': null, 'brto': null, //
    'kartof': 'Kartoffeln', 'tomat': 'Tomaten', 'kase': 'Käse',
    'jogurt': 'Joghurt', 'milk': null, 'cheese': 'Käse', 'bread': 'Brot',
    'lait': 'Milch', 'huevos': 'Eier', 'potat': null, 'chee': null,
    'pom': null, 'app': null,
  },
  'fr': {
    'lai': 'Lait', 'fromag': 'Fromage', 'fromgae': 'Fromage', 'pai': null, //
    'tomat': 'Tomates', 'yaou': null, 'oeuf': 'Œufs', 'milk': 'Lait',
    'milch': 'Lait', 'cheese': 'Fromage', 'potat': null, 'kart': null,
    'choc': null, 'zwie': null, 'hue': null,
  },
  'es': {
    'lec': 'Leche', 'lehce': 'Leche', 'queso': 'Queso', 'qeuso': 'Queso', //
    'tomat': 'Tomates', 'hue': 'Huevos', 'pata': null, 'milk': 'Leche',
    'milch': 'Leche', 'fromage': 'Queso', 'potat': null, 'kart': null,
    'choc': null, 'zwie': null, 'bro': null,
  },
  'nl': {
    'mel': 'Melk', 'mekl': null, 'broo': 'Brood', 'kaas': 'Kaas', //
    'aardapel': 'Aardappelen', 'tomat': 'Tomaten', 'milk': 'Melk',
    'milch': 'Melk', 'cheese': 'Kaas', 'leche': 'Melk', 'potat': null,
    'kart': null, 'choc': null, 'haf': null, 'pom': null,
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late GrocerySuggestionService catalog;
  setUpAll(() {
    db = memoryDb();
    attachWords(db);
    catalog = GrocerySuggestionService(db, prior: HouseholdPriorService(db));
  });
  tearDownAll(() async {
    setGroceryDisplayLang(null);
    await db.close();
  });

  Future<List<HouseholdSuggestion>> suggest(String query, String lang) async =>
      (HouseholdSuggestionEngine()
            ..beginQuery(query)
            ..setEveryday(everydayGroceries(query, lang: lang))
            ..setGrocerySuggestions(
                HouseholdSuggestionSource.catalog,
                await catalog.suggest(query, kGlobalGroupId,
                    suggestionContext: GrocerySuggestionContext.shoppingList)))
          .suggestions;

  /// The names the app has for the item in [lang].
  Set<String> names(String id, String lang) => {
        for (final name
            in Words.shipped.list[id]?.names(lang) ?? const <String>[])
          foldItemWords(name),
      };

  for (final MapEntry(key: lang, value: typed) in _typed.entries) {
    test('in $lang', () async {
      setGroceryDisplayLang(lang);
      final foreign = <String>[], wrongFirst = <String>[];
      final twice = <String>[];
      for (final MapEntry(key: query, value: first) in typed.entries) {
        final shown = await suggest(query, lang);
        final ids = <String>{};
        final said = '$query: ${shown.map((s) => s.name).join(', ')}';
        if (Platform.environment['ADD_LINE_MISSES'] == '1') {
          // ignore: avoid_print
          print('LANG $lang $said');
        }
        for (final s in shown) {
          final id = s.canonicalItemId;
          if (s.brand || (id == null && _own(s.name, lang))) {
            continue;
          }
          if (id != null && !ids.add(id) ||
              shown.any((other) =>
                  other != s &&
                  !other.brand &&
                  sameEverydayThing(other.name, s.name))) {
            twice.add('${s.name} in $said');
          }
          if (id == null || !names(id, lang).contains(foldItemWords(s.name))) {
            foreign.add('${s.name} in $said');
          }
        }
        if (first != null && shown.firstOrNull?.name != first) {
          wrongFirst.add('$first in $said');
        }
      }
      expect(foreign, isEmpty);
      expect(twice, isEmpty);
      expect(wrongFirst, isEmpty);
    });
  }

  // Several things for each pair of languages, typed in full and begun.
  const langs = ['en', 'de', 'fr', 'es', 'nl'];
  const things = [
    ['Milk', 'Milch', 'Lait', 'Leche', 'Melk'],
    ['Cheese', 'Käse', 'Fromage', 'Queso', 'Kaas'],
    ['Eggs', 'Eier', 'Œufs', 'Huevos', 'Eieren'],
    ['Potatoes', 'Kartoffeln', 'Pommes de terre', 'Patatas', 'Aardappelen'],
    ['Onions', 'Zwiebeln', 'Oignons', 'Cebollas', 'Uien'],
    ['Strawberries', 'Erdbeeren', 'Fraises', 'Fresas', 'Aardbeien'],
    [
      'Rice pudding',
      'Milchreis',
      'Riz au lait',
      'Arroz con leche',
      'Rijstepap'
    ],
    ['Black pudding', 'Blutwurst', 'Boudin noir', 'Morcilla', 'Bloedworst'],
    ['Coconut', 'Kokosnuss', 'Noix de coco', 'Coco', 'Kokosnoot'],
    ['Trout', 'Forelle', 'Truite', 'Trucha', 'Forel'],
  ];
  for (final (a, from) in langs.indexed) {
    for (final (b, to) in langs.indexed) {
      if (a == b) continue;
      test('$from words in an app in $to', () async {
        setGroceryDisplayLang(to);
        final missed = <String>[];
        for (final names in things) {
          final word = names[a].toLowerCase(), want = names[b];
          final begun = word.length > 5 ? word.substring(0, 5) : word;
          for (final (typed, lines) in [(word, 2), (begun, 8)]) {
            final shown = await suggest(typed, to);
            // Begun, a rare thing makes room for what the app's own names
            // offer: "milch" is milk before it is rice pudding.
            if (typed != word &&
                shown.isNotEmpty &&
                const ['Rice pudding', 'Black pudding'].contains(names[0])) {
              continue;
            }
            final id = Words.shipped.list.named(want, to)!.id;
            if (!shown.take(lines).any((s) => s.canonicalItemId == id)) {
              missed.add('$typed, not $want: '
                  '${shown.map((s) => s.name).join(', ')}');
            }
          }
        }
        expect(missed, isEmpty);
      });
    }
  }

  test('a rare thing goes by the catalog\'s name in the app\'s language',
      () async {
    setGroceryDisplayLang('en');
    expect((await suggest('mispel', 'en')).first.name,
        Words.shipped.list['medlar']!.name('en'));
    setGroceryDisplayLang('nl');
    // No Dutch name is known for it.
    expect((await suggest('mispel', 'nl')).map((s) => s.canonicalItemId),
        isNot(contains('medlar')));
  });

  test('what the household buys keeps a name, whatever the language', () async {
    setGroceryDisplayLang('nl');
    for (var week = 1; week < 5; week++) {
      await db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
        id: 'medlar$week',
        groupId: 'home',
        canonicalItemId: const Value('medlar'),
        purchasedAt: DateTime.now().subtract(Duration(days: 7 * week)),
      ));
    }
    final shown = await catalog.suggest('mispel', 'home',
        suggestionContext: GrocerySuggestionContext.shoppingList);
    expect(shown.first.canonicalItemId, 'medlar');
  });

  test('one letter off a short word is not two letters off a long one',
      () async {
    setGroceryDisplayLang('en');
    final shown = await catalog.suggest('milc', kGlobalGroupId,
        suggestionContext: GrocerySuggestionContext.shoppingList);
    expect(shown.first.name, 'Milk');
    expect(shown.map((s) => s.name), isNot(contains('Minced beef')));
  });
}

bool _own(String name, String lang) =>
    Words.shipped.list.all.any((thing) => thing.names(lang).contains(name));
