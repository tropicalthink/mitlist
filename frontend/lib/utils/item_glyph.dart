import 'package:flutter/foundation.dart';

/// The picture for a grocery or household item: an emoji the phone already
/// has, chosen from the item's catalog id, else its words (in the app's five
/// languages), else its category. Nothing is downloaded or bundled: the
/// platform's own emoji font draws it, so the app grows by this table only.
///
/// Only emoji from Unicode Emoji 12.0 or older are used, which every phone
/// from Android 10 and iOS 13 draws.
@immutable
class ItemGlyph {
  const ItemGlyph(this.emoji, this.category);

  final String emoji;

  /// The catalog category the picture belongs to (`dairy`, `produce`, ...).
  final String category;

  @override
  bool operator ==(Object other) =>
      other is ItemGlyph && other.emoji == emoji && other.category == category;

  @override
  int get hashCode => Object.hash(emoji, category);

  @override
  String toString() => 'ItemGlyph($emoji, $category)';
}

/// How sure [itemGlyphFor] is: the item itself, or only its kind.
enum ItemGlyphMatch { item, category }

/// The picture for an item, or null when nothing fits (the caller shows a
/// quiet placeholder). [canonicalItemId] is a catalog slug ("whole-milk") or
/// a household id (a UUID, ignored here); [category] is the catalog's.
({ItemGlyph glyph, ItemGlyphMatch match})? itemGlyphFor({
  String? canonicalItemId,
  String name = '',
  String category = '',
}) {
  final index = _GlyphIndex.instance;
  final id = canonicalItemId;
  if (id != null && !_uuid.hasMatch(id)) {
    final found = index.phrase(id.replaceAll(RegExp(r'[-_]+'), ' '));
    if (found != null) return (glyph: found, match: ItemGlyphMatch.item);
  }
  final fromName = index.phrase(name);
  if (fromName != null) return (glyph: fromName, match: ItemGlyphMatch.item);
  final byCategory = _categoryGlyphs[foldItemWords(category)];
  if (byCategory != null) {
    return (glyph: byCategory, match: ItemGlyphMatch.category);
  }
  return null;
}

final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false);

/// Lower case, accents folded (`ä` to `a`, `ß` to `ss`), amounts and
/// punctuation dropped, single spaces.
String foldItemWords(String text) {
  final buffer = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_fold[char] ?? char);
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'[^a-z\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

const _fold = {
  'ä': 'a', 'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', //
  'ö': 'o', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', //
  'ü': 'u', 'ù': 'u', 'ú': 'u', 'û': 'u', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', //
  'ñ': 'n', 'ç': 'c', 'ß': 'ss', 'œ': 'oe', 'æ': 'ae', "'": ' ',
};

class _GlyphIndex {
  _GlyphIndex._() {
    for (final entry in _glyphWords) {
      for (final word in entry.words) {
        final folded = foldItemWords(word);
        if (folded.contains(' ')) {
          _phrases[folded] = entry.glyph;
        } else {
          _words[folded] = entry.glyph;
        }
      }
    }
    _suffixes = _words.keys.where((w) => w.length >= 4).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
  }

  static final instance = _GlyphIndex._();

  final Map<String, ItemGlyph> _phrases = {};
  final Map<String, ItemGlyph> _words = {};
  late final List<String> _suffixes;

  ItemGlyph? phrase(String text) {
    final folded = foldItemWords(text);
    if (folded.isEmpty) return null;
    final whole =
        _phrases[folded] ?? (folded.contains(' ') ? null : _word(folded));
    if (whole != null) return whole;
    final tokens = folded.split(' ');
    // Names inside longer ones ("organic peanut butter", "Thé glacé pêche"),
    // in the plural too ("patates douces").
    for (final size in const [3, 2]) {
      for (var i = tokens.length - size; i >= 0; i--) {
        final found = _phraseOf(tokens.sublist(i, i + size));
        if (found != null) return found;
      }
    }
    // The last word names the thing in English, German and Dutch ("whole
    // milk", "Bio Milch"); French and Spanish name it first, often joined by
    // "de" ("jus de pomme", "fideos de huevo"): the words before the join
    // come first. A word that says which kind of another thing ("Tomates
    // cherry") counts only when nothing else does.
    final join = tokens.indexWhere(_joins.contains, 1);
    final order = join < 0
        ? tokens.reversed
        : [
            ...tokens.sublist(0, join).reversed,
            ...tokens.sublist(join).reversed
          ];
    for (final kinds in const [false, true]) {
      for (final token in order) {
        if (_stop.contains(token) || _kinds.contains(token) != kinds) continue;
        final found = _word(token);
        if (found != null) return found;
      }
    }
    return null;
  }

  ItemGlyph? _phraseOf(List<String> words) {
    var keys = const [''];
    for (final word in words) {
      final forms = {
        word,
        for (final end in const ['s', 'es', 'en'])
          if (word.length > end.length + 2 && word.endsWith(end))
            word.substring(0, word.length - end.length),
      };
      keys = [
        for (final key in keys)
          for (final form in forms) key.isEmpty ? form : '$key $form',
      ];
    }
    for (final key in keys) {
      final found = _phrases[key];
      if (found != null) return found;
    }
    return null;
  }

