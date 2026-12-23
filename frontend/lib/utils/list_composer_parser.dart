import '../services/scan/everyday_groceries.dart';
import 'amount_text.dart';
import 'item_glyph.dart' show ItemGlyphMatch, foldItemWords, itemGlyphFor;

/// The result of parsing a quick-add composer string such as `"2 kg flour"`
/// into a structured name / quantity / unit.
class ParsedComposerItem {
  const ParsedComposerItem({
    required this.name,
    this.quantity = 1,
    this.unit = '',
    this.note = '',
  });

  final String name;
  final double quantity;
  final String unit;

  /// What a recipe line says to do with it ("finely chopped"); only
  /// [parseAddLine] reads one.
  final String note;
}

/// Parses a free-text composer entry into [ParsedComposerItem].
///
/// The amount may stand before the thing or after it, joined to its unit or
/// not, in figures or in words:
/// - `"2 milk"`, `"2x milk"`, `"500g flour"`, `"1,5 l water"`, `"½ tsp salt"`,
///   `"2-3 lemons"` (the most that is needed), `"ca. 500 g mince"`;
/// - `"milk 2 l"`, `"flour 500g"`, `"eggs x6"`, `"milk (2)"`, `"eggs - 6"`,
///   `"tomatoes 2 cans"`;
/// - `"two avocados"`, `"a dozen eggs"`, `"ein halbes Kilo Hackfleisch"`;
/// - `"6 x 1,5 l water"` is six of `"× 1,5 l"`, `"6 pack beer"` six beers.
///
/// The word after the quantity is a unit only when it is one in the app's
/// languages (`"2 Dosen Tomaten"`); otherwise it starts the name (`"2 oat
/// milk"` → 2 × oat milk). A word joining the unit to the thing is dropped:
/// `"2 cans of beans"`, `"200 g de farine"`, `"100 g d'amandes"`.
///
/// Where the words could be a name, they are one: a bare number after it
/// counts only behind a thing we know (`"eggs 12"`, not `"nappies size 4"`),
/// and so does a number in words. Anything that doesn't fit falls back to the
/// whole trimmed string as the item name with quantity 1.
ParsedComposerItem parseComposerItem(String text) => _parse(text.trim());

/// [parseComposerItem] for the add line, where a pasted recipe line says more
/// than the thing: "1 onion, finely chopped" is an onion, with the rest as
/// its note.
ParsedComposerItem parseAddLine(String text) {
  // "3 Knoblauchzehe(n)".
  var line = text.trim().replaceFirst(_maybePlural, '');
  final notes = <String>[];
  final sized = _sizedContainer.firstMatch(line);
  if (sized != null && _containers.contains(_bare(sized.group(4)!))) {
    line = '${sized.group(1)} ${sized.group(4)} ${sized.group(5)}';
    notes.add(sized.group(2)!.trim());
  }
  final comma = _betweenItems.firstMatch(line);
  if (comma != null && _saysHow(line.substring(comma.end))) {
    notes.insert(0, line.substring(comma.end).trim());
    line = line.substring(0, comma.start).trim();
  }
  final bracket = _aside.firstMatch(line);
  if (bracket != null &&
      (_startsWithAmount.hasMatch(line) || _saysHow(bracket.group(1)!))) {
    notes.insert(0, bracket.group(1)!.trim());
    line = line.replaceRange(bracket.start, bracket.end, ' ').trim();
  }
  final short = line.replaceFirst(_toTaste, '').trim();
  final parsed = _parse(short.isEmpty ? line : short);
  if (parsed.name.isEmpty) return _parse(text.trim());
  final (name, how) =
      parsed.unit.isEmpty ? (parsed.name, '') : _withoutHow(parsed.name);
  if (how.isNotEmpty) notes.insert(0, how);
  return ParsedComposerItem(
    name: name,
    quantity: parsed.quantity,
    unit: parsed.unit,
    note: notes.join(', '),
  );
}

/// "butter softened" of a measured line, and what to do with it apart.
(String, String) _withoutHow(String name) {
  final words = name.split(_spaces);
  var from = words.length;
  while (from > 1 &&
      (_prepared.contains(foldItemWords(words[from - 1])) ||
          (from < words.length && _and.hasMatch(' ${words[from - 1]} ')))) {
    from--;
  }
  if (from == words.length || isEverydayWord(name)) return (name, '');
  return (words.take(from).join(' '), words.skip(from).join(' '));
}

/// [loose] is a line still being typed: its thing need not be known yet.
ParsedComposerItem _parse(String written, {bool loose = false}) {
  final text = written
      .replaceAll('⁄', '/')
      .replaceFirstMapped(_openRange, (m) => '${m[1]}-${m[2]}');
  final whole = ParsedComposerItem(name: text);
  if (text.isEmpty || _isAName(text)) return whole;
  return _amountBefore(text, loose: loose) ?? _amountAfter(text) ?? whole;
}

/// Names that begin with a number, in figures or in words.
bool _isAName(String text) =>
    _numberNames.hasMatch(text.toLowerCase().trim().replaceAll(_spaces, ' '));

