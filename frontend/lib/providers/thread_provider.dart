import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/meal_plan_repository.dart';
import 'list_provider.dart' show appDatabaseProvider;

/// How many of a household's list lines are for one meal or one chore, and
/// how many of those are ticked (plans/072 threads).
class LinkTally {
  const LinkTally({required this.total, required this.ticked});

  static const none = LinkTally(total: 0, ticked: 0);

  final int total;
  final int ticked;

  /// Every line for it is ticked. False when no line is for it: a thread
  /// with no stored link says nothing (law 3).
  bool get allTicked => total > 0 && ticked >= total;

  LinkTally operator +(LinkTally other) =>
      LinkTally(total: total + other.total, ticked: ticked + other.ticked);

  @override
  bool operator ==(Object other) =>
      other is LinkTally && other.total == total && other.ticked == ticked;

  @override
  int get hashCode => Object.hash(total, ticked);

  @override
  String toString() => 'LinkTally($ticked/$total)';
}

/// A household's lines by what they are for: [meals] by planned meal id,
/// [chores] by chore id. A line for both counts in each.
class ThreadTallies {
  const ThreadTallies({this.meals = const {}, this.chores = const {}});

  final Map<String, LinkTally> meals;
  final Map<String, LinkTally> chores;

  /// The lines for planned meal [id], under its local id or the server id it
  /// synced as.
  LinkTally meal(String id) => _either(meals, id, MealPlanRepository.resolveId);

  /// The supply lines for chore [id]; [resolveId] maps a chore made on this
  /// device to its server id (`ChoreRepository.resolveId`).
  LinkTally chore(String id, {String Function(String)? resolveId}) =>
      _either(chores, id, resolveId);

  static LinkTally _either(Map<String, LinkTally> byId, String id,
      String Function(String)? resolveId) {
    final own = byId[id];
    final resolved = resolveId?.call(id);
    if (resolved == null || resolved == id) return own ?? LinkTally.none;
    return (own ?? LinkTally.none) + (byId[resolved] ?? LinkTally.none);
  }

  /// Whether everything planned meal [id] needs is ticked, counting the
  /// lines of [earlier] meals too: a line two dinners share is for the first
  /// (`planList`), so a later dinner is in only once the earlier ones'
  /// lines are. Pass the meals planned before it in the same shop (the week
  /// on screen). False when no line is for it.
  bool mealAllIn(String id, {Iterable<String> earlier = const []}) {
    final own = meal(id);
    if (!own.allTicked) return false;
    for (final e in earlier) {
      final t = meal(e);
      if (t.total > 0 && !t.allTicked) return false;
    }
    return true;
  }

  static ThreadTallies fromRows(
      List<({String? meal, String? chore, int total, int ticked})> rows) {
    final meals = <String, LinkTally>{};
    final chores = <String, LinkTally>{};
    for (final row in rows) {
      final tally = LinkTally(total: row.total, ticked: row.ticked);
      if (row.meal case final id?) {
        meals[id] = (meals[id] ?? LinkTally.none) + tally;
      }
      if (row.chore case final id?) {
        chores[id] = (chores[id] ?? LinkTally.none) + tally;
      }
    }
    return ThreadTallies(meals: meals, chores: chores);
  }
}

/// Every link tally of household [groupId], from the device's own copy of
/// its lists: one grouped query, redone when a list line changes. Read one
/// meal or chore through [mealLinesProvider] and [choreSuppliesProvider],
/// which only notify when that one changes.
final threadTalliesProvider =
    StreamProvider.family<ThreadTallies, String>((ref, groupId) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchListItemLinkTallies(groupId).map(ThreadTallies.fromRows);
});

/// The lines for one planned meal: "every line for meal X is ticked" is
/// `allTicked`. For a dinner whose lines another, earlier dinner shares,
/// use [ThreadTallies.mealAllIn] with the week's earlier meals.
final mealLinesProvider = Provider.family<AsyncValue<LinkTally>,
    ({String groupId, String mealPlanId})>((ref, key) {
  return ref.watch(threadTalliesProvider(key.groupId)
      .select((tallies) => tallies.whenData((t) => t.meal(key.mealPlanId))));
});

/// The supply lines for one chore: "every supply line for chore Y is
/// ticked" is `allTicked`. Pass the chore's server id where it has one.
final choreSuppliesProvider =
    Provider.family<AsyncValue<LinkTally>, ({String groupId, String choreId})>(
        (ref, key) {
  return ref.watch(threadTalliesProvider(key.groupId)
      .select((tallies) => tallies.whenData((t) => t.chore(key.choreId))));
});
