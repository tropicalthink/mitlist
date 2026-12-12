import '../l10n/app_localizations.dart';

/// "Every day", "Every 2 weeks": how often a chore with [frequency] repeats,
/// as one phrase so "every" agrees with its unit in each language ("Jeden
/// Tag", "Toutes les semaines"). Null for a frequency counted in no unit
/// (one-off, as needed).
String? choreRepeatLabel(
  AppLocalizations l10n,
  String frequency,
  int interval,
) =>
    switch (frequency) {
      'hourly' => l10n.choreEveryHour(interval),
      'daily' => l10n.choreEveryDay(interval),
      'weekly' => l10n.choreEveryWeek(interval),
      'monthly' => l10n.choreEveryMonth(interval),
      'yearly' => l10n.choreEveryYear(interval),
      _ => null,
    };
