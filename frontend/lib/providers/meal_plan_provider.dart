import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/meal_plan_models.dart';
import '../models/recipe_models.dart';
import '../providers/recipe_provider.dart';
import '../repositories/meal_plan_repository.dart';
import '../services/meal_plan_service.dart';
import '../services/response_cache_interceptor.dart';
import 'list_provider.dart' show appDatabaseProvider, syncSchedulerProvider;

final mealPlanServiceProviderAsync =
    FutureProvider<MealPlanService>((ref) async {
  return await MealPlanService.create(ref);
});

typedef TodayMeal = ({MealPlan plan, Recipe? recipe});

typedef WeekMealPlanSummary = ({String day, String slot, String title});

const _weekDayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

final mealPlanRepositoryProvider =
    FutureProvider<MealPlanRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(mealPlanServiceProviderAsync.future);
  return MealPlanRepository(
    db: db,
    remote: service,
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
  );
});

final todayMealPlansProvider =
    FutureProvider.family<List<TodayMeal>, String>((ref, groupId) async {
  ref.keepAlive();
  final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
  final repo = await ref.read(mealPlanRepositoryProvider.future);
  final fresh = await repo.getFreshCached(groupId, from: today, to: today);
  if (fresh != null) return _withRecipes(ref, fresh);
  final cached = await repo.getCached(groupId, from: today, to: today);
  if (cached == null) {
    return _withRecipes(ref, await repo.load(groupId, from: today, to: today));
  }
  // Paint the meals saved on the device; the server's copy replaces them
  // when it lands (offline, the saved ones stay).
  var disposed = false;
  ref.onDispose(() => disposed = true);
  unawaited(repo
      .load(groupId, from: today, to: today)
      .then((plans) => _withRecipes(ref, plans))
      .then((meals) {
    if (!disposed) ref.state = AsyncData(meals);
  }).catchError((Object _) {}));
  return _withRecipes(ref, cached);
});

Future<List<TodayMeal>> _withRecipes(Ref ref, List<MealPlan> plans) async {
  // Recipe lookups stay best-effort and per-plan: a null recipe already
  // degrades gracefully, so an offline miss shows the plan without its title
  // rather than failing the whole card.
  final recipeRepo = await ref.read(recipeRepositoryProvider.future);
  final recipeSvc = await ref.read(recipeServiceProviderAsync.future);
  final recipes = await Future.wait(
    plans.map((plan) async {
      final cached = await recipeRepo.getRecipeOnce(plan.recipeId);
      if (cached != null) return cached;
      try {
        // Live only: it is cached below, and must not be a stale copy.
        final recipe = await ResponseCacheInterceptor.liveOnly(
            () => recipeSvc.getRecipe(plan.recipeId));
        await recipeRepo.cacheRecipes([recipe]);
        return recipe;
      } catch (_) {
        return null;
      }
    }),
  );
  final results = <TodayMeal>[];
  for (var i = 0; i < plans.length; i++) {
    results.add((plan: plans[i], recipe: recipes[i]));
  }
  return results;
}

/// This-week meal plan rows for the Kitchen tab summary card.
final weekMealPlansSummaryProvider =
    FutureProvider.family<List<WeekMealPlanSummary>, String>(
        (ref, groupId) async {
  ref.keepAlive();
  final now = DateTime.now();
  final weekStart = now.subtract(Duration(days: now.weekday - 1));
  final weekEnd = weekStart.add(const Duration(days: 6));
  final repo = await ref.read(mealPlanRepositoryProvider.future);
  final plans = await repo.load(
    groupId,
    from: DateFormat('yyyy-MM-dd').format(weekStart),
    to: DateFormat('yyyy-MM-dd').format(weekEnd),
  );
  return plans.map((plan) {
    final dayIndex = plan.date.weekday - 1;
    return (
      day: _weekDayLabels[dayIndex.clamp(0, 6)],
      slot: plan.slot,
      title: 'Meal',
    );
  }).toList();
});
