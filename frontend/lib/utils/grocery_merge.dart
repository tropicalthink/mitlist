import '../models/list_models.dart';
import 'recipe_units.dart';

/// A line on a shopping list, as merging sees it: what it is and the unit
/// its amount is counted in.
class GroceryLine {
  const GroceryLine({
    required this.name,
    this.unit = '',
    this.canonicalItemId,
  });

  GroceryLine.of(ListItem item)
      : name = item.name,
        unit = item.unit,
        canonicalItemId = item.canonicalItemId;

  final String name;
  final String unit;

  /// The household's grocery item this line is, when it is linked.
  final String? canonicalItemId;
}

/// Where one ingredient goes on a list. [into] is the index of the line it
/// tops up, and then [name] and [unit] are that line's own, with [amount]
/// converted into its unit; null [into] is a new line.
class GroceryAdd {
  const GroceryAdd({
    required this.name,
    required this.unit,
    required this.amount,
    this.canonicalItemId,
    this.into,
  });

  final String name;
  final String unit;
  final double amount;
  final String? canonicalItemId;
  final int? into;
}

/// The index of the line in [lines] that is the same thing as an
/// ingredient: the same grocery item, else the same name. Units are not
/// compared.
int? sameGroceryLine(
  List<GroceryLine> lines, {
  required String name,
  String? canonicalItemId,
}) =>
    _sameThing(lines, name: name, canonicalItemId: canonicalItemId).firstOrNull;

/// How a person adds an ingredient to a list that holds [lines]: onto the
/// line that is the same thing when the amounts add up (500 g onto 1 kg of
/// flour makes 1.5 kg; a teaspoon onto tablespoons; a count onto a count),
/// else as a line of its own rather than a wrong sum. An ingredient with no
/// amount of its own ([measured] false) or a loose one (a pinch, a sprig)
/// that matches a line it cannot add to is already covered: null.
GroceryAdd? planGroceryAdd(
  List<GroceryLine> lines, {
  required String name,
  required double amount,
  String unit = '',
  String? canonicalItemId,
  bool measured = true,
}) {
  final same =
      _sameThing(lines, name: name, canonicalItemId: canonicalItemId).toList();
  for (final i in same) {
    final line = lines[i];
    final converted = convertUnitAmount(amount, from: unit, to: line.unit);
    if (converted == null) continue;
    final rounded = (converted * 1000).roundToDouble() / 1000;
    // Too little to show in the line's unit: the line already covers it.
    if (rounded <= 0) return null;
    return GroceryAdd(
      name: line.name,
      unit: line.unit,
      amount: rounded,
      canonicalItemId: line.canonicalItemId ?? canonicalItemId,
      into: i,
    );
  }
  if (same.isNotEmpty &&
      (!measured || (ingredientUnit(unit)?.loose ?? false))) {
    return null;
  }
  return GroceryAdd(
    name: name,
    unit: unit,
    amount: amount,
    canonicalItemId: canonicalItemId,
  );
}

/// Lines that are the same grocery item first, then lines of the same name.
Iterable<int> _sameThing(
  List<GroceryLine> lines, {
  required String name,
  String? canonicalItemId,
}) sync* {
  if (canonicalItemId != null) {
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].canonicalItemId == canonicalItemId) yield i;
    }
  }
  final key = groceryNameKey(name);
  for (var i = 0; i < lines.length; i++) {
    final id = lines[i].canonicalItemId;
    if ((canonicalItemId == null || id != canonicalItemId) &&
        groceryNameKey(lines[i].name) == key) {
      yield i;
    }
  }
}

/// A name as the server compares list items: lower case, runs of space as
/// one.
String groceryNameKey(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