  ItemGlyph? _word(String token) {
    final exact = _words[token] ?? _phrases[token];
    if (exact != null) return exact;
    for (final plural in const ['es', 's', 'n', 'en']) {
      if (token.length > plural.length + 2 && token.endsWith(plural)) {
        final singular =
            _words[token.substring(0, token.length - plural.length)];
        if (singular != null) return singular;
      }
    }
    // German joins words ("Vollmilch", "Bioeier"): the end names the thing.
    if (token.length >= 6) {
      for (final suffix in _suffixes) {
        if (token.length > suffix.length && token.endsWith(suffix)) {
          return _words[suffix];
        }
      }
    }
    return null;
  }
}

/// Words that join a thing to what it is made of or with, in French and
/// Spanish ("jus de pomme", "nouilles aux œufs", "leche con chocolate").
const _joins = {'de', 'd', 'du', 'des', 'del', 'a', 'al', 'au', 'aux', 'con'};

/// Fruit that also names a kind of tomato.
const _kinds = {'cherry', 'cerise', 'cerises', 'cereza', 'cerezas', 'kirsch'};

const _stop = {
  'de',
  'du',
  'des',
  'la',
  'le',
  'les',
  'el',
  'los',
  'las',
  'con',
  'van',
  'het',
  'een',
  'and',
  'und',
  'en',
  'et',
  'y',
  'of',
  'with',
  'mit',
  'bio',
  'organic',
  'fresh',
  'frisch',
  'frais',
  'fresco',
  'vers',
  'a',
  'al',
  'au',
};

class _Words {
  const _Words(this.glyph, this.words);
  final ItemGlyph glyph;
  final List<String> words;
}

const _categoryGlyphs = <String, ItemGlyph>{
  'produce': ItemGlyph('🥬', 'produce'),
  'dairy': ItemGlyph('🥛', 'dairy'),
  'meat': ItemGlyph('🥩', 'meat'),
  'fish': ItemGlyph('🐟', 'fish'),
  'bakery': ItemGlyph('🥖', 'bakery'),
  'frozen': ItemGlyph('🧊', 'frozen'),
  'beverages': ItemGlyph('🥤', 'beverages'),
  'snacks': ItemGlyph('🍿', 'snacks'),
  'pantry': ItemGlyph('🥫', 'pantry'),
  'spreads': ItemGlyph('🍯', 'spreads'),
  'international': ItemGlyph('🥢', 'international'),
  'health': ItemGlyph('💊', 'health'),
  'personal care': ItemGlyph('🧴', 'personal care'),
  'household': ItemGlyph('🧽', 'household'),
  'baby': ItemGlyph('🍼', 'baby'),
  'pet': ItemGlyph('🐾', 'pet'),
  'flowers': ItemGlyph('💐', 'flowers'),
};

