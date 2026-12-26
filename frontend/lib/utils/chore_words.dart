import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../models/group_models.dart' show GroupMemberProfile;
import 'calendar_days.dart';
import 'chore_day.dart';
import 'chore_turn.dart';
import 'member_names.dart';

/// The people of a household as its chores name them: first names, "You" for
/// the reader, and whoever moved out still by name on what they did.
class ChorePeople {
  ChorePeople({
    required this.me,
    required this.fullNames,
    this.living = const [],
    this.former = const {},
  }) : names = shortMemberNames(fullNames);

  /// The household's [members], as [me] sees them.
  factory ChorePeople.of(
    Iterable<GroupMemberProfile> members, {
    required String? me,
  }) =>
      ChorePeople(
        me: me,
        fullNames: {for (final m in members) m.userId: m.displayName},
        living: [
          for (final m in members)
            if (m.isActive && m.userId == me) m.userId,
          for (final m in members)
            if (m.isActive && m.userId != me) m.userId,
        ],
        former: {
          for (final m in members)
            if (!m.isActive) m.userId,
        },
      );

  static final none = ChorePeople(me: null, fullNames: const {});

  final String? me;
  final Map<String, String> fullNames;
  final Map<String, String> names;

  /// Who lives there now, the reader first.
  final List<String> living;

  /// Who no longer does.
  final Set<String> former;

  /// Whether there is anyone to pass a turn to.
  bool get together => living.length > 1;

  bool isMe(String? id) => id != null && (id.isEmpty || id == me);

  /// "You", "Ana", or "Someone" while the household's people are not known.
  String called(AppLocalizations l10n, String? id) =>
      isMe(id) ? l10n.activityYou : names[id] ?? l10n.choreLedgerSomeone;

  /// The letter, or two, a badge shows.
  String initials(String? id) => switch (names[id]) {
        final String name when name.trim().isNotEmpty => name
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => firstLetter(w))
            .join(),
        _ => '?',
      };
}

/// How the turn moves on between people ("Take turns").
String choreOrderLabel(AppLocalizations l10n, String assignmentType) =>
    switch (assignmentType) {
      'who-least-did-first' => l10n.choreCreationAssignLeastDone,
      'random' => l10n.choreCreationAssignRandom,
      'in-alphabetical-order' => l10n.choreCreationAssignAlphabetical,
      _ => l10n.choreCreationAssignTakeTurns,
    };

/// "Always Ana", and "Always you" to Ana.
String choreAlwaysLabel(AppLocalizations l10n, ChorePeople people, String id) =>
    people.isMe(id)
        ? l10n.choreWhoAlwaysYou
        : l10n.choreWhoAlways(people.called(l10n, id));

/// How big a job it is.
String choreEffortLabel(AppLocalizations l10n, int effort) => switch (effort) {
      1 => l10n.choreEffortQuick,
      3 => l10n.choreEffortBig,
      _ => l10n.choreEffortMedium,
    };

/// The day a turn is for, inside a line: "today", "tomorrow", the weekday
/// within the week ahead, else the date.
String choreDay(AppLocalizations l10n, DateTime day, {DateTime? now}) {
  final ahead = daysBetween(now ?? DateTime.now(), day);
  if (ahead <= 0) return l10n.momentDayToday;
  if (ahead == 1) return l10n.momentDayTomorrow;
  if (ahead < 7) return DateFormat.EEEE(l10n.localeName).format(day);
  return DateFormat.MMMd(l10n.localeName).format(day);
}

/// Who did it last and how long ago: "Ana did it 8 days ago". Days while
/// they can be counted, then weeks, then only that it is a while.
String choreLastWords(
  AppLocalizations l10n,
  TimeDone? last,
  ChorePeople people, {
  DateTime? now,
}) {
  if (last == null) return l10n.choreNotDoneYet;
  final days = daysBetween(last.on, now ?? DateTime.now()).clamp(0, 9999);
  final weeks = (days / 7).round();
  final mine = people.isMe(last.by);
  final name = people.called(l10n, last.by);
  if (days <= 20) {
    return mine
        ? l10n.choreLastDoneYou(days)
        : l10n.choreLastDoneBy(name, days);
  }
  if (weeks <= 9) {
    return mine
        ? l10n.choreLastDoneYouWeeks(weeks)
        : l10n.choreLastDoneByWeeks(name, weeks);
  }
  return mine ? l10n.choreLastDoneYouLong : l10n.choreLastDoneByLong(name);
}

