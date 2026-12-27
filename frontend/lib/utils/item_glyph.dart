/// The picture for a grocery or household item: a line drawing from the
/// app's own font, chosen from the item's catalog id, else its words (in the
/// app's five languages), else its category.
///
/// ItemIcon draws it with Noto Emoji (monochrome, OFL), bundled as
/// assets/fonts/NotoEmoji-ItemIcons.ttf and cut to exactly the pictures this
/// table names: after adding or changing one, run
/// `tool/subset_item_font.py` (test/utils/item_glyph_font_test.dart fails
/// until the font has it). The phone's own emoji font is never used, so any
/// picture Noto Emoji has can be used, whatever the phone's age.
library;

import '../services/words/known_words.dart';
import 'item_pictures.dart';

class ItemGlyph {
  const ItemGlyph(this.emoji, this.category);

  /// The picture's characters in the bundled font.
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

typedef ItemGlyphFound = ({ItemGlyph glyph, ItemGlyphMatch match});

/// The picture for an item, or null when nothing fits (the caller shows a
/// quiet placeholder). [canonicalItemId] is a catalog slug ("whole-milk") or
/// a household id (a UUID, ignored here); [category] is the catalog's.
///
/// Answers are kept per (id, name, category): a list redraws its lines often
/// and asks the same questions every time.
ItemGlyphFound? itemGlyphFor({
  String? canonicalItemId,
  String name = '',
  String category = '',
}) {
  final key = (canonicalItemId, name, category);
  if (itemPictures == null) return _staple(name);
  final kept = _answers[key];
  if (kept != null) return kept.found;
  final found = _lookUp(canonicalItemId, name, category);
  if (_answers.length >= _keptAnswers) _answers.remove(_answers.keys.first);
  _answers[key] = (found: found);
  return found;
}

ItemGlyphFound? _staple(String name) {
  final folded = foldItemWords(name);
  for (final MapEntry(key: words, value: glyph) in kStaplePictures.entries) {
    if (words.split('|').contains(folded)) {
      return (glyph: glyph, match: ItemGlyphMatch.item);
    }
  }
  return null;
}

/// Every picture the table can draw (the bundled font must have them all).
Set<String> itemGlyphPictures() => {
      for (final glyph in _categoryGlyphs.values) glyph.emoji,
      for (final glyph in _idGlyphs.values)
        if (glyph.emoji.isNotEmpty) glyph.emoji,
      for (final words in itemPictures?.words ?? const <PictureWords>[])
        if (words.glyph.emoji.isNotEmpty) words.glyph.emoji,
    };

/// Builds the word index now, so the first list drawn does not pay for it.
void warmItemGlyphs() {
  if (itemPictures != null) _GlyphIndex.instance;
}

/// What the first list offers (widgets/list/staple_chips.dart), folded, with
/// its pictures: all a browser draws until the table is there.
const kStaplePictures = {
  'milk|milch|lait|leche|melk': ItemGlyph('🥛', 'dairy'),
  'bread|brot|pain|pan|brood': ItemGlyph('🍞', 'bakery'),
  'eggs|eier|oeufs|huevos|eieren': ItemGlyph('🥚', 'dairy'),
  'butter|beurre|mantequilla|boter': ItemGlyph('🧈', 'dairy'),
  'bananas|bananen|bananes|platanos': ItemGlyph('🍌', 'produce'),
  'coffee|kaffee|cafe|koffie': ItemGlyph('☕', 'beverages'),
};

const _keptAnswers = 4096;
final _answers = <(String?, String, String), ({ItemGlyphFound? found})>{};

ItemGlyphFound? _lookUp(String? id, String name, String category) {
  final index = _GlyphIndex.instance;
  if (id != null && id.isNotEmpty && !_uuid.hasMatch(id)) {
    final pinned = _idGlyphs[id];
    if (pinned != null) {
      if (identical(pinned, kKindOnly)) return _byCategory(category);
      return (glyph: pinned, match: ItemGlyphMatch.item);
    }
    // The name exactly as the table has it knows better than a catalog item it
    // was only near to ("Rosinen", linked to raisin bread).
    final named = index.named(name);
    if (named != null && _fits(named, category)) {
      return (glyph: named, match: ItemGlyphMatch.item);
    }
    final found = index.phrase(id.replaceAll(_idSeparators, ' '));
    if (identical(found, kKindOnly)) return _byCategory(category);
    if (found != null && _fits(found, category)) {
      return (glyph: found, match: ItemGlyphMatch.item);
    }
  }
  final fromName = index.phrase(name);
  if (fromName != null &&
      !identical(fromName, kKindOnly) &&
      _fits(fromName, category)) {
    return (glyph: fromName, match: ItemGlyphMatch.item);
  }
  return _byCategory(category);
}

/// Whether a picture can be right for something of [category]: words never
/// make a cleaner into food or food into a cleaner ("Soda" in household is
/// washing soda, "Crema de ojos" no cream to eat), nor a cake into flowers
/// ("Hefekranz"). Baby things are both; plants are flowers or produce.
bool _fits(ItemGlyph glyph, String category) {
  if (category.isEmpty || _anyKind.contains(glyph.emoji)) return true;
  final kind = foldItemWords(category);
  final its = glyph.category;
  if (!_categoryGlyphs.containsKey(kind) || kind == 'baby' || its == 'baby') {
    return true;
  }
  if (kind == 'flowers' || its == 'flowers') {
    return const {'flowers', 'produce'}.contains(kind) &&
        const {'flowers', 'produce'}.contains(its);
  }
  return _notFood.contains(kind) == _notFood.contains(its);
}

const _notFood = {'household', 'personal care', 'health', 'pet'};

/// Pictures of things kept with food and with the cleaning things alike:
/// paper and foil, ice.
const _anyKind = {'\u{1F9FB}', '\u{1F9CA}'};

ItemGlyphFound? _byCategory(String category) {
  if (category.isEmpty) return null;
  final glyph = _categoryGlyphs[foldItemWords(category)];
  return glyph == null ? null : (glyph: glyph, match: ItemGlyphMatch.category);
}

final _idSeparators = RegExp(r'[-_]+');
final _accented = RegExp(
  '(?<![a-z\u{e0}-\u{ff}])(ros|th|t)\u{e9}(?![a-z\u{e0}-\u{ff}])',
  caseSensitive: false,
  unicode: true,
);
final _bracketed = RegExp(r'\([^)]*\)?');
final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false);

