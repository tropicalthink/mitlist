import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:sqlite3/sqlite3.dart';

String? _emoji({String? id, String name = '', String category = ''}) =>
    itemGlyphFor(canonicalItemId: id, name: name, category: category)
        ?.glyph
        .emoji;

void main() {
  group('an item gets its own picture', () {
    test('from its catalog id', () {
      expect(_emoji(id: 'milk'), '🥛');
      expect(_emoji(id: 'whole_milk'), '🥛');
      expect(_emoji(id: 'peanut-butter'), '🥜');
      expect(_emoji(id: 'chicken_breast'), '🍗');
    });

    test('from the words typed, in each of the app languages', () {
      expect(_emoji(name: 'Milk'), '🥛');
      expect(_emoji(name: 'Vollmilch'), '🥛');
      expect(_emoji(name: 'Hähnchenbrust'), '🍗');
      expect(_emoji(name: 'Bioeier'), '🥚');
      expect(_emoji(name: 'aardappelen'), '🥔');
      expect(_emoji(name: "lait d'avoine"), '🥛');
      expect(_emoji(name: 'pechuga de pollo'), '🍗');
      expect(_emoji(name: 'Tomatoes'), '🍅');
      expect(_emoji(name: '2 l milk'), '🥛');
      expect(_emoji(name: 'organic peanut butter'), '🥜');
    });

    test('a household id is not read as words', () {
      expect(
        _emoji(id: '6f1c2b0e-9a3d-4c55-8e21-0d7b6a1f2c3e', name: 'Fassi'),
        isNull,
      );
    });
  });

  test('dairy pictures: a yoghurt is not an ice cream', () {
    for (final word in [
      'Joghurt',
      'yoghurt',
      'Yaourt',
      'yogur',
      'Skyr',
      'Naturjoghurt'
    ]) {
      expect(_emoji(name: word), '🥣', reason: word);
    }
    expect(_emoji(id: 'yogurt'), '🥣');
    expect(_emoji(name: 'Vla'), '🍮');
    expect(_emoji(name: 'Eis'), '🍨');
    expect(_emoji(name: 'Havermelk'), '🥛');
    expect(_emoji(name: 'Sahne'), '🥛');
    expect(_emoji(name: 'Käse'), '🧀');
  });

  test('an unknown word falls back to its kind, then to nothing', () {
    final kind = itemGlyphFor(name: 'Fassi', category: 'dairy');
    expect(kind?.glyph.emoji, '🥛');
    expect(kind?.match, ItemGlyphMatch.category);
    expect(itemGlyphFor(name: 'Fassi'), isNull);
  });

  // How many lines get a picture, on the gold sets people's real words came
  // from and across the catalog. Floors only go up.
  test('coverage on the gold sets and the catalog', () {
    var linked = 0, typed = 0, rows = 0, notGroceries = 0, falseItem = 0;
    for (final path in const [
      'test/fixtures/resolution_gold.jsonl',
      'test/fixtures/resolution_gold_intl.jsonl',
    ]) {
      for (final line in File(path).readAsLinesSync()) {
        if (line.trim().isEmpty || line.startsWith('#')) continue;
        final row = jsonDecode(line) as Map<String, dynamic>;
        final accept = (row['accept'] as List).cast<String>();
        final text = row['text'] as String;
        if (accept.isEmpty) {
          notGroceries++;
          if (itemGlyphFor(name: text)?.match == ItemGlyphMatch.item) {
            falseItem++;
          }
          continue;
        }
        rows++;
        if (itemGlyphFor(canonicalItemId: accept.first, name: text)?.match ==
            ItemGlyphMatch.item) {
          linked++;
        }
        if (itemGlyphFor(name: text)?.match == ItemGlyphMatch.item) typed++;
      }
    }

    final dir = Directory.systemTemp.createTempSync('glyph');
    addTearDown(() => dir.deleteSync(recursive: true));
    final dbPath = '${dir.path}/ref.sqlite';
    File(dbPath).writeAsBytesSync(gzip.decode(
        File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync()));
    final db = sqlite3.open(dbPath);
    addTearDown(db.dispose);
    var catalog = 0, catalogItem = 0, catalogAny = 0;
    for (final r in db
        .select('SELECT id, name_en, category FROM canonical_items_table')) {
      catalog++;
      final found = itemGlyphFor(
        canonicalItemId: r['id'] as String,
        name: r['name_en'] as String,
        category: r['category'] as String,
      );
      if (found != null) catalogAny++;
      if (found?.match == ItemGlyphMatch.item) catalogItem++;
    }

    String pct(int n, int of) => '${(100 * n / of).toStringAsFixed(1)}%';
    // ignore: avoid_print
    print('item pictures: gold linked ${pct(linked, rows)}, '
        'gold typed ${pct(typed, rows)} of $rows rows; '
        'non-groceries given an item picture $falseItem of $notGroceries; '
        'catalog item ${pct(catalogItem, catalog)}, '
        'any ${pct(catalogAny, catalog)} of $catalog');
    expect(linked / rows, greaterThanOrEqualTo(0.94));
    expect(typed / rows, greaterThanOrEqualTo(0.865));
    expect(falseItem, 0, reason: 'a word that is not groceries gets no item');
    expect(catalogItem / catalog, greaterThanOrEqualTo(0.68));
    expect(catalogAny / catalog, greaterThanOrEqualTo(0.99));
  });
}