/// Whose turn it is and when, or, once its day has come for the reader or
/// for anyone, who did it last: the one line under a chore's name.
String choreRowWords(
  AppLocalizations l10n,
  ChoreTurn turn,
  ChorePeople people, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  if (turn.over) return choreLastWords(l10n, turn.last, people, now: today);
  switch (turn.place) {
    case ChorePlace.yours || ChorePlace.anyone:
      return choreLastWords(l10n, turn.last, people, now: today);
    case ChorePlace.putAway:
      return choreLastWords(l10n, turn.last, people, now: today);
    case ChorePlace.later when turn.due == null:
      return l10n.choreWhenNeeded;
    case ChorePlace.coming || ChorePlace.later:
      final due = turn.due;
      final who = turn.holder == null && !turn.mine
          ? null
          : turn.mine
              ? l10n.activityYou
              : people.called(l10n, turn.holder);
      if (turn.isNow) {
        return who == null || turn.mine
            ? toBeginningOfSentenceCase(l10n.momentDayToday)
            : l10n.choreSomeonesTurn(who);
      }
      final day = toBeginningOfSentenceCase(choreDay(l10n, due!, now: today));
      return who == null || !people.together ? day : '$day · $who';
  }
}

/// "Sam's away, this one's yours till Thursday.", for a turn of the reader's
/// passed on for a housemate's time away that is not over; else null.
String? choreHandedLine(
    AppLocalizations l10n, ChoreTurn turn, ChorePeople people,
    {DateTime? now}) {
  final from = turn.current.pendingAssignment;
  if (from == null || !turn.mine || !turn.current.turnOpen) return null;
  if (!from.handedForAway) return null;
  final today = dateOnly(now ?? DateTime.now());
  final until = from.awayEndsOn!;
  if (until.isBefore(today)) return null;
  final name = people.names[from.handedFrom];
  if (name == null) return null;
  return daysBetween(today, until) < 7
      ? l10n.momentAwayHandedDay(
          name, DateFormat.EEEE(l10n.localeName).format(until))
      : l10n.momentAwayHandedDate(
          name, DateFormat.MMMd(l10n.localeName).format(until));
}

/// The change to the plan [offer] is about, as a question answered with one
/// of two buttons; null for a kind this app does not know.
({String text, String yes})? choreOfferWords(
    AppLocalizations l10n, Chore chore, ChoreOffer offer) {
  switch (offer.kind) {
    case 'put_away':
      return (
        text: l10n.choreOfferPutAway(
            chore.name, (offer.quietDays / 7).round().clamp(1, 99)),
        yes: l10n.chorePutAwayAction,
      );
    case 'rhythm':
      final weeks = offer.everyDays % 7 == 0;
      return (
        text: l10n.choreOfferRhythm(chore.name, offer.everyDays),
        yes: weeks
            ? l10n.choreEveryWeeks(offer.everyDays ~/ 7)
            : l10n.choreEveryDays(offer.everyDays),
      );
    case 'weekday':
      final index = choreWeekdays.indexOf(offer.weekday);
      if (index < 0) return null;
      // 1 January 2024 was a Monday.
      final day =
          DateFormat.EEEE(l10n.localeName).format(DateTime(2024, 1, 1 + index));
      return (
        text: l10n.choreOfferWeekday(chore.name, day, offer.times),
        yes: l10n.choreOfferWeekdayYes(day),
      );
    case 'mine':
      return (
        text: l10n.choreOfferMine(chore.name, offer.times),
        yes: l10n.choreOfferMineYes,
      );
  }
  return null;
}

/// Why the turn is whose it is, in one sentence.
String? choreWhyWords(
    AppLocalizations l10n, ChoreTurn turn, ChorePeople people) {
  if (turn.place == ChorePlace.putAway) return l10n.chorePutAwayWhy;
  final handed = choreHandedLine(l10n, turn, people);
  if (handed != null) return handed;
  if (turn.place == ChorePlace.anyone && turn.holder != null) {
    return l10n.choreWhyWaiting;
  }
  final why = choreWhy(turn.current);
  if (why == ChoreWhy.nobody) return l10n.choreWhyNobody;
  if (!people.together) return null;
  final mine = turn.mine;
  if (turn.holder == null && !mine) return null;
  final name = people.called(l10n, turn.holder);
  final fromId = turn.current.pendingAssignment?.handedFrom;
  final from = people.called(l10n, fromId);
  switch (why) {
    case ChoreWhy.nobody:
      return l10n.choreWhyNobody;
    case ChoreWhy.taken when mine:
      return l10n.choreWhyTakenYou(from);
    case ChoreWhy.given || ChoreWhy.away || ChoreWhy.left || ChoreWhy.taken:
      return mine
          ? l10n.choreWhyGivenYou(from)
          : people.isMe(fromId)
              ? l10n.choreWhyGivenAway(name)
              : l10n.choreWhyGiven(name, from);
    case ChoreWhy.always:
      return mine ? l10n.choreWhyAlwaysYou : l10n.choreWhyAlways(name);
    case ChoreWhy.least:
      return mine ? l10n.choreWhyLeastYou : l10n.choreWhyLeast(name);
    case ChoreWhy.lot:
      return mine ? l10n.choreWhyLotYou : l10n.choreWhyLot(name);
    case ChoreWhy.round:
      return mine ? l10n.choreWhyRoundYou : l10n.choreWhyRound(name);
  }
}
