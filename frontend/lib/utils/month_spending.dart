import '../models/finance_models.dart';
import 'expense_categories.dart';

/// One category's spending in a month, and in the month before.
class CategorySpending {
  const CategorySpending({
    required this.key,
    required this.cents,
    required this.previousCents,
    required this.expenses,
  });

  /// A named category key, or 'other'.
  final String key;
  final int cents;
  final int previousCents;

  /// This month's expenses in it, newest first.
  final List<Expense> expenses;
}

/// What the household spent in [month] by category, against the month
/// before, in the household currency.
class MonthSpending {
  const MonthSpending({
    required this.month,
    required this.total,
    required this.previousTotal,
    required this.categories,
  });

  final DateTime month;
  final int total;
  final int previousTotal;

  /// Biggest first; a category spent on only last month is listed too.
  final List<CategorySpending> categories;
}

/// An expense's value in the household currency.
int householdCents(Expense e) => e.baseAmount > 0 ? e.baseAmount : e.amount;

/// The first day of [date]'s month, local time.
DateTime monthOf(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month);
}

MonthSpending monthSpending(List<Expense> expenses, DateTime month) {
  final current = DateTime(month.year, month.month);
  final previous = DateTime(month.year, month.month - 1);
  final now = <String, List<Expense>>{};
  final before = <String, int>{};
  for (final e in expenses) {
    final key = isNamedExpenseCategory(e.category)
        ? e.category.trim().toLowerCase()
        : 'other';
    final m = monthOf(e.date);
    if (m == current) {
      (now[key] ??= []).add(e);
    } else if (m == previous) {
      before[key] = (before[key] ?? 0) + householdCents(e);
    }
  }
  int sum(List<Expense> list) =>
      list.fold<int>(0, (a, e) => a + householdCents(e));
  final categories = [
    for (final key in {...now.keys, ...before.keys})
      CategorySpending(
        key: key,
        cents: sum(now[key] ?? const []),
        previousCents: before[key] ?? 0,
        expenses: [...?now[key]]..sort((a, b) => b.date.compareTo(a.date)),
      ),
  ]..sort((a, b) {
      final byNow = b.cents.compareTo(a.cents);
      return byNow != 0 ? byNow : b.previousCents.compareTo(a.previousCents);
    });
  return MonthSpending(
    month: current,
    total: categories.fold<int>(0, (a, c) => a + c.cents),
    previousTotal: categories.fold<int>(0, (a, c) => a + c.previousCents),
    categories: categories,
  );
}