final _numberNames = RegExp(
  r'^(?:7 ?up|seven ?up|(?:5|five)[ -]spice|half (?:and|&) half'
  r'|\d+ (?:in|en) \d+ .*|(?:one|two) percent .*'
  r'|(?:\d+|three|four|five|drei|vier|trois|quatre)[ -]'
  r'(?:cheese|käse|kaas|grain|korn|granen|minute|minuten)[ -].+'
  r'|quatre[ -]quarts|tres leches|\d{4,} .*)$',
);

/// The amount [text] starts with, and what it leaves: null when it does not
/// start with one.
ParsedComposerItem? _amountBefore(String text, {required bool loose}) {
  final pack = _multipack.firstMatch(text);
  if (pack != null) {
    var words = pack.group(4)!.split(_spaces);
    if (words.length > 1 && _containers.contains(_bare(words.first))) {
      words = words.sublist(1);
    }
    final count = double.parse(pack.group(1)!);
    if (count > 0) {
      return ParsedComposerItem(
        name: _withoutConnector(words).join(' '),
        quantity: count,
        unit: '× ${pack.group(2)} ${pack.group(3)}',
      );
    }
  }
  final several = _packOf.firstMatch(text) ?? _nPack.firstMatch(text);
  if (several != null) {
    return ParsedComposerItem(
      name: _withoutConnector(several.group(2)!.split(_spaces)).join(' '),
      quantity: double.parse(several.group(1)!),
    );
  }

  var parts = text.split(_spaces);
  if (parts.length > 1 &&
      _about.contains(_bare(parts.first)) &&
      _startsWithDigit.hasMatch(parts[1])) {
    parts = parts.sublist(1);
  } else if (_tilde.hasMatch(parts.first)) {
    parts = [parts.first.substring(1), ...parts.skip(1)];
  }
  // "500g", "2x", "10er": a figure written onto its unit is two words.
  final glued = _glued.firstMatch(parts.first);
  if (glued != null) {
    final unit = _bare(glued.group(2)!);
    if (unit == 'x' || unit == '×' || unit == 'er' || _units.contains(unit)) {
      parts = [
        glued.group(1)!,
        if (unit != 'er') glued.group(2)!,
        ...parts.skip(1),
      ];
    }
  }

  // "2-3 lemons", "2 à 3 carottes": as many as may be needed.
  final (range, rangeWords) = _range(parts);
  // "1 1/2" and "1 ½" are one amount written as two words.
  var taken = range != null ? rangeWords : 2;
  var quantity = range ?? readAmount(parts.take(2).join(' '));
  if (quantity == null) {
    taken = 1;
    quantity = readAmount(parts.first);
  }
  // A number in words, or an article, is an amount only before a unit or a
  // thing we know: "Two tickets for Sam" is not two of "tickets for Sam".
  var inWords = false;
  if (quantity == null &&
      parts.length > 1 &&
      _aLittle.contains(_bare(parts[0]))) {
    (quantity, taken) = (1, 0);
  } else if (quantity == null) {
    (quantity, taken) = _spokenAmount(parts);
    inWords = true;
  }
  if (quantity == null || quantity <= 0 || parts.length <= taken) return null;
  var unit = '';
  var words = parts.skip(taken).toList();
  if (words.length >= 2 &&
      (words.first.toLowerCase() == 'x' || words.first == '×')) {
    words = words.skip(1).toList();
  }
  if (words.length >= 2) {
    final unitWords = _unitWords(words);
    if (unitWords > 0 && unitWords < words.length) {
      unit = words.take(unitWords).join(' ');
      words = _withoutConnector(words.skip(unitWords).toList());
    }
  }
  final name = words.join(' ').trim();
  if (name.isEmpty) return null;
  if ((inWords || range != null) && unit.isEmpty && !loose && !_known(name)) {
    return null;
  }
  return ParsedComposerItem(name: name, quantity: quantity, unit: unit);
}

/// The amount written after the name, as people also write it.
ParsedComposerItem? _amountAfter(String text) {
  final bracket = _endBracket.firstMatch(text);
  if (bracket != null) {
    final said = _onlyAmount(bracket.group(2)!);
    if (said == null) return null;
    return ParsedComposerItem(
        name: bracket.group(1)!.trim(), quantity: said.$1, unit: said.$2);
  }
  final parts = text.split(_spaces);
  for (var words = parts.length > 3 ? 3 : parts.length - 1;
      words > 0;
      words--) {
    final at = parts.length - words;
    final said = _onlyAmount(parts.sublist(at).join(' '));
    if (said == null) continue;
    final (quantity, unit, alone) = said;
    if (_beforeANumber.contains(_bare(parts[at - 1]))) return null;
    final name =
        parts.take(at).join(' ').replaceFirst(_trailingMark, '').trim();
    if (name.isEmpty) return null;
    // A lone number is a count only of something counted: "Berlin 4" is a
    // name, "nappies 4" a size.
    if (alone &&
        (quantity > 99 ||
            quantity != quantity.roundToDouble() ||
            _sized.contains(foldItemWords(name)) ||
            !_known(name))) {
      return null;
    }
    return ParsedComposerItem(name: name, quantity: quantity, unit: unit);
  }
  return null;
}

