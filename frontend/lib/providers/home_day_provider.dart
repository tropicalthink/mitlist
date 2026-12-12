import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/finance_models.dart';
import 'finance_provider.dart';
import 'meal_plan_provider.dart';
import 'recipe_provider.dart';

// What Home reads beyond today's caches: a later day's meals (after dinner it
// shows tomorrow's) and the household's repeating bills. Both paint from the
// device first and never wait on the network when a saved copy exists.

/// The meals planned on [day] ('yyyy-MM-dd') with their recipes as saved on
/// the device.
final mealsOnDayProvider = FutureProvider.autoDispose
    .family<List<TodayMeal>, ({String groupId, String day})>((ref, key) async {
  final repo = await ref.read(mealPlanRepositoryProvider.future);
  var plans = await repo.getCached(key.groupId, from: key.day, to: key.day);
  if (plans == null) {
    try {
      plans = await repo.load(key.groupId, from: key.day, to: key.day);
    } catch (_) {
      plans = const [];
    }
  }
  final recipes = await ref.read(recipeRepositoryProvider.future);
  return [
    for (final plan in plans)
      (
        plan: plan,
        recipe: switch (plan.entry.recipeId) {
          final id? => await recipes.getRecipeOnce(id),
          null => null,
        },
      ),
  ];
});

/// The day key [mealsOnDayProvider] takes.
String mealDayKey(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

/// The household's repeating bills: the saved copy at once, then the
/// server's when it answers.
final homeRecurringExpensesProvider = FutureProvider.autoDispose
    .family<List<RecurringExpense>, String>((ref, groupId) async {
  final repo = await ref.read(financeRepositoryProvider.future);
  final saved = await repo.getRecurringExpensesOnce(groupId);
  if (saved == null) return repo.loadRecurringExpenses(groupId);
  var disposed = false;
  ref.onDispose(() => disposed = true);
  unawaited(repo.loadRecurringExpenses(groupId).then((fresh) {
    if (!disposed) ref.state = AsyncData(fresh);
  }).catchError((Object _) {}));
  return saved;
});
