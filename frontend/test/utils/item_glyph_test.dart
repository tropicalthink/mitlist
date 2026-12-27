import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/item_glyph.dart';

import '../../tool/item_glyph_coverage.dart';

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

    test('from its name before the catalog item it was taken for', () {
      expect(_emoji(id: 'raisin_braid', name: 'Rosinen', category: 'bakery'),
          '🍇');
      expect(_emoji(id: 'raisin_braid', name: 'Zopf', category: 'bakery'),
          _emoji(id: 'raisin_braid', category: 'bakery'));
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

  // Two foods in one name: the thing is the one the language names it by,
  // not the other food that only says which kind ("Tomates cherry" are
  // tomatoes, not cherries). English, German and Dutch put the thing last;
  // French and Spanish put it first, often joined by "de".
  test('a name made of two foods draws the thing, in every language', () {
    const compounds = {
      '🍅': [
        'Cherry tomatoes', 'Kirschtomaten', 'Cherry-Tomaten', //
        'Cherrytomaatjes', 'Kerstomaatjes', 'Tomates cerises',
        'Tomates cherry', 'Tomate cherry', 'Tomates cereza',
      ],
      '🍠': [
        'Sweet potatoes', 'Süßkartoffeln', 'Zoete aardappelen', //
        'Patates douces', 'Boniatos', 'Batatas',
      ],
      '🥜': [
        'Peanut butter', 'Erdnussbutter', 'Pindakaas', //
        'Beurre de cacahuètes', "Beurre d'arachide",
        'Mantequilla de cacahuete', 'Mantequilla de maní', 'Crema de cacahuete',
      ],
      '🥥': [
        'Coconut milk', 'Kokosmilch', 'Kokosnussmilch', 'Kokosmelk', //
        'Lait de coco', 'Leche de coco',
      ],
      '🥤': [
        'Ice tea', 'Iced tea', 'Eistee', 'IJsthee', 'Thé glacé', //
        'Thé glacé pêche', 'Té helado',
      ],
      '🍝': [
        'Egg noodles', 'Eiernudeln', 'Eiernoedels', 'Nouilles aux œufs', //
        'Fideos de huevo', 'Espaguetis', 'Spaghettis',
      ],
      '🧃': [
        'Apple juice', 'Apfelsaft', 'Appelsap', 'Jus de pomme', //
        'Zumo de manzana', 'Lemon juice', 'Zitronensaft', 'Citroensap',
        'Jus de citron', 'Zumo de limón',
      ],
      '🍲': [
        'Chicken stock', 'Hühnerbrühe', 'Kippenbouillon', //
        'Bouillon de poulet', 'Caldo de pollo',
      ],
      '🍯': [
        'Strawberry jam', 'Erdbeermarmelade', 'Aardbeienjam', //
        'Confiture de fraises', 'Mermelada de fresa',
      ],
      '🧀': [
        'Cream cheese', 'Frischkäse', 'Roomkaas', //
        'Fromage à la crème', 'Queso crema',
      ],
      '🥛': [
        'Chocolate milk', 'Schokomilch', 'Chocomelk', //
        'Lait chocolaté', 'Leche con chocolate',
      ],
      '🫒': [
        'Olive oil', 'Olivenöl', 'Olijfolie', "Huile d'olive", //
        'Aceite de oliva',
      ],
    };
    final wrong = <String>[];
    compounds.forEach((emoji, names) {
      for (final name in names) {
        final drawn = _emoji(name: name);
        if (drawn != emoji) wrong.add('$name: $drawn, want $emoji');
      }
    });
    expect(wrong, isEmpty);
    // The other food alone still draws as itself.
    expect(_emoji(name: 'Cerises'), '🍒');
    expect(_emoji(name: 'cherry'), '🍒');
    expect(_emoji(name: 'Tarte aux cerises'), '🥧');
    expect(_emoji(name: 'Glace'), '🍨');
    expect(_emoji(name: 'Helado de vainilla'), '🍨');
    expect(_emoji(name: 'Manzana'), '🍏');
  });

  test('the gold names draw their picture', () {
    final wrong = <String>[];
    var rows = 0;
    for (final line
        in File('test/fixtures/item_glyph_gold.jsonl').readAsLinesSync()) {
      if (line.trim().isEmpty || line.startsWith('#')) continue;
      final row = jsonDecode(line) as Map<String, dynamic>;
      rows++;
      final found = itemGlyphFor(
        canonicalItemId: row['id'] as String?,
        name: row['name'] as String,
        category: row['category'] as String? ?? '',
      );
      final drawn =
          found?.match == ItemGlyphMatch.item ? found!.glyph.emoji : '';
      if (drawn != row['glyph']) {
        wrong.add('${row['name']}: "$drawn", want "${row['glyph']}"');
      }
    }
    expect(rows, greaterThan(500));
    expect(wrong, isEmpty);
  });

  test('words never turn a cleaner into food or food into a cleaner', () {
    expect(_emoji(name: 'Soda', category: 'household'), '🧽');
    expect(_emoji(name: 'Soda', category: 'beverages'), '🥤');
    expect(_emoji(name: 'Crema de ojos', category: 'personal care'), '🧴');
    expect(_emoji(name: 'Hefekranz', category: 'bakery'), '🥖');
    expect(_emoji(name: 'Baking paper', category: 'pantry'), '🧻');
    expect(_emoji(name: 'Beef bones', category: 'meat'), '🦴');
    expect(_emoji(name: 'Dog chew bone', category: 'pet'), '🦴');
  });

  test('the table is written folded', () {
    final source = File('lib/utils/item_glyph_words.dart').readAsStringSync();
    final table = source.substring(source.indexOf('const _glyphWords'));
    final glyph = RegExp(r'ItemGlyph\([^)]*\)');
    final literal = RegExp(r"'([^']*)'");
    final unfolded = <String>[];
    var words = 0;
    for (final entry in table.split('PictureWords(').skip(1)) {
      final text = literal
          .allMatches(entry.replaceAll(glyph, ''))
          .map((m) => m[1])
          .join();
      for (final word in text.split('|')) {
        words++;
        if (word.isEmpty || foldItemWords(word) != word) unfolded.add(word);
      }
    }
    expect(words, greaterThan(10000));
    expect(unfolded, isEmpty);
  });

  test('an unknown word falls back to its kind, then to nothing', () {
    final kind = itemGlyphFor(name: 'Fassi', category: 'dairy');
    expect(kind?.glyph.emoji, '🥛');
    expect(kind?.match, ItemGlyphMatch.category);
    expect(itemGlyphFor(name: 'Fassi'), isNull);
  });

  // How many lines get a picture, on the gold sets people's real words came
  // from and across the catalog in each language. Floors only go up, the
  // count of items whose languages disagree only goes down.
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

    // The things the first catalogue had, so the floors stay comparable. Its
    // names are now the word list's, with a Dutch one for every common thing
    // (the catalogue had 129), which is why Dutch has floors of its own.
    final first =
        File('test/fixtures/old_catalog_ids.txt').readAsLinesSync().toSet();
    final items = [
      for (final it in loadCatalog())
        if (first.contains(it.id)) it,
    ];
    final cover = GlyphCoverage(
      items,
      loadHead().intersection({for (final it in items) it.id}),
    );
    final report = StringBuffer('item pictures: gold linked '
        '${pct(linked, rows)}, typed ${pct(typed, rows)} of $rows; '
        'non-groceries given an item picture $falseItem of $notGroceries');
    const floors = {
      false: (
        item: 0.943,
        en: 0.947,
        de: 0.905,
        fr: 0.895,
        es: 0.899,
        nl: 0.880
      ),
      true: (
        item: 0.949,
        en: 0.949,
        de: 0.937,
        fr: 0.937,
        es: 0.931,
        nl: 0.950
      ),
    };
    const ceilings = {false: 395, true: 10};
    for (final head in [false, true]) {
      final l = cover.linked(headOnly: head);
      final t = {
        for (final lang in languages) lang: cover.typed(lang, headOnly: head),
      };
      final disagree = cover.disagreements(headOnly: head).length;
      report.write('\n${head ? 'head' : 'catalog'} (${l.total}): item '
          '${pct(l.item, l.total)}, none ${l.none}; typed '
          '${t.entries.map((e) => '${e.key} ${pct(e.value.item, e.value.total)}').join(', ')}; '
          'disagreements $disagree');
      final floor = floors[head]!;
      double share(String lang) => t[lang]!.item / t[lang]!.total;
      expect(l.item / l.total, greaterThanOrEqualTo(floor.item));
      expect(l.none, 0, reason: 'every catalog item has a picture');
      expect(share('en'), greaterThanOrEqualTo(floor.en));
      expect(share('de'), greaterThanOrEqualTo(floor.de));
      expect(share('fr'), greaterThanOrEqualTo(floor.fr));
      expect(share('es'), greaterThanOrEqualTo(floor.es));
      expect(share('nl'), greaterThanOrEqualTo(floor.nl));
      expect(disagree, lessThanOrEqualTo(ceilings[head]!));
    }
    // ignore: avoid_print
    print(report);
    expect(linked / rows, greaterThanOrEqualTo(0.95));
    expect(typed / rows, greaterThanOrEqualTo(0.88));
    expect(falseItem, 0, reason: 'a word that is not groceries gets no item');
  });
}