/// [text] when it is an amount and nothing else: "2", "x2", "2x", "500 g",
/// "2 cans", "6 pack". The last is whether it is a lone number.
(double, String, bool)? _onlyAmount(String text) {
  final match = _amountAlone.firstMatch(text.trim());
  if (match == null) return null;
  final quantity = readAmount(match.group(2)!);
  if (quantity == null || quantity <= 0) return null;
  final times = match.group(1) != null;
  final word = match.group(3)!.trim();
  if (word.isEmpty) return (quantity, '', !times);
  if (times) return null;
  final bare = _bare(word);
  if (bare == 'x' || bare == '×') return (quantity, '', false);
  if (quantity > 3 && _packWord.hasMatch(bare)) return (quantity, '', false);
  return _unitWords([word]) == 1 ? (quantity, word, false) : null;
}

/// Whether [name] is a thing people buy, in any of the app's languages.
bool _known(String name) =>
    isEverydayWord(name) ||
    itemGlyphFor(name: name)?.match == ItemGlyphMatch.item;

/// "2-3", "2 - 3", "2 à 3", "2 to 3": the higher, and its words.
(double?, int) _range(List<String> parts) {
  final one = _rangeWord.firstMatch(parts.first);
  final String from, to;
  final int words;
  if (one != null) {
    (from, to, words) = (one.group(1)!, one.group(2)!, 1);
  } else if (parts.length > 3 && _rangeJoins.contains(parts[1].toLowerCase())) {
    (from, to, words) = (parts[0], parts[2], 3);
  } else {
    return (null, 0);
  }
  final low = readAmount(from), high = readAmount(to);
  return low == null || high == null || low >= high ? (null, 0) : (high, words);
}

/// An amount in words at the start of [parts], and how many it takes: "two",
/// "a", "half a", "ein halbes", "a couple of", "ein paar".
(double?, int) _spokenAmount(List<String> parts) {
  if (parts.length < 2) return (null, 1);
  final words = [for (final p in parts.take(4)) _bare(p)];
  String at(int i) => i < words.length ? words[i] : '';
  if (_halves.contains(at(0))) return (0.5, _articles.contains(at(1)) ? 2 : 1);
  if (_articles.contains(at(0))) {
    if (_halves.contains(at(1))) return (0.5, 2);
    if (at(1) == 'paar') return (1, 2);
    if (at(1) == 'couple') return (2, at(2) == 'of' ? 3 : 2);
    return (1, 1);
  }
  if (at(0) == 'couple') return (2, at(1) == 'of' ? 2 : 1);
  if (at(0) == 'de' && at(1) == 'la') return (1, 2);
  if (_some.contains(at(0))) return (1, 1);
  return (_numberWords[at(0)]?.toDouble(), 1);
}

const _articles = {
  'a', 'an', 'ein', 'eine', 'einen', 'einem', 'un', 'une', 'una', 'een', //
};
const _halves = {
  'half', 'halbe', 'halber', 'halbes', 'halben', 'demi', 'demie', 'medio', //
  'media', 'halve',
};

/// Small measures written with no number: "Prise Salz", "scheutje olie".
const _aLittle = {
  'pinch', 'dash', 'handful', 'prise', 'schuss', 'handvoll', 'pincée', //
  'poignée', 'brins', 'pizca', 'puñado', 'snufje', 'scheutje', 'takje',
  'handje', 'handvol',
};

/// Words that say no more than "some".
const _some = {'some', 'etwas', 'paar', 'du', 'des', 'unos', 'unas', 'wat'};
const _numberWords = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
  'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'twelve': 12,
  'zwei': 2, 'drei': 3, 'vier': 4, 'fünf': 5, 'sechs': 6, 'sieben': 7,
  'acht': 8, 'neun': 9, 'zehn': 10, 'zwölf': 12,
  'deux': 2, 'trois': 3, 'quatre': 4, 'cinq': 5, 'sept': 7, 'huit': 8,
  'neuf': 9, 'dix': 10, 'douze': 12,
  'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7,
  'ocho': 8, 'nueve': 9, 'diez': 10, 'doce': 12,
  'twee': 2, 'drie': 3, 'vijf': 5, 'zes': 6, 'zeven': 7, 'negen': 9,
  'tien': 10, 'twaalf': 12,
};

/// Words before a number that make it a size or a kind, not a count.
const _beforeANumber = {
  'size', 'sizes', 'grösse', 'größe', 'gr', 'taille', 'talla', 'maat', //
  'type', 'typ', 'tipo', 'no', 'nr', 'number', 'stage', 'stufe', 'étape',
  'etapa', 'fase', 'phase', 'omega', 'factor', 'faktor', 'lsf', 'spf',
};

/// Sold by size: a number after them is the size. Folded.
const _sized = {
  'diapers', 'nappies', 'windeln', 'couches', 'panales', 'luiers', 'pampers', //
};
const _about = {
  'ca', 'circa', 'etwa', 'ungefähr', 'env', 'environ', 'about', 'approx', //
  'approximately', 'aprox', 'ongeveer',
};
const _rangeJoins = {
  '-', '–', 'à', 'a', 'to', 'bis', 'o', 'ou', 'or', 'oder', 'tot', 'of', //
};

