import '../models/finance_models.dart';
import 'expense_history_guess.dart' show expenseKey;

/// The rhythm [description] has been added on lately, when it looks like a
/// bill: the last two times and [today] a month apart (26 to 35 days) or a
/// week apart (6 to 8 days), for about the same amount each time (within
/// 15%, [amountCents] too when typed). 'monthly', 'weekly' or null.
String? repeatRhythm(
  String description,
  DateTime today,
  List<Expense> history, {
  int? amountCents,
}) {
  final key = expenseKey(description);
  if (key.length < 2) return null;
  final same = [
    for (final e in history)
      if (expenseKey(e.description) == key) e,
  ]..sort((a, b) => a.date.compareTo(b.date));
  if (same.length < 2) return null;
  final last = same[same.length - 1];
  final before = same[same.length - 2];
  int days(DateTime a, DateTime b) {
    final x = a.toLocal(), y = b.toLocal();
    return DateTime(y.year, y.month, y.day)
        .difference(DateTime(x.year, x.month, x.day))
        .inDays;
  }

  final gaps = [days(before.date, last.date), days(last.date, today)];
  final String rhythm;
  if (gaps.every((g) => g >= 26 && g <= 35)) {
    rhythm = 'monthly';
  } else if (gaps.every((g) => g >= 6 && g <= 8)) {
    rhythm = 'weekly';
  } else {
    return null;
  }
  final amounts = [
    before.amount,
    last.amount,
    if (amountCents != null && amountCents > 0) amountCents,
  ];
  final lo = amounts.reduce((a, b) => a < b ? a : b);
  final hi = amounts.reduce((a, b) => a > b ? a : b);
  if (lo <= 0 || hi > lo * 1.15) return null;
  return rhythm;
}

/// When a rule made today for [rhythm] first charges: a month or a week
/// after [date].
DateTime firstRepeatAfter(DateTime date, String rhythm) {
  final d = date.toLocal();
  if (rhythm == 'weekly') return DateTime(d.year, d.month, d.day + 7);
  // The 31st falls on a short month's last day.
  final lastDay = DateTime(d.year, d.month + 2, 0).day;
  return DateTime(d.year, d.month + 1, d.day > lastDay ? lastDay : d.day);
}
