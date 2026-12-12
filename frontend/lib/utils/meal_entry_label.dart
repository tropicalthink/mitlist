import '../l10n/app_localizations.dart';
import '../models/meal_plan_models.dart';

/// What a planned meal is called on screen: a recipe meal by its recipe's
/// title (null while unknown, so each surface keeps its own fallback),
/// leftovers as "Leftovers" or "Leftovers: Chili", eating out as "Eating out".
String? mealTitle(
        MealEntry entry, String? recipeTitle, AppLocalizations l10n) =>
    switch (entry) {
      RecipeMeal() => recipeTitle,
      Leftovers() => recipeTitle == null
          ? l10n.mealEntryLeftovers
          : l10n.mealEntryLeftoversOf(recipeTitle),
      EatingOut() => l10n.mealEntryEatingOut,
    };