/// Containers a size is printed on: "a 400 g tin of tomatoes".
const _containers = {
  'can', 'cans', 'tin', 'tins', 'jar', 'jars', 'pack', 'packs', 'packet', //
  'packets', 'bottle', 'bottles', 'bag', 'bags', 'tub', 'tubs', 'carton',
  'cartons', 'dose', 'dosen', 'glas', 'gläser', 'packung', 'packungen',
  'päckchen', 'flasche', 'flaschen', 'becher', 'beutel', 'boîte', 'boîtes',
  'pot', 'pots', 'paquet', 'paquets', 'bouteille', 'bouteilles', 'brique',
  'briques', 'sachet', 'sachets', 'lata', 'latas', 'bote', 'botes', 'paquete',
  'paquetes', 'botella', 'botellas', 'bolsa', 'bolsas', 'blik', 'blikken',
  'blikje', 'blikjes', 'pak', 'pakken', 'fles', 'flessen', 'zak', 'zakken',
};

const _measure = r'(kg|mg|ml|cl|dl|oz|lbs?|gr|g|l|liter|litre|litros?)';
final _multipack = RegExp(
  r'^(\d+)\s*[x×*]\s*(\d+(?:[.,]\d+)?)\s*'
  '$_measure'
  r'\b\.?\s+(.+)$',
  caseSensitive: false,
);

/// "pack de 6 bières", "pack of 6 beers", "lot de 6 yaourts".
final _packOf = RegExp(
  r'^(?:pack|lot|paquete)\s+(?:de|of|van|mit|à)\s+([1-9]\d?)\s+(.+)$',
  caseSensitive: false,
);

/// "6 pack beer", "6er Pack Bier", "12-pack cola": that many of them; "2
/// pack noodles" is two packs.
final _nPack = RegExp(
  r'^((?:[4-9]|[1-9]\d)(?=(?:er)?[\s-]?pack)|\d+(?=er[\s-]?pack|-pack))'
  r'(?:er)?[\s-]?pack\s+(.+)$',
  caseSensitive: false,
);
final _packWord = RegExp(r'^(?:er)?[ -]?pack$');
final _sizedContainer = RegExp(
  r'^(\d+)\s*\((\d+(?:[.,]\d+)?\s*'
  '$_measure'
  r')\.?\)\s+(\S+)\s+(.+)$',
  caseSensitive: false,
);
final _glued = RegExp(
  r'^(\d+(?:[.,]\d+)?(?:[-–]\d+(?:[.,]\d+)?)?|\d*[¼½¾⅓⅔]|\d/\d)'
  r'([^\d\s.,/%+¼½¾⅓⅔–-]+\.?)$',
);
final _amountAlone = RegExp(
  r'^([x×]\s?)?(\d+(?:[.,]\d+)?|\d+/\d+|\d*\s?[¼½¾⅓⅔])\s?-?'
  r'([^\d\s.,%()+-]*(?: pack)?\.?)$',
  caseSensitive: false,
);
final _rangeWord =
    RegExp(r'^(\d+(?:[.,]\d+)?|\d*[¼½¾⅓⅔])[-–](\d+(?:[.,]\d+)?|\d*[¼½¾⅓⅔])$');

/// "8 -10 strawberries".
final _openRange = RegExp(r'^(\d+) ?[-–] ?(\d+)(?= )');
final _maybePlural = RegExp(r'(?<=\p{L})\([a-z]{1,2}\)', unicode: true);
final _aside = RegExp(r'\s*\(([^()]*)\)\s*');
final _startsWithAmount = RegExp(r'^[\d¼½¾⅓⅔]');
final _endBracket = RegExp(r'^(.*\S)\s*\(([^()]*)\)$');
final _trailingMark = RegExp(r'\s*[-–—:=]$');
final _startsWithDigit = RegExp(r'^\d');
final _digit = RegExp(r'\d');
final _tilde = RegExp(r'^[~≈]\d');
final _spaces = RegExp(r'\s+');

/// The words in what is being typed that name the thing, without its amount:
/// "mil" in "2 mil" and in "zwei mil". What the add line suggests for. Of
/// several things typed in one go ("milk, eggs, bre", "milk and bre") it is
/// the last, the one being typed.
String composerQuery(String text) => _beingTyped(text).name;

ParsedComposerItem _beingTyped(String text) {
  var last = text.split(_betweenItems).last;
  if (last.trim().isEmpty) return const ParsedComposerItem(name: '');
  final and = _and.allMatches(last).lastOrNull;
  if (and != null) {
    final before = splitComposerItems(last.substring(0, and.start));
    if (before.isNotEmpty &&
        before.every((item) => isEverydayWord(_parse(item).name))) {
      last = last.substring(and.end);
    }
  }
  final parsed = _parse(last.trim(), loose: true);
  return ParsedComposerItem(
      name: parsed.name.trim(), quantity: parsed.quantity, unit: parsed.unit);
}