/// Lower case, accents folded (`ä` to `a`, `ß` to `ss`), amounts and
/// punctuation dropped, single spaces.
String foldItemWords(String text) {
  final lower = text.toLowerCase();
  var at = 0;
  var space = true;
  // Most names are letters with single spaces between, and are what they fold
  // to: the word list folds 14,000 of them as the app starts.
  for (; at < lower.length; at++) {
    final unit = lower.codeUnitAt(at);
    if (unit >= 0x61 && unit <= 0x7a) {
      space = false;
    } else if (unit == 0x20 && !space) {
      space = true;
    } else {
      break;
    }
  }
  final String folded;
  if (at == lower.length) {
    folded = lower;
  } else {
    final buffer = StringBuffer(lower.substring(0, at));
    for (; at < lower.length; at++) {
      final unit = lower.codeUnitAt(at);
      if (unit >= 0x61 && unit <= 0x7a) {
        buffer.writeCharCode(unit);
        space = false;
        continue;
      }
      final mapped = unit < 0x80 ? null : _fold[unit];
      if (mapped != null) {
        buffer.write(mapped);
        space = false;
      } else if (!space) {
        buffer.write(' ');
        space = true;
      }
    }
    folded = buffer.toString();
  }
  return space && folded.isNotEmpty
      ? folded.substring(0, folded.length - 1)
      : folded;
}

const _fold = {
  0xe4: 'a', 0xe0: 'a', 0xe1: 'a', 0xe2: 'a', 0xe3: 'a',
  0xe5: 'a', // ä à á â ã å
  0xf6: 'o', 0xf2: 'o', 0xf3: 'o', 0xf4: 'o', 0xf5: 'o',
  0xf8: 'o', // ö ò ó ô õ ø
  0xfc: 'u', 0xf9: 'u', 0xfa: 'u', 0xfb: 'u', // ü ù ú û
  0xe9: 'e', 0xe8: 'e', 0xea: 'e', 0xeb: 'e', // é è ê ë
  0xed: 'i', 0xec: 'i', 0xee: 'i', 0xef: 'i', // í ì î ï
  0xf1: 'n', 0xe7: 'c', 0xdf: 'ss', 0x153: 'oe', 0xe6: 'ae', // ñ ç ß œ æ
};

