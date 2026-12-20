import '../../utils/household_cooks.dart';

/// What a keepsake on the pinwall board marks (plan 072, tier 4).
enum KeepsakeKind {
  /// The household's first month: "One month here."
  householdMonth,

  /// A year, or several, since the household began: "A year here."
  householdYears,

  /// A recipe cooked a round number of times: "Cooked here 10 times."
  recipeCooks,
}

/// A household first or anniversary, derived from the household's own rows
/// (never stored, so every phone finds the same ones and none comes back
/// after a reinstall). About the household and its things, never a person.
class KeepsakeFact {
  const KeepsakeFact({
    required this.id,
    required this.kind,
    required this.at,
    required this.title,
    this.count = 1,
  });

  /// Stable across phones: what it is about and which one.
  final String id;
  final KeepsakeKind kind;

  /// When it became true.
  final DateTime at;

  /// What the note is about: the household's name or the recipe's title.
  final String title;

  /// Years, or cooks.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is KeepsakeFact &&
      other.id == id &&
      other.kind == kind &&
      other.at == at &&
      other.title == title &&
      other.count == count;

  @override
  int get hashCode => Object.hash(id, kind, at, title, count);

  @override
  String toString() => 'KeepsakeFact($id, $at)';
}

/// A keepsake arrives at most once a week per household (Budgets): one
/// that comes true within a week of the last waits for the week to pass.
const keepsakeSpacing = Duration(days: 7);

/// How long a keepsake stays pinned after it arrives, unless taken down.
const keepsakeStay = Duration(days: 14);

/// The cook counts a recipe's keepsake marks.
const keepsakeCookCounts = [10, 25, 50, 100];

/// [months] calendar months after [from], on the same day or the month's
/// last when it is shorter (31 January, one month on: 28 February).
DateTime addMonths(DateTime from, int months) {
  final target = DateTime(from.year, from.month + months, 1);
  final last = DateTime(target.year, target.month + 1, 0).day;
  return DateTime(target.year, target.month,
      from.day > last ? last : from.day, from.hour, from.minute);
}

/// The household's month and years, up to [now]. [createdAt] is when the
/// household was made, as the server has it.
List<KeepsakeFact> householdKeepsakes({
  required String groupId,
  required String name,
  required DateTime createdAt,
  required DateTime now,
}) {
  final start = createdAt.toLocal();
  final facts = <KeepsakeFact>[];
  final month = addMonths(start, 1);
  if (!month.isAfter(now)) {
    facts.add(KeepsakeFact(
      id: 'month:$groupId',
      kind: KeepsakeKind.householdMonth,
      at: month,
      title: name,
    ));
  }
  for (var years = 1;; years++) {
    final at = addMonths(start, 12 * years);
    if (at.isAfter(now)) break;
    facts.add(KeepsakeFact(
      id: 'years:$groupId:$years',
      kind: KeepsakeKind.householdYears,
      at: at,
      title: name,
      count: years,
    ));
  }
  return facts;
}

/// One recipe as the keepsakes read it: the server's all-time count is only
/// the household's own when [groupId] is the household.
typedef KeepsakeRecipe = ({
  String id,
  String title,
  String? groupId,
  int? cookCount,
});

/// The cooks that made a recipe's count round ([keepsakeCookCounts]), with
/// the day each happened. Only where the day is known for sure: the cooks
/// list covers a year, so the all-time count says how many came before it;
/// without that count nothing is said.
List<KeepsakeFact> recipeKeepsakes({
  required HouseholdCooks cooks,
  required Iterable<KeepsakeRecipe> recipes,
}) {
  final groupId = cooks.groupId;
  if (groupId == null) return const [];
  final byRecipe = <String, List<DateTime>>{};
  for (final c in cooks.cooks) {
    (byRecipe[c.recipeId] ??= []).add(c.cookedAt);
  }
  final facts = <KeepsakeFact>[];
  for (final recipe in recipes) {
    final known = byRecipe[recipe.id];
    if (known == null || recipe.groupId != groupId) continue;
    final server = recipe.cookCount;
    if (server == null) continue;
    final total = cooks
        .tallyOf(recipe.id, recipeGroupId: recipe.groupId, serverCount: server)
        .count;
    final days = [...known]..sort();
    // Cooks older than the list: the all-time count is ahead of it.
    final before = total - days.length;
    if (before < 0) continue;
    for (final n in keepsakeCookCounts) {
      final i = n - 1 - before;
      if (i < 0 || i >= days.length) continue;
      facts.add(KeepsakeFact(
        id: 'cooks:${recipe.id}:$n',
        kind: KeepsakeKind.recipeCooks,
        at: days[i].toLocal(),
        title: recipe.title,
        count: n,
      ));
    }
  }
  return facts;
}

/// The keepsake on the board at [now], or null: each arrives the day it came
/// true, or a week after the one before if that is later, and stays
/// [keepsakeStay]. A keepsake taken down ([removed]) still holds its week,
/// so every phone agrees which one is up.
KeepsakeFact? keepsakeOnBoard(
  Iterable<KeepsakeFact> facts, {
  required DateTime now,
  Set<String> removed = const {},
}) {
  final sorted = [...facts]..sort((a, b) {
      final at = a.at.compareTo(b.at);
      return at != 0 ? at : a.id.compareTo(b.id);
    });
  DateTime? previous;
  KeepsakeFact? shown;
  for (final fact in sorted) {
    var arrives = fact.at;
    if (previous != null) {
      final next = previous.add(keepsakeSpacing);
      if (next.isAfter(arrives)) arrives = next;
    }
    if (arrives.isAfter(now)) break;
    previous = arrives;
    final up = now.isBefore(arrives.add(keepsakeStay));
    shown = up && !removed.contains(fact.id) ? fact : null;
  }
  return shown;
}
