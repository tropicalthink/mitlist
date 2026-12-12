import '../l10n/app_localizations.dart';
import 'household_cooks.dart';

/// The quiet line a recipe shows about its cooks: "Cooked 4 times · last
/// 12 days ago", "Cooked once · yesterday"; null when never cooked.
String? cookedSummary(CookTally tally, AppLocalizations l10n, {DateTime? now}) {
  if (tally.count <= 0) return null;
  final count = l10n.recipeCookedCount(tally.count);
  final last = tally.last;
  if (last == null) return count;
  final when = cookedAgo(last, now ?? DateTime.now(), l10n);
  return '$count · ${tally.count == 1 ? when : l10n.recipeCookedLast(when)}';
}

/// How long ago [at] was, in calendar days up to two weeks, then weeks up
/// to two months, then months.
String cookedAgo(DateTime at, DateTime now, AppLocalizations l10n) {
  final a = at.toLocal(), n = now.toLocal();
  final days = DateTime.utc(n.year, n.month, n.day)
      .difference(DateTime.utc(a.year, a.month, a.day))
      .inDays
      .clamp(0, 1 << 20);
  if (days < 14) return l10n.recipeCookedDaysAgo(days);
  if (days < 61) return l10n.recipeCookedWeeksAgo(days ~/ 7);
  return l10n.recipeCookedMonthsAgo(days ~/ 30);
}
