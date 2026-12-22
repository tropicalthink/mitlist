import 'amount_text.dart';

/// The result of parsing a quick-add composer string such as `"2 kg flour"`
/// into a structured name / quantity / unit.
class ParsedComposerItem {
  const ParsedComposerItem({
    required this.name,
    this.quantity = 1,
    this.unit = '',
  });

  final String name;
  final double quantity;
  final String unit;
}

/// An amount written after the name, as people also write it: "milk 2 l",
/// "flour 500g", "eggs x6", "eggs 6x". A bare trailing number is left alone
/// ("nappies size 4" is a name), so the amount needs a unit or an "x".
final _trailingAmount = RegExp(
  r'^(.+?)\s+(?:(\d+(?:[.,]\d+)?)\s?(g|kg|mg|l|ml|cl|dl|oz|lb|lbs)|[x×]\s?(\d+(?:[.,]\d+)?)|(\d+(?:[.,]\d+)?)\s?[x×])$',
  caseSensitive: false,
);

/// Parses a free-text composer entry into [ParsedComposerItem].
///
/// Rules (kept deliberately forgiving):
/// - A leading amount is the quantity (`"2 milk"` → 2 × milk), as
///   [readAmount] reads it: `"1,5 l water"`, `"1/2 cup milk"`,
///   `"1 1/2 cups flour"`, `"½ tsp salt"`.
/// - The word after the quantity is a unit only when it is one in the app's
///   languages (`"2 kg flour"`, `"2 Dosen Tomaten"`); otherwise it starts
///   the name (`"2 oat milk"` → 2 × oat milk). A multiplying "x" is dropped
///   (`"2 x milk"` → 2 × milk).
/// - A word joining the unit to the thing is dropped: `"2 cans of beans"` →
///   2 cans × beans, `"200 g de farine"`, `"100 g d'amandes"`.
/// - Anything that doesn't fit (no quantity, non-positive quantity, empty name)
///   falls back to the whole trimmed string as the item name with quantity 1.
ParsedComposerItem parseComposerItem(String text) {
  final trailing = _trailingAmount.firstMatch(text.trim());
  if (trailing != null) {
    final name = trailing.group(1)!.trim();
    final quantity = double.tryParse(
        (trailing.group(2) ?? trailing.group(4) ?? trailing.group(5)!)
            .replaceAll(',', '.'));
    if (name.isNotEmpty && quantity != null && quantity > 0) {
      return ParsedComposerItem(
        name: name,
        quantity: quantity,
        unit: trailing.group(3) ?? '',
      );
    }
  }
  final parts = text.trim().split(RegExp(r'\s+'));
  // "1 1/2" and "1 ½" are one amount written as two words.
  var taken = 2;
  var quantity = readAmount(parts.take(2).join(' '));
  if (quantity == null) {
    taken = 1;
    quantity = readAmount(parts.first);
  }
  if (quantity == null || quantity <= 0 || parts.length <= taken) {
    return ParsedComposerItem(name: text.trim());
  }
  var unit = '';
  var words = parts.skip(taken).toList();
  if (words.length >= 2) {
    final word = words.first.toLowerCase();
    final unitWords = _unitWords(words);
    if (word == 'x' || word == '×') {
      words = words.skip(1).toList();
    } else if (unitWords > 0 && unitWords < words.length) {
      unit = words.take(unitWords).join(' ');
      words = _withoutConnector(words.skip(unitWords).toList());
    }
  }
  final name = words.join(' ').trim();
  if (name.isEmpty) return ParsedComposerItem(name: text.trim());
  return ParsedComposerItem(name: name, quantity: quantity, unit: unit);
}

/// The words in what is being typed that name the thing, without its amount:
/// "mil" in "2 mil". What the add line suggests for. Of several things typed
/// in one go ("milk, eggs, bre") it is the last, the one being typed.
String composerQuery(String text) {
  final last = text.split(_betweenItems).last;
  return last.trim().isEmpty ? '' : parseComposerItem(last).name.trim();
}

