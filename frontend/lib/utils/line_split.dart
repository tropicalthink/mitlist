import 'dart:math' as math;

/// A priced line of an itemised expense: a receipt's line, or one typed into
/// the notes as "Oat milk 2.49".
class ExpenseLine {
  const ExpenseLine(this.name, this.cents);

  final String name;
  final int cents;
}

final RegExp _pricedLine =
    RegExp(r'^\s*(.*?\S)\s+(-?\d{1,6}[.,]\d{2})\s*$', multiLine: false);

/// The priced lines in [notes], one per line as the receipt scan writes them
/// ("ORANGE NET 2.49"); empty unless there are at least two, since one line
/// is no itemisation.
List<ExpenseLine> parseExpenseLines(String notes) {
  final lines = <ExpenseLine>[];
  for (final raw in notes.split('\n')) {
    final match = _pricedLine.firstMatch(raw);
    if (match == null) continue;
    final cents =
        (double.parse(match.group(2)!.replaceAll(',', '.')) * 100).round();
    lines.add(ExpenseLine(match.group(1)!, cents));
  }
  return lines.length >= 2 ? lines : const [];
}

/// A line's name reduced to its words ("OATLY  Hafer 1L" -> "oatly hafer l"),
/// so the same product on another receipt finds what the household chose.
String lineKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\s]+', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// What the household's own records say about who a line is for.
class LineEvidence {
  const LineEvidence({this.addedBy = const {}, this.chosen = const {}});

  /// Per key (a canonical item id or a [lineKey]), how many times each
  /// person put it on a shopping list.
  final Map<String, Map<String, int>> addedBy;

  /// Per key, the people it was split between the last time someone split a
  /// receipt by item. The household's own choice beats everything else.
  final Map<String, Set<String>> chosen;

  /// Each person's share of everything put on the household's lists.
  Map<String, double> get overallShare {
    final totals = <String, int>{};
    for (final counts in addedBy.values) {
      counts.forEach((user, n) => totals[user] = (totals[user] ?? 0) + n);
    }
    final sum = totals.values.fold<int>(0, (a, b) => a + b);
    if (sum == 0) return const {};
    return {for (final e in totals.entries) e.key: e.value / sum};
  }
}

/// Who a line is for when nobody has said: the people it was split between
/// last time; else the one person who puts it on the lists far more than
/// they put things on the lists in general (Ana's oat milk, not the milk the
/// person who keeps the list adds every week); else everyone. Unsure means
/// everyone, which is what an equal split already does.
Set<String> defaultLinePeople({
  required List<String> keys,
  required List<String> members,
  required LineEvidence evidence,
  Map<String, double>? overallShare,
}) {
  final everyone = members.toSet();
  for (final key in keys) {
    final last = evidence.chosen[key]?.intersection(everyone);
    if (last != null && last.isNotEmpty) return last;
  }
  final share = overallShare ?? evidence.overallShare;
  for (final key in keys) {
    final counts = evidence.addedBy[key];
    if (counts == null) continue;
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    if (total < 2) continue;
    final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    if (!everyone.contains(top.key)) continue;
    final itemShare = top.value / total;
    final usual = share[top.key] ?? 0;
    if (itemShare >= 0.9 && usual > 0 && itemShare / usual >= 1.6) {
      return {top.key};
    }
  }
  return everyone;
}

/// Each person's part of [totalCents] when every line is split equally
/// between its people: the lines' shares, scaled to the total (a discount,
/// a deposit or a line the scan missed spreads in proportion), whole cents
/// by largest remainder, so the parts add up to the total exactly.
Map<String, int> lineSplitAmounts(
  List<ExpenseLine> lines,
  List<Set<String>> people,
  int totalCents,
) {
  final raw = <String, double>{};
  for (var i = 0; i < lines.length; i++) {
    final who = people[i];
    if (who.isEmpty) continue;
    for (final user in who) {
      raw[user] = (raw[user] ?? 0) + lines[i].cents / who.length;
    }
  }
  // Someone whose lines are only a discount owes nothing, not less than
  // nothing; the rest share the total.
  final owing = {for (final e in raw.entries) e.key: math.max(0.0, e.value)};
  final sum = owing.values.fold<double>(0, (a, b) => a + b);
  if (raw.isEmpty || sum <= 0) return const {};
  final exact = {
    for (final e in owing.entries) e.key: e.value * totalCents / sum,
  };
  final floors = {for (final e in exact.entries) e.key: e.value.floor()};
  var left = totalCents - floors.values.fold<int>(0, (a, b) => a + b);
  final byRemainder = exact.keys.toList()
    ..sort(
        (a, b) => (exact[b]! - floors[b]!).compareTo(exact[a]! - floors[a]!));
  for (final user in byRemainder) {
    if (left <= 0) break;
    floors[user] = floors[user]! + 1;
    left--;
  }
  return {
    for (final e in floors.entries)
      if (e.value > 0) e.key: e.value,
  };
}
