import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../models/recipe_edit_start.dart';
import '../models/recipe_models.dart';
import '../screens/meal_plans/meal_plan_screen.dart';
import '../screens/recipes/cook_mode_screen.dart';
import '../screens/recipes/cookbook_add_recipes_screen.dart';
import '../screens/recipes/cookbook_detail_screen.dart';
import '../screens/recipes/cookbooks_screen.dart';
import '../screens/recipes/recipe_creation_screen.dart';
import '../screens/recipes/recipe_detail_screen.dart';
import '../screens/recipes/recipes_screen.dart';
import '../screens/recipes/shared_recipe_screen.dart';
import '../utils/route_extra.dart';

Widget kitchenPage(String name, GoRouterState state) {
  switch (name) {
    case 'recipes':
      return const RecipesScreen();
    case 'recipeCreate':
      final extra = extraAs<Map<Object?, Object?>>(state.extra);
      return RecipeCreationScreen(
        startManual: extra?['entryMode'] == 'manual',
        startWithLink: extra?['entryMode'] == 'url',
        initialTitle: extraAs(extra?['initialTitle']),
        initialIngredients: extraAs(extra?['initialIngredients']),
        initialSteps: extraAs(extra?['initialSteps']),
        initialUrl: state.uri.queryParameters['url'],
        initialText: extraAs(extra?['importText']),
      );
    case 'mealPlan':
      // ?date=yyyy-MM-dd opens that day's week; &add=1 opens its recipes to
      // plan a meal (the calendar's links).
      return MealPlanScreen(
        initialDate: DateTime.tryParse(state.uri.queryParameters['date'] ?? ''),
        addOnOpen: state.uri.queryParameters['add'] == '1',
      );
    case 'cookbooks':
      return const CookbooksScreen();
    case 'cookbookDetail':
      return CookbookDetailScreen(
        collectionId: state.pathParameters['collectionId']!,
        initial: extraAs(state.extra),
      );
    case 'cookbookAddRecipes':
      return CookbookAddRecipesScreen(
        collectionId: state.pathParameters['collectionId']!,
        excludedRecipeIds: extraAs<Set<String>>(state.extra) ?? const {},
      );
    case 'recipeDetail':
      return RecipeDetailScreen(
        recipeId: state.pathParameters['recipeId']!,
        initial: state.extra is Recipe ? state.extra as Recipe : null,
        plannedServings:
            int.tryParse(state.uri.queryParameters['servings'] ?? ''),
        plannedMealId: state.uri.queryParameters['meal'],
      );
    case 'recipeEdit':
      return RecipeCreationScreen(editing: state.extra as RecipeEditStart);
    case 'recipeCook':
      final extra = extraAs<Map<Object?, Object?>>(state.extra);
      return CookModeScreen(
        recipeId: state.pathParameters['recipeId']!,
        recipe: extraAs(extra?['recipe']),
        ingredients: extraAs(extra?['ingredients']),
        steps: extraAs(extra?['steps']),
        servings: extraAs(extra?['servings']),
        mealPlanId: extraAs(extra?['mealPlanId']),
      );
    case 'sharedRecipe':
      return SharedRecipeScreen(token: state.pathParameters['token']!);
    default:
      throw ArgumentError.value(name, 'name');
  }
}
