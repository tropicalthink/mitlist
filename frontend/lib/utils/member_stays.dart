import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import 'calendar_days.dart';

/// How far ahead a temporary member's last day is mentioned on Chores and
/// Money (D-62). Household settings always show it.
const kStaySoonDays = 14;

/// Active members whose last day is today or within [kStaySoonDays] days,
/// soonest first.
List<GroupMemberProfile> leavingSoon(
  Iterable<GroupMemberProfile> members, {
  DateTime? now,
}) {
  final today = _day(now ?? DateTime.now());
  final until = addDays(today, kStaySoonDays);
  return [
    for (final m in members)
      if (m.isActive)
        if (m.leavesOn case final day?)
          if (!day.isBefore(today) && !day.isAfter(until)) m,
  ]..sort((a, b) => a.leavesOn!.compareTo(b.leavesOn!));
}

/// One quiet line about who leaves soon: the reader's own last day first,
/// else "Lea leaves on Jan 10", else "Leaving soon: Lea, Sam, Noor, 4 more".
/// [settleUp] adds the nudge to settle before going (the Money tab);
/// [only] keeps the members it names to those (people with something to
/// settle). Null when nobody leaves soon.
String? stayLine({
  required AppLocalizations l10n,
  required Iterable<GroupMemberProfile> members,
  required String? myUserId,
  bool settleUp = false,
  Set<String>? only,
  DateTime? now,
}) {
  final soon = [
    for (final m in leavingSoon(members, now: now))
      if (only == null || only.contains(m.userId)) m,
  ];
  if (soon.isEmpty) return null;
  String day(DateTime d) => DateFormat.MMMd(l10n.localeName).format(d);
  final mine = soon.where((m) => m.userId == myUserId).firstOrNull;
  if (mine != null) {
    return settleUp
        ? l10n.moneyStaySettleYou(day(mine.leavesOn!))
        : l10n.memberStaySetYou(day(mine.leavesOn!));
  }
  if (soon.length == 1) {
    final m = soon.single;
    return settleUp
        ? l10n.moneyStaySettleOne(_firstName(m.displayName), day(m.leavesOn!))
        : l10n.memberStaySet(_firstName(m.displayName), day(m.leavesOn!));
  }
  const shown = 3;
  final names = [
    for (final m in soon.take(soon.length <= shown + 1 ? soon.length : shown))
      _firstName(m.displayName),
  ];
  if (names.length < soon.length) {
    names.add(l10n.choreMorePeople(soon.length - names.length));
  }
  return l10n.memberStayMany(names.join(', '));
}

String _firstName(String name) {
  final trimmed = name.trim();
  final space = trimmed.indexOf(' ');
  return space <= 0 ? trimmed : trimmed.substring(0, space);
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);