/// A name found inside longer words, from token [start] to [end].
class _Hit {
  const _Hit(this.glyph, this.start, this.end, this.rank, [this.key = '']);
  final ItemGlyph glyph;

  /// The known word it was found by ('' for a name of several words).
  final String key;
  final int start;
  final int end;

  /// 0 for a name of several words or one that says what the thing is (a
  /// yoghurt, a juice: "Joghurt Erdbeere" is a yoghurt), 2 for a word that
  /// only says which kind of another thing ("cherry", "frozen"), else 1.
  final int rank;
}

class _GlyphIndex {
  _GlyphIndex._(ItemPictures pictures) : _romance = pictures.romance {
    for (final entry in pictures.words) {
      for (final word in entry.words.split('|')) {
        (word.contains(' ') ? _phrases : _words)[word] = entry.glyph;
        if (entry.form) _forms.add(word);
      }
    }
    // The table names most things in the plural; a list says "Cotton swab".
    for (final names in [_words, _phrases]) {
      for (final MapEntry(key: word, value: glyph) in names.entries.toList()) {
        if (word.length < 5 || !word.endsWith('s') || word.endsWith('ss')) {
          continue;
        }
        final one = word.substring(0, word.length - 1);
        if (names.containsKey(one) || _words.containsKey(one)) continue;
        names[one] = glyph;
        if (_forms.contains(word)) _forms.add(one);
      }
    }
  }

  static final instance = _GlyphIndex._(itemPictures!);

  final Set<String> _romance;

  final Map<String, ItemGlyph> _phrases = {};
  final Map<String, ItemGlyph> _words = {};
  final Set<String> _forms = {};

  /// The picture of the thing called exactly [text], if the table has it.
  ItemGlyph? named(String text) {
    final folded = foldItemWords(text);
    if (_modifiers.contains(folded) || _accented.hasMatch(text)) return null;
    final glyph = _words[folded] ?? _phrases[folded];
    return identical(glyph, kKindOnly) ? null : glyph;
  }

  /// The picture [text] names: [kKindOnly] when its words say it is
  /// something no picture fits, null when they say nothing.
  ItemGlyph? phrase(String text) {
    // Names only their accent tells apart: "Rosé" is wine, "Rose" a flower,
    // "thé" and "té" are tea.
    text = text.replaceAllMapped(
      _accented,
      (m) => m[0]!.toLowerCase().startsWith('r') ? 'rose wine' : 'tea',
    );
    // "Mozzarella (Büffelmilch)": the words outside the brackets name it.
    final open = text.indexOf('(');
    if (open > 0) {
      final outside = _phrase(text.replaceAll(_bracketed, ' '));
      if (outside != null) return outside;
    }
    return _phrase(text);
  }

