import '../models/recipe_models.dart';

/// A run of a recipe's ingredients under one group heading ("For the sauce"),
/// in recipe order. [heading] is '' for lines before the first heading and
/// for a recipe without groups.
class IngredientGroup {
  final String heading;
  final List<RecipeIngredient> items;

  const IngredientGroup(this.heading, this.items);
}

/// [ingredients] cut into groups wherever the heading changes. A heading that
/// comes back later starts a new group, so the recipe's order holds.
List<IngredientGroup> groupIngredients(List<RecipeIngredient> ingredients) {
  final groups = <IngredientGroup>[];
  for (final ingredient in ingredients) {
    final heading = ingredient.section.trim();
    if (groups.isEmpty || groups.last.heading != heading) {
      groups.add(IngredientGroup(heading, [ingredient]));
    } else {
      groups.last.items.add(ingredient);
    }
  }
  return groups;
}

/// The note to show after [ingredient]'s name. Empty when a screen shows the
/// raw line instead, which already holds the note.
String noteBesideName(RecipeIngredient ingredient) =>
    ingredient.name.isNotEmpty ? ingredient.note : '';

/// The ingredients a form saves from its [lines]. A line still as the import
/// read it keeps everything the import read (amount, note, group); an edited
/// or added line is read again by [parse] and joins the group of the line
/// above it. [lineOf] turns an imported line's raw text into the line the
/// form shows for it.
List<CreateIngredientRequest> ingredientsFromLines(
  List<String> lines, {
  required List<RecipeClipIngredient> imported,
  required String Function(String rawText) lineOf,
  required CreateIngredientRequest Function(String line) parse,
}) {
  final unused = <String, List<RecipeClipIngredient>>{};
  for (final ingredient in imported) {
    unused.putIfAbsent(lineOf(ingredient.rawText), () => []).add(ingredient);
  }
  var section = imported.isEmpty ? '' : imported.first.section;
  final out = <CreateIngredientRequest>[];
  for (final line in lines) {
    final matches = unused[line];
    if (matches != null && matches.isNotEmpty) {
      final match = matches.removeAt(0);
      section = match.section;
      out.add(CreateIngredientRequest.fromClip(match));
      continue;
    }
    final typed = parse(line);
    out.add(CreateIngredientRequest(
      name: typed.name,
      quantity: typed.quantity,
      unit: typed.unit,
      rawText: typed.rawText,
      note: typed.note,
      section: section,
    ));
  }
  return out;
}
