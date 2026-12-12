import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/weekly_summary_models.dart';

/// What got done in the week behind, one phrase each: "6 chores done",
/// "14 things bought". Empty when nothing was.
List<String> weekStoryDone(WeekStory story, AppLocalizations l10n) => [
      if (story.choresDone > 0) l10n.weekStoryChoresDone(story.choresDone),
      if (story.itemsBought > 0) l10n.weekStoryItemsBought(story.itemsBought),
      if (story.mealsHad > 0) l10n.weekStoryMealsHad(story.mealsHad),
    ];

/// What is coming in the week from [today]: each bill with its day, then the
/// chores due and the meals planned. Empty when nothing is.
List<String> weekStoryAhead(
  WeekStory story,
  AppLocalizations l10n,
  DateTime today,
) {
  final day = DateTime(today.year, today.month, today.day);
  return [
    for (final bill in story.billsAhead)
      switch (DateTime.utc(bill.due.year, bill.due.month, bill.due.day)
          .difference(DateTime.utc(day.year, day.month, day.day))
          .inDays) {
        0 => l10n.weekStoryBillToday(bill.name),
        1 => l10n.weekStoryBillTomorrow(bill.name),
        _ => l10n.weekStoryBillOn(
            bill.name, DateFormat.EEEE(l10n.localeName).format(bill.due)),
      },
    if (story.choresAhead > 0) l10n.weekStoryChoresAhead(story.choresAhead),
    if (story.mealsAhead > 0) l10n.weekStoryMealsAhead(story.mealsAhead),
  ];
}

/// The week in one paragraph, as the Monday push says it: "Last week: 6
/// chores done, 14 things bought. This week: Rent due Friday." Empty when
/// nothing was done and nothing is coming.
String weekStoryBody(WeekStory story, AppLocalizations l10n, DateTime today) {
  final done = weekStoryDone(story, l10n);
  final ahead = weekStoryAhead(story, l10n, today);
  return [
    if (done.isNotEmpty) l10n.weekStoryLastWeek(done.join(', ')),
    if (ahead.isNotEmpty) l10n.weekStoryThisWeek(ahead.join(', ')),
  ].join(' ');
}
