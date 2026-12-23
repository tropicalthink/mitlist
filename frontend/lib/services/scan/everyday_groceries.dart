// The words people write on a shopping list most, in each of the app's
// languages, commonest first: what the add line offers before anything else.
//
// The catalog knows thousands of items and nothing about how common one is:
// "che" offered four cheddars and no cheese, "bro" a make-up brush to a German
// after bread. This table is the everyday half of every household's list, and
// it is code: it answers in the same frame as the keystroke, on the first
// screen of a first launch, before any catalog is installed or downloaded.
//
// A new row: put it where it is as common as its neighbours. "/" separates
// other words for the same thing, the usual one first. The id is the
// catalog's (test/services/everyday_groceries_test.dart checks it), empty
// where the catalog has no such item. Scored by add_line_eval_test.dart.
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart' show groceryDisplayLang;
import '../words/word_layer.dart';
import '../words/words.dart';

/// One match of what was typed.
class EverydayGrocery {
  const EverydayGrocery({
    required this.canonicalItemId,
    required this.name,
    this.brand = false,
  });

  /// A name of its own beside the thing's: Milka and Lindt are both chocolate,
  /// and two different lines.
  final bool brand;

  /// The catalog item, or null where the catalog has none.
  final String? canonicalItemId;

  /// The word as people write it, in the reader's language.
  final String name;
}

/// The everyday words [query] begins, in the reader's language [lang]: a word
/// typed in full first ("tomato" is Tomatoes), then by how common they are;
/// from three letters also words inside a name ("juice" is orange juice), and
/// after them the same for the other languages' words, offered under the
/// reader's: "milch" is Milk in an English app. Then the words a slip or two
/// away ("tomatos", "yoghu", "brocolli"), when nothing starts that way. One
/// line per thing, and none for a thing with no name in the reader's language.
List<EverydayGrocery> everydayGroceries(
  String query, {
  required String lang,
  int limit = 8,
}) {
  if (kTinyWords) {
    return [
      for (final match
          in Words.shipped.suggest(query, lang: lang, limit: limit))
        EverydayGrocery(
          canonicalItemId: match.thing.id,
          name: match.name,
          brand: match.brand,
        ),
    ];
  }
  final q = foldItemWords(query);
  if (q.isEmpty || limit <= 0) return const [];
  final words = _wordsFor(lang);
  // "fresh basil", "verse melk": what follows is the thing.
  final fresh = q.split(' ');
  if (fresh.length > 1 && fresh[1].length > 1 && _fresh.contains(fresh[0])) {
    if (_matches(words, q, inside: false).isEmpty) {
      return everydayGroceries(fresh.skip(1).join(' '),
          lang: lang, limit: limit);
    }
  }
  // "kaese", "broetchen": umlauts typed as two letters.
  final plain = q.replaceAllMapped(_umlaut, (m) => m[1]!);
  List<_Word> matches(List<_Word> words, {bool inside = true}) {
    final found = _matches(words, q, inside: inside);
    return found.isEmpty && plain != q
        ? _matches(words, plain, inside: inside)
        : found;
  }

  var found = matches(words);
  if (q.length >= 3) {
    final foreign = matches([
      for (final other in _langs)
        if (other != lang) ..._wordsFor(other),
    ], inside: false);
    bool whole(_Word w) => w.names(q) || w.names(plain);
    // A brand it begins ("Milka") or a word inside a name ("Cottage cheese")
    // comes after what the word means in another language.
    bool aside(_Word w) =>
        q.length >= 4 && !whole(w) && (w.isBrand || w.folded.contains(' $q'));
    found = [
      ...found.where((w) => !aside(w)),
      ...foreign.where(whole),
      ...found.where(aside),
      if (found.isEmpty && q.length >= 4) ..._nearly(words, q),
      // A beginning says little while the reader's own words go on that way.
      if (found.isEmpty || q.length >= 4) ...foreign.where((w) => !whole(w)),
    ];
  }
  final seen = <int>{};
  return [
    for (final word in found)
      if (seen.add(word.row))
        if (_named(word, lang) case final name?)
          EverydayGrocery(
            canonicalItemId: word.id,
            name: name,
            brand: word.isBrand,
          ),
  ].take(limit).toList(growable: false);
}

/// What the thing [word] names is called in [lang]; a brand is its own name.
String? _named(_Word word, String lang) {
  if (word.isBrand) return word.name;
  final names = _namesByRow.putIfAbsent(lang, () {
    final first = <int, _Word>{};
    for (final w in _wordsFor(lang)) {
      first[w.row] ??= w;
    }
    return first;
  });
  return word.lang == lang ? word.name : names[word.row]?.name;
}

final _namesByRow = <String, Map<int, _Word>>{};

const _fresh = {
  'fresh', 'frische', 'frischer', 'frisches', 'frais', 'fraiche', 'verse', //
};

List<_Word> _matches(List<_Word> words, String q, {bool inside = true}) {
  final singular = _singularOf(q);
  final whole = <_Word>[], one = <_Word>[];
  final starts = <_Word>[], within = <_Word>[];
  for (final word in words) {
    if (word.folded == q) {
      whole.add(word);
    } else if (word.names(q) || singular.contains(word.folded)) {
      one.add(word);
    } else if (word.folded.startsWith(q)) {
      starts.add(word);
    } else if (inside && q.length >= 3 && word.folded.contains(' $q')) {
      within.add(word);
    }
  }
  return [...whole, ...one, ...starts, ...within];
}

/// The words [q] begins but for a letter or space missing, extra, wrong or
/// swapped with its neighbour, two of those from eight letters on: the
/// nearest first, and a word typed to its end before one still going on.
List<_Word> _nearly(List<_Word> words, String q) {
  final most = q.length >= 8 ? 2 : 1;
  final near = [for (var i = 0; i < 4; i++) <_Word>[]];
  for (final word in words) {
    // Four letters with one wrong are another word: a lamp is no lamb.
    if (q.length == 4 && _oneWrong(q, word.folded)) continue;
    final (slips, whole) = _slips(q, word.folded, most);
    if (slips > 0 && slips <= most) {
      near[(slips - 1) * 2 + (whole ? 0 : 1)].add(word);
    }
  }
  return [for (final group in near) ...group];
}

bool _oneWrong(String typed, String word) {
  if (word.length < typed.length) return false;
  var wrong = 0;
  for (var i = 0; i < typed.length; i++) {
    if (typed.codeUnitAt(i) != word.codeUnitAt(i)) wrong++;
  }
  return wrong == 1;
}

/// How many slips [typed] is from beginning [word], and whether that is all
/// of it; more than [most] is answered as [most] + 1. The first letter has to be right: people know how
/// a word starts, and short words are all one letter from another.
(int, bool) _slips(String typed, String word, int most) {
  final m = typed.length, n = word.length;
  if (n < 4 || m > n + most || typed.codeUnitAt(0) != word.codeUnitAt(0)) {
    return (most + 1, false);
  }
  var before = List<int>.filled(n + 1, 0);
  var above = List<int>.generate(n + 1, (j) => j);
  for (var i = 1; i <= m; i++) {
    final row = List<int>.filled(n + 1, i);
    final a = typed.codeUnitAt(i - 1);
    var best = i;
    for (var j = 1; j <= n; j++) {
      final b = word.codeUnitAt(j - 1);
      var d = above[j - 1] + (a == b ? 0 : 1);
      if (above[j] + 1 < d) d = above[j] + 1;
      if (row[j - 1] + 1 < d) d = row[j - 1] + 1;
      if (i > 1 &&
          j > 1 &&
          a == word.codeUnitAt(j - 2) &&
          typed.codeUnitAt(i - 2) == b &&
          before[j - 2] + 1 < d) {
        d = before[j - 2] + 1;
      }
      row[j] = d;
      if (d < best) best = d;
    }
    // A swap can still bring the next letter back by one.
    if (best > most + 1) return (most + 1, false);
    before = above;
    above = row;
  }
  // The word in full with letters after it ("milky") is another word.
  var slips = above[n] + (m > n ? 1 : 0);
  for (var j = 0; j < n; j++) {
    if (above[j] < slips) slips = above[j];
  }
  return (slips, above[n] <= slips);
}

/// Whether [name] is one of the words of the table, in any language, in the
/// singular or the plural.
bool isEverydayWord(String name) {
  if (kTinyWords) return Words.shipped.list.has(name);
  final folded = foldItemWords(name);
  return _index.singular.containsKey(folded) ||
      _singularOf(folded).any(_index.exact.containsKey);
}

/// Whether [name] is written as a list writes it: exactly a word of the
/// table, in any language.
bool isEverydayName(String name) => kTinyWords
    ? Words.shipped.list.has(name, exactly: true)
    : _index.exact.containsKey(foldItemWords(name));

/// Whether [a] and [b] are the same thing on a list in other words: the
/// singular and the plural ("tomato", "Tomatoes"), another word for it
/// ("zucchini", "courgettes"), or the same word in another language ("milk",
/// "Milch"). "Beans" and "Kidney beans" are not.
bool sameEverydayThing(String a, String b) {
  // "Filter 3" and "Filter 4", which folding leaves without their numbers.
  if (_figures(a) != _figures(b)) return false;
  final one = foldItemWords(a), other = foldItemWords(b);
  if (one.isEmpty || other.isEmpty) return false;
  if (one == other) return true;
  if (kTinyWords) {
    if (Words.shipped.list.same(a, b, groceryDisplayLang) case final same?) {
      return same;
    }
  }
  final rowA = kTinyWords ? null : _index.rowOf(one),
      rowB = kTinyWords ? null : _index.rowOf(other);
  if (rowA != null && rowB != null) return rowA == rowB;
  final wordsA = one.split(' '), wordsB = other.split(' ');
  if (wordsA.length != wordsB.length) return false;
  for (final (i, word) in wordsA.indexed) {
    if (word != wordsB[i] &&
        !_singulars(word).contains(wordsB[i]) &&
        !_singulars(wordsB[i]).contains(word)) {
      return false;
    }
  }
  return true;
}

/// Whether [name] is an everyday thing the catalog has no item for ("Rosinen"):
/// whatever it is closest to there (raisin bread) is something else.
bool isOutsideCatalog(String name) {
  if (kTinyWords) return false;
  final row = _index.rowOf(foldItemWords(name));
  // (A brand says no more than that its row was not looked up.)
  return row != null &&
      row < kEverydayGroceries.length &&
      kEverydayGroceries[row].$1.isEmpty &&
      !_kindOfCatalog.contains(kEverydayGroceries[row].$2);
}