/// What was typed with [name] in place of the words naming the thing, so a
/// picked suggestion keeps the amount: "2 mil" and Milk is "2 Milk". An
/// amount in words becomes figures: "zwei mil" is "2 Milch" whatever Milch is.
String composerWithName(String typed, String name) {
  final being = _beingTyped(typed);
  final words = being.name;
  final at = words.isEmpty ? -1 : typed.lastIndexOf(words);
  if (at < 0) return name;
  final result = typed.replaceRange(at, at + words.length, name).trim();
  final start = typed.lastIndexOf(_betweenItems, at) + 1;
  final before = typed.substring(start, at).trim();
  if (before.isEmpty || readAmount(before[0]) != null) return result;
  if (_spokenAmount([...before.split(_spaces), name]).$1 == null) return result;
  final amount = being.quantity == being.quantity.roundToDouble()
      ? '${being.quantity.round()}'
      : '${being.quantity}';
  return [
    typed.substring(0, start).trim(),
    if (being.unit.isNotEmpty) '$amount ${being.unit}',
    if (being.unit.isEmpty && being.quantity != 1) amount,
    name,
  ].where((part) => part.isNotEmpty).join(' ');
}

/// The items in what was typed, pasted or dictated into the add line: one per
/// line (bullets, numbers, checkboxes, a chat's "Sam:" and headings dropped),
/// and a written list split at its commas ("milk, eggs and bread"). Words
/// with nothing between them are split only when each is a thing on nearly
/// every list ("milk eggs bread"), and "and" joins two things only then too:
/// "mac and cheese" stays whole, and so do a comma inside an amount ("1,5 kg
/// flour") and one before what to do with it ("1 onion, chopped").
List<String> splitComposerItems(String text) {
  final raw = text.trim().split(_newLine);
  final lines = [
    for (final line in raw)
      if (_withoutBullet(
              line.replaceAll(_invisible, '').replaceFirst(_chatPrefix, ''),
              // "24. Dezember" on its own is a date, not the 24th line.
              numbers: raw.length > 1)
          case final words when words.isNotEmpty)
        words,
  ];
  if (lines.length > 1) {
    final things = [
      for (final (i, line) in lines.indexed)
        if (!_heading.hasMatch(line) &&
            !(i == 0 && _listNames.contains(foldItemWords(line))))
          line,
    ];
    if (things.isNotEmpty) {
      return [for (final line in things) ..._itemsIn(line)];
    }
  }
  return [for (final line in lines) ..._itemsIn(line)];
}

String _withoutBullet(String line, {required bool numbers}) {
  var rest = line.trim();
  while (true) {
    var next = rest.replaceFirst(_bullet, '').trim();
    if (numbers) next = next.replaceFirst(_lineNumber, '').trim();
    if (next == rest) return rest;
    rest = next;
  }
}

List<String> _itemsIn(String line) {
  final items = <String>[];
  for (final part in line.split(_betweenItems)) {
    final words = part.trim();
    if (words.isEmpty) continue;
    if (items.isNotEmpty && _saysHow(words)) {
      items.last = '${items.last}, $words';
    } else {
      items.add(words);
    }
  }
  if (items.length > 1 && items.any((p) => _words(parseAddLine(p).name) > 4)) {
    return [line];
  }
  return [
    for (final (i, item) in items.indexed)
      ..._joined(item, listed: i > 0 && i == items.length - 1),
  ];
}

/// [item] split at its "and" or "+", or into the known things it is made of.
/// The last of a written list ([listed]) is split at its "and" whatever the
/// words are, as dictation writes one.
List<String> _joined(String item, {required bool listed}) {
  final plain = item.replaceFirst(_toTaste, '').trim();
  if (_betweenItems.hasMatch(plain) || _isAName(plain)) return [item];
  final plus = plain.split(_plus);
  if (plus.length > 1 && plus.every((p) => p.trim().isNotEmpty)) {
    return [for (final p in plus) p.trim()];
  }
  final sides = [for (final side in plain.split(_and)) side.trim()];
  if (sides.length > 1) {
    if (sides.any((s) => s.isEmpty)) return [item];
    if (_oneDish.contains(foldItemWords(plain))) return [item];
    if (listed && sides.length == 2) return sides;
    return sides.every((s) => isEverydayWord(_parse(s).name)) ? sides : [item];
  }
  return _runTogether(plain) ?? [item];
}

/// "milk eggs bread", "2 milk 10 eggs": the things in words with nothing
/// between them, or null when they may be one thing. Three at least (two when
/// both have their own amount), every one an everyday word, and none that
/// goes with its neighbour ("chocolate cookies").
List<String>? _runTogether(String text) {
  final words = text.split(_spaces);
  if (words.length < 3 || words.length > 24) return null;
  final things = <String>[], names = <String>[];
  var amounts = 0, at = 0;
  while (at < words.length) {
    final from = at;
    if (_startsWithDigit.hasMatch(words[at])) {
      if (readAmount(words[at]) == null && !_glued.hasMatch(words[at])) {
        return null;
      }
      amounts++;
      at++;
      final rest = words.sublist(at);
      final unit = rest.length < 2 ? 0 : _unitWords(rest);
      if (unit > 0 && unit < rest.length) {
        at += unit;
        if (_connectors.contains(words[at].toLowerCase())) at++;
      }
    }
    var took = 0;
    for (var size = 4; size > 0 && took == 0; size--) {
      if (at + size > words.length) continue;
      final name = words.sublist(at, at + size).join(' ');
      if (!_digit.hasMatch(name) && isEverydayName(name)) took = size;
    }
    if (took == 0) return null;
    names.add(foldItemWords(words.sublist(at, at + took).join(' ')));
    at += took;
    things.add(words.sublist(from, at).join(' '));
  }
  if (things.length < 2 || (amounts < 2 && things.length < 3)) return null;
  if (amounts < 2) {
    if (_dishes.contains(names.first)) return null;
    for (var i = 1; i < names.length; i++) {
      if (_dishes.contains(names[i]) && _flavours.contains(names[i - 1])) {
        return null;
      }
    }
  }
  return things;
}