  ItemGlyph? _phrase(String text) {
    final folded = foldItemWords(text);
    if (folded.isEmpty) return null;
    final whole = _phrases[folded];
    if (whole != null) return whole;
    final tokens = folded.split(' ');
    if (tokens.length == 1) {
      return _modifiers.contains(folded) ? null : _word(folded)?.glyph;
    }

    // Every name inside the words, the longest one at each place ("organic
    // peanut butter", "Thé glacé pêche", "patates douces").
    final hits = <_Hit>[];
    var romance = tokens.any(_romance.contains);
    for (var start = 0; start < tokens.length; start++) {
      final token = tokens[start];
      if (_stop.contains(token) ||
          _joins.contains(token) ||
          _modifiers.contains(token) ||
          (start > 0 && _afterwards.contains(token))) {
        continue;
      }
      for (var size = tokens.length - start < 4 ? tokens.length - start : 4;
          size >= 2;
          size--) {
        final glyph = _phraseOf(tokens, start, size);
        if (glyph != null) {
          hits.add(_Hit(glyph, start, start + size - 1, 0));
          break;
        }
      }
      if (hits.isNotEmpty && hits.last.start == start) continue;
      final word = _word(token, romance: romance);
      if (word == null) continue;
      // "Pasta de atún" is a paste of tuna.
      final paste = token == 'pasta' &&
          start + 1 < tokens.length &&
          tokens[start + 1] == 'de';
      final rank = paste || _kindWords.contains(word.key)
          ? 2
          : _forms.contains(word.key)
              ? 0
              : 1;
      hits.add(_Hit(word.glyph, start, start, rank, word.key));
      if (_romance.contains(word.key)) romance = true;
    }
    if (hits.isEmpty) return null;
    if (hits.length == 1) return hits.single.glyph;

    // What comes before "de", "with", "mit" is the thing, what follows says
    // what it is made of or with ("jus de pomme", "cream cheese with herbs",
    // "Filet de hareng à la sauce tomate" is herring): the first part that
    // names something wins. A word that only says which kind ("Filet de
    // saumon", "Carne de almeja", "Barra de chocolate") leaves the thing to
    // what follows, unless it says no picture fits ("Graines de tournesol").
    // English, German and Dutch name the thing last ("whole milk"), French
    // and Spanish first ("Yaourt fraise", "Melon miel").
    final joins = [
      for (var i = 1; i < tokens.length; i++)
        if (_joins.contains(tokens[i])) i,
    ];
    int part(_Hit hit) {
      if (hit.rank == 2 && !identical(hit.glyph, kKindOnly)) {
        return joins.length + 1;
      }
      return joins.where((j) => j <= hit.end).length;
    }

    int order(_Hit a, _Hit b) {
      if (romance) {
        if (a.start != b.start) return a.start - b.start;
      } else if (a.end != b.end) {
        return b.end - a.end;
      }
      return (b.end - b.start) - (a.end - a.start);
    }

    hits.sort((a, b) {
      final byPart = part(a) - part(b);
      if (byPart != 0) return byPart;
      return a.rank != b.rank ? a.rank - b.rank : order(a, b);
    });
    // A salad of something is a dish ("Salade de thon", "Tuna salad",
    // "Ensalada de pasta"); a salad alone is the leaves.
    final top = hits.first;
    if (_saladWords.contains(top.key) &&
        hits.any((h) =>
            !identical(h.glyph, kKindOnly) &&
            h.glyph.emoji != top.glyph.emoji)) {
      return _saladDish;
    }
    return top.glyph;
  }