// Words per picture: English (also the catalog's slugs), German, Dutch,
// French, Spanish. Accents are folded before matching.
const _glyphWords = <_Words>[
  // Dairy and eggs
  _Words(ItemGlyph('🥛', 'dairy'), [
    'milk',
    'milch',
    'melk',
    'lait',
    'leche',
    'lait chocolate',
    'buttermilk',
    'buttermilch',
    'karnemelk',
    'oat milk',
    'hafermilch',
    'havermelk',
    // Plant drinks are sold as drinks, poured as milk.
    'oat drink',
    'haferdrink',
    'sojadrink',
    'mandeldrink',
    'reisdrink',
    'kokosdrink',
    'haverdrank',
    'sojadrank',
    'amandeldrank',
    'rijstdrank',
    'kokosdrank',
    'bebida de avena',
    'bebida de soja',
    'bebida de almendras',
    'bebida de arroz',
    'cream',
    'sahne',
    'schlagsahne',
    'room',
    'slagroom',
    'creme',
    'nata',
    'kefir',
    'quark',
    'kwark'
  ]),
  _Words(ItemGlyph('🧀', 'dairy'), [
    'cheese',
    'kase',
    'kaas',
    'fromage',
    'queso',
    'cheddar',
    'gouda',
    'mozzarella',
    'parmesan',
    'feta',
    'brie',
    'camembert',
    'emmental',
    'emmentaler',
    'gruyere',
    'mascarpone',
    'ricotta',
    'halloumi',
    'parmigiano',
    'pecorino',
    'queso crema'
  ]),
  _Words(ItemGlyph('🥚', 'dairy'), [
    'egg',
    'eggs',
    'ei',
    'eier',
    'eieren',
    'oeuf',
    'oeufs',
    'huevo',
    'huevos'
  ]),
  _Words(ItemGlyph('🧈', 'dairy'), [
    'butter',
    'boter',
    'beurre',
    'mantequilla',
    'margarine',
    'margarina',
    'ghee'
  ]),
  // A yoghurt is a bowl, not a cone: the soft-serve picture read as ice
  // cream on every list.
  _Words(ItemGlyph('🥣', 'dairy'),
      ['yogurt', 'yoghurt', 'joghurt', 'yaourt', 'yogur', 'skyr']),
  _Words(ItemGlyph('🍮', 'dairy'), ['pudding', 'vla', 'custard', 'flan']),
  _Words(ItemGlyph('🍨', 'frozen'), [
    'ice cream',
    'eis',
    'speiseeis',
    'ijs',
    'glace',
    'helado',
    'gelato',
    'sorbet'
  ]),
  // Bakery
  _Words(ItemGlyph('🍞', 'bakery'), [
    'bread',
    'brot',
    'brood',
    'pain',
    'pan',
    'toast',
    'toastbrot',
    'loaf',
    'sandwich bread',
    'vollkornbrot',
    'roggenbrot'
  ]),
  _Words(ItemGlyph('🥖', 'bakery'),
      ['baguette', 'stokbrood', 'barra', 'ciabatta']),
  _Words(ItemGlyph('🥐', 'bakery'),
      ['croissant', 'croissants', 'gipfeli', 'hornchen', 'pastry', 'gebak']),
  _Words(ItemGlyph('🥯', 'bakery'), [
    'bagel',
    'bagels',
    'roll',
    'rolls',
    'bun',
    'buns',
    'brotchen',
    'semmel',
    'semmeln',
    'broodje',
    'broodjes',
    'petit pain',
    'panecillo',
    'wrap',
    'wraps'
  ]),
  _Words(ItemGlyph('🥨', 'bakery'),
      ['pretzel', 'pretzels', 'brezel', 'brezeln', 'breze', 'krakeling']),
  _Words(ItemGlyph('🥞', 'pantry'), [
    'pancake',
    'pancakes',
    'pfannkuchen',
    'pannenkoek',
    'pannenkoeken',
    'crepe',
    'crepes',
    'tortitas'
  ]),
  _Words(ItemGlyph('🧇', 'frozen'), [
    'waffle',
    'waffles',
    'waffel',
    'waffeln',
    'wafel',
    'wafels',
    'gaufre',
    'gaufres',
    'gofre'
  ]),
  _Words(ItemGlyph('🍰', 'bakery'), [
    'cake',
    'kuchen',
    'torte',
    'taart',
    'gateau',
    'tarta',
    'pastel',
    'cheesecake'
  ]),
  _Words(ItemGlyph('🧁', 'bakery'),
      ['muffin', 'muffins', 'cupcake', 'cupcakes', 'magdalenas']),
  _Words(ItemGlyph('🥧', 'bakery'), ['pie', 'quiche', 'tart']),
  _Words(ItemGlyph('🍩', 'bakery'), [
    'donut',
    'donuts',
    'doughnut',
    'doughnuts',
    'krapfen',
    'berliner',
    'beignet',
    'rosquilla'
  ]),
  // Fruit
  _Words(ItemGlyph('🍎', 'produce'), [
    'apple',
    'apples',
    'apfel',
    'appel',
    'appels',
    'pomme',
    'pommes',
    'manzana',
    'manzanas'
  ]),
  _Words(ItemGlyph('🍐', 'produce'), [
    'pear',
    'pears',
    'birne',
    'birnen',
    'peer',
    'peren',
    'poire',
    'poires',
    'pera',
    'peras'
  ]),
  _Words(ItemGlyph('🍊', 'produce'), [
    'orange',
    'oranges',
    'orangen',
    'sinaasappel',
    'sinaasappels',
    'naranja',
    'naranjas',
    'mandarin',
    'mandarine',
    'mandarinen',
    'clementine',
    'clementines',
    'clementinen',
    'mandarina'
  ]),
  _Words(ItemGlyph('🍋', 'produce'), [
    'lemon',
    'lemons',
    'zitrone',
    'zitronen',
    'citroen',
    'citroenen',
    'citron',
    'citrons',
    'limon',
    'limones',
    'lime',
    'limes',
    'limette',
    'limetten',
    'limoen',
    'lima'
  ]),
  _Words(ItemGlyph('🍌', 'produce'), [
    'banana',
    'bananas',
    'banane',
    'bananen',
    'banaan',
    'platano',
    'platanos'
  ]),
  _Words(ItemGlyph('🍉', 'produce'),
      ['watermelon', 'wassermelone', 'watermeloen', 'pasteque', 'sandia']),
  _Words(ItemGlyph('🍈', 'produce'),
      ['melon', 'melone', 'meloen', 'honeydew', 'cantaloupe']),
  _Words(ItemGlyph('🍇', 'produce'), [
    'grape',
    'grapes',
    'traube',
    'trauben',
    'weintrauben',
    'druif',
    'druiven',
    'raisin',
    'raisins',
    'uva',
    'uvas',
    'blueberry',
    'blueberries',
    'heidelbeeren',
    'blaubeeren',
    'bosbessen',
    'myrtilles',
    'arandanos'
  ]),
  _Words(ItemGlyph('🍓', 'produce'), [
    'strawberry',
    'strawberries',
    'erdbeere',
    'erdbeeren',
    'aardbei',
    'aardbeien',
    'fraise',
    'fraises',
    'fresa',
    'fresas',
    'raspberry',
    'raspberries',
    'himbeeren',
    'frambozen',
    'framboises',
    'frambuesas',
    'berries',
    'beeren'
  ]),
  _Words(ItemGlyph('🍒', 'produce'), [
    'cherry',
    'cherries',
    'kirsche',
    'kirschen',
    'kers',
    'kersen',
    'cerise',
    'cerises',
    'cereza',
    'cerezas'
  ]),
  _Words(ItemGlyph('🍑', 'produce'), [
    'peach',
    'peaches',
    'pfirsich',
    'pfirsiche',
    'perzik',
    'perziken',
    'peche',
    'peches',
    'melocoton',
    'nectarine',
    'nectarines',
    'nektarine',
    'nektarinen',
    'apricot',
    'apricots',
    'aprikose',
    'aprikosen',
    'abrikoos',
    'abricot',
    'albaricoque',
    'plum',
    'plums',
    'pflaume',
    'pflaumen',
    'pruim',
    'prune',
    'ciruela'
  ]),
  _Words(ItemGlyph('🥭', 'produce'), ['mango', 'mangos', 'mangoes', 'mangue']),
  _Words(ItemGlyph('🍍', 'produce'), ['pineapple', 'ananas', 'pina']),
  _Words(ItemGlyph('🥥', 'produce'),
      ['coconut', 'kokosnuss', 'kokos', 'kokosnoot', 'noix de coco', 'coco']),
  _Words(ItemGlyph('🥝', 'produce'), ['kiwi', 'kiwis']),
  // Vegetables
  _Words(ItemGlyph('🍅', 'produce'), [
    'tomato',
    'tomatoes',
    'tomate',
    'tomaten',
    'tomaat',
    'tomates',
    'tomaatjes',
    'cherry tomatoes'
  ]),
  _Words(ItemGlyph('🫒', 'produce'), [
    'olive',
    'olives',
    'oliven',
    'olijf',
    'olijven',
    'oliva',
    'olivas',
    'aceituna',
    'aceitunas',
    'olive oil',
    'olivenol',
    'olijfolie',
    'huile d olive',
    'aceite de oliva'
  ]),
  _Words(ItemGlyph('🍆', 'produce'),
      ['eggplant', 'aubergine', 'aubergines', 'berenjena']),
  _Words(ItemGlyph('🥑', 'produce'),
      ['avocado', 'avocados', 'avocat', 'aguacate', 'aguacates']),
  _Words(ItemGlyph('🥦', 'produce'), [
    'broccoli',
    'brokkoli',
    'brocoli',
    'cauliflower',
    'blumenkohl',
    'bloemkool',
    'chou fleur',
    'coliflor'
  ]),
  _Words(ItemGlyph('🥬', 'produce'), [
    'lettuce',
    'salad',
    'salat',
    'kopfsalat',
    'sla',
    'salade',
    'lechuga',
    'ensalada',
    'spinach',
    'spinat',
    'spinazie',
    'epinards',
    'espinacas',
    'kale',
    'grunkohl',
    'boerenkool',
    'cabbage',
    'kohl',
    'kool',
    'chou',
    'col',
    'rucola',
    'arugula',
    'rocket',
    'roquette',
    'leek',
    'lauch',
    'porree',
    'prei',
    'poireau',
    'puerro',
    'chard',
    'mangold',
    'bok choy',
    'pak choi'
  ]),
  _Words(ItemGlyph('🥒', 'produce'), [
    'cucumber',
    'cucumbers',
    'gurke',
    'gurken',
    'salatgurke',
    'komkommer',
    'concombre',
    'pepino',
    'pepinos',
    'zucchini',
    'courgette',
    'courgettes',
    'calabacin',
    'pickles',
    'gewurzgurken',
    'augurken',
    'cornichons'
  ]),
  _Words(ItemGlyph('🌶️', 'produce'), [
    'chili',
    'chilli',
    'chilis',
    'chillies',
    'pepper',
    'peppers',
    'paprika',
    'bell pepper',
    'peperoni',
    'jalapeno',
    'jalapenos',
    'piment',
    'poivron',
    'poivrons',
    'pimiento',
    'pimientos',
    'guindilla'
  ]),
  _Words(ItemGlyph('🌽', 'produce'),
      ['corn', 'sweetcorn', 'mais', 'maiskolben', 'elote', 'maiz']),
  _Words(ItemGlyph('🥕', 'produce'), [
    'carrot',
    'carrots',
    'karotte',
    'karotten',
    'mohre',
    'mohren',
    'wortel',
    'wortels',
    'wortelen',
    'carotte',
    'carottes',
    'zanahoria',
    'zanahorias'
  ]),
  _Words(ItemGlyph('🧄', 'produce'),
      ['garlic', 'knoblauch', 'knoflook', 'ail', 'ajo', 'ajos']),
  _Words(ItemGlyph('🧅', 'produce'), [
    'onion',
    'onions',
    'zwiebel',
    'zwiebeln',
    'ui',
    'uien',
    'oignon',
    'oignons',
    'cebolla',
    'cebollas',
    'shallot',
    'shallots',
    'schalotte',
    'schalotten',
    'sjalot',
    'echalote',
    'chalota',
    'spring onions',
    'scallions',
    'fruhlingszwiebeln',
    'lente uitjes'
  ]),
  _Words(ItemGlyph('🥔', 'produce'), [
    'potato',
    'potatoes',
    'kartoffel',
    'kartoffeln',
    'erdapfel',
    'aardappel',
    'aardappelen',
    'aardappels',
    'pomme de terre',
    'pommes de terre',
    'patata',
    'patatas',
    'papas'
  ]),
  _Words(ItemGlyph('🍠', 'produce'), [
    'sweet potato',
    'sweet potatoes',
    'susskartoffel',
    'susskartoffeln',
    'zoete aardappel',
    'patate douce',
    'boniato',
    'batata',
    'camote'
  ]),
  _Words(ItemGlyph('🍄', 'produce'), [
    'mushroom',
    'mushrooms',
    'pilz',
    'pilze',
    'champignon',
    'champignons',
    'paddenstoel',
    'paddenstoelen',
    'champinon',
    'champinones',
    'setas'
  ]),
  _Words(ItemGlyph('🌿', 'produce'), [
    'herbs',
    'krauter',
    'kruiden',
    'herbes',
    'hierbas',
    'basil',
    'basilikum',
    'basilicum',
    'basilic',
    'albahaca',
    'parsley',
    'petersilie',
    'peterselie',
    'persil',
    'perejil',
    'mint',
    'minze',
    'munt',
    'menthe',
    'menta',
    'coriander',
    'cilantro',
    'koriander',
    'dill',
    'dille',
    'aneth',
    'eneldo',
    'rosemary',
    'rosmarin',
    'rozemarijn',
    'romarin',
    'romero',
    'thyme',
    'thymian',
    'tijm',
    'thym',
    'tomillo',
    'chives',
    'schnittlauch',
    'bieslook',
    'ciboulette',
    'cebollino'
  ]),
  _Words(ItemGlyph('🥜', 'snacks'), [
    'peanut',
    'peanuts',
    'erdnuss',
    'erdnusse',
    'pinda',
    'pindas',
    'cacahuete',
    'cacahuetes',
    'peanut butter',
    'erdnussbutter',
    'pindakaas',
    'beurre de cacahuete',
    'beurre d arachide',
    'crema de cacahuete',
    'mantequilla de cacahuete',
    'mantequilla de mani',
    'crema de mani',
    'mani',
    'nuts',
    'nusse',
    'noten',
    'noix',
    'nueces',
    'almonds',
    'mandeln',
    'amandelen',
    'amandes',
    'almendras',
    'cashews',
    'walnuts',
    'walnusse',
    'walnoten'
  ]),
  _Words(ItemGlyph('🌰', 'snacks'), [
    'chestnut',
    'chestnuts',
    'maronen',
    'kastanien',
    'kastanjes',
    'marrons',
    'castanas',
    'hazelnuts',
    'haselnusse',
    'hazelnoten',
    'noisettes',
    'avellanas'
  ]),
  // Pantry
  _Words(ItemGlyph('🍝', 'pantry'), [
    'pasta',
    'nudeln',
    'spaghetti',
    'penne',
    'fusilli',
    'macaroni',
    'makkaroni',
    'lasagne',
    'lasagna',
    'tagliatelle',
    'pates',
    'fideos',
    'noodles',
    'noedels',
    'nouilles',
    'espagueti',
    'espaguetis'
  ]),
  _Words(ItemGlyph('🍚', 'pantry'),
      ['rice', 'reis', 'rijst', 'riz', 'arroz', 'basmati', 'risotto']),
  _Words(ItemGlyph('🍜', 'international'),
      ['ramen', 'instant noodles', 'mie', 'udon', 'soba', 'pho']),
  _Words(ItemGlyph('🥣', 'pantry'), [
    'cereal',
    'cereals',
    'cornflakes',
    'muesli',
    'musli',
    'granola',
    'oats',
    'porridge',
    'haferflocken',
    'havermout',
    'flocons d avoine',
    'avena',
    'cereales',
    'ontbijtgranen'
  ]),
  _Words(ItemGlyph('🍲', 'pantry'), [
    'soup',
    'suppe',
    'soep',
    'soupe',
    'sopa',
    'stew',
    'eintopf',
    'broth',
    'bruhe',
    'bouillon',
    'caldo',
    'stock'
  ]),
  _Words(ItemGlyph('🥫', 'pantry'), [
    'canned',
    'can',
    'cans',
    'dose',
    'dosen',
    'blik',
    'conserve',
    'conserves',
    'lata',
    'latas',
    'beans',
    'bohnen',
    'bonen',
    'haricots',
    'frijoles',
    'alubias',
    'judias',
    'chickpeas',
    'kichererbsen',
    'kikkererwten',
    'pois chiches',
    'garbanzos',
    'lentils',
    'linsen',
    'linzen',
    'lentilles',
    'lentejas',
    'tomato paste',
    'passata',
    'tomatenmark'
  ]),
  _Words(ItemGlyph('🧂', 'pantry'), [
    'salt',
    'salz',
    'zout',
    'sel',
    'sal',
    'spices',
    'gewurze',
    'epices',
    'especias',
    'black pepper',
    'pfeffer',
    'peper',
    'poivre',
    'pimienta'
  ]),
  _Words(ItemGlyph('🍯', 'spreads'), [
    'honey',
    'honig',
    'honing',
    'miel',
    'jam',
    'marmelade',
    'konfiture',
    'confiture',
    'mermelada',
    'aardbeienjam',
    'nutella',
    'syrup',
    'sirup',
    'siroop',
    'sirop',
    'sirope',
    'maple syrup'
  ]),
  _Words(ItemGlyph('🌾', 'pantry'), [
    'flour',
    'mehl',
    'bloem',
    'meel',
    'farine',
    'harina',
    'baking powder',
    'backpulver',
    'bakpoeder',
    'yeast',
    'hefe',
    'gist',
    'levure',
    'levadura'
  ]),
  _Words(ItemGlyph('🍫', 'snacks'), [
    'chocolate',
    'schokolade',
    'chocolade',
    'chocolat',
    'cocoa',
    'kakao',
    'cacao'
  ]),
  _Words(ItemGlyph('🍪', 'snacks'), [
    'cookie',
    'cookies',
    'biscuit',
    'biscuits',
    'kekse',
    'keks',
    'koekjes',
    'koek',
    'galletas',
    'crackers',
    'cracker'
  ]),
  _Words(ItemGlyph('🍬', 'snacks'), [
    'candy',
    'sweets',
    'bonbons',
    'sussigkeiten',
    'gummibarchen',
    'snoep',
    'drop',
    'bonbon',
    'caramelos',
    'chuches',
    'gum',
    'kaugummi',
    'kauwgom'
  ]),
  _Words(ItemGlyph('🍿', 'snacks'),
      ['popcorn', 'chips', 'crisps', 'snacks', 'palomitas', 'patatas fritas']),
  // Meat and fish
  _Words(ItemGlyph('🍗', 'meat'), [
    'chicken',
    'hahnchen',
    'huhn',
    'hahnchenbrust',
    'kip',
    'kipfilet',
    'poulet',
    'pollo',
    'turkey',
    'pute',
    'putenbrust',
    'kalkoen',
    'dinde',
    'pavo',
    'drumsticks',
    'wings'
  ]),
  _Words(ItemGlyph('🥩', 'meat'), [
    'beef',
    'rind',
    'rindfleisch',
    'rundvlees',
    'boeuf',
    'ternera',
    'steak',
    'steaks',
    'meat',
    'fleisch',
    'vlees',
    'viande',
    'carne',
    'pork',
    'schwein',
    'schweinefleisch',
    'varkensvlees',
    'porc',
    'cerdo',
    'lamb',
    'lamm',
    'lam',
    'agneau',
    'cordero',
    'mince',
    'minced meat',
    'ground beef',
    'hackfleisch',
    'hack',
    'gehakt',
    'viande hachee',
    'carne picada',
    'schnitzel'
  ]),
  _Words(ItemGlyph('🥓', 'meat'), [
    'bacon',
    'speck',
    'spek',
    'lard',
    'lardons',
    'tocino',
    'beicon',
    'pancetta'
  ]),
  _Words(ItemGlyph('🍖', 'meat'), [
    'ham',
    'schinken',
    'jamon',
    'jambon',
    'salami',
    'chorizo',
    'cold cuts',
    'aufschnitt',
    'beleg',
    'vleeswaren',
    'charcuterie',
    'embutidos',
    'ribs',
    'spareribs'
  ]),
  _Words(ItemGlyph('🌭', 'meat'), [
    'sausage',
    'sausages',
    'wurst',
    'wurstchen',
    'bratwurst',
    'worst',
    'worstjes',
    'saucisse',
    'saucisses',
    'salchicha',
    'salchichas',
    'hot dog',
    'hot dogs',
    'frankfurter'
  ]),
  _Words(ItemGlyph('🍔', 'meat'),
      ['burger', 'burgers', 'hamburger', 'hamburgers', 'patties']),
  _Words(ItemGlyph('🐟', 'fish'), [
    'fish',
    'fisch',
    'vis',
    'poisson',
    'pescado',
    'salmon',
    'lachs',
    'zalm',
    'saumon',
    'tuna',
    'thunfisch',
    'tonijn',
    'thon',
    'atun',
    'cod',
    'kabeljau',
    'kabeljauw',
    'cabillaud',
    'bacalao',
    'trout',
    'forelle',
    'forel',
    'truite',
    'trucha',
    'herring',
    'hering',
    'haring',
    'sardines',
    'sardinen',
    'sardientjes',
    'sardinas',
    'fish fingers',
    'fischstabchen',
    'vissticks'
  ]),
  _Words(ItemGlyph('🦐', 'fish'), [
    'shrimp',
    'shrimps',
    'prawns',
    'garnelen',
    'krabben',
    'garnalen',
    'crevettes',
    'gambas',
    'langostinos'
  ]),
  _Words(ItemGlyph('🦑', 'fish'), [
    'squid',
    'calamari',
    'tintenfisch',
    'inktvis',
    'calamar',
    'calamares',
    'octopus',
    'pulpo'
  ]),
  _Words(
      ItemGlyph('🦀', 'fish'), ['crab', 'krabbe', 'krab', 'crabe', 'cangrejo']),
  _Words(ItemGlyph('🦪', 'fish'), [
    'oysters',
    'austern',
    'oesters',
    'huitres',
    'ostras',
    'mussels',
    'muscheln',
    'mosselen',
    'moules',
    'mejillones',
    'clams'
  ]),
  _Words(ItemGlyph('🍣', 'international'), ['sushi', 'nori', 'wasabi']),
  // International and ready meals
  _Words(ItemGlyph('🌮', 'international'),
      ['tacos', 'taco', 'taco shells', 'nachos', 'salsa', 'guacamole']),
  _Words(ItemGlyph('🌯', 'international'),
      ['tortilla', 'tortillas', 'burrito', 'burritos', 'fajitas']),
  _Words(ItemGlyph('🥙', 'international'),
      ['pita', 'pitas', 'falafel', 'hummus', 'kebab', 'doner', 'gyros']),
  _Words(ItemGlyph('🥟', 'international'), [
    'dumplings',
    'gyoza',
    'ravioli',
    'tortellini',
    'maultaschen',
    'pierogi'
  ]),
  _Words(ItemGlyph('🍛', 'international'),
      ['curry', 'curry paste', 'currypaste', 'masala']),
  _Words(ItemGlyph('🥢', 'international'), [
    'soy sauce',
    'sojasauce',
    'sojasaus',
    'sauce soja',
    'salsa de soja',
    'tofu',
    'miso',
    'sriracha',
    'coconut milk',
    'kokosmilch',
    'kokosnussmilch',
    'kokosmelk',
    'lait de coco',
    'leche de coco'
  ]),
  _Words(ItemGlyph('🍕', 'frozen'),
      ['pizza', 'pizzas', 'tiefkuhlpizza', 'diepvriespizza']),
  _Words(ItemGlyph('🍟', 'frozen'), [
    'fries',
    'french fries',
    'pommes frites',
    'frites',
    'friet',
    'patatas fritas congeladas'
  ]),
  _Words(ItemGlyph('🥪', 'bakery'),
      ['sandwich', 'sandwiches', 'bocadillo', 'tosti']),
  _Words(ItemGlyph('🥗', 'produce'),
      ['salad mix', 'salatmischung', 'slamix', 'mesclun']),
  _Words(ItemGlyph('🍅', 'pantry'), [
    'ketchup',
    'tomato sauce',
    'tomatensauce',
    'tomatensaus',
    'sauce tomate',
    'salsa de tomate',
    'tomate frito'
  ]),
  _Words(ItemGlyph('🥫', 'pantry'), [
    'mustard',
    'senf',
    'mosterd',
    'moutarde',
    'mostaza',
    'mayonnaise',
    'mayo',
    'mayonesa',
    'sauce',
    'sosse',
    'saus',
    'dressing',
    'pesto'
  ]),
  // Drinks
  _Words(ItemGlyph('☕', 'beverages'), [
    'coffee',
    'kaffee',
    'koffie',
    'cafe',
    'espresso',
    'coffee beans',
    'kaffeebohnen',
    'koffiebonen'
  ]),
  _Words(ItemGlyph('🍵', 'beverages'),
      ['tea', 'tee', 'thee', 'green tea', 'gruner tee', 'chai', 'infusion']),
  _Words(ItemGlyph('🧃', 'beverages'), [
    'juice',
    'saft',
    'sap',
    'jus',
    'zumo',
    'orange juice',
    'orangensaft',
    'sinaasappelsap',
    'jus d orange',
    'zumo de naranja',
    'apfelsaft',
    'appelsap',
    'citroensap',
    'smoothie'
  ]),
  _Words(ItemGlyph('🥤', 'beverages'), [
    'soda',
    'cola',
    'coke',
    'lemonade',
    'limonade',
    'limo',
    'limonada',
    'refresco',
    'fanta',
    'sprite',
    'energy drink',
    'iced tea',
    'ice tea',
    'eistee',
    'ijsthee',
    'the glace',
    'te helado'
  ]),
  _Words(ItemGlyph('💧', 'beverages'), [
    'water',
    'wasser',
    'eau',
    'agua',
    'sparkling water',
    'mineralwasser',
    'sprudel',
    'spa',
    'bruiswater',
    'mineraalwater'
  ]),
  _Words(ItemGlyph('🍺', 'beverages'), [
    'beer',
    'bier',
    'biere',
    'cerveza',
    'lager',
    'pils',
    'ale',
    'ipa',
    'radler',
    'weissbier',
    'weizen'
  ]),
  _Words(ItemGlyph('🍷', 'beverages'), [
    'wine',
    'wein',
    'wijn',
    'vin',
    'vino',
    'red wine',
    'rotwein',
    'rode wijn',
    'vin rouge',
    'vino tinto',
    'white wine',
    'weisswein',
    'witte wijn',
    'vin blanc',
    'vino blanco',
    'rose'
  ]),
  _Words(ItemGlyph('🍾', 'beverages'),
      ['champagne', 'sekt', 'prosecco', 'cava', 'cremant']),
  _Words(ItemGlyph('🥃', 'beverages'), [
    'whisky',
    'whiskey',
    'vodka',
    'wodka',
    'gin',
    'rum',
    'ron',
    'tequila',
    'schnaps',
    'liquor',
    'likor'
  ]),
  _Words(ItemGlyph('🧊', 'frozen'), [
    'ice',
    'ice cubes',
    'eiswurfel',
    'ijsblokjes',
    'glacons',
    'hielo',
    'frozen',
    'tiefkuhl',
    'diepvries',
    'surgeles',
    'congelados',
    'frozen peas',
    'erbsen',
    'erwten',
    'petits pois',
    'guisantes',
    'peas'
  ]),
  // Household and personal care
  _Words(ItemGlyph('🧻', 'household'), [
    'toilet paper',
    'toilettenpapier',
    'klopapier',
    'wc papier',
    'toiletpapier',
    'wc rolle',
    'papier toilette',
    'papel higienico',
    'kitchen roll',
    'paper towels',
    'kuchenrolle',
    'keukenrol',
    'essuie tout',
    'papel de cocina',
    'tissues',
    'taschentucher',
    'tempos',
    'zakdoekjes',
    'mouchoirs',
    'panuelos',
    'napkins',
    'servietten',
    'servetten',
    'serviettes',
    'servilletas'
  ]),
  _Words(ItemGlyph('🧼', 'personal care'), [
    'soap',
    'seife',
    'zeep',
    'savon',
    'jabon',
    'hand soap',
    'handseife',
    'handzeep',
    'shower gel',
    'duschgel',
    'douchegel',
    'gel douche',
    'gel de ducha'
  ]),
  _Words(ItemGlyph('🧴', 'personal care'), [
    'shampoo',
    'conditioner',
    'spulung',
    'lotion',
    'body lotion',
    'sunscreen',
    'sonnencreme',
    'zonnebrand',
    'creme solaire',
    'protector solar',
    'deodorant',
    'deo',
    'desodorante',
    'toothpaste',
    'zahnpasta',
    'tandpasta',
    'dentifrice',
    'pasta de dientes',
    'dentifrico',
    'mouthwash',
    'mundwasser',
    'mondwater'
  ]),
  _Words(ItemGlyph('🧽', 'household'), [
    'sponge',
    'sponges',
    'schwamm',
    'schwamme',
    'spons',
    'sponzen',
    'eponge',
    'eponges',
    'esponja',
    'esponjas',
    'dish soap',
    'spulmittel',
    'afwasmiddel',
    'liquide vaisselle',
    'lavavajillas',
    'cleaner',
    'reiniger',
    'schoonmaakmiddel',
    'nettoyant',
    'limpiador',
    'dishwasher tabs',
    'spulmaschinentabs',
    'vaatwastabletten',
    'tablettes lave vaisselle'
  ]),
  _Words(ItemGlyph('🧺', 'household'), [
    'laundry detergent',
    'detergent',
    'waschmittel',
    'wasmiddel',
    'lessive',
    'detergente',
    'fabric softener',
    'weichspuler',
    'wasverzachter',
    'adoucissant',
    'suavizante'
  ]),
  _Words(ItemGlyph('🧹', 'household'),
      ['broom', 'besen', 'bezem', 'balai', 'escoba']),
  _Words(ItemGlyph('🗑️', 'household'), [
    'bin bags',
    'trash bags',
    'garbage bags',
    'mullbeutel',
    'mullsacke',
    'vuilniszakken',
    'sacs poubelle',
    'bolsas de basura'
  ]),
  _Words(ItemGlyph('🔋', 'household'),
      ['batteries', 'battery', 'batterien', 'batterijen', 'piles', 'pilas']),
  _Words(ItemGlyph('💡', 'household'), [
    'light bulb',
    'lightbulb',
    'bulbs',
    'gluhbirne',
    'leuchtmittel',
    'lamp',
    'gloeilamp',
    'ampoule',
    'bombilla'
  ]),
  _Words(ItemGlyph('🕯️', 'household'), [
    'candles',
    'candle',
    'kerzen',
    'kerze',
    'kaarsen',
    'bougies',
    'velas',
    'tealights',
    'teelichter'
  ]),
  _Words(ItemGlyph('🧷', 'household'), [
    'foil',
    'aluminium foil',
    'aluminum foil',
    'alufolie',
    'aluminiumfolie',
    'papier aluminium',
    'papel de aluminio',
    'cling film',
    'frischhaltefolie',
    'vershoudfolie',
    'film alimentaire',
    'baking paper',
    'backpapier',
    'bakpapier',
    'papier cuisson',
    'papel de horno',
    'freezer bags',
    'gefrierbeutel',
    'diepvrieszakjes'
  ]),
  _Words(ItemGlyph('💊', 'health'), [
    'medicine',
    'pills',
    'tabletten',
    'ibuprofen',
    'paracetamol',
    'aspirin',
    'aspirine',
    'vitamins',
    'vitamine',
    'vitaminen',
    'vitaminas',
    'medikamente',
    'medicijnen',
    'medicaments',
    'medicamentos'
  ]),
  _Words(ItemGlyph('🩹', 'health'), [
    'plasters',
    'band aids',
    'bandaids',
    'pflaster',
    'pleisters',
    'pansements',
    'tiritas'
  ]),
  _Words(ItemGlyph('🍼', 'baby'), [
    'baby food',
    'babynahrung',
    'babyvoeding',
    'formula',
    'milchpulver',
    'flesvoeding',
    'lait infantile',
    'leche infantil',
    'diapers',
    'nappies',
    'windeln',
    'luiers',
    'couches',
    'panales',
    'wipes',
    'feuchttucher',
    'billendoekjes',
    'lingettes',
    'toallitas'
  ]),
  _Words(ItemGlyph('🐾', 'pet'), [
    'cat food',
    'katzenfutter',
    'kattenvoer',
    'nourriture pour chat',
    'comida para gatos',
    'dog food',
    'hundefutter',
    'hondenvoer',
    'croquettes',
    'pienso',
    'cat litter',
    'katzenstreu',
    'kattenbakvulling',
    'litiere',
    'arena para gatos',
    'pet food',
    'tierfutter'
  ]),
  _Words(ItemGlyph('💐', 'flowers'), [
    'flowers',
    'blumen',
    'bloemen',
    'fleurs',
    'flores',
    'bouquet',
    'blumenstrauss',
    'boeket',
    'ramo',
    'tulips',
    'tulpen',
    'tulipes',
    'tulipanes',
    'roses',
    'rosen',
    'rozen',
    'rosas'
  ]),
];
