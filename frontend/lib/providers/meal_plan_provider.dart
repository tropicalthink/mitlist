import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/meal_plan_models.dart';
import '../models/recipe_models.dart';
import '../providers/recipe_provider.dart';
import '../repositories/meal_plan_repository.dart';
import '../services/meal_plan_service.dart';
import '../services/response_cache_interceptor.dart';
import '../utils/calendar_days.dart';
import 'list_provider.dart'
    show appDatabaseProvider, sseServiceProvider, syncSchedulerProvider;
import 'oauth_provider.dart' show serverProvidersAnswerProvider;

final mealPlanServiceProviderAsync =
    FutureProvider<MealPlanService>((ref) async {
  return await MealPlanService.create(ref);
});

typedef TodayMeal = ({MealPlan plan, Recipe? recipe});

/// The Monday and Sunday of [now]'s week, as calendar days: on a week whose
/// clocks change, counting back in 24-hour steps lands on the wrong day.
({String from, String to}) mealPlanWeekRange(DateTime now) {
  final monday =
      addDays(DateTime(now.year, now.month, now.day), 1 - now.weekday);
  final format = DateFormat('yyyy-MM-dd');
  return (from: format.format(monday), to: format.format(addDays(monday, 6)));
}

final mealPlanRepositoryProvider =
    FutureProvider<MealPlanRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(mealPlanServiceProviderAsync.future);
  return MealPlanRepository(
    db: db,
    remote: service,
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
    entriesSupported: () async {
      bool? entries(Map<String, dynamic>? answer) =>
          answer == null ? null : answer['meal_plan_entries'] == true;
      final known =
          entries(await ref.read(serverProvidersAnswerProvider.future));
      if (known == true) return true;
      // Asked before the server was updated, or never answered: ask again.
      return entries(await ref.refresh(serverProvidersAnswerProvider.future));
    },
  );
});

final todayMealPlansProvider =
    FutureProvider.family<List<TodayMeal>, String>((ref, groupId) async {
  ref.keepAlive();
  final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
  _readAgainOnChange(ref, groupId, () async {
    final repo = await ref.read(mealPlanRepositoryProvider.future);
    return _withRecipes(ref, await repo.load(groupId, from: today, to: today));
  }, (meals) => ref.state = AsyncData(meals));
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

/// These summaries live for the whole app: they read again when a meal is
/// planned, changed or removed here, and at midnight, when "today" moves.
/// When a housemate changes [groupId]'s meals (or the live stream missed
/// events), [readLive] asks the server once per burst of events (the cached
/// copy the summary would start from predates the change) and [show] puts
/// its answer up.
void _readAgainOnChange<T>(
  Ref ref,
  String groupId,
  Future<T> Function() readLive,
  void Function(T value) show,
) {
  var disposed = false;
  final local =
      MealPlanRepository.localChanges.listen((_) => ref.invalidateSelf());
  Timer? burst;
  final live = ref.read(sseServiceProvider).events.listen((event) {
    if (event.groupId != groupId) return;
    if (!event.type.startsWith('meal_plan:') && !event.isResync) return;
    burst?.cancel();
    burst = Timer(_liveBurst, () {
      readLive().then((value) {
        if (!disposed) show(value);
      }, onError: (Object _) {});
    });
  });
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now), ref.invalidateSelf);
  ref.onDispose(() {
    disposed = true;
    local.cancel();
    live.cancel();
    burst?.cancel();
    timer.cancel();
  });
}

/// How long the meal summaries wait for a housemate's next change before
/// asking the server, so a week planned in one go is one request.
const _liveBurst = Duration(milliseconds: 300);

Future<List<TodayMeal>> _withRecipes(Ref ref, List<MealPlan> plans) async {
  // Recipe lookups stay best-effort and per-plan: a null recipe already
  // degrades gracefully, so an offline miss shows the plan without its title
  // rather than failing the whole card.
  final recipeRepo = await ref.read(recipeRepositoryProvider.future);
  final recipeSvc = await ref.read(recipeServiceProviderAsync.future);
  final recipes = await Future.wait(
    plans.map((plan) async {
      // Leftovers show the recipe they reuse; eating out has none.
      final recipeId = plan.entry.recipeId;
      if (recipeId == null) return null;
      final cached = await recipeRepo.getRecipeOnce(recipeId);
      if (cached != null) return cached;
      try {
        // Live only: it is cached below, and must not be a stale copy.
        final recipe = await ResponseCacheInterceptor.liveOnly(
            () => recipeSvc.getRecipe(recipeId));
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

/// This week's meal plans, for the Kitchen tab's meal plan count.
final weekMealPlansSummaryProvider =
    FutureProvider.family<List<MealPlan>, String>((ref, groupId) async {
  ref.keepAlive();
  final week = mealPlanWeekRange(DateTime.now());
  Future<List<MealPlan>> load() async {
    final repo = await ref.read(mealPlanRepositoryProvider.future);
    return repo.load(groupId, from: week.from, to: week.to);
  }

  _readAgainOnChange(
      ref, groupId, load, (plans) => ref.state = AsyncData(plans));
  return load();
});
