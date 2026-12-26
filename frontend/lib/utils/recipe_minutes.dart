import '../l10n/app_localizations.dart';

/// How long a recipe takes, as people say it: "45 min", "3 h 35 min".
String recipeMinutes(int minutes, AppLocalizations l10n) {
  if (minutes < 60) return l10n.recipeMinLabel(minutes);
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0
      ? l10n.cookModeTimerHours('$hours')
      : l10n.cookModeTimerHoursMinutes('$hours', '$rest');
}