/// Things that name the kind of another when they stand before it, and the
/// things they do it to: "chocolate cookies", "Schinken Käse Toast". Folded.
const _flavours = {
  'milk', 'chocolate', 'cheese', 'butter', 'coffee', 'cream', 'chicken', //
  'ham', 'tuna', 'salmon', 'garlic', 'honey', 'beef', 'salami', 'pesto',
  'milch', 'schokolade', 'kase', 'kaffee', 'sahne', 'hahnchen', 'schinken',
  'thunfisch', 'lachs', 'knoblauch', 'honig', 'melk', 'chocolade', 'kaas',
  'boter', 'kip', 'tonijn', 'zalm', 'knoflook', 'honing',
};
const _dishes = {
  'cookies', 'biscuits', 'chips', 'crisps', 'pizza', 'soup', 'salad', 'cake', //
  'ice cream', 'yogurt', 'crackers', 'rolls', 'toast', 'popcorn', 'curry',
  'muffins', 'bagels', 'croissants', 'wraps', 'tortillas', 'spread', 'steak',
  'kekse', 'suppe', 'salat', 'kuchen', 'eis', 'joghurt', 'brotchen',
  'baguette', 'koekjes', 'soep', 'salade', 'taart', 'ijs', 'yoghurt',
  'broodjes', 'soupe', 'gateau', 'gateaux', 'glace', 'sopa', 'ensalada',
  'tarta', 'galletas', 'helado',
};

/// Two things everyone knows as one. Folded.
const _oneDish = {
  'mac and cheese', 'fish and chips', 'cookies and cream', 'rice and peas', //
  'surf and turf', 'peaches and cream', 'rice and beans',
};

/// What to do with a thing rather than another thing: "finely chopped",
/// "fein gehackt", "coupées en dés". Not when it names a thing itself:
/// "grated cheese".
bool _saysHow(String words) {
  final said = foldItemWords(words).split(' ');
  if (said.length > 8 || _startsWithDigit.hasMatch(words.trim())) return false;
  if (_toTaste.hasMatch(' ${words.trim()}')) return true;
  if (said.length > 1 && _purpose.contains(said.first)) return true;
  return said.any(_prepared.contains) &&
      !said.any((w) => !_prepared.contains(w) && isEverydayWord(w)) &&
      (said.every(_prepared.contains) || !_known(words));
}

/// What a remark begins with: "for sprinkling", "at room temperature". Folded.
const _purpose = {
  'at', 'for', 'in', 'cut', 'plus', 'or', 'fur', 'zum', 'zur', 'oder', 'bei', //
  'pour', 'ou', 'para', 'o', 'voor', 'om', 'op', 'of',
};

/// Folded.
const _prepared = {
  // English
  'chopped', 'minced', 'sliced', 'diced', 'grated', 'peeled', 'crushed', //
  'sifted', 'softened', 'melted', 'beaten', 'drained', 'rinsed', 'trimmed',
  'halved', 'quartered', 'shredded', 'cubed', 'divided', 'packed', 'juiced',
  'zested', 'toasted', 'cored', 'seeded', 'deseeded', 'pitted', 'stemmed',
  'crumbled', 'separated', 'whisked', 'mashed', 'finely', 'roughly',
  'coarsely', 'thinly', 'optional', 'garnish', 'cooled', 'thawed',
  'defrosted', 'boneless', 'skinless', 'torn', 'slivered', 'chilled',
  // German
  'gehackt', 'gepresst', 'gerieben', 'geschalt', 'geschnitten', 'gewurfelt',
  'gewaschen', 'zerlassen', 'geschmolzen', 'weich', 'zimmerwarm',
  'abgetropft', 'gesiebt', 'halbiert', 'geviertelt', 'zerdruckt', 'entkernt',
  'entsteint', 'gerostet', 'verquirlt', 'getrennt', 'aufgetaut', 'gehobelt',
  'geputzt', 'fein', 'grob',
  // French
  'hache', 'hachee', 'haches', 'hachees', 'emince', 'emincee', 'eminces',
  'emincees', 'rape', 'rapee', 'rapes', 'rapees', 'epluche', 'epluchee',
  'epluches', 'epluchees', 'coupe', 'coupee', 'coupes', 'coupees', 'fondu',
  'ramolli', 'battu', 'battus', 'pele', 'pelee', 'peles', 'pelees', 'egoutte',
  'egouttee', 'egouttes', 'egouttees', 'cisele', 'ciselee', 'ecrase',
  'ecrasee', 'tamise', 'tamisee', 'finement', 'rondelles', 'lamelles',
  'facultatif',
  // Spanish
  'picado', 'picada', 'picados', 'picadas', 'rallado', 'rallada', 'pelado',
  'pelada', 'pelados', 'peladas', 'cortado', 'cortada', 'cortados',
  'cortadas', 'troceado', 'troceada', 'batido', 'batidos', 'derretida',
  'ablandada', 'escurrido', 'escurrida', 'escurridos', 'escurridas',
  'tamizada', 'finamente', 'rodajas', 'opcional',
  // Dutch
  'gesnipperd', 'gesneden', 'geperst', 'geraspt', 'geschild', 'gehakt',
  'gewassen', 'gesmolten', 'zacht', 'uitgelekt', 'gehalveerd', 'geklopt',
  'gezeefd', 'blokjes', 'plakjes', 'reepjes', 'fijn', 'fijngehakt', 'grof',
  'optioneel', 'geroosterd', 'ontdooid',
};