/// What was typed with [name] in place of the words naming the thing, so a
/// picked suggestion keeps the amount: "2 mil" and Milk is "2 Milk".
String composerWithName(String typed, String name) {
  final words = composerQuery(typed);
  final at = words.isEmpty ? -1 : typed.lastIndexOf(words);
  return at < 0 ? name : typed.replaceRange(at, at + words.length, name).trim();
}

/// The items in what was pasted or dictated into the add line: one per line
/// (bullets, numbers and checkboxes dropped), and a written list split at
/// its commas ("milk, eggs and bread", as dictation writes it). A single
/// name stays whole, "and" included ("mac and cheese"), and so does a comma
/// inside an amount ("1,5 kg flour").
List<String> splitComposerItems(String text) {
  final items = <String>[];
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.replaceFirst(_bullet, '').trim();
    if (line.isEmpty) continue;
    final parts = line
        .split(_betweenItems)
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length < 2 || parts.any((p) => _words(p) > 4)) {
      items.add(line);
      continue;
    }
    final last = parts.removeLast();
    final tail = last.split(_and).map((p) => p.trim()).toList();
    parts.addAll(
        tail.length == 2 && tail.every((p) => p.isNotEmpty) ? tail : [last]);
    items.addAll(parts);
  }
  return items;
}

/// A comma or semicolon between things, not the comma of "1,5 kg".
final _betweenItems = RegExp(r'(?<!\d),|,(?!\d)|;');
final _bullet = RegExp(r'^\s*(?:[-*•·▪◦–—]|\d+[.)]|\[[ xX]?\]|[☐☑✓✔])\s*');
final _and = RegExp(r'\s+(?:and|und|en|et|y|e|&)\s+', caseSensitive: false);
int _words(String s) => s.split(RegExp(r'\s+')).length;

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
  'rolls',
  'stück', 'stk', 'st', 'dose', 'dosen', 'pck', 'pkg', 'pckg', 'packung',
  'packungen', 'flasche', 'flaschen', 'fl', 'bund', 'glas', 'gläser',
  'becher', 'beutel', 'tüte', 'tüten', 'päckchen', 'kasten', 'kästen', 'netz',
  'rolle', 'rollen', 'tafel', 'tafeln',
  'boîte', 'boîtes', 'paquet', 'paquets', 'bouteille', 'bouteilles',
  'sachet', 'sachets', 'botte', 'bottes', 'pièce', 'pièces', 'brique',
  'briques', 'pot', 'pots', 'barquette', 'barquettes',
  'lata', 'latas', 'paquete', 'paquetes', 'botella', 'botellas', 'bolsa',
  'bolsas', 'caja', 'cajas', 'bote', 'botes', 'ud', 'uds', 'unidad',
  'unidades', 'manojo', 'manojos', 'docena', 'docenas', 'cartón', 'cartones',
  'blik', 'blikken', 'pak', 'pakken', 'pakje', 'pakjes', 'fles', 'flessen',
  'stuk', 'stuks', 'zak', 'zakken', 'zakje', 'zakjes', 'doos', 'dozen',
  'bos', 'bossen', 'krat', 'kratten', 'potten', 'rol',
  // Recipe measures.
  'cup', 'cups', 'tbsp', 'tsp', 'tablespoon', 'tablespoons', 'teaspoon',
  'teaspoons', 'pinch', 'clove', 'cloves', 'slice', 'slices',
  'el', 'tl', 'esslöffel', 'teelöffel', 'tasse', 'tassen', 'prise', 'zehe',
  'zehen', 'scheibe', 'scheiben',
  'gousse', 'gousses', 'tranche', 'tranches', 'pincée', 'pincées', 'cuillère',
  'cuillères',
  'cs', 'cc', 'cda', 'cdas', 'cdta', 'cdtas', 'cucharada', 'cucharadas',
  'cucharadita', 'cucharaditas', 'diente', 'dientes', 'pizca', 'taza', 'tazas',
  'rebanada', 'rebanadas',
  'eetlepel', 'eetlepels', 'theelepel', 'theelepels', 'teen', 'teentjes',
  'snufje', 'plak', 'plakken', 'kopje', 'kopjes',
};