/// Rows without an id of their own that the catalog still has: as mineral
/// water, as Mexican chorizo.
const _kindOfCatalog = {'Sparkling water', 'Chorizo'};

String _figures(String name) => name.replaceAll(_notDigits, '');
final _notDigits = RegExp(r'\D+');

/// The everyday word for the catalog's [canonicalItemId] in [lang].
String? everydayName(String canonicalItemId, String lang) => kTinyWords
    ? Words.shipped.list[canonicalItemId]?.names(lang).firstOrNull
    : _nameById.putIfAbsent(lang, () {
        final names = <String, String>{};
        for (final word in _wordsFor(lang)) {
          if (word.id case final id? when !word.isBrand) {
            names[id] ??= word.name;
          }
        }
        return names;
      })[canonicalItemId];

final _nameById = <String, Map<String, String>>{};

/// What one word (folded) may be the plural of, in any of the languages:
/// "tomatoes" of "tomato", "peren" of "peer", "eier" of "ei".
Set<String> _singulars(String word) {
  final n = word.length;
  String cut(int letters) => word.substring(0, n - letters);
  return {
    if (n >= 4 && word.endsWith('s') && !word.endsWith('ss')) cut(1),
    if (n >= 4 && word.endsWith('x')) cut(1),
    if (n >= 5 && word.endsWith('es')) cut(2),
    if (n >= 5 && word.endsWith('ies')) '${cut(3)}y',
    if (n >= 5 && word.endsWith('ves')) ...['${cut(3)}f', '${cut(3)}fe'],
    if (n >= 5 && word.endsWith('n')) cut(1),
    if (n >= 4 && word.endsWith('er')) cut(2),
    if (n >= 6 && word.endsWith('eren')) cut(4),
    if (n >= 4 && word.endsWith('en')) ...{cut(2), ..._dutchSingular(cut(2))},
  };
}

/// "tomat" is "tomaat", "druiv" is "druif", "fless" is "fles".
Iterable<String> _dutchSingular(String stem) sync* {
  if (stem.length < 3) return;
  final last = stem[stem.length - 1], before = stem[stem.length - 2];
  final head = stem.substring(0, stem.length - 1);
  if ('aeou'.contains(before) && !'aeiou'.contains(last)) {
    yield '$head$before$last';
  }
  if (last == 'v') yield '${head}f';
  if (last == before) yield head;
}

const _langs = ['en', 'de', 'fr', 'es', 'nl'];
final _umlaut = RegExp('([aou])e');

class _Word {
  _Word(this.row, this.id, this.name, this.lang) : folded = foldItemWords(name);

  /// The language it is a word of.
  final String lang;

  final int row;

  bool get isBrand => row >= kEverydayGroceries.length;

  final String? id;
  final String name;
  final String folded;
  late final Set<String> one = _singularOf(folded);

  /// Whether [q] is this word in full, in the singular or the plural.
  bool names(String q) => folded == q || one.contains(q);
}

/// What [folded] may be the plural of: by its last word ("bell pepper") or,
/// as French and Spanish write it, its first ("pomme de terre").
Set<String> _singularOf(String folded) {
  final words = folded.split(' ');
  return {
    for (final last in _singulars(words.last))
      [...words.take(words.length - 1), last].join(' '),
    if (words.length > 1)
      for (final first in _singulars(words.first))
        [first, ...words.skip(1)].join(' '),
  };
}

/// The words of one language, folded, commonest first; made on first use.
final _byLang = <String, List<_Word>>{};

List<_Word> _wordsFor(String lang) => _byLang.putIfAbsent(lang, () {
      return [
        for (final (i, row) in kEverydayGroceries.indexed)
          for (final name in switch (lang) {
            'de' => row.$3,
            'fr' => row.$4,
            'es' => row.$5,
            'nl' => row.$6,
            _ => row.$2,
          }
              .split('/'))
            if (name.isNotEmpty)
              _Word(i, row.$1.isEmpty ? null : row.$1, name, lang),
        for (final (i, (id, names, where)) in kEverydayBrands.indexed)
          if (where.isEmpty || where == lang)
            for (final name in names.split('/'))
              _Word(kEverydayGroceries.length + i, id.isEmpty ? null : id, name,
                  lang),
      ];
    });

/// Every word of every language.
class _Index {
  _Index() {
    for (final lang in _langs) {
      for (final word in _wordsFor(lang)) {
        (exact[word.folded] ??= {})[lang] ??= word.row;
      }
    }
    singular.addAll(exact);
    for (final lang in _langs) {
      for (final word in _wordsFor(lang)) {
        for (final one in word.one) {
          if (!exact.containsKey(one)) {
            (singular[one] ??= {})[lang] ??= word.row;
          }
        }
      }
    }
  }

  /// Folded name to the row it names in each language.
  final Map<String, Map<String, int>> exact = {};

  /// [exact], and the singulars of its words.
  final Map<String, Map<String, int>> singular = {};

  /// The one thing [folded] names, in the reader's language first; null when
  /// it names none, or several.
  int? rowOf(String folded) {
    if (_loose.contains(folded)) return null;
    final rows = singular[folded] ??
        _singularOf(folded).map((one) => exact[one]).nonNulls.firstOrNull;
    if (rows == null) return null;
    final own = rows[groceryDisplayLang];
    if (own != null) return own;
    final all = rows.values.toSet();
    return all.length == 1 ? all.single : null;
  }
}

final _index = _Index();

/// Words that stand beside a narrower one in the table: "Beans" finds kidney
/// beans, but beans on the list are not a tin of kidney beans. Folded.
const _loose = {
  'beans', 'bohnen', 'bonen', 'frijoles', 'biscuits', 'gateaux', 'bonbons', //
  'snoep', 'worst', 'wurst', 'salat', 'salade', 'soap', 'seife', 'savon',
  'jabon', 'zeep', 'stock', 'dressing', 'ice', 'paper', 'cacao', 'pate',
  'lasagne', 'sirup', 'sirop', 'formula', 'avena', 'curry', 'flan', 'vla',
  'coton', 'watten',
};

/// Names people write instead of the thing, with the thing's catalog id and
/// the language that has them (empty: all). Picked, they stay the name.
const kEverydayBrands = <(String, String, String)>[
  ('chocolate_hazelnut_spread', 'Nutella', ''),
  ('cola', 'Coca-Cola', ''),
  ('cola', 'Coke Zero/Cola Zero', ''),
  ('cola', 'Pepsi', ''),
  ('lemonade', 'Fanta', ''),
  ('lemonade', 'Sprite', ''),
  ('energy_drink', 'Red Bull', ''),
  ('cream_cheese', 'Philadelphia', ''),
  ('potato_chips', 'Pringles', ''),
  ('potato_chips', "Lay's", ''),
  ('tortilla_chips', 'Doritos', ''),
  ('gummy_bears', 'Haribo', ''),
  ('cookies', 'Oreo', ''),
  ('chocolate', 'KitKat', ''),
  ('chocolate', 'Snickers', ''),
  ('chocolate', 'Twix', ''),
  ('chocolate', "M&M's", ''),
  ('chocolate', 'Milka', ''),
  ('chocolate', 'Lindt', ''),
  ('chocolate', 'Toblerone', ''),
  ('chocolate', "Tony's Chocolonely", ''),
  ('chocolate', 'Kinder', ''),
  ('chocolate', 'Ferrero Rocher', ''),
  ('ice_cream', "Ben & Jerry's", ''),
  ('ice_cream', 'Magnum', ''),
  ('ketchup', 'Heinz Ketchup', ''),
  ('mayonnaise', "Hellmann's", ''),
  ('chili_sauce', 'Tabasco', ''),
  ('chili_sauce', 'Sriracha', ''),
  ('pasta', 'Barilla', ''),
  ('broth', 'Knorr', ''),
  ('broth', 'Maggi', ''),
  ('soy_sauce', 'Kikkoman', ''),
  ('coffee', 'Nescafé', ''),
  ('coffee_capsules', 'Nespresso', ''),
  ('cocoa', 'Nesquik', ''),
  ('breakfast_cereal', "Kellogg's", ''),
  ('oat_milk', 'Oatly', ''),
  ('oat_milk', 'Alpro', ''),
  ('yogurt', 'Activia', ''),
  ('yogurt', 'Actimel', ''),
  ('mineral_water', 'Evian', ''),
  ('mineral_water', 'Volvic', ''),
  ('mineral_water', 'San Pellegrino', ''),
  ('mineral_water', 'Perrier', ''),
  ('beer', 'Heineken', ''),
  ('beer', 'Corona', ''),
  ('aperol', 'Aperol', ''),
  ('baileys', 'Baileys', ''),
  ('', 'Babybel', ''),
  ('diapers', 'Pampers', ''),
  ('facial_tissue', 'Kleenex', ''),
  ('toothpaste', 'Colgate', ''),
  ('toothbrush', 'Oral-B', ''),
  ('face_cream', 'Nivea', ''),
  ('hand_soap', 'Dove', ''),
  ('razor_blade', 'Gillette', ''),
  ('sanitary_pad', 'Always', ''),
  ('tampon', 'Tampax', ''),
  ('laundry_detergent', 'Ariel', ''),
  ('laundry_detergent', 'Persil', ''),
  ('dish_soap', 'Fairy', ''),
  ('dishwasher_tablets', 'Finish', ''),
  ('cat_food', 'Whiskas', ''),
  ('cat_food', 'Felix', ''),
  ('dog_food', 'Pedigree', ''),
  ('air_freshener', 'Febreze', ''),
  ('facial_tissue', 'Tempo/Tempos', 'de'),
  ('kitchen_roll', 'Zewa', 'de'),
  ('dish_soap', 'Pril', 'de'),
  ('chocolate', 'Ritter Sport', 'de'),
  ('fabric_softener', 'Lenor', 'de'),
  ('dishwasher_tablets', 'Somat', 'de'),
  ('', 'Kiri', 'fr'),
  ('', 'La Vache qui rit', 'fr'),
  ('', 'Boursin', 'fr'),
  ('mineral_water', 'Badoit', 'fr'),
  ('mineral_water', 'Vittel', 'fr'),
  ('lemonade', 'Orangina', 'fr'),
  ('lemonade', 'Oasis', 'fr'),
  ('', 'Ricard', 'fr'),
  ('cocoa', 'Cola Cao', 'es'),
  ('', 'Aquarius', 'es'),
  ('diapers', 'Dodotis', 'es'),
  ('chocolate_hazelnut_spread', 'Nocilla', 'es'),
  ('beer', 'Mahou', 'es'),
  ('beer', 'Estrella Galicia', 'es'),
  ('', 'Chocomel', 'nl'),
  ('', 'Optimel', 'nl'),
  ('peanut_butter', 'Calvé pindakaas', 'nl'),
  ('laundry_detergent', 'Robijn', 'nl'),
  ('dish_soap', 'Dreft', 'nl'),
  ('coffee', 'Douwe Egberts', 'nl'),
  ('mineral_water', 'Spa blauw', 'nl'),
  ('beer', 'Hertog Jan', 'nl'),
  ('marmite', 'Marmite', 'en'),
  ('tea', 'Yorkshire Tea', 'en'),
  ('tea', 'PG Tips', 'en'),
  ('chocolate', 'Cadbury', 'en'),
  ('potato_chips', 'Walkers', 'en'),
  ('breakfast_cereal', 'Weetabix', 'en'),
  ('breakfast_cereal', 'Cheerios', 'en'),
  ('', 'Ribena', 'en'),
  ('cola', 'Dr Pepper', 'en'),
  ('', 'Gatorade', 'en'),
];

