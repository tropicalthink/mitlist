import 'recipe_models.dart';

/// A saved recipe opened in the form to be edited, with the ingredients and
/// steps it starts from (what its detail page shows).
class RecipeEditStart {
  const RecipeEditStart({
    required this.recipe,
    this.ingredients = const [],
    this.steps = const [],
  });

  final Recipe recipe;
  final List<RecipeIngredient> ingredients;
  final List<RecipeStep> steps;
}
