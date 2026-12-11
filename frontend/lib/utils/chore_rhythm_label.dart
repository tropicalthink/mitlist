import '../l10n/app_localizations.dart';

/// How often a chore comes round, as a person says it: "Weekly",
/// "Every 2 weeks", "One-off".
String choreRhythmLabel(AppLocalizations l10n, String frequency, int interval) {
  if (interval > 1) {
    final unit = switch (frequency) {
      'hourly' => l10n.choreCreationUnitHourPlural,
      'daily' => l10n.choreCreationUnitDayPlural,
      'weekly' => l10n.choreCreationUnitWeekPlural,
      'monthly' => l10n.choreCreationUnitMonthPlural,
      'yearly' => l10n.choreCreationUnitYearPlural,
      _ => '',
    };
    if (unit.isNotEmpty) return l10n.choreEveryInterval(interval, unit);
  }
  return switch (frequency) {
    'hourly' => l10n.choreFrequencyHourly,
    'daily' => l10n.choreFrequencyDaily,
    'weekly' => l10n.choreFrequencyWeekly,
    'monthly' => l10n.choreFrequencyMonthly,
    'yearly' => l10n.choreFrequencyYearly,
    'adaptive' => l10n.choreFrequencyAsNeeded,
    _ => l10n.choreFrequencyOneOff,
  };
}
