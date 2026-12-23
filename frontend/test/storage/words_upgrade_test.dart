// What a household taught an earlier version, and what it bought, still counts
// once the big catalogue is gone: every id that was ever in use names its
// thing, on every schema a phone can be on.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/words/word_assets.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/uuid_validation.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

import '../support/words.dart';

const _home = '11111111-1111-1111-1111-111111111111';
const _fassi = '5b1f3c5e-9a3d-5c55-8e21-0d7b6a1f2c3e';

/// A thing the old catalogue had no name for, as a housemate's newer app
/// sends it: under its server id, as the household's own.
final _raisins = apiCanonicalId('raisins');

int _daysAgo(int days) =>
    DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch ~/
    1000;

/// What the earlier version wrote, in its own words.
void _live(s3.Database db) {
  var n = 0;
  void bought(String id, int every, int times) {
    for (var i = 0; i < times; i++) {
      db.execute(
          'INSERT INTO purchase_history_table (id, group_id, canonical_item_id, '
          'quantity, unit, version, purchased_at) VALUES (?, ?, ?, 1, ?, 0, ?)',
          ['p${n++}', _home, id, '', _daysAgo(every * (i + 1))]);
    }
  }

  void item(String id, String group, String de, String en, String category,
          {int global = 0}) =>
      db.execute(
          'INSERT INTO canonical_items_table (id, group_id, name_de, name_en, '
          'category, is_global, created_at, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, 0, 0)',
          [id, group, de, en, category, global]);
  void alias(String id, String text, {String group = _home}) => db.execute(
      'INSERT INTO item_aliases_table (id, group_id, canonical_item_id, '
      'alias_text, created_at, updated_at) VALUES (?, ?, ?, ?, 0, 0)',
      ['a${n++}', group, id, text]);
  void lesson(String kind, String word, String? id, {String? from}) =>
      db.execute(
          'INSERT INTO corrections_table (id, group_id, kind, raw_text, '
          'resolved_canonical_item_id, corrected_value_json, created_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            'c${n++}', _home, kind, word, id, //
            from == null ? null : '{"from":"$from"}', _daysAgo(3),
          ]);
  void pair(String a, String b, int count) {
    final ids = [a, b]..sort();
    db.execute(
        'INSERT INTO item_cooccurrence_table (group_id, item_a_id, item_b_id, '
        'count, last_seen_at) VALUES (?, ?, ?, ?, ?)',
        [_home, ...ids, count, _daysAgo(7)]);
  }

  bought('milk', 7, 10);
  bought('medlar', 7, 8); // kept for the households that have it
  bought(_fassi, 7, 6); // minted here from a word nobody knew
  bought(_raisins, 7, 6);
  item(_fassi, _home, 'Fassi', 'Fassi', '');
  item(_raisins, _home, 'Rosinen', 'Raisins', 'pantry');
  alias(_fassi, 'fassi');
  alias('mineral_water', 'blubberwasser');
  lesson('alias', 'blubberwasser', 'mineral_water');
  lesson('alias', 'trockenbeeren', _raisins, from: _raisins);
  lesson('reject', 'zopf', 'raisin_braid');
  pair('milk', 'medlar', 8);
  pair('milk', _raisins, 5);
  db.execute(
      'INSERT INTO store_aisles_table (id, group_id, store_id, '
      'canonical_item_id, aisle, sort_order, created_at, updated_at) '
      "VALUES ('s1', ?, 'rewe', 'milk', 'Kühlregal', 3, 0, 0)",
      [_home]);
  db.execute("INSERT INTO lists_table (id, group_id, name, type, created_at, "
      "updated_at) VALUES ('wl', '$_home', 'Groceries', 'shopping', 0, 0)");
  for (final (id, name, canonical) in [
    ('w1', 'Mispeln', 'medlar'),
    ('w2', 'Rosinen', _raisins),
  ]) {
    db.execute(
        'INSERT INTO list_items_table (id, list_id, name, quantity, unit, '
        'checked, position, canonical_item_id, created_at, updated_at) '
        "VALUES (?, 'wl', ?, 1, '', 0, 0, ?, 0, 0)",
        [id, name, canonical]);
  }
  // The catalogue as a browser held it.
  item('milk', '__global__', 'Milch', 'Milk', 'dairy', global: 1);
  item('raisin_braid', '__global__', 'Rosinenzopf', 'Raisin Braid', 'bakery',
      global: 1);
  alias('raisin_braid', 'rosinen', group: '__global__');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('every id the old catalogue had still names its thing', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    attachWords(db);
    final ids = File('test/fixtures/old_catalog_ids.txt').readAsLinesSync();
    expect(ids, hasLength(3257));
    final rows = {
      for (final row in await db.getCanonicalItemsByIds(ids)) row.id: row,
    };
    expect(ids.where((id) => !rows.containsKey(id)), isEmpty);
    expect(rows.values.where((r) => r.nameEn.isEmpty || r.category.isEmpty),
        isEmpty);
    // And a housemate's server id leads back to it.
    final byGroup = {
      for (final row in await db.getCanonicalItemsByGroup(_home))
        apiCanonicalId(row.id): row.id,
    };
    expect(ids.where((id) => byGroup[apiCanonicalId(id)] != id), isEmpty);
  });

  for (final (fixture, version) in const [
    ('schema_v17_app_1_0_5.sql', 17),
    ('schema_v21_main.sql', 21),
    ('schema_v22_store_2026_12_15.sql', 22),
  ]) {
    test('v$version: history, words, corrections and predictions stay',
        () async {
      final dir = Directory.systemTemp.createTempSync('mitwords');
      addTearDown(() => dir.deleteSync(recursive: true));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (_) async => dir.path);
      final old = File('${dir.path}/grocery_ref.sqlite')
        ..writeAsStringSync('x');
      final path = '${dir.path}/mitlist.sqlite';
      final raw = s3.sqlite3.open(path)
        ..execute(File('test/fixtures/drift/$fixture').readAsStringSync());
      _live(raw);
      raw
        ..execute('PRAGMA user_version = $version')
        ..dispose();
      setGroceryDisplayLang('en');
      addTearDown(() => setGroceryDisplayLang(null));

      for (final launch in ['the update', 'the next launch']) {
        final db = AppDatabase(NativeDatabase(File(path)));
        attachWords(db);
        await settleCatalog(db);
        expect(old.existsSync(), isFalse);
        final prior = HouseholdPriorService(db);

        expect(await db.getGroupPurchaseCountsForPrior(groupId: _home),
            {'milk': 10, 'medlar': 8, _fassi: 6, 'raisins': 6},
            reason: launch);

        final link = CanonicalLinkService(CanonicalResolverService(db));
        for (final (line, id) in [
          ('Milk', 'milk'), ('milch', 'milk'), ('Medlar', 'medlar'), //
          ('Mispeln', 'medlar'), ('fassi', _fassi), ('Rosinen', 'raisins'),
          ('blubberwasser', 'mineral_water'), ('trockenbeeren', 'raisins'),
        ]) {
          expect(await link.resolveHighConfidence(line, _home), id,
              reason: '$line after $launch');
        }
        expect(await link.resolveHighConfidence('Zopf', _home),
            isNot('raisin_braid'));

        final due = await RestockService(db, prior: prior).due(groupId: _home);
        expect(
            {for (final s in due) s.canonicalItemId: s.name.toLowerCase()},
            allOf(containsPair('milk', isNotEmpty),
                containsPair('medlar', isNotEmpty), contains('raisins')),
            reason: launch);

        final typed = await GrocerySuggestionService(db, prior: prior).suggest(
            'med', _home,
            suggestionContext: GrocerySuggestionContext.shoppingList);
        expect(typed.first.canonicalItemId, 'medlar');

        final lines = {
          for (final line in await db.select(db.listItemsTable).get())
            line.id: line.canonicalItemId,
        };
        expect((lines['w1'], lines['w2']), ('medlar', 'raisins'));
        final pairs = await db.select(db.itemCooccurrenceTable).get();
        expect({for (final p in pairs) (p.itemAId, p.itemBId, p.count)},
            {('medlar', 'milk', 8), ('milk', 'raisins', 5)});
        expect(
            (await db.getStoreAisle(
                    groupId: _home, storeId: 'rewe', canonicalItemId: 'milk'))!
                .aisle,
            'Kühlregal');
        // Of the old catalogue nothing is left in the database.
        final kept = await db.select(db.canonicalItemsTable).get();
        expect([for (final row in kept) row.id], [_fassi]);
        expect(await db.select(db.itemAliasesTable).get(), hasLength(2));
        await db.close();
      }
    });
  }
}