final _toTaste = RegExp(
  r'\s+(?:to taste|to serve|for serving|for garnish|nach (?:geschmack|belieben)'
  r'|zum (?:servieren|garnieren|arbeiten|frittieren|braten|bestreuen'
  r'|bestäuben|einfetten)|für die form|au goût|selon (?:le )?goût'
  r'|pour (?:servir|le moule|la cuisson|décorer)'
  r'|a temperatura ambiente|c/n|al gusto|para (?:servir|decorar|freír)'
  r'|naar smaak|om te (?:serveren|bakken|garneren))$',
  caseSensitive: false,
);

/// A comma or semicolon between things, not the comma of "1,5 kg".
/// nor one inside brackets.
final _betweenItems = RegExp(r'(?:(?<!\d),|,(?!\d)|;)(?![^()]*\))');
final _newLine = RegExp(r'\r?\n');
final _bullet = RegExp(r'^(?:[-*•·▪◦–—>]|\[[ xX]?\]|[☐☑☒✓✔])\s*');

/// "1. milk"; "1.5 kg" has no line number.
final _lineNumber = RegExp(r'^\d{1,2}[.)](?!\d)\s*');

/// Direction and byte order marks a chat's copy carries.
final _invisible = RegExp('[${String.fromCharCodes(const [
      0x200e,
      0x200f,
      0x202a,
      0x202c,
      0xfeff
    ])}]');

/// "[22.12.26, 18:03:12] Sam: ", "22/12/2026, 18:03 - Sam: ": a line copied
/// out of a chat.
final _chatPrefix = RegExp(
  r'^\s*\[?(?:\d{1,2}[./-]\d{1,2}[./-]\d{2,4},?\s+\d{1,2}:\d{2}(?::\d{2})?'
  r'|\d{1,2}:\d{2}(?::\d{2})?,?\s+\d{1,2}[./-]\d{1,2}[./-]\d{2,4})'
  r'(?:\s?[aApP]\.?[mM]\.?)?\]?\s*[-–]?\s*[^:\n]{1,40}:\s+',
);

/// "Dairy:" over the lines it heads.
final _heading = RegExp(r'^[^\d,;]{1,40}:$');

/// What a pasted list calls itself. Folded.
const _listNames = {
  'shopping list', 'shopping', 'groceries', 'grocery list', 'to buy', //
  'einkaufsliste', 'einkaufszettel', 'einkauf', 'einkaufen', 'courses',
  'liste de courses', 'lista de la compra', 'lista de compras', 'compra',
  'boodschappen', 'boodschappenlijst', 'boodschappenlijstje',
};
final _and = RegExp(r'\s+(?:and|und|en|et|y|e|&)\s+', caseSensitive: false);
final _plus = RegExp(r'\s+\+\s+');
int _words(String s) => s.split(_spaces).length;

/// How many of [words] make the unit they start with: one for "kg", three
/// for "c. à soupe"; none when they do not start with a unit.
int _unitWords(List<String> words) {
  for (final phrase in _unitPhrases) {
    if (phrase.length > words.length) continue;
    var i = 0;
    while (i < phrase.length && _bare(words[i]) == phrase[i]) {
      i++;
    }
    if (i == phrase.length) return phrase.length;
  }
  return _units.contains(_bare(words.first)) ? 1 : 0;
}

/// A word lower case and without a trailing full stop ("Pck." is "pck").
String _bare(String word) =>
    word.toLowerCase().replaceFirst(RegExp(r'\.$'), '');

/// The name after a unit without the word joining them: "of beans" is beans,
/// "de la confiture" confiture, "d'amandes" amandes.
List<String> _withoutConnector(List<String> words) {
  final elided = _elision.firstMatch(words.first);
  if (elided != null) return [elided.group(1)!, ...words.skip(1)];
  if (words.length < 2) return words;
  final first = words.first.toLowerCase();
  if (first == 'de') {
    if (words[1].toLowerCase() == 'la' && words.length > 2) {
      return words.sublist(2);
    }
    final article = _elidedArticle.firstMatch(words[1]);
    if (article != null) return [article.group(1)!, ...words.skip(2)];
  }
  return _connectors.contains(first) ? words.sublist(1) : words;
}

final _elision = RegExp(r"^[dD]['’](.+)$");
final _elidedArticle = RegExp(r"^[lL]['’](.+)$");

/// Words that join a unit to its thing: "2 cans of beans", "200 g de
/// farine", "100 g del queso", "2 pakken van melk", "2 Dosen von Tomaten".
const _connectors = {'of', 'de', 'del', 'van', 'von'};

