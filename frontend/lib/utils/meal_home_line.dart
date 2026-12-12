import '../l10n/app_localizations.dart';
import 'meal_servings.dart';

/// A member's first name for who-is-home lines; "Someone" when the profile
/// has no name.
String memberFirstName(String displayName, AppLocalizations l10n) {
  final name = displayName.trim();
  return name.isEmpty
      ? l10n.calendarExternalSomeone
      : name.split(RegExp(r'\s+')).first;
}

/// "3 of 4 home · Jonas away", naming who is away when one or two are;
/// "Only Mira home" when one is, so the evening can be something easy. The
/// meal planner and Home say it the same way.
String mealHomeLine(
  MealHome home,
  String Function(String userId) nameOf,
  AppLocalizations l10n,
) {
  if (home.count == 0) return l10n.mealPlanNobodyHome;
  if (home.count == 1) return l10n.mealPlanOnlyHome(nameOf(home.home.single));
  final count = l10n.mealPlanHomeCount(home.count, home.householdSize);
  final away = home.away;
  if (away.length > 2) return count;
  final names = away.length == 1
      ? nameOf(away.single)
      : l10n.mealPlanHomeNamesPair(nameOf(away[0]), nameOf(away[1]));
  return '$count · ${l10n.mealPlanHomeAway(away.length, names)}';
}