/// Catalog id, English, German, French, Spanish, Dutch; a word empty where
/// the country does not have the thing.
const kEverydayGroceries = <(String, String, String, String, String, String)>[
  ('milk', 'Milk', 'Milch', 'Lait', 'Leche', 'Melk'),
  ('bread', 'Bread', 'Brot', 'Pain', 'Pan', 'Brood'),
  ('eggs', 'Eggs', 'Eier', 'Œufs', 'Huevos', 'Eieren'),
  ('butter', 'Butter', 'Butter', 'Beurre', 'Mantequilla', 'Boter'),
  ('cheese', 'Cheese', 'Käse', 'Fromage', 'Queso', 'Kaas'),
  ('banana', 'Bananas', 'Bananen', 'Bananes', 'Plátanos', 'Bananen'),
  ('apple', 'Apples', 'Äpfel', 'Pommes', 'Manzanas', 'Appels'),
  ('tomato', 'Tomatoes', 'Tomaten', 'Tomates', 'Tomates', 'Tomaten'),
  (
    'potato',
    'Potatoes',
    'Kartoffeln',
    'Pommes de terre',
    'Patatas/Papas',
    'Aardappelen'
  ),
  ('onion', 'Onions', 'Zwiebeln', 'Oignons', 'Cebollas', 'Uien'),
  ('coffee', 'Coffee', 'Kaffee', 'Café', 'Café', 'Koffie'),
  ('yogurt', 'Yogurt', 'Joghurt', 'Yaourt', 'Yogur', 'Yoghurt'),
  (
    'toilet_paper',
    'Toilet paper/Toilet roll',
    'Toilettenpapier/Klopapier',
    'Papier toilette',
    'Papel higiénico',
    'Wc-papier/Toiletpapier'
  ),
  (
    'chicken_breast',
    'Chicken breast',
    'Hähnchenbrust',
    'Blanc de poulet',
    'Pechuga de pollo',
    'Kipfilet'
  ),
  ('chicken', 'Chicken', 'Hähnchen', 'Poulet', 'Pollo', 'Kip'),
  ('pasta', 'Pasta', 'Nudeln/Pasta', 'Pâtes', 'Pasta', 'Pasta'),
  ('rice', 'Rice', 'Reis', 'Riz', 'Arroz', 'Rijst'),
  ('garlic', 'Garlic', 'Knoblauch', 'Ail', 'Ajo', 'Knoflook'),
  ('carrot', 'Carrots', 'Karotten/Möhren', 'Carottes', 'Zanahorias', 'Wortels'),
  ('cucumber', 'Cucumber', 'Gurke', 'Concombre', 'Pepino', 'Komkommer'),
  (
    'bell_pepper',
    'Bell peppers/Peppers',
    'Paprika',
    'Poivrons',
    'Pimientos',
    'Paprika'
  ),
  (
    'mineral_water',
    'Water/Mineral water',
    'Wasser/Mineralwasser',
    'Eau/Eau minérale',
    'Agua/Agua mineral',
    'Water/Mineraalwater'
  ),
  (
    'orange_juice',
    'Orange juice',
    'Orangensaft',
    "Jus d'orange",
    'Zumo de naranja',
    'Sinaasappelsap'
  ),
  ('lemon', 'Lemons', 'Zitronen', 'Citrons', 'Limones', 'Citroenen'),
  (
    'head_lettuce',
    'Lettuce',
    'Salat/Kopfsalat',
    'Salade/Laitue',
    'Lechuga',
    'Sla'
  ),
  (
    'ground_beef',
    'Ground beef/Minced beef',
    'Hackfleisch',
    'Viande hachée/Steak haché',
    'Carne picada',
    'Gehakt'
  ),
  (
    'olive_oil',
    'Olive oil',
    'Olivenöl',
    "Huile d'olive",
    'Aceite de oliva',
    'Olijfolie'
  ),
  ('sugar', 'Sugar/Granulated sugar', 'Zucker', 'Sucre', 'Azúcar', 'Suiker'),
  ('flour', 'Flour', 'Mehl', 'Farine', 'Harina', 'Bloem/Meel'),
  ('salt', 'Salt', 'Salz', 'Sel', 'Sal', 'Zout'),
  ('pepper', 'Pepper/Black pepper', 'Pfeffer', 'Poivre', 'Pimienta', 'Peper'),
  (
    'breakfast_cereal',
    'Cereal/Breakfast cereal',
    'Cerealien/Frühstücksflocken',
    'Céréales',
    'Cereales',
    'Ontbijtgranen'
  ),
  ('muesli', 'Muesli', 'Müsli', 'Muesli', 'Muesli', 'Muesli'),
  (
    'oatmeal',
    'Oats',
    'Haferflocken',
    "Flocons d'avoine",
    'Copos de avena/Avena',
    'Havermout'
  ),
  ('avocado', 'Avocados', 'Avocados', 'Avocats', 'Aguacates', "Avocado's"),
  (
    'mushrooms',
    'Mushrooms',
    'Champignons/Pilze',
    'Champignons',
    'Champiñones',
    'Champignons'
  ),
  ('ham', 'Ham', 'Schinken', 'Jambon', 'Jamón', 'Ham'),
  (
    'pork_bacon',
    'Bacon',
    'Speck/Bacon',
    'Bacon/Lardons',
    'Beicon/Bacon',
    'Bacon/Spek'
  ),
  ('salmon', 'Salmon', 'Lachs', 'Saumon', 'Salmón', 'Zalm'),
  ('tuna', 'Tuna', 'Thunfisch', 'Thon', 'Atún', 'Tonijn'),
  ('cream', 'Cream', 'Sahne', 'Crème', 'Nata', 'Room/Slagroom'),
  (
    'potato_chips',
    'Chips/Crisps',
    'Chips/Kartoffelchips',
    'Chips',
    'Patatas fritas/Papas fritas',
    'Chips'
  ),
  (
    'chocolate',
    'Chocolate',
    'Schokolade',
    'Chocolat',
    'Chocolate',
    'Chocolade'
  ),
  (
    'cookies',
    'Cookies/Biscuits',
    'Kekse',
    'Biscuits/Gâteaux',
    'Galletas',
    'Koekjes'
  ),
  ('tea', 'Tea', 'Tee', 'Thé', 'Té', 'Thee'),
  ('beer', 'Beer', 'Bier', 'Bière', 'Cerveza', 'Bier'),
  ('wine', 'Wine', 'Wein', 'Vin', 'Vino', 'Wijn'),
  (
    'kitchen_roll',
    'Paper towels/Kitchen roll',
    'Küchenrolle/Küchenpapier',
    'Essuie-tout/Sopalin',
    'Papel de cocina',
    'Keukenpapier/Keukenrol'
  ),
  (
    'dish_soap',
    'Dish soap/Washing-up liquid',
    'Spülmittel/Spüli',
    'Liquide vaisselle',
    'Lavavajillas/Jabón de platos',
    'Afwasmiddel'
  ),
  (
    'laundry_detergent',
    'Laundry detergent/Detergent',
    'Waschmittel',
    'Lessive',
    'Detergente',
    'Wasmiddel'
  ),
  (
    'trash_bags',
    'Trash bags/Bin bags/Garbage bags',
    'Müllbeutel/Mülltüten',
    'Sacs poubelle',
    'Bolsas de basura',
    'Vuilniszakken'
  ),
  (
    'dishwasher_tablets',
    'Dishwasher tablets',
    'Spülmaschinentabs',
    'Pastilles lave-vaisselle',
    'Pastillas lavavajillas',
    'Vaatwastabletten'
  ),
  ('shampoo', 'Shampoo', 'Shampoo', 'Shampoing', 'Champú', 'Shampoo'),
  (
    'toothpaste',
    'Toothpaste',
    'Zahnpasta',
    'Dentifrice',
    'Pasta de dientes',
    'Tandpasta'
  ),
  (
    'hand_soap',
    'Soap/Hand soap',
    'Seife/Handseife',
    'Savon',
    'Jabón/Jabón de manos',
    'Zeep/Handzeep'
  ),
  (
    'shower_gel',
    'Shower gel',
    'Duschgel',
    'Gel douche',
    'Gel de ducha',
    'Douchegel'
  ),
  ('deodorant', 'Deodorant', 'Deo', 'Déodorant', 'Desodorante', 'Deodorant'),
  (
    'facial_tissue',
    'Tissues',
    'Taschentücher',
    'Mouchoirs',
    'Pañuelos',
    'Zakdoekjes'
  ),
  ('strawberry', 'Strawberries', 'Erdbeeren', 'Fraises', 'Fresas', 'Aardbeien'),
  ('orange', 'Oranges', 'Orangen', 'Oranges', 'Naranjas', 'Sinaasappels'),
  (
    'grape',
    'Grapes',
    'Trauben/Weintrauben',
    'Raisin/Raisins',
    'Uvas',
    'Druiven'
  ),
  (
    'blueberry',
    'Blueberries',
    'Blaubeeren/Heidelbeeren',
    'Myrtilles',
    'Arándanos',
    'Blauwe bessen'
  ),
  (
    'raspberry',
    'Raspberries',
    'Himbeeren',
    'Framboises',
    'Frambuesas',
    'Frambozen'
  ),
  ('pear', 'Pears', 'Birnen', 'Poires', 'Peras', 'Peren'),
  ('lime', 'Limes', 'Limetten', 'Citrons verts', 'Limas', 'Limoenen'),
  ('mango', 'Mango', 'Mango', 'Mangue', 'Mango', 'Mango'),
  ('pineapple', 'Pineapple', 'Ananas', 'Ananas', 'Piña', 'Ananas'),
  (
    'watermelon',
    'Watermelon',
    'Wassermelone',
    'Pastèque',
    'Sandía',
    'Watermeloen'
  ),
  ('peach', 'Peaches', 'Pfirsiche', 'Pêches', 'Melocotones', 'Perziken'),
  ('kiwi', 'Kiwis', 'Kiwis', 'Kiwis', 'Kiwis', "Kiwi's"),
  ('spinach', 'Spinach', 'Spinat', 'Épinards', 'Espinacas', 'Spinazie'),
  ('broccoli', 'Broccoli', 'Brokkoli', 'Brocoli', 'Brócoli', 'Broccoli'),
  (
    'zucchini',
    'Zucchini/Courgettes',
    'Zucchini',
    'Courgettes',
    'Calabacín',
    'Courgette'
  ),
  (
    'eggplant',
    'Eggplant/Aubergine',
    'Aubergine',
    'Aubergine',
    'Berenjena',
    'Aubergine'
  ),
  (
    'cauliflower',
    'Cauliflower',
    'Blumenkohl',
    'Chou-fleur',
    'Coliflor',
    'Bloemkool'
  ),
  ('leek', 'Leeks', 'Lauch/Porree', 'Poireaux', 'Puerro', 'Prei'),
  ('celery', 'Celery', 'Sellerie', 'Céleri', 'Apio', 'Selderij'),
  ('corn', 'Corn/Sweetcorn', 'Mais', 'Maïs', 'Maíz', 'Mais'),
  (
    'green_beans',
    'Green beans',
    'Grüne Bohnen',
    'Haricots verts',
    'Judías verdes',
    'Sperziebonen'
  ),
  ('peas', 'Peas', 'Erbsen', 'Petits pois', 'Guisantes', 'Erwten/Doperwten'),
  (
    'sweet_potato',
    'Sweet potatoes',
    'Süßkartoffeln',
    'Patates douces',
    'Batatas/Boniatos',
    'Zoete aardappelen'
  ),
  ('pumpkin', 'Pumpkin', 'Kürbis', 'Potiron/Citrouille', 'Calabaza', 'Pompoen'),
  ('ginger', 'Ginger', 'Ingwer', 'Gingembre', 'Jengibre', 'Gember'),
  ('parsley', 'Parsley', 'Petersilie', 'Persil', 'Perejil', 'Peterselie'),
  ('basil', 'Basil', 'Basilikum', 'Basilic', 'Albahaca', 'Basilicum'),
  (
    'cilantro',
    'Cilantro/Coriander',
    'Koriander',
    'Coriandre',
    'Cilantro',
    'Koriander'
  ),
  (
    'mozzarella',
    'Mozzarella',
    'Mozzarella',
    'Mozzarella',
    'Mozzarella',
    'Mozzarella'
  ),
  ('parmesan', 'Parmesan', 'Parmesan', 'Parmesan', 'Parmesano', 'Parmezaan'),
  ('feta', 'Feta', 'Feta', 'Feta', 'Feta', 'Feta'),
  (
    'cream_cheese',
    'Cream cheese',
    'Frischkäse',
    'Fromage frais',
    'Queso crema',
    'Roomkaas'
  ),
  ('cheddar', 'Cheddar', 'Cheddar', 'Cheddar', 'Cheddar', 'Cheddar'),
  (
    'sour_cream',
    'Sour cream',
    'Saure Sahne/Schmand',
    'Crème aigre',
    'Crema agria',
    'Zure room'
  ),
  (
    'creme_fraiche',
    'Crème fraîche',
    'Crème fraîche',
    'Crème fraîche',
    'Crème fraîche',
    'Crème fraîche'
  ),
  ('quark', 'Quark', 'Quark', 'Fromage blanc', 'Queso quark', 'Kwark'),
  (
    'oat_milk',
    'Oat milk',
    'Hafermilch',
    "Lait d'avoine",
    'Leche de avena/Bebida de avena',
    'Havermelk/Haverdrank'
  ),
  (
    'almond_milk',
    'Almond milk',
    'Mandelmilch',
    "Lait d'amande",
    'Leche de almendras',
    'Amandelmelk'
  ),
  ('tofu', 'Tofu', 'Tofu', 'Tofu', 'Tofu', 'Tofu'),
  ('hummus', 'Hummus', 'Hummus', 'Houmous', 'Hummus', 'Hummus'),
  (
    'sausages',
    'Sausages',
    'Würstchen/Wurst',
    'Saucisses',
    'Salchichas',
    'Worst/Worstjes'
  ),
  ('salami', 'Salami', 'Salami', 'Salami/Saucisson', 'Salami', 'Salami'),
  ('turkey_meat', 'Turkey', 'Pute', 'Dinde', 'Pavo', 'Kalkoen'),
  (
    'shrimp',
    'Shrimp/Prawns',
    'Garnelen',
    'Crevettes',
    'Gambas/Camarones',
    'Garnalen'
  ),
  (
    'fish_sticks',
    'Fish sticks/Fish fingers',
    'Fischstäbchen',
    'Bâtonnets de poisson',
    'Palitos de pescado',
    'Vissticks'
  ),
  (
    'bread_roll',
    'Rolls/Bread rolls',
    'Brötchen',
    'Petits pains',
    'Panecillos',
    'Broodjes'
  ),
  (
    'toast_bread',
    'Toast/Sliced bread',
    'Toast/Toastbrot',
    'Pain de mie',
    'Pan de molde',
    'Toastbrood'
  ),
  (
    'baguette',
    'Baguette',
    'Baguette',
    'Baguette',
    'Barra de pan/Baguette',
    'Stokbrood'
  ),
  (
    'croissant',
    'Croissants',
    'Croissants',
    'Croissants',
    'Cruasanes',
    'Croissants'
  ),
  (
    'flour_tortilla',
    'Tortillas/Wraps',
    'Tortillas/Wraps',
    'Tortillas/Wraps',
    'Tortillas',
    "Tortilla's/Wraps"
  ),
  (
    'spaghetti',
    'Spaghetti',
    'Spaghetti',
    'Spaghetti',
    'Espaguetis',
    'Spaghetti'
  ),
  ('', 'Noodles', 'Asianudeln', 'Nouilles', 'Fideos', 'Noedels'),
  (
    'pasta_sauce',
    'Tomato sauce/Pasta sauce',
    'Tomatensoße',
    'Sauce tomate',
    'Salsa de tomate',
    'Tomatensaus'
  ),
  (
    '',
    'Passata',
    'Passierte Tomaten',
    'Passata/Coulis de tomates',
    'Tomate triturado',
    'Passata'
  ),
  (
    'tomato_paste',
    'Tomato paste',
    'Tomatenmark',
    'Concentré de tomates',
    'Tomate concentrado',
    'Tomatenpuree'
  ),
  (
    'canned_tomatoes',
    'Canned tomatoes/Tinned tomatoes/Crushed tomatoes',
    'Dosentomaten',
    'Tomates en conserve',
    'Tomate en lata',
    'Tomatenblokjes'
  ),
  (
    'chickpeas',
    'Chickpeas',
    'Kichererbsen',
    'Pois chiches',
    'Garbanzos',
    'Kikkererwten'
  ),
  (
    'kidney_beans',
    'Kidney beans/Beans',
    'Kidneybohnen/Bohnen',
    'Haricots rouges',
    'Alubias rojas/Frijoles',
    'Kidneybonen/Bonen'
  ),
  ('lentils', 'Lentils', 'Linsen', 'Lentilles', 'Lentejas', 'Linzen'),
  ('couscous', 'Couscous', 'Couscous', 'Couscous', 'Cuscús', 'Couscous'),
  ('quinoa', 'Quinoa', 'Quinoa', 'Quinoa', 'Quinoa', 'Quinoa'),
  (
    'sunflower_oil',
    'Sunflower oil',
    'Sonnenblumenöl',
    'Huile de tournesol',
    'Aceite de girasol',
    'Zonnebloemolie'
  ),
  ('vinegar', 'Vinegar', 'Essig', 'Vinaigre', 'Vinagre', 'Azijn'),
  (
    'soy_sauce',
    'Soy sauce',
    'Sojasoße',
    'Sauce soja',
    'Salsa de soja',
    'Sojasaus'
  ),
  ('ketchup', 'Ketchup', 'Ketchup', 'Ketchup', 'Kétchup', 'Ketchup'),
  (
    'mayonnaise',
    'Mayonnaise/Mayo',
    'Mayonnaise/Mayo',
    'Mayonnaise',
    'Mayonesa',
    'Mayonaise'
  ),
  ('mustard', 'Mustard', 'Senf', 'Moutarde', 'Mostaza', 'Mosterd'),
  ('green_pesto', 'Pesto', 'Pesto', 'Pesto', 'Pesto', 'Pesto'),
  ('honey', 'Honey', 'Honig', 'Miel', 'Miel', 'Honing'),
  ('jam', 'Jam', 'Marmelade/Konfitüre', 'Confiture', 'Mermelada', 'Jam'),
  (
    'peanut_butter',
    'Peanut butter',
    'Erdnussbutter',
    'Beurre de cacahuète',
    'Mantequilla de cacahuete',
    'Pindakaas'
  ),
  (
    'chocolate_hazelnut_spread',
    'Chocolate spread',
    'Nuss-Nougat-Creme',
    'Pâte à tartiner',
    'Crema de cacao',
    'Chocoladepasta'
  ),
  (
    'maple_syrup',
    'Maple syrup',
    'Ahornsirup',
    "Sirop d'érable",
    'Sirope de arce',
    'Ahornsiroop'
  ),
  (
    'baking_powder',
    'Baking powder',
    'Backpulver',
    'Levure chimique',
    'Levadura química',
    'Bakpoeder'
  ),
  ('yeast', 'Yeast', 'Hefe', 'Levure', 'Levadura', 'Gist'),
  (
    'vanilla_sugar',
    'Vanilla sugar',
    'Vanillezucker',
    'Sucre vanillé',
    'Azúcar vainillado',
    'Vanillesuiker'
  ),
  (
    'cinnamon',
    'Cinnamon/Ground cinnamon',
    'Zimt',
    'Cannelle',
    'Canela',
    'Kaneel'
  ),
  ('oregano', 'Oregano', 'Oregano', 'Origan', 'Orégano', 'Oregano'),
  ('', 'Almonds', 'Mandeln', 'Amandes', 'Almendras', 'Amandelen'),
  ('', 'Walnuts', 'Walnüsse', 'Noix', 'Nueces', 'Walnoten'),
  ('', 'Peanuts', 'Erdnüsse', 'Cacahuètes', 'Cacahuetes', "Pinda's"),
  ('', 'Raisins', 'Rosinen', 'Raisins secs', 'Pasas', 'Rozijnen'),
  ('popcorn', 'Popcorn', 'Popcorn', 'Pop-corn', 'Palomitas', 'Popcorn'),
  (
    'gummy_bears',
    'Gummy bears',
    'Gummibärchen',
    'Bonbons',
    'Gominolas',
    'Snoep'
  ),
  ('ice_cream', 'Ice cream', 'Eis', 'Glace', 'Helado', 'IJs'),
  (
    'frozen_pizza',
    'Pizza/Frozen pizza',
    'Pizza/Tiefkühlpizza',
    'Pizza',
    'Pizza',
    'Pizza'
  ),
  (
    'frozen_french_fries',
    'Fries/French fries',
    'Pommes',
    'Frites',
    'Patatas congeladas',
    'Friet/Patat'
  ),
  (
    'frozen_berries',
    'Frozen berries',
    'Tiefkühlbeeren',
    'Fruits rouges surgelés',
    'Frutos rojos congelados',
    'Diepvriesfruit'
  ),
  (
    'apple_juice',
    'Apple juice',
    'Apfelsaft',
    'Jus de pomme',
    'Zumo de manzana',
    'Appelsap'
  ),
  ('cola', 'Cola/Coke', 'Cola', 'Coca/Cola', 'Cola', 'Cola'),
  ('lemonade', 'Lemonade', 'Limonade', 'Limonade', 'Limonada', 'Limonade'),
  ('diapers', 'Diapers/Nappies', 'Windeln', 'Couches', 'Pañales', 'Luiers'),
  (
    'wet_wipes',
    'Wet wipes',
    'Feuchttücher',
    'Lingettes',
    'Toallitas',
    'Vochtige doekjes'
  ),
  (
    'sanitary_pad',
    'Pads/Sanitary pads',
    'Binden',
    'Serviettes hygiéniques',
    'Compresas',
    'Maandverband'
  ),
  ('tampon', 'Tampons', 'Tampons', 'Tampons', 'Tampones', 'Tampons'),
  (
    'cat_food',
    'Cat food',
    'Katzenfutter',
    'Nourriture pour chat',
    'Comida para gatos',
    'Kattenvoer'
  ),
  (
    'dog_food',
    'Dog food',
    'Hundefutter',
    'Nourriture pour chien',
    'Comida para perros',
    'Hondenvoer'
  ),
  (
    'cat_litter',
    'Cat litter',
    'Katzenstreu',
    'Litière',
    'Arena para gatos',
    'Kattenbakvulling'
  ),
  ('sponge', 'Sponges', 'Schwämme', 'Éponges', 'Esponjas', 'Sponzen'),
  (
    'aluminum_foil',
    'Foil/Aluminium foil',
    'Alufolie',
    'Papier aluminium',
    'Papel de aluminio',
    'Aluminiumfolie'
  ),
  (
    'baking_paper',
    'Baking paper/Parchment paper',
    'Backpapier',
    'Papier cuisson',
    'Papel de horno',
    'Bakpapier'
  ),
  (
    'cling_film',
    'Cling film/Plastic wrap',
    'Frischhaltefolie',
    'Film alimentaire',
    'Film transparente',
    'Vershoudfolie'
  ),
  ('batteries', 'Batteries', 'Batterien', 'Piles', 'Pilas', 'Batterijen'),
  ('', 'Light bulbs', 'Glühbirnen', 'Ampoules', 'Bombillas', 'Lampen'),
  (
    'all_purpose_cleaner',
    'Cleaner/All-purpose cleaner',
    'Allzweckreiniger',
    'Nettoyant multi-usage',
    'Limpiador multiusos',
    'Allesreiniger'
  ),
  (
    'fabric_softener',
    'Fabric softener',
    'Weichspüler',
    'Adoucissant',
    'Suavizante',
    'Wasverzachter'
  ),
  (
    'hair_conditioner',
    'Conditioner/Hair conditioner',
    'Spülung/Haarspülung',
    'Après-shampoing',
    'Acondicionador',
    'Conditioner'
  ),
  (
    '',
    'Green onions/Spring onions/Scallions',
    'Frühlingszwiebeln/Lauchzwiebeln',
    'Oignons nouveaux/Cébettes',
    'Cebolletas/Cebollines',
    'Bosui/Lente-ui'
  ),
  (
    'red_onions',
    'Red onions',
    'Rote Zwiebeln',
    'Oignons rouges',
    'Cebollas moradas/Cebolla roja',
    'Rode uien'
  ),
  (
    '',
    'Cherry tomatoes',
    'Kirschtomaten/Cocktailtomaten',
    'Tomates cerises',
    'Tomates cherry',
    'Cherrytomaten'
  ),
  ('canned_olives', 'Olives', 'Oliven', 'Olives', 'Aceitunas', 'Olijven'),
  (
    '',
    'Pickles',
    'Gewürzgurken/Essiggurken',
    'Cornichons',
    'Pepinillos',
    'Augurken'
  ),
  (
    'buttermilk',
    'Buttermilk',
    'Buttermilch',
    'Lait ribot/Babeurre',
    'Suero de mantequilla',
    'Karnemelk'
  ),
  ('coconut', 'Coconut', 'Kokosnuss', 'Noix de coco', 'Coco', 'Kokosnoot'),
  (
    'coconut_milk',
    'Coconut milk',
    'Kokosmilch',
    'Lait de coco',
    'Leche de coco',
    'Kokosmelk'
  ),
  (
    'soy_milk',
    'Soy milk',
    'Sojamilch',
    'Lait de soja/Boisson soja',
    'Leche de soja/Bebida de soja',
    'Sojamelk'
  ),
  (
    'broth',
    'Stock cubes/Broth/Stock',
    'Gemüsebrühe/Brühe/Brühwürfel',
    'Bouillon/Bouillon cube',
    'Caldo/Caldo de pollo',
    'Bouillonblokjes/Bouillon'
  ),
  (
    'breadcrumbs',
    'Breadcrumbs',
    'Paniermehl/Semmelbrösel',
    'Chapelure',
    'Pan rallado',
    'Paneermeel'
  ),
  (
    'cornstarch',
    'Cornstarch/Cornflour',
    'Speisestärke/Stärke',
    'Maïzena/Fécule',
    'Maicena',
    'Maïzena'
  ),
  ('red_wine', 'Red wine', 'Rotwein', 'Vin rouge', 'Vino tinto', 'Rode wijn'),
  (
    'white_wine',
    'White wine',
    'Weißwein',
    'Vin blanc',
    'Vino blanco',
    'Witte wijn'
  ),
  (
    'prosecco',
    'Prosecco/Sparkling wine',
    'Sekt/Prosecco',
    'Champagne/Prosecco/Mousseux',
    'Cava/Champán',
    'Prosecco'
  ),
  (
    '',
    'Sparkling water',
    'Sprudel/Sprudelwasser',
    'Eau gazeuse/Eau pétillante',
    'Agua con gas',
    'Bruiswater/Spa rood'
  ),
  ('iced_tea', 'Iced tea', 'Eistee', 'Thé glacé', 'Té helado', 'IJsthee'),
  (
    'cocoa',
    'Hot chocolate/Cocoa',
    'Kakao',
    'Cacao/Chocolat en poudre',
    'Cacao',
    'Cacao/Chocolademelk'
  ),
  (
    'energy_drink',
    'Energy drink',
    'Energydrink',
    'Boisson énergisante',
    'Bebida energética',
    'Energiedrank'
  ),
  ('halloumi', 'Halloumi', 'Halloumi', 'Halloumi', 'Halloumi', 'Halloumi'),
  (
    'gouda',
    'Gouda',
    'Gouda',
    'Gouda',
    'Gouda',
    'Goudse kaas/Jonge kaas/Oude kaas'
  ),
  (
    'emmental',
    'Emmental',
    'Emmentaler',
    'Emmental/Emmental râpé',
    'Emmental',
    'Emmentaler'
  ),
  (
    'goat_cheese',
    'Goat cheese',
    'Ziegenkäse',
    'Fromage de chèvre/Chèvre',
    'Queso de cabra',
    'Geitenkaas'
  ),
  ('ricotta', 'Ricotta', 'Ricotta', 'Ricotta', 'Ricotta', 'Ricotta'),
  (
    'mascarpone',
    'Mascarpone',
    'Mascarpone',
    'Mascarpone',
    'Mascarpone',
    'Mascarpone'
  ),
  (
    'cottage_cheese',
    'Cottage cheese',
    'Hüttenkäse/Körniger Frischkäse',
    'Cottage cheese',
    'Requesón',
    'Hüttenkäse/Cottage cheese'
  ),
  (
    'grated_cheese',
    'Grated cheese',
    'Geriebener Käse/Reibekäse',
    'Fromage râpé/Gruyère râpé/Gruyère',
    'Queso rallado',
    'Geraspte kaas'
  ),
  (
    'camembert',
    'Camembert',
    'Camembert',
    'Camembert',
    'Camembert',
    'Camembert'
  ),
  ('brie', 'Brie', 'Brie', 'Brie', 'Brie', 'Brie'),
  (
    'cold_cuts',
    'Cold cuts/Deli meat',
    'Aufschnitt',
    'Charcuterie',
    'Fiambre',
    'Vleeswaren'
  ),
  (
    'liver_sausage',
    'Liver sausage',
    'Leberwurst',
    'Pâté',
    'Paté',
    'Leverworst'
  ),
  ('', 'Chorizo', 'Chorizo', 'Chorizo', 'Chorizo', 'Chorizo'),
  (
    'raw_ham',
    'Serrano ham/Prosciutto',
    'Serranoschinken/Parmaschinken',
    'Jambon cru',
    'Jamón serrano',
    'Rauwe ham'
  ),
  (
    'chicken_thighs',
    'Chicken thighs',
    'Hähnchenschenkel',
    'Cuisses de poulet',
    'Muslos de pollo',
    'Kippendijen'
  ),
  (
    'chicken_wings',
    'Chicken wings',
    'Hähnchenflügel',
    'Ailes de poulet',
    'Alitas de pollo',
    'Kippenvleugels'
  ),
  ('beef', 'Beef', 'Rindfleisch', 'Bœuf', 'Ternera', 'Rundvlees'),
  ('pork', 'Pork', 'Schweinefleisch', 'Porc', 'Cerdo', 'Varkensvlees'),
  ('lamb_meat', 'Lamb', 'Lammfleisch/Lamm', 'Agneau', 'Cordero', 'Lamsvlees'),
  ('beef_steak', 'Steak', 'Steak', 'Steak', 'Filete/Bistec', 'Biefstuk'),
  (
    '',
    'Meatballs',
    'Frikadellen/Fleischbällchen',
    'Boulettes',
    'Albóndigas',
    'Gehaktballen'
  ),
  ('', 'Fish', 'Fisch', 'Poisson', 'Pescado', 'Vis'),
  ('cod', 'Cod', 'Kabeljau', 'Cabillaud', 'Bacalao', 'Kabeljauw'),
  (
    'canned_sardines',
    'Sardines',
    'Sardinen',
    'Sardines',
    'Sardinas',
    'Sardientjes'
  ),
  ('mussels', 'Mussels', 'Muscheln', 'Moules', 'Mejillones', 'Mosselen'),
  ('radish', 'Radishes', 'Radieschen', 'Radis', 'Rábanos', 'Radijsjes/Radijs'),
  (
    'beetroot',
    'Beetroot/Beets',
    'Rote Bete/Rote Beete',
    'Betterave',
    'Remolacha',
    'Rode bieten/Bietjes'
  ),
  ('kale', 'Kale', 'Grünkohl', 'Chou kale', 'Kale', 'Boerenkool'),
  (
    '',
    'Cabbage',
    'Weißkohl/Kohl',
    'Chou/Chou blanc',
    'Repollo/Col',
    'Witte kool'
  ),
  (
    '',
    'Red cabbage',
    'Rotkohl',
    'Chou rouge',
    'Lombarda/Col lombarda',
    'Rode kool'
  ),
  (
    'brussels_sprouts',
    'Brussels sprouts',
    'Rosenkohl',
    'Choux de Bruxelles',
    'Coles de Bruselas',
    'Spruitjes'
  ),
  ('asparagus', 'Asparagus', 'Spargel', 'Asperges', 'Espárragos', 'Asperges'),
  ('arugula', 'Arugula/Rocket', 'Rucola', 'Roquette', 'Rúcula', 'Rucola'),
  (
    'lambs_lettuce',
    "Lamb's lettuce",
    'Feldsalat',
    'Mâche',
    'Canónigos',
    'Veldsla'
  ),
  ('endive', 'Endive/Chicory', 'Chicorée', 'Endives', 'Endivias', 'Witlof'),
  ('fennel', 'Fennel', 'Fenchel', 'Fenouil', 'Hinojo', 'Venkel'),
  (
    'artichoke',
    'Artichokes',
    'Artischocken',
    'Artichauts',
    'Alcachofas',
    'Artisjokken'
  ),
  (
    '',
    'Chilies/Chillies/Chili',
    'Chilischoten/Chili',
    'Piments/Piment',
    'Chiles/Guindilla',
    'Chilipepers/Rode peper'
  ),
  ('shallots', 'Shallots', 'Schalotten', 'Échalotes', 'Chalotas', 'Sjalotten'),
  (
    'bean_sprouts',
    'Bean sprouts',
    'Sojasprossen',
    'Pousses de soja',
    'Brotes de soja',
    'Taugé'
  ),
  ('chives', 'Chives', 'Schnittlauch', 'Ciboulette', 'Cebollino', 'Bieslook'),
  ('mint', 'Mint', 'Minze', 'Menthe', 'Menta/Hierbabuena', 'Munt'),
  ('dill', 'Dill', 'Dill', 'Aneth', 'Eneldo', 'Dille'),
  ('rosemary', 'Rosemary', 'Rosmarin', 'Romarin', 'Romero', 'Rozemarijn'),
  ('thyme', 'Thyme', 'Thymian', 'Thym', 'Tomillo', 'Tijm'),
  (
    'bay_leaf',
    'Bay leaves',
    'Lorbeerblätter',
    'Laurier',
    'Laurel',
    'Laurierblaadjes'
  ),
  ('plum', 'Plums', 'Pflaumen', 'Prunes', 'Ciruelas', 'Pruimen'),
  ('cherry', 'Cherries', 'Kirschen', 'Cerises', 'Cerezas', 'Kersen'),
  ('apricot', 'Apricots', 'Aprikosen', 'Abricots', 'Albaricoques', 'Abrikozen'),
  (
    'nectarine',
    'Nectarines',
    'Nektarinen',
    'Nectarines',
    'Nectarinas',
    'Nectarines'
  ),
  (
    'mandarin',
    'Mandarins/Tangerines/Clementines',
    'Mandarinen/Clementinen',
    'Clémentines/Mandarines',
    'Mandarinas',
    'Mandarijnen'
  ),
  (
    'pomelo',
    'Grapefruit',
    'Grapefruit',
    'Pamplemousse',
    'Pomelo',
    'Grapefruit'
  ),
  ('honeydew_melon', 'Melon', 'Melone', 'Melon', 'Melón', 'Meloen'),
  (
    'pomegranate',
    'Pomegranate',
    'Granatapfel',
    'Grenade',
    'Granada',
    'Granaatappel'
  ),
  ('blackberry', 'Blackberries', 'Brombeeren', 'Mûres', 'Moras', 'Bramen'),
  ('dates', 'Dates', 'Datteln', 'Dattes', 'Dátiles', 'Dadels'),
  ('fig', 'Figs', 'Feigen', 'Figues', 'Higos', 'Vijgen'),
  ('', 'Nuts', 'Nüsse', 'Fruits secs', 'Frutos secos', 'Noten'),
  (
    'cashew_nuts',
    'Cashews',
    'Cashews/Cashewkerne',
    'Noix de cajou',
    'Anacardos',
    'Cashewnoten'
  ),
  ('', 'Hazelnuts', 'Haselnüsse', 'Noisettes', 'Avellanas', 'Hazelnoten'),
  (
    'pistachio_kernels',
    'Pistachios',
    'Pistazien',
    'Pistaches',
    'Pistachos',
    'Pistachenoten'
  ),
  (
    '',
    'Pine nuts',
    'Pinienkerne',
    'Pignons de pin/Pignons',
    'Piñones',
    'Pijnboompitten'
  ),
  (
    'sunflower_seeds',
    'Sunflower seeds',
    'Sonnenblumenkerne',
    'Graines de tournesol',
    'Pipas/Pipas de girasol',
    'Zonnebloempitten'
  ),
  (
    'chia_seeds',
    'Chia seeds',
    'Chiasamen',
    'Graines de chia',
    'Semillas de chía',
    'Chiazaad'
  ),
  ('', 'Granola', 'Granola', 'Granola', 'Granola', 'Granola'),
  (
    'crackers',
    'Crackers',
    'Cracker/Salzstangen',
    'Biscuits apéritif/Crackers',
    'Galletas saladas/Crackers',
    'Crackers'
  ),
  (
    'crispbread',
    'Crispbread',
    'Knäckebrot',
    'Pain suédois/Biscottes',
    'Pan crujiente',
    'Knäckebröd/Beschuit'
  ),
  (
    'rice_cakes',
    'Rice cakes',
    'Reiswaffeln',
    'Galettes de riz',
    'Tortitas de arroz',
    'Rijstwafels'
  ),
  (
    'tortilla_chips',
    'Tortilla chips/Nachos',
    'Tortilla-Chips/Nachos',
    'Chips tortilla/Nachos',
    'Nachos',
    'Tortillachips/Nachos'
  ),
  (
    'pretzel',
    'Pretzels',
    'Brezeln/Laugenbrezeln',
    'Bretzels',
    'Pretzels',
    'Pretzels'
  ),
  (
    'pita_bread',
    'Pita bread/Pita/Flatbread',
    'Fladenbrot/Pitabrot',
    'Pain pita',
    'Pan de pita',
    'Pitabroodjes'
  ),
  ('naan_bread', 'Naan', 'Naan', 'Naan', 'Pan naan', 'Naanbrood/Naan'),
  (
    '',
    'Burger buns',
    'Burgerbrötchen/Burger Buns',
    'Pains à burger/Pains burger',
    'Pan de hamburguesa',
    'Hamburgerbroodjes'
  ),
  ('bagel', 'Bagels', 'Bagels', 'Bagels', 'Bagels', 'Bagels'),
  ('', 'Cake', 'Kuchen', 'Gâteau', 'Tarta/Pastel', 'Taart/Cake'),
  (
    'puff_pastry',
    'Puff pastry',
    'Blätterteig',
    'Pâte feuilletée',
    'Masa de hojaldre/Hojaldre',
    'Bladerdeeg'
  ),
  (
    '',
    'Pizza dough',
    'Pizzateig',
    'Pâte à pizza',
    'Masa de pizza',
    'Pizzadeeg'
  ),
  ('muffin', 'Muffins', 'Muffins', 'Muffins', 'Magdalenas/Muffins', 'Muffins'),
  (
    'lasagna_sheets',
    'Lasagne sheets/Lasagne',
    'Lasagneplatten/Lasagne',
    'Lasagnes/Feuilles de lasagne',
    'Placas de lasaña/Lasaña',
    'Lasagnebladen/Lasagne'
  ),
  ('gnocchi', 'Gnocchi', 'Gnocchi', 'Gnocchis', 'Ñoquis', 'Gnocchi'),
  ('', 'Soup', 'Suppe', 'Soupe', 'Sopa', 'Soep'),
  (
    '',
    'Curry paste',
    'Currypaste',
    'Pâte de curry',
    'Pasta de curry',
    'Currypasta'
  ),
  (
    'curry_powder',
    'Curry powder/Curry',
    'Currypulver/Curry',
    'Curry en poudre/Curry',
    'Curry en polvo/Curry',
    'Kerriepoeder/Kerrie'
  ),
  (
    'paprika_powder',
    'Paprika powder/Smoked paprika',
    'Paprikapulver',
    'Paprika/Paprika en poudre',
    'Pimentón',
    'Paprikapoeder'
  ),
  ('', 'Turmeric', 'Kurkuma', 'Curcuma', 'Cúrcuma', 'Kurkuma'),
  ('ground_cumin', 'Cumin', 'Kreuzkümmel/Kümmel', 'Cumin', 'Comino', 'Komijn'),
  (
    '',
    'Nutmeg',
    'Muskatnuss/Muskat',
    'Noix de muscade',
    'Nuez moscada',
    'Nootmuskaat'
  ),
  (
    'chili_sauce',
    'Hot sauce',
    'Chilisoße',
    'Sauce piquante',
    'Salsa picante',
    'Hete saus'
  ),
  (
    'bbq_sauce',
    'BBQ sauce',
    'Grillsoße/BBQ-Soße',
    'Sauce barbecue',
    'Salsa barbacoa',
    'Barbecuesaus'
  ),
  (
    'salad_dressing',
    'Salad dressing/Dressing',
    'Salatdressing/Dressing',
    'Vinaigrette/Sauce salade',
    'Aliño',
    'Dressing/Slasaus'
  ),
  ('capers', 'Capers', 'Kapern', 'Câpres', 'Alcaparras', 'Kappertjes'),
  (
    'vegetable_oil',
    'Oil/Vegetable oil',
    'Öl/Rapsöl',
    'Huile',
    'Aceite',
    'Olie'
  ),
  (
    'brown_sugar',
    'Brown sugar',
    'Brauner Zucker',
    'Sucre roux/Cassonade',
    'Azúcar moreno',
    'Bruine suiker/Basterdsuiker'
  ),
  (
    'powdered_sugar',
    'Icing sugar/Powdered sugar',
    'Puderzucker/Staubzucker',
    'Sucre glace',
    'Azúcar glas',
    'Poedersuiker'
  ),
  (
    'frozen_peas',
    'Frozen peas',
    'Tiefkühlerbsen/TK-Erbsen',
    'Petits pois surgelés',
    'Guisantes congelados',
    'Diepvrieserwten'
  ),
  (
    'frozen_vegetables',
    'Frozen vegetables',
    'Tiefkühlgemüse/TK-Gemüse',
    'Légumes surgelés',
    'Verduras congeladas',
    'Diepvriesgroente'
  ),
  (
    'frozen_spinach',
    'Frozen spinach',
    'Tiefkühlspinat/Rahmspinat',
    'Épinards surgelés',
    'Espinacas congeladas',
    'Diepvriesspinazie'
  ),
  ('', 'Vegetables/Veg', 'Gemüse', 'Légumes', 'Verduras', 'Groente'),
  ('', 'Fruit', 'Obst', 'Fruits', 'Fruta', 'Fruit'),
  (
    'green_salad',
    'Salad',
    'Salatmischung',
    'Salade verte',
    'Ensalada',
    'Salade'
  ),
  ('', 'Snacks', 'Snacks', 'Apéro/Snacks', 'Snacks', 'Snacks/Borrelhapjes'),
  (
    '',
    'Sweets/Candy',
    'Süßigkeiten',
    'Bonbons/Sucreries',
    'Caramelos/Chuches',
    'Snoepjes'
  ),
  (
    '',
    'Chewing gum',
    'Kaugummi',
    'Chewing-gum/Chewing gum',
    'Chicles',
    'Kauwgom'
  ),
  (
    'whipping_cream',
    'Whipped cream/Whipping cream',
    'Schlagsahne',
    'Crème fouettée/Crème liquide/Chantilly',
    'Nata montada/Nata para montar',
    'Slagroom'
  ),
  (
    'condensed_milk',
    'Condensed milk',
    'Kondensmilch/Kaffeesahne',
    'Lait concentré',
    'Leche condensada',
    'Gecondenseerde melk/Koffiemelk'
  ),
  ('skyr', 'Skyr', 'Skyr', 'Skyr', 'Skyr', 'Skyr'),
  (
    'greek_yogurt',
    'Greek yogurt',
    'Griechischer Joghurt',
    'Yaourt grec',
    'Yogur griego',
    'Griekse yoghurt'
  ),
  (
    'plain_yogurt',
    'Plain yogurt',
    'Naturjoghurt',
    'Yaourt nature',
    'Yogur natural',
    'Volle yoghurt'
  ),
  (
    'pudding_cream',
    'Pudding',
    'Pudding',
    'Crème dessert/Flan',
    'Natillas/Flan',
    'Vla/Pudding'
  ),
  (
    'granola_bar',
    'Protein bars',
    'Proteinriegel/Müsliriegel',
    'Barres de céréales',
    'Barritas de cereales',
    'Mueslirepen'
  ),
  (
    'canned_sauerkraut',
    'Sauerkraut',
    'Sauerkraut',
    'Choucroute',
    'Chucrut',
    'Zuurkool'
  ),
  ('gin', 'Gin', 'Gin', 'Gin', 'Ginebra', 'Gin'),
  ('vodka', 'Vodka', 'Wodka', 'Vodka', 'Vodka', 'Wodka'),
  ('rum', 'Rum', 'Rum', 'Rhum', 'Ron', 'Rum'),
  (
    'syrup',
    'Orange squash/Squash/Cordial',
    'Sirup',
    'Sirop/Sirop de grenadine',
    'Sirope',
    'Siroop/Limonadesiroop'
  ),
  (
    'coffee_filter',
    'Coffee filters',
    'Kaffeefilter',
    'Filtres à café',
    'Filtros de café',
    'Koffiefilters'
  ),
  (
    'coffee_capsules',
    'Coffee capsules/Coffee pods',
    'Kaffeekapseln/Kaffeepads',
    'Capsules de café/Dosettes de café',
    'Cápsulas de café',
    'Koffiepads/Koffiecups'
  ),
  (
    'coffee_beans',
    'Coffee beans',
    'Kaffeebohnen',
    'Café en grains',
    'Café en grano',
    'Koffiebonen'
  ),
  (
    'green_tea',
    'Green tea',
    'Grüner Tee',
    'Thé vert',
    'Té verde',
    'Groene thee'
  ),
  (
    'toothbrush',
    'Toothbrush',
    'Zahnbürste/Zahnbürsten',
    'Brosse à dents',
    'Cepillo de dientes',
    'Tandenborstel'
  ),
  (
    'mouthwash',
    'Mouthwash',
    'Mundspülung/Mundwasser',
    'Bain de bouche',
    'Enjuague bucal',
    'Mondwater'
  ),
  (
    'dental_floss',
    'Dental floss/Floss',
    'Zahnseide',
    'Fil dentaire',
    'Hilo dental',
    'Flosdraad/Tandzijde'
  ),
  ('', 'Plasters/Band-aids', 'Pflaster', 'Pansements', 'Tiritas', 'Pleisters'),
  (
    'razor_blade',
    'Razor blades/Razors',
    'Rasierklingen/Rasierer',
    'Rasoirs/Lames de rasoir',
    'Cuchillas de afeitar/Maquinillas de afeitar',
    'Scheermesjes'
  ),
  (
    'shaving_foam',
    'Shaving foam',
    'Rasierschaum',
    'Mousse à raser',
    'Espuma de afeitar',
    'Scheerschuim'
  ),
  (
    'sunscreen',
    'Sunscreen/Sun cream',
    'Sonnencreme',
    'Crème solaire',
    'Crema solar/Protector solar',
    'Zonnebrand/Zonnebrandcrème'
  ),
  (
    'hand_cream',
    'Hand cream',
    'Handcreme',
    'Crème mains',
    'Crema de manos',
    'Handcrème'
  ),
  (
    'face_cream',
    'Face cream/Moisturiser',
    'Gesichtscreme',
    'Crème visage',
    'Crema facial',
    'Dagcrème/Gezichtscrème'
  ),
  (
    'body_lotion',
    'Body lotion',
    'Bodylotion',
    'Lait corporel',
    'Crema corporal',
    'Bodylotion'
  ),
  (
    '',
    'Cotton pads',
    'Wattepads',
    'Cotons démaquillants/Coton',
    'Discos de algodón',
    'Wattenschijfjes/Watten'
  ),
  (
    'cotton_bud',
    'Cotton buds/Cotton swabs',
    'Wattestäbchen',
    'Cotons-tiges',
    'Bastoncillos',
    'Wattenstaafjes'
  ),
  (
    '',
    'Painkillers/Paracetamol/Ibuprofen',
    'Ibuprofen/Paracetamol/Schmerztabletten',
    'Paracétamol/Doliprane/Ibuprofène',
    'Paracetamol/Ibuprofeno',
    'Paracetamol/Ibuprofen'
  ),
  ('', 'Vitamins', 'Vitamine', 'Vitamines', 'Vitaminas', 'Vitamines'),
  (
    'toilet_cleaner',
    'Toilet cleaner',
    'WC-Reiniger',
    'Gel WC',
    'Limpiador de baño/Limpiador WC',
    'Wc-reiniger/Wc-eend'
  ),
  (
    'glass_cleaner',
    'Glass cleaner',
    'Glasreiniger',
    'Nettoyant vitres/Produit vitres',
    'Limpiacristales',
    'Glasreiniger/Glassex'
  ),
  (
    'bleach',
    'Bleach',
    'Chlorreiniger',
    'Javel/Eau de Javel',
    'Lejía',
    'Bleek/Chloor'
  ),
  ('descaler', 'Descaler', 'Entkalker', 'Détartrant', 'Antical', 'Ontkalker'),
  (
    'dishwasher_salt',
    'Dishwasher salt',
    'Spülmaschinensalz/Regeneriersalz',
    'Sel lave-vaisselle/Sel régénérant',
    'Sal para lavavajillas',
    'Vaatwaszout'
  ),
  (
    '',
    'Rinse aid',
    'Klarspüler',
    'Liquide de rinçage',
    'Abrillantador',
    'Glansspoelmiddel'
  ),
  (
    'stain_remover',
    'Stain remover',
    'Fleckenentferner',
    'Détachant',
    'Quitamanchas',
    'Vlekverwijderaar'
  ),
  (
    '',
    'Freezer bags',
    'Gefrierbeutel',
    'Sacs de congélation/Sacs congélation',
    'Bolsas de congelación',
    'Diepvrieszakjes'
  ),
  (
    '',
    'Napkins/Serviettes',
    'Servietten',
    'Serviettes/Serviettes en papier',
    'Servilletas',
    'Servetten'
  ),
  (
    'cleaning_cloth',
    'Cloths',
    'Putzlappen/Spültücher',
    'Chiffons/Lavettes',
    'Bayetas',
    'Vaatdoekjes'
  ),
  ('mop_head', 'Mop', 'Wischmopp', 'Serpillière', 'Fregona', 'Dweil'),
  (
    'scouring_sponge',
    'Scourers',
    'Topfreiniger',
    'Tampons à récurer',
    'Estropajos',
    'Schuursponsjes'
  ),
  (
    'rubber_gloves',
    'Rubber gloves',
    'Gummihandschuhe',
    'Gants de ménage',
    'Guantes de goma/Guantes de limpieza',
    'Rubberen handschoenen'
  ),
  (
    '',
    'Candles/Tea lights',
    'Kerzen/Teelichter',
    'Bougies',
    'Velas',
    'Kaarsen/Waxinelichtjes'
  ),
  ('', 'Matches', 'Streichhölzer', 'Allumettes', 'Cerillas', 'Lucifers'),
  ('', 'Lighter', 'Feuerzeug', 'Briquet', 'Mechero', 'Aansteker'),
  (
    '',
    'Tape/Sellotape',
    'Klebeband/Tesafilm',
    'Scotch',
    'Cinta adhesiva/Celo',
    'Plakband'
  ),
  ('all_purpose_glue', 'Glue', 'Kleber', 'Colle', 'Pegamento', 'Lijm'),
  (
    '',
    'Wrapping paper/Gift wrap',
    'Geschenkpapier',
    'Papier cadeau',
    'Papel de regalo',
    'Cadeaupapier/Inpakpapier'
  ),
  (
    '',
    'Birthday card',
    'Geburtstagskarte',
    "Carte d'anniversaire",
    'Tarjeta de cumpleaños',
    'Verjaardagskaart'
  ),
  ('', 'Flowers', 'Blumen', 'Fleurs', 'Flores', 'Bloemen'),
  (
    '',
    'Potting soil',
    'Blumenerde',
    'Terreau',
    'Tierra para plantas',
    'Potgrond'
  ),
  (
    'vacuum_cleaner_bag',
    'Vacuum bags',
    'Staubsaugerbeutel',
    'Sacs aspirateur',
    'Bolsas de aspiradora',
    'Stofzuigerzakken'
  ),
  (
    'baby_food_jars',
    'Baby food',
    'Babybrei/Babynahrung',
    'Petits pots',
    'Potitos',
    'Babyvoeding'
  ),
  (
    'infant_formula',
    'Baby formula/Formula',
    'Milchpulver/Pre-Nahrung',
    'Lait infantile/Lait bébé',
    'Leche de fórmula',
    'Flesvoeding'
  ),
  (
    'bird_seed',
    'Bird food/Bird seed',
    'Vogelfutter',
    'Graines pour oiseaux',
    'Comida para pájaros',
    'Vogelvoer'
  ),
  (
    '',
    'Ice cubes/Ice',
    'Eiswürfel',
    'Glaçons',
    'Hielo/Cubitos de hielo',
    'IJsblokjes'
  ),
  (
    '',
    'Charcoal',
    'Grillkohle',
    'Charbon de bois/Charbon',
    'Carbón',
    'Houtskool'
  ),
  ('', 'Pens', 'Stifte/Kugelschreiber', 'Stylos', 'Bolígrafos', 'Pennen'),
  (
    '',
    'Printer paper/Paper',
    'Druckerpapier',
    'Papier imprimante',
    'Papel de impresora/Folios',
    'Printpapier'
  ),
  ('', 'Stamps', 'Briefmarken', 'Timbres', 'Sellos', 'Postzegels'),
  (
    'air_freshener',
    'Air freshener',
    'Lufterfrischer',
    'Désodorisant',
    'Ambientador',
    'Luchtverfrisser'
  ),
  (
    'hazelnut_spread',
    'Hazelnut spread',
    'Schokocreme',
    'Pâte à tartiner chocolat',
    'Crema de avellanas',
    'Hazelnootpasta'
  ),
  (
    '',
    'Mashed potatoes',
    'Kartoffelpüree',
    'Purée',
    'Puré de patatas',
    'Aardappelpuree'
  ),
  (
    'free_range_egg',
    'Free-range eggs/Organic eggs',
    'Bio-Eier/Freilandeier',
    'Œufs bio',
    'Huevos camperos',
    'Scharreleieren'
  ),
  (
    'whole_grain_bread',
    'Wholemeal bread/Brown bread',
    'Vollkornbrot',
    'Pain complet',
    'Pan integral',
    'Volkorenbrood'
  ),
  (
    'lactose_free_milk',
    'Lactose-free milk',
    'Laktosefreie Milch',
    'Lait sans lactose',
    'Leche sin lactosa',
    'Lactosevrije melk'
  ),
  (
    'sugar_snap_peas',
    'Sugar snaps/Mangetout',
    'Zuckerschoten',
    'Pois gourmands',
    'Tirabeques',
    'Sugarsnaps/Peultjes'
  ),
  (
    'black_beans',
    'Black beans',
    'Schwarze Bohnen',
    'Haricots noirs',
    'Alubias negras/Judías negras',
    'Zwarte bonen'
  ),
  (
    'white_beans',
    'White beans/Baked beans',
    'Weiße Bohnen',
    'Haricots blancs',
    'Alubias blancas/Alubias',
    'Witte bonen'
  ),
  (
    '',
    'Sprinkles',
    'Zuckerstreusel',
    'Vermicelles',
    'Fideos de chocolate',
    'Hagelslag'
  ),
  (
    '',
    'Stroopwafels',
    'Stroopwafeln',
    'Stroopwafels',
    'Stroopwafels',
    'Stroopwafels'
  ),
  ('', '', '', '', '', 'Ontbijtkoek'),
  ('', '', '', '', '', 'Filet americain'),
  (
    '',
    'Smoked sausage',
    'Räucherwurst',
    'Saucisse fumée',
    'Salchicha ahumada',
    'Rookworst'
  ),
  ('liquorice', 'Liquorice', 'Lakritz', 'Réglisse', 'Regaliz', 'Drop'),
  (
    '',
    'Croquettes',
    'Kroketten',
    'Croquettes',
    'Croquetas',
    'Kroketten/Bitterballen'
  ),
  ('', '', 'Maultaschen', '', '', ''),
  ('spatzle', 'Spätzle', 'Spätzle', 'Spätzle', 'Spätzle', 'Spätzle'),
  (
    'meatloaf',
    'Meatloaf',
    'Leberkäse',
    'Pain de viande',
    'Pastel de carne',
    'Gehaktbrood'
  ),
  (
    'apple_spritzer',
    'Apple spritzer',
    'Apfelschorle/Schorle',
    'Jus de pomme pétillant',
    'Zumo de manzana con gas',
    'Appelsap met bubbels'
  ),
  ('radler', 'Shandy', 'Radler', 'Panaché', 'Clara', 'Radler'),
  (
    'rice_pudding',
    'Rice pudding',
    'Milchreis',
    'Riz au lait',
    'Arroz con leche',
    'Rijstepap'
  ),
  ('', 'Comté', 'Comté', 'Comté', 'Comté', 'Comté'),
  ('', 'Reblochon', 'Reblochon', 'Reblochon', 'Reblochon', 'Reblochon'),
  (
    'apple_sauce',
    'Apple sauce',
    'Apfelmus',
    'Compote/Compote de pommes',
    'Compota de manzana',
    'Appelmoes'
  ),
  ('', 'Rillettes', 'Rillettes', 'Rillettes', 'Rillettes', 'Rillettes'),
  ('', '', '', '', 'Tomate frito', ''),
  ('', 'Manchego', 'Manchego', 'Manchego', 'Queso manchego', 'Manchego'),
  (
    'cooked_ham',
    'Cooked ham',
    'Kochschinken',
    'Jambon blanc',
    'Jamón york/Jamón cocido',
    'Gekookte ham'
  ),
  ('hake', 'Hake', 'Seehecht', 'Colin/Merlu', 'Merluza', 'Heek'),
  (
    '',
    'Spanish omelette',
    'Spanische Tortilla',
    'Tortilla espagnole',
    'Tortilla de patatas',
    'Spaanse tortilla'
  ),
  ('', 'Gazpacho', 'Gazpacho', 'Gaspacho', 'Gazpacho', 'Gazpacho'),
  ('', 'Black pudding', 'Blutwurst', 'Boudin noir', 'Morcilla', 'Bloedworst'),
  ('', 'Crumpets', '', '', '', ''),
  ('gravy', 'Gravy', 'Bratensoße', 'Jus de viande', 'Salsa de carne', 'Jus'),
  ('cider', 'Cider', 'Cider', 'Cidre', 'Sidra', 'Cider'),
  ('', 'Coleslaw', 'Krautsalat', 'Coleslaw', 'Ensalada de col', 'Koolsalade'),
  (
    '',
    'Tomato soup',
    'Tomatensuppe',
    'Soupe de tomates',
    'Sopa de tomate',
    'Tomatensoep'
  ),
  (
    'garlic_powder',
    'Garlic powder',
    'Knoblauchpulver',
    'Ail en poudre',
    'Ajo en polvo',
    'Knoflookpoeder'
  ),
  (
    'onion_powder',
    'Onion powder',
    'Zwiebelpulver',
    'Oignon en poudre',
    'Cebolla en polvo',
    'Uienpoeder'
  ),
  (
    'egg_white',
    'Egg whites',
    'Eiweiß',
    "Blancs d'œufs",
    'Claras de huevo',
    'Eiwit'
  ),
];