/// Units written as more than one word, as [_bare] reads each of them.
const _unitPhrases = [
  ['cuillère', 'à', 'soupe'],
  ['cuillères', 'à', 'soupe'],
  ['cuillère', 'à', 'café'],
  ['cuillères', 'à', 'café'],
  ['c', 'à', 'soupe'],
  ['c', 'à', 'café'],
  ['c', 'à', 's'],
  ['c', 'à', 'c'],
];

/// Units of a shopping or recipe line in English, German, French, Spanish and
/// Dutch, lower case and without a trailing full stop.
const _units = {
  // Weight and volume.
  'g', 'gr', 'gram', 'grams', 'gramm', 'gramme', 'grammes', 'gramo', 'gramos',
  'kg', 'kilo', 'kilos', 'kilogram', 'kilograms', 'kilogramme',
  'kilogrammes', 'kilogramm', 'mg', 'pfund', 'lb', 'lbs', 'oz', 'pound',
  'pounds', 'ounce', 'ounces',
  'l', 'liter', 'liters', 'litre', 'litres', 'litro', 'litros', 'ltr',
  'ml', 'cl', 'dl', 'milliliter', 'milliliters', 'millilitre', 'millilitres',
  'gallon', 'gallons', 'pint', 'pints', 'quart', 'quarts',
  // Containers and counts.
  'can', 'cans', 'tin', 'tins', 'pack', 'packs', 'packet', 'packets',
  'bottle', 'bottles', 'box', 'boxes', 'bag', 'bags', 'jar', 'jars',
  'bunch', 'bunches', 'piece', 'pieces', 'pc', 'pcs', 'carton', 'cartons',
  'loaf', 'loaves', 'head', 'heads', 'stick', 'sticks', 'tub', 'tubs', 'roll',
  'rolls', 'dozen', 'dozens', 'tube', 'tubes', 'crate', 'crates', 'case',
  'cases', 'punnet', 'punnets',
  'stück', 'stk', 'st', 'dose', 'dosen', 'pck', 'pkg', 'pckg', 'packung',
  'packungen', 'flasche', 'flaschen', 'fl', 'bund', 'glas', 'gläser',
  'becher', 'beutel', 'tüte', 'tüten', 'päckchen', 'kasten', 'kästen', 'netz',
  'rolle', 'rollen', 'dutzend', 'würfel', 'schale', 'schalen', 'kiste',
  'kisten', 'laib', 'sack', 'tuben', 'riegel', 'kopf', 'köpfe', 'stange',
  'stangen', 'tafel', 'tafeln',
  'boîte', 'boîtes', 'paquet', 'paquets', 'bouteille', 'bouteilles',
  'sachet', 'sachets', 'botte', 'bottes', 'pièce', 'pièces', 'brique',
  'briques', 'douzaine', 'douzaines', 'boite', 'boites', 'filets',
  'tablette', 'tablettes', 'canette', 'canettes', 'pot', 'pots', 'barquette',
  'barquettes',
  'lata', 'latas', 'paquete', 'paquetes', 'botella', 'botellas', 'bolsa',
  'bolsas', 'caja', 'cajas', 'bote', 'botes', 'ud', 'uds', 'unidad',
  'unidades', 'barra', 'barras', 'tarro', 'tarros', 'malla', 'mallas',
  'manojo', 'manojos', 'docena', 'docenas', 'cartón', 'cartones',
  'blik', 'blikken', 'pak', 'pakken', 'pakje', 'pakjes', 'fles', 'flessen',
  'stuk', 'stuks', 'zak', 'zakken', 'zakje', 'zakjes', 'doos',
  'bos', 'bossen', 'krat', 'kratten', 'potten', 'rol', 'bosje', 'bosjes',
  'blikje',
  'blikjes', 'flesje', 'flesjes',
  // Recipe measures.
  'dash', 'dashes', 'handful', 'handfuls', 'handvoll', 'schuss', 'poignée',
  'poignées', 'brin', 'brins', 'branche', 'branches', 'feuille', 'feuilles',
  'unité', 'unités', 'puñado', 'puñados', 'hoja', 'hojas', 'scheutje',
  'scheutjes', 'handje', 'handvol', 'blaadje', 'blaadjes', 'blatt', 'blätter',
  'btl', 'pk', 'msp', 'mililitro', 'mililitros', 'kilogramo', 'kilogramos',
  'cup', 'cups', 'tbsp', 'tsp', 'tablespoon', 'tablespoons', 'teaspoon',
  'teaspoons', 'pinch', 'clove', 'cloves', 'slice', 'slices',
  'el', 'tl', 'esslöffel', 'teelöffel', 'tasse', 'tassen', 'prise', 'zehe',
  'zehen', 'scheibe', 'scheiben',
  'gousse', 'gousses', 'tranche', 'tranches', 'pincée', 'pincées', 'cuillère',
  'cuillères',
  'cs', 'cc', 'cda', 'cdas', 'cdta', 'cdtas', 'cucharada', 'cucharadas',
  'cucharadita', 'cucharaditas', 'diente', 'dientes', 'pizca', 'taza', 'tazas',
  'rebanada', 'rebanadas',
  'eetlepel', 'eetlepels', 'theelepel', 'theelepels', 'teen', 'tenen',
  'teentje', 'takje',
  'takjes', 'snuf', 'teentjes',
  'snufje', 'plak', 'plakken', 'kopje', 'kopjes',
};
