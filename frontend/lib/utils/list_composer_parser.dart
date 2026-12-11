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
/// - A leading numeric token is treated as a quantity (`"2 milk"` → 2 × milk).
///   Comma decimals are accepted (`"1,5 l water"`).
/// - If a short, non-numeric token follows the quantity, it's treated as a unit
///   (`"2 kg flour"` → 2 kg × flour). Units longer than 12 chars are ignored.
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
  if (parts.length < 2) return ParsedComposerItem(name: text.trim());
  final quantity = double.tryParse(parts.first.replaceAll(',', '.'));
  if (quantity == null || quantity <= 0) {
    return ParsedComposerItem(name: text.trim());
  }
  var unit = '';
  var nameStart = 1;
  if (parts.length >= 3 &&
      parts[1].length <= 12 &&
      !RegExp(r'\d').hasMatch(parts[1])) {
    unit = parts[1];
    nameStart = 2;
  }
  final name = parts.skip(nameStart).join(' ').trim();
  if (name.isEmpty) return ParsedComposerItem(name: text.trim());
  return ParsedComposerItem(name: name, quantity: quantity, unit: unit);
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
        .split(RegExp(r'(?<!\d),|,(?!\d)|;'))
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

final _bullet = RegExp(r'^\s*(?:[-*•·▪◦–—]|\d+[.)]|\[[ xX]?\]|[☐☑✓✔])\s*');
final _and = RegExp(r'\s+(?:and|und|en|et|y|e|&)\s+', caseSensitive: false);
int _words(String s) => s.split(RegExp(r'\s+')).length;
