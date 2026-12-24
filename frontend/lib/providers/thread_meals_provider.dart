import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/meal_plan_models.dart';
import '../repositories/meal_plan_repository.dart';
import '../router.dart' show currentGroupIdProvider;
import 'meal_plan_provider.dart';
import 'recipe_provider.dart';

/// A planned recipe meal as a list line names it (plan 072, thread 1).
class ThreadMeal {
  const ThreadMeal({
    required this.id,
    required this.date,
    required this.slot,
    required this.title,
  });

  final String id;

  /// The meal's day (a local date, no time).
  final DateTime date;
  final String slot;

  /// The recipe's title.
  final String title;

  @override
  bool operator ==(Object other) =>
      other is ThreadMeal &&
      other.id == id &&
      other.date == date &&
      other.slot == slot &&
      other.title == title;

  @override
  int get hashCode => Object.hash(id, date, slot, title);
}

/// The recipe meals of household [groupId] this device knows, by id (local
/// and synced): from the saved meal-plan windows and the recipes saved here,
/// never the network. Read again when a meal is planned or changed here.
final threadMealsProvider =
    FutureProvider.family<Map<String, ThreadMeal>, String>(
        (ref, groupId) async {
  final sub =
      MealPlanRepository.localChanges.listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  final repo = await ref.watch(mealPlanRepositoryProvider.future);
  final recipes = await ref.watch(recipeRepositoryProvider.future);
  final plans = await repo.knownPlans(groupId);
  final out = <String, ThreadMeal>{};
  final titles = <String, String?>{};
  for (final plan in plans) {
    final entry = plan.entry;
    if (entry is! RecipeMeal) continue;
    final title = titles.containsKey(entry.recipeId)
        ? titles[entry.recipeId]
        : titles[entry.recipeId] =
            (await recipes.getRecipeOnce(entry.recipeId))?.title.trim();
    if (title == null || title.isEmpty) continue;
    final meal = ThreadMeal(
      id: plan.id,
      date: DateTime(plan.date.year, plan.date.month, plan.date.day),
      slot: plan.slot,
      title: title,
    );
    out[plan.id] = meal;
    final synced = MealPlanRepository.resolveId(plan.id);
    if (synced != plan.id) out[synced] = meal;
  }
  return out;
});

/// Asks the server for the week ahead when a line is for a meal this device
/// has not heard of: a housemate planned it, and this phone may never open
/// the meal plan. Once per meal; offline, again when the line is next drawn.
final _unheardMealsProvider = Provider.family<_UnheardMeals, String>(
    (ref, groupId) => _UnheardMeals(ref, groupId));

class _UnheardMeals {
  _UnheardMeals(this._ref, this._groupId);

  final Ref _ref;
  final String _groupId;
  final _asked = <String>{};
  final _toAsk = <String>{};

  void need(String mealPlanId) {
    if (!_asked.add(mealPlanId)) return;
    // Every line drawn in this frame shares one request.
    if (_toAsk.isEmpty) scheduleMicrotask(_ask);
    _toAsk.add(mealPlanId);
  }

  Future<void> _ask() async {
    final ids = {..._toAsk};
    _toAsk.clear();
    try {
      final repo = await _ref.read(mealPlanRepositoryProvider.future);
      final recipes = await _ref.read(recipeRepositoryProvider.future);
      final now = DateTime.now();
      final week = await repo.load(
        _groupId,
        from: MealPlanRepository.day(now),
        to: MealPlanRepository.day(DateTime(now.year, now.month, now.day + 6)),
      );
      for (final plan in week) {
        final entry = plan.entry;
        if (!ids.contains(plan.id) || entry is! RecipeMeal) continue;
        if (await recipes.getRecipeOnce(entry.recipeId) == null) {
          await recipes
              .cacheRecipes([await recipes.loadRecipe(entry.recipeId)]);
        }
      }
      _ref.invalidate(threadMealsProvider(_groupId));
    } catch (_) {
      _asked.removeAll(ids);
    }
  }
}

/// The meal list line [mealPlanId] is for, in the household on screen; null
/// while unknown. A line watches it only when it has a link.
final lineMealProvider =
    Provider.autoDispose.family<ThreadMeal?, String>((ref, mealPlanId) {
  final groupId = ref.watch(currentGroupIdProvider);
  if (groupId == null || groupId.isEmpty) return null;
  final (loaded, meal) = ref.watch(threadMealsProvider(groupId).select((meals) {
    final known = meals.valueOrNull;
    return (
      known != null,
      known?[mealPlanId] ?? known?[MealPlanRepository.resolveId(mealPlanId)],
    );
  }));
  if (loaded && meal == null) {
    ref.read(_unheardMealsProvider(groupId)).need(mealPlanId);
  }
  return meal;
});

/// "for Thursday's curry": the faint mark on a list line for a planned
/// meal. Only for a meal from today to six days ahead, where a weekday
/// names one day; null otherwise (truth over completeness).
String? mealLineMark(
  ThreadMeal meal,
  AppLocalizations l10n, {
  required String locale,
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final days = DateTime.utc(meal.date.year, meal.date.month, meal.date.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
  if (days < 0 || days > 6) return null;
  if (days == 0) return l10n.momentLineForMealToday(meal.title);
  return l10n.momentLineForMeal(
      DateFormat.EEEE(locale).format(meal.date), meal.title);
}
