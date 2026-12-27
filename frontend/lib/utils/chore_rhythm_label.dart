import '../l10n/app_localizations.dart';

/// How often a chore comes round, as a person says it: "Every week",
/// "Every 2 weeks", "One-off".
String choreRhythmLabel(AppLocalizations l10n, String frequency, int interval) {
  final every = interval < 1 ? 1 : interval;
  return switch (frequency) {
    'hourly' => l10n.choreEveryHours(every),
    'daily' => l10n.choreEveryDays(every),
    'weekly' => l10n.choreEveryWeeks(every),
    'monthly' => l10n.choreEveryMonths(every),
    'yearly' => l10n.choreEveryYears(every),
    'adaptive' => l10n.choreWhenNeeded,
    _ => l10n.choreFrequencyOneOff,
  };
}
