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

/// Parses a free-text composer entry into [ParsedComposerItem].
///
/// Rules (kept deliberately forgiving):
/// - A leading numeric token is treated as a quantity (`"2 milk"` → 2 × milk).
///   Comma decimals are accepted (`"1,5 l water"`).
/// - The word after the quantity is a unit only when it is one in the app's
///   languages (`"2 kg flour"`, `"2 Dosen Tomaten"`); otherwise it starts
///   the name (`"2 oat milk"` → 2 × oat milk). A multiplying "x" is dropped
///   (`"2 x milk"` → 2 × milk).
/// - Anything that doesn't fit (no quantity, non-positive quantity, empty name)
///   falls back to the whole trimmed string as the item name with quantity 1.
ParsedComposerItem parseComposerItem(String text) {
  final parts = text.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return ParsedComposerItem(name: text.trim());
  final quantity = double.tryParse(parts.first.replaceAll(',', '.'));
  if (quantity == null || quantity <= 0) {
    return ParsedComposerItem(name: text.trim());
  }
  var unit = '';
  var nameStart = 1;
  if (parts.length >= 3) {
    final word = parts[1].toLowerCase();
    if (word == 'x' || word == '×') {
      nameStart = 2;
    } else if (_units.contains(word) ||
        _units.contains(word.replaceFirst(RegExp(r'\.$'), ''))) {
      unit = parts[1];
      nameStart = 2;
    }
  }
  final name = parts.skip(nameStart).join(' ').trim();
  if (name.isEmpty) return ParsedComposerItem(name: text.trim());
  return ParsedComposerItem(name: name, quantity: quantity, unit: unit);
}

/// Units of a shopping or recipe line in English, German, French, Spanish and
/// Dutch, lower case and without a trailing full stop.
const _units = {
  // Weight and volume.
  'g', 'gr', 'gram', 'grams', 'gramm', 'gramme', 'grammes', 'gramo', 'gramos',
  'kg', 'kilo', 'kilos', 'mg', 'pfund', 'lb', 'lbs', 'oz',
  'l', 'liter', 'liters', 'litre', 'litres', 'litro', 'litros', 'ltr',
  'ml', 'cl', 'dl',
  // Containers and counts.
  'can', 'cans', 'tin', 'tins', 'pack', 'packs', 'packet', 'packets',
  'bottle', 'bottles', 'box', 'boxes', 'bag', 'bags', 'jar', 'jars',
  'bunch', 'bunches', 'piece', 'pieces', 'pc', 'pcs',
  'stück', 'stk', 'st', 'dose', 'dosen', 'pck', 'pkg', 'pckg', 'packung',
  'packungen', 'flasche', 'flaschen', 'fl', 'bund', 'glas', 'gläser',
  'becher', 'beutel', 'tüte', 'tüten',
  'boîte', 'boîtes', 'paquet', 'paquets', 'bouteille', 'bouteilles',
  'sachet', 'sachets', 'botte', 'bottes', 'pièce', 'pièces',
  'lata', 'latas', 'paquete', 'paquetes', 'botella', 'botellas', 'bolsa',
  'bolsas', 'caja', 'cajas', 'bote', 'botes', 'ud', 'uds', 'unidad',
  'unidades', 'manojo', 'manojos',
  'blik', 'blikken', 'pak', 'pakken', 'pakje', 'pakjes', 'fles', 'flessen',
  'stuk', 'stuks', 'zak', 'zakken', 'zakje', 'zakjes', 'doos', 'dozen',
  'bos', 'bossen',
  // Recipe measures.
  'cup', 'cups', 'tbsp', 'tsp', 'tablespoon', 'tablespoons', 'teaspoon',
  'teaspoons', 'pinch', 'clove', 'cloves', 'slice', 'slices',
  'el', 'tl', 'prise', 'zehe', 'zehen', 'scheibe', 'scheiben',
  'gousse', 'gousses', 'tranche', 'tranches', 'pincée', 'pincées',
  'cs', 'cc', 'cda', 'cdas', 'cdta', 'cdtas', 'cucharada', 'cucharadas',
  'cucharadita', 'cucharaditas', 'diente', 'dientes', 'pizca',
  'eetlepel', 'eetlepels', 'theelepel', 'theelepels', 'teen', 'teentjes',
  'snufje', 'plak', 'plakken',
};
