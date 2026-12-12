import '../models/finance_models.dart';

/// How this household split an expense like the one being added, read off
/// the last one with the same description: the people, the mode and each
/// person's weight in that mode (1 for equal, a share count, or basis
/// points of a percentage).
class SplitPattern {
  const SplitPattern(this.mode, this.weights, {this.everyoneThen = false});

  final String mode;
  final Map<String, int> weights;

  /// An equal split between everyone the household's records show was
  /// around by then. Read as "everyone", so a person who has joined since
  /// is in it and nobody who was left out on purpose is.
  final bool everyoneThen;

  SplitPattern withEveryoneThen() =>
      SplitPattern(mode, weights, everyoneThen: true);
}

class HistoryGuess {
  const HistoryGuess({this.category, this.split});

  /// The category the household gave it last time; null for "other".
  final String? category;
  final SplitPattern? split;
}

/// A description reduced to what names the expense: lower case, no digits,
/// no punctuation ("Lidl 12.03." and "lidl" are the same shop).
String expenseKey(String description) => description
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\s]+', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// What the household did the last time it recorded [description], from
/// [history] (any order), or null when it never has. The household's own
/// choice beats any word list, and a correction teaches it: the corrected
/// expense is the next one this reads.
HistoryGuess? guessFromHistory(String description, List<Expense> history) {
  final key = expenseKey(description);
  if (key.length < 2) return null;
  Expense? last;
  for (final e in history) {
    if (expenseKey(e.description) != key) continue;
    if (last == null || e.date.isAfter(last.date)) last = e;
  }
  if (last == null) return null;
  final category = last.category.trim().toLowerCase();
  var split = splitPatternOf(last.splits);
  if (split != null && split.mode == 'equal') {
    // Who had shown up in the household's money by the last one's date.
    final around = <String>{};
    for (final e in history) {
      if (e.date.isAfter(last.date)) continue;
      around.add(e.payerId);
      for (final s in e.splits ?? const <Split>[]) {
        around.add(s.userId);
      }
    }
    if (split.weights.keys.toSet().containsAll(around)) {
      split = split.withEveryoneThen();
    }
  }
  return HistoryGuess(
    category: category.isEmpty || category == 'other' ? null : category,
    split: split,
  );
}

/// The split [splits] read as an equal split (amounts a cent apart), small
/// whole shares (amounts in a ratio of 12 or less), else percentages.
SplitPattern? splitPatternOf(List<Split>? splits) {
  final owing = [
    for (final s in splits ?? const <Split>[])
      if (s.amount > 0) s
  ];
  if (owing.isEmpty) return null;
  final amounts = [for (final s in owing) s.amount];
  final lo = amounts.reduce((a, b) => a < b ? a : b);
  final hi = amounts.reduce((a, b) => a > b ? a : b);
  if (hi - lo <= 1) {
    return SplitPattern('equal', {for (final s in owing) s.userId: 1});
  }
  final divisor = amounts.reduce(_gcd);
  final shares = [for (final a in amounts) a ~/ divisor];
  if (shares.every((s) => s <= 12)) {
    return SplitPattern('shares', {
      for (var i = 0; i < owing.length; i++) owing[i].userId: shares[i],
    });
  }
  final total = amounts.fold<int>(0, (a, b) => a + b);
  final points = [for (final a in amounts) (a * 10000 / total).round()];
  // Rounding can miss 100% by a point; the largest share takes it.
  final largest = points.indexOf(points.reduce((a, b) => a > b ? a : b));
  points[largest] += 10000 - points.fold<int>(0, (a, b) => a + b);
  return SplitPattern('percentage', {
    for (var i = 0; i < owing.length; i++) owing[i].userId: points[i],
  });
}

int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);
