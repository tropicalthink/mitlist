import '../models/recipe_models.dart';

/// A planned meal as the ranker reads it.
typedef PlannedMeal = ({DateTime date, String slot, String recipeId});

/// Why a recipe is suggested, with the numbers its line is written from.
sealed class SuggestionReason {
  const SuggestionReason();
}

/// The household plans it about every [weeks] weeks, and it is due.
final class UsuallyEvery extends SuggestionReason {
  final int weeks;
  const UsuallyEvery(this.weeks);
}

/// Last planned [weeks] weeks ago.
final class NotHadInWeeks extends SuggestionReason {
  final int weeks;
  const NotHadInWeeks(this.weeks);
}

/// Saved recently and never planned.
final class NewRecipe extends SuggestionReason {
  const NewRecipe();
}

/// Planned [timesPlanned] times in the last twelve weeks, not due yet.
final class Favourite extends SuggestionReason {
  final int timesPlanned;
  const Favourite(this.timesPlanned);
}

class MealSuggestion {
  final Recipe recipe;

  /// Null when there is nothing to say for it.
  final SuggestionReason? reason;

  /// Planned in the six days before, or already in the week: ranked last.
  final bool recent;

  const MealSuggestion(this.recipe, this.reason, {this.recent = false});
}

/// How many suggestions the picker shows above all recipes.
const suggestionCount = 5;

const _historyDays = 84;
const _recentDays = 6;
const _newForDays = 28;

/// A recipe is due once this share of its usual gap has passed.
const _dueAt = 0.85;

enum _Tier { due, fresh, known, unplanned, recent }

/// Every recipe in [recipes], best first, for [slot] on [date]:
///
/// 1. recipes the household plans in that slot at least twice and that are
///    due against their own usual gap, the most planned first;
/// 2. recipes saved in the last four weeks and never planned, newest first;
/// 3. the rest that were planned before, the most planned first;
/// 4. recipes never planned, in the order given;
/// 5. last, anything planned in the six days before [date] or already in
///    [week].
///
/// Only [history] before [date] and within twelve weeks counts. The newest
/// never-planned recipe always gets a place among the first
/// [suggestionCount]. Pure and deterministic: ties keep [recipes]' order.
List<MealSuggestion> rankMealSuggestions({
  required List<Recipe> recipes,
  required Iterable<PlannedMeal> history,
  required Iterable<PlannedMeal> week,
  required DateTime date,
  required String slot,
}) {
  final today = _day(date);
  int daysBefore(DateTime d) => today.difference(_day(d)).inDays;

  final inSlot = <String, List<int>>{};
  final lastAny = <String, int>{};
  final everPlanned = <String>{};
  final recent = {for (final m in week) m.recipeId};
  for (final m in history) {
    final ago = daysBefore(m.date);
    if (ago <= 0) continue;
    everPlanned.add(m.recipeId);
    if (ago > _historyDays) continue;
    if (ago <= _recentDays) recent.add(m.recipeId);
    final last = lastAny[m.recipeId];
    if (last == null || ago < last) lastAny[m.recipeId] = ago;
    if (m.slot == slot) (inSlot[m.recipeId] ??= []).add(ago);
  }

  final scored = <({MealSuggestion s, _Tier tier, List<num> keys, int at})>[];
  for (final (at, recipe) in recipes.indexed) {
    final id = recipe.id;
    if (recent.contains(id)) {
      scored.add((
        s: MealSuggestion(recipe, null, recent: true),
        tier: _Tier.recent,
        keys: const [],
        at: at,
      ));
      continue;
    }
    final uses = (inSlot[id] ?? [])..sort();
    final since = lastAny[id];
    if (uses.length >= 2) {
      final gaps = [
        for (var i = 1; i < uses.length; i++) uses[i] - uses[i - 1],
      ]..sort();
      final usual = gaps[(gaps.length - 1) ~/ 2].clamp(7, _historyDays);
      final due = uses.first / usual;
      if (due >= _dueAt) {
        scored.add((
          s: MealSuggestion(
              recipe,
              uses.length >= 3
                  ? UsuallyEvery((usual / 7).round())
                  : NotHadInWeeks(uses.first ~/ 7)),
          tier: _Tier.due,
          keys: [-uses.length, -due],
          at: at,
        ));
        continue;
      }
    }
    if (since != null) {
      scored.add((
        s: MealSuggestion(
            recipe,
            uses.length >= 3
                ? Favourite(uses.length)
                : since >= 14
                    ? NotHadInWeeks(since ~/ 7)
                    : null),
        tier: _Tier.known,
        keys: [-uses.length, -since],
        at: at,
      ));
      continue;
    }
    final saved = daysBefore(recipe.createdAt.toLocal());
    final fresh =
        !everPlanned.contains(id) && saved >= 0 && saved <= _newForDays;
    scored.add((
      s: MealSuggestion(recipe, fresh ? const NewRecipe() : null),
      tier: fresh ? _Tier.fresh : _Tier.unplanned,
      keys: fresh ? [-recipe.createdAt.microsecondsSinceEpoch] : const [],
      at: at,
    ));
  }

  scored.sort((a, b) {
    final byTier = a.tier.index.compareTo(b.tier.index);
    if (byTier != 0) return byTier;
    for (var i = 0; i < a.keys.length && i < b.keys.length; i++) {
      final byKey = a.keys[i].compareTo(b.keys[i]);
      if (byKey != 0) return byKey;
    }
    return a.at.compareTo(b.at);
  });
  final ranked = [for (final x in scored) x.s];

  final newest = scored.indexWhere((x) => x.tier == _Tier.fresh);
  if (newest >= suggestionCount) {
    ranked.insert(suggestionCount - 1, ranked.removeAt(newest));
  }
  return ranked;
}

/// [d]'s calendar day, free of clock changes.
DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
