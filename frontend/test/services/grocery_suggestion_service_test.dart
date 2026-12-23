// The add line's suggestions: what the household says and buys, then the word
// list, in the reader's language.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/memory_db.dart';
import '../support/words.dart';

const _home = 'home';

void main() {
  late AppDatabase db;
  late GrocerySuggestionService service;
  final now = DateTime(2026, 8, 12, 12);

  setUp(() {
    db = memoryDb();
    attachWords(db);
    setGroceryDisplayLang('en');
    service = GrocerySuggestionService(db,
        prior: HouseholdPriorService(db, clock: () => now));
  });
  tearDown(() async {
    setGroceryDisplayLang(null);
    await db.close();
  });

  Future<List<GrocerySuggestion>> suggest(String q, {String home = _home}) =>
      service.suggest(q, home,
          suggestionContext: GrocerySuggestionContext.shoppingList);
  Future<List<String>> ids(String q, {String home = _home}) async =>
      [for (final s in await suggest(q, home: home)) s.canonicalItemId];

  Future<void> buy(String id, int times) async {
    for (var i = 0; i < times; i++) {
      await db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
        id: '$id-$i',
        groupId: _home,
        canonicalItemId: Value(id),
        purchasedAt: now.subtract(Duration(days: 7 * i + 1)),
      ));
    }
  }

  test('a beginning, a slip, a word inside and a missing hyphen', () async {
    expect((await ids('banan')).first, 'banana');
    expect((await ids('bannana')).first, 'banana');
    expect((await ids('tomaten')).first, 'tomato');
    expect(await ids('juice'), contains('orange_juice'));
    expect(await ids('corn fl'), contains('corn_flakes'));
    setGroceryDisplayLang('de');
    expect(await ids('o-saft'), contains('orange_juice'));
  });

  test('nonsense and mere punctuation suggest nothing', () async {
    expect(await ids('qwzxpf'), isEmpty);
    expect(await ids('- -'), isEmpty);
  });

  test('what the household buys comes first among what fits the letters',
      () async {
    final before = await ids('to');
    expect(before.first, isNot('tofu'));
    await buy('tofu', 4);
    final after = await ids('to');
    expect(after.first, 'tofu');
    expect(after, contains('tomato'));
    expect(await ids('to', home: 'next door'), before);
    // Fitting the letters comes before being familiar.
    expect(await ids('tomat'), isNot(contains('tofu')));
  });

  test('a word typed in full names its thing, however familiar another is',
      () async {
    await buy('milk_chocolate', 9);
    expect((await ids('milk')).first, 'milk');
  });

  test('a word the household taught shows its thing', () async {
    await LearningService(db).wordMeans(
        groupId: _home,
        userId: 'u',
        word: 'blubberwasser',
        canonicalItemId: 'mineral_water');
    expect((await ids('blubber')).first, 'mineral_water');
    expect(await ids('blubber', home: 'next door'),
        isNot(contains('mineral_water')));
  });

  test('one letter answers at once from what the household buys', () async {
    await buy('tofu', 3);
    expect(await ids('t'), contains('tofu'));
  });
}