  ItemGlyph? _phraseOf(List<String> tokens, int from, int size) {
    if (_stop.contains(tokens[from + size - 1]) ||
        _joins.contains(tokens[from + size - 1])) {
      return null;
    }
    var keys = const [''];
    for (var i = from; i < from + size; i++) {
      final word = tokens[i];
      final forms = [
        word,
        for (final end in const ['s', 'es', 'en', 'n'])
          if (word.length > end.length + 2 && word.endsWith(end))
            word.substring(0, word.length - end.length),
      ];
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

  /// The picture one word names, and the known word it was found by.
  ({ItemGlyph glyph, String key})? _word(String token, {bool romance = false}) {
    final exact = _words[token] ?? _phrases[token];
    if (exact != null) return (glyph: exact, key: token);
    for (final (plural, stem) in const [
      ('es', 3), ('s', 3), ('n', 3), ('en', 3), ('e', 4), ('x', 4), //
    ]) {
      if (token.length >= plural.length + stem && token.endsWith(plural)) {
        final key = token.substring(0, token.length - plural.length);
        final singular = _words[key];
        if (singular != null) return (glyph: singular, key: key);
      }
    }
    // German and Dutch join words ("Vollmilch", "Bioeier", "Tiefkühlerbsen"):
    // the longest known word the token ends with names the thing.
    // A kind of tail says less than what comes before it ("Lachsfilet",
    // "Putensteak", "Garnelenfleisch").
    if (token.length >= 6) {
      for (var i = 3; i <= token.length - 4; i++) {
        final tail = token.substring(i);
        if (_wholeWords.contains(tail)) continue;
        final found = _words[tail];
        if (found == null) continue;
        if (_kindWords.contains(tail)) {
          final head = _word(token.substring(0, i));
          if (head != null && !_kindWords.contains(head.key)) return head;
        }
        return (glyph: found, key: tail);
      }
      for (final tail in _shortTails) {
        // "Kräutertee", not French "fouettée", "lactée", "pimentée".
        if (tail == 'tee' &&
            (romance ||
                token.endsWith('ttee') ||
                token.endsWith('ctee') ||
                token.endsWith('altee'))) {
          continue;
        }
        if (token.length >= tail.length + 3 && token.endsWith(tail)) {
          return (glyph: _words[tail]!, key: tail);
        }
      }
    }
    // Else the known word it begins with ("Lammbraten", "Schweinerippe",
    // "Kakaogetränk"), past how it is kept ("Tiefkühlpaprika").
    if (token.length >= 7) {
      for (var i = token.length - 3; i >= 4; i--) {
        final head = token.substring(0, i);
        if (_modifiers.contains(head)) return _word(token.substring(i));
        if (!_heads.contains(head)) continue;
        final found = _words[head];
        if (found != null) return (glyph: found, key: head);
      }
    }
    return null;
  }
}

/// Words after which comes what a thing is made of or with, not the thing
/// ("jus de pomme", "nouilles aux œufs", "leche con chocolate", "cacao en
/// poudre", "cream cheese with herbs", "Thunfisch in Öl").
const _joins = {
  'de', 'd', 'du', 'des', 'del', 'a', 'al', 'au', 'aux', 'con', 'en', 'para',
  'pour', 'sin', 'sans', 'with', 'mit', 'met', 'avec', 'in', 'im', 'for', //
  'fur', 'voor', 'zum', 'zur', 'ohne', 'without', 'zonder', 'uit', 'from',
  'van',
};

/// Words that say which kind of another thing, counted only when nothing
/// else is named: fruit that names a kind of tomato, the meat of a fish, a
/// pepper's kind, a tin.
const _kindWords = {
  'cherry', 'cerise', 'cerises', 'cereza', 'cerezas', 'kirsch', //
  'canned', 'can', 'cans', 'tin', 'tinned', 'dose', 'dosen', 'blik', //
  'conserve', 'conserves', 'lata', 'latas', 'enlatado', 'enlatados', //
  'fleisch', 'vlees', 'meat', 'viande', 'carne', 'steak', 'steaks', //
  'filet', 'filets', 'fillet', 'fillets', 'filete', 'filetes', //
  'boulette', 'boulettes', 'albondiga', 'albondigas', //
  'pepper', 'peper', 'pfeffer', 'poivre', 'pimienta', //
  'baby', 'babys', 'frikadelle', 'frikadellen', 'conserva', 'conservas', //
  'konserve', 'konserven', 'seeds', 'samen', 'graines', 'graine', //
  'semillas', 'zaden', 'pitten', 'kerne',
  // The flesh, a cut or a form of something named after it ("Chair de
  // crabe", "Bistec de pavo", "Barre de céréales", "Cola de rape").
  'chair', 'bistec', 'bistecs', 'barra', 'barras', 'barrita', 'barritas', //
  'barre', 'barres', 'cola', 'colas', 'hackfleisch', 'gehacktes', 'hack', //
  // A cream of something is that thing ("Almond cream", "Crème d'amande",
  // "Mandelcreme"), as a cream alone is cream.
  'cream', 'creams', 'creme', 'cremes', 'crema', 'cremas',
  // Offal says which animal's by the animal ("Foie de poulet", "Putenleber").
  'liver', 'livers', 'leber', 'foie', 'foies', 'higado', 'higados', 'lever',
  'abats', 'lomo', 'sahne',
};

const _saladWords = {
  'salad', 'salads', 'salade', 'salades', 'ensalada', 'ensaladas', 'salat', //
  'salate', 'sla',
};
const _saladDish = ItemGlyph('🥗', 'produce');

/// Words that name a thing on their own but only say how it was made after
/// another word ("Tostadas" is toast, "Semillas de girasol tostadas" seeds).
const _afterwards = {'tostado', 'tostada', 'tostados', 'tostadas'};

/// How a thing is kept, which says nothing about what it is.
const _modifiers = {
  'frozen', 'tiefkuhl', 'tk', 'gefroren', 'surgele', 'surgeles', //
  'surgelee', 'surgelees', 'congelado', 'congelados', 'congelada', //
  'congeladas', 'diepvries', 'bevroren', 'tiefgekuhlt', 'tiefgefroren',
};

/// Short words that end German compounds ("Pfefferminztee", "Vanilleeis",
/// "Senföl").
const _shortTails = ['tee', 'eis', 'ol'];

/// Known words that name the thing only on their own, never as the end of a
/// longer word ("Dextrose" is no rosé, "Bäckerei" no egg).
const _wholeWords = {
  'rose',
  'mais',
  'lima',
  'pera',
  'pina',
  'nata',
  'room',
  'gist',
  'drop',
  'hack',
  'lamp',
  'cola',
  'limo',
  'soda',
  'chai',
  'mint',
  'tart',
  'roll',
  'ramo',
  'coco',
  'kers',
  'peer',
  'kool',
  'sala',
  'mani',
  'beer',
  'wine',
  'spek',
  'speck',
  'lard',
  'pils',
  'cake',
  'corn',
  'rice',
  'nuts',
  'pear',
  'lime',
  'kiwi',
  'deo',
  'glace',
  'creme',
  'cream',
  'sauce',
  'olive',
  'orange',
  'flan',
  'pain',
  'pan',
  'vin',
  'jus',
  'ail',
  'col',
  'sel',
  'sal',
  'tea',
  'ice',
  'ham',
  'pie',
  'bun',
  'gin',
  'rum',
  'ron',
  'ale',
  'ipa',
  'mie',
  'kip',
  'ijs',
  'spa',
  'ui',
  'ei',
  'sap',
  'eau',
  'can',
  'dose',
  'pommes',
  'paprika',
  'frozen',
  'mince',
  'eaux',
  'ceras',
  'ling',
};

/// German and Dutch words that begin a compound named after them when its
/// end is unknown ("Lammbraten", "Eierkocher", "Kakaogetränk"). Only these:
/// other words begin unrelated words too ("Porterhouse", "Matelas").
const _heads = {
  'rinder', 'rind', 'schweine', 'schwein', 'kalbs', 'kalb', 'lamm', //
  'hahnchen', 'huhner', 'huhn', 'puten', 'enten', 'ganse', 'hirsch', //
  'lachs', 'thunfisch', 'kabeljau', 'hering', 'fisch', 'garnelen', //
  'krabben', 'muschel', 'tintenfisch', 'forellen', 'makrelen', //
  'eier', 'milch', 'kase', 'sahne', 'butter', 'joghurt', 'quark', //
  'kaffee', 'kakao', 'schoko', 'schokoladen', 'honig', 'zimt', //
  'kartoffel', 'tomaten', 'zwiebel', 'knoblauch', 'paprika', 'gurken', //
  'apfel', 'birnen', 'kirsch', 'erdbeer', 'himbeer', 'bananen', //
  'zitronen', 'orangen', 'nuss', 'haselnuss', 'mandel', 'walnuss', //
  'erdnuss', 'kokos', 'reis', 'nudel', 'brot', 'pilz', 'spargel', //
  'kinder', 'baby', 'katzen', 'hunde', 'vogel', 'wein', 'bier', //
  'varkens', 'runder', 'kalfs', 'kippen', 'kalkoen', 'eenden', 'zalm', //
  'kaas', 'melk', 'koffie', 'appel', 'aardbeien', 'chocolade', 'boter',
};

const _stop = {
  'de', 'du', 'des', 'la', 'le', 'les', 'el', 'los', 'las', 'con', 'van',
  'het', 'een', 'and', 'und', 'en', 'et', 'y', 'of', 'with', 'mit', 'bio',
  'organic', 'fresh', 'frisch', 'frais', 'fresco', 'vers', 'a', 'al', 'au',
  'x', 'pack', 'packung', 'stuck', 'g', 'kg', 'ml', 'l', 'tl',
  'waschen', // "Auto waschen" is a chore, not laundry
};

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

/// Catalog items whose words would draw the wrong thing.
const _idGlyphs = <String, ItemGlyph>{};
