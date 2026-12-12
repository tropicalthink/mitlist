import 'package:flutter/widgets.dart' show StringCharacters;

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

/// The ingredients a form saves from its [lines]. [kept] pairs each line the
/// form started with (from an import, or the saved recipe) with what was read
/// from it. A line still as it was keeps all of that (amount, note, group). A
/// changed or added line is sent as its words alone, for the server to read
/// with the parser imports use; it stays in the group of the line it replaced
/// when the form has as many lines as it started with, else joins the group
/// of the line above it.
List<CreateIngredientRequest> ingredientsFromLines(
  List<String> lines, {
  required List<(String, CreateIngredientRequest)> kept,
}) {
  final unused = <String, List<CreateIngredientRequest>>{};
  for (final (line, ingredient) in kept) {
    unused.putIfAbsent(line, () => []).add(ingredient);
  }
  final samePlaces = lines.length == kept.length;
  var section = kept.isEmpty ? '' : kept.first.$2.section;
  final out = <CreateIngredientRequest>[];
  for (final (i, line) in lines.indexed) {
    final matches = unused[line];
    if (matches != null && matches.isNotEmpty) {
      final match = matches.removeAt(0);
      section = match.section;
      out.add(match);
      continue;
    }
    if (samePlaces) section = kept[i].$2.section;
    out.add(CreateIngredientRequest(rawText: line, section: section));
  }
  return out;
}

/// An ingredient's name as the recipe screens show it: with a capital first
/// letter, whatever the source's language wrote ("onions" on an English page,
/// "Zwiebeln" on a German one).
String displayIngredientName(String name) {
  if (name.isEmpty) return name;
  final first = name.characters.first;
  return first.toUpperCase() + name.substring(first.length);
}
