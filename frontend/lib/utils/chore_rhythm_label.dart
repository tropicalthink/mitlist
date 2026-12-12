import '../l10n/app_localizations.dart';

/// How often a chore comes round, as a person says it: "Weekly",
/// "Every 2 weeks", "One-off".
String choreRhythmLabel(AppLocalizations l10n, String frequency, int interval) {
  if (interval > 1) {
    final every = switch (frequency) {
      'hourly' => l10n.choreEveryHours(interval),
      'daily' => l10n.choreEveryDays(interval),
      'weekly' => l10n.choreEveryWeeks(interval),
      'monthly' => l10n.choreEveryMonths(interval),
      'yearly' => l10n.choreEveryYears(interval),
      _ => null,
    };
    if (every != null) return every;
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
