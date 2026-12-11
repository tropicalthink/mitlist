import '../models/recipe_models.dart';

/// How often a household cooked one recipe, and when last.
typedef CookTally = ({int count, DateTime? last});

/// Cooked this often in [favouriteWindow] makes a recipe a household
/// favourite, the same rule the meal suggestions use.
const favouriteCooks = 3;
const favouriteWindow = Duration(days: 84);

/// A household's cooks as this device knows them (plans/064): the server's,
/// with this device's not yet sent laid over them and the ones taken back
/// left out.
class HouseholdCooks {
  /// The household, null for [empty].
  final String? groupId;

  /// Every known cook, newest first.
  final List<RecipeCook> cooks;

  /// Cooks of [cooks] the server does not have yet (queued, or kept here
  /// because the server has no cooked history).
  final Set<String> unsent;

  /// Cooks the server has that were taken back here, not yet sent.
  final List<RecipeCook> takenBack;

  HouseholdCooks({
    required this.groupId,
    required List<RecipeCook> cooks,
    this.unsent = const {},
    this.takenBack = const [],
  }) : cooks = [...cooks]..sort((a, b) => b.cookedAt.compareTo(a.cookedAt));

  static final empty = HouseholdCooks(groupId: null, cooks: const []);

  /// The cook of the planned meal [mealPlanId], if it was cooked.
  RecipeCook? forMeal(String mealPlanId) {
    for (final c in cooks) {
      if (c.mealPlanId == mealPlanId) return c;
    }
    return null;
  }

  /// How often [recipe] was cooked: the server's count on the recipe when it
  /// is this household's (it covers all time), with this device's unsent
  /// cooks added and taken-back ones removed; else the cooks known here.
  CookTally tally(Recipe recipe) => tallyOf(recipe.id,
      recipeGroupId: recipe.groupId,
      serverCount: recipe.cookCount,
      serverLast: recipe.lastCookedAt);

  /// [tally] from a recipe's parts: its id, its household, and the server's
  /// count and last cook on it.
  CookTally tallyOf(
    String recipeId, {
    String? recipeGroupId,
    int? serverCount,
    DateTime? serverLast,
  }) {
    final mine = [
      for (final c in cooks)
        if (c.recipeId == recipeId) c
    ];
    final newest = mine.isEmpty ? null : mine.first.cookedAt;
    // A read without a household counts the recipe's own, which may be
    // another household than this one.
    final server =
        recipeGroupId == null || recipeGroupId == groupId ? serverCount : null;
    if (server == null) return (count: mine.length, last: newest);
    final added = mine.where((c) => unsent.contains(c.id)).length;
    final removed = [
      for (final c in takenBack)
        if (c.recipeId == recipeId) c
    ];
    final count = server + added - removed.length;
    if (count <= 0) return (count: 0, last: null);
    // The server's last cook stands unless it was taken back.
    var last = serverLast;
    if (last != null &&
        removed.any((c) => c.cookedAt.isAtSameMomentAs(last!))) {
      last = null;
    }
    if (newest != null && (last == null || newest.isAfter(last))) {
      last = newest;
    }
    return (count: count, last: last);
  }

  /// Whether the household cooked [recipeId] at least [favouriteCooks] times
  /// in the [favouriteWindow] before [now].
  bool isFavourite(String recipeId, {DateTime? now}) {
    final from = (now ?? DateTime.now()).subtract(favouriteWindow);
    var n = 0;
    for (final c in cooks) {
      if (c.recipeId != recipeId || c.cookedAt.isBefore(from)) continue;
      if (++n >= favouriteCooks) return true;
    }
    return false;
  }
}
