import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import 'calendar_days.dart';

/// The heading over the things of one [day], the same on every page that
/// tells what happened when: "Today", "Yesterday", "Thursday, 24 December",
/// and the year once it is another one. It begins with a capital in every
/// language, as a heading does.
String dayHeading(AppLocalizations l10n, DateTime day, {DateTime? now}) {
  final local = day.toLocal();
  final today = now ?? DateTime.now();
  final format = local.year == today.year
      ? DateFormat.MMMMEEEEd(l10n.localeName)
      : DateFormat.yMMMMd(l10n.localeName);
  return switch (daysBetween(local, today)) {
    0 => l10n.expenseToday,
    1 => l10n.expenseYesterday,
    _ => toBeginningOfSentenceCase(format.format(local), l10n.localeName),
  };
}
