import '../models/group_models.dart';

/// Who moved in first decides (D-82). These read the roster the server
/// sends: `first_joined_at` (a rejoin keeps it), ties by user id.

/// How long a guest may go unseen before anyone can remove them at once.
const kQuietGuestDays = 7;

/// How long a "Moved out" gives the person asked about to answer.
const kMovedOutNoticeDays = 7;

/// [members] in move-in order, longest-standing first. Anyone the server
/// gave no move-in day goes last, in the order they came.
List<GroupMemberProfile> byMoveIn(Iterable<GroupMemberProfile> members) {
  final list = List.of(members);
  final position = {for (var i = 0; i < list.length; i++) list[i].userId: i};
  list.sort((a, b) {
    final at = a.firstJoinedAt, bt = b.firstJoinedAt;
    if (at == null || bt == null) {
      if (at != null) return -1;
      if (bt != null) return 1;
      return position[a.userId]!.compareTo(position[b.userId]!);
    }
    final byDay = at.compareTo(bt);
    return byDay != 0 ? byDay : a.userId.compareTo(b.userId);
  });
  return list;
}

/// The active member who moved in first; null when nobody is known.
GroupMemberProfile? longestStanding(Iterable<GroupMemberProfile> members) {
  for (final m in byMoveIn(members)) {
    if (m.isActive && m.firstJoinedAt != null) return m;
  }
  return null;
}

/// Whether someone in [roster] (former members too) moved in before [userId]:
/// they joined a household someone else started. Null when it cannot be told.
bool? movedInAfterSomeone(
  Iterable<GroupMemberProfile> roster,
  String? userId,
) {
  if (userId == null) return null;
  final ordered = byMoveIn(roster);
  final index = ordered.indexWhere((m) => m.userId == userId);
  if (index < 0 || ordered[index].firstJoinedAt == null) return null;
  return index > 0;
}

/// Whole days since [moment], at least 0.
int daysSince(DateTime moment, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(moment.toLocal()).inDays;
  return diff < 0 ? 0 : diff;
}

/// A guest nobody has seen for [kQuietGuestDays] days: shown faded, with
/// when they were last here.
bool isQuietGuest(GroupMemberProfile member, {DateTime? now}) {
  final seen = member.lastSeenAt;
  return member.isActive &&
      seen != null &&
      daysSince(seen, now: now) >= kQuietGuestDays;
}

/// The reader's own membership while someone else has said they moved out
/// and the day still stands; null otherwise.
GroupMemberProfile? movedOutAskOn(
  Iterable<GroupMemberProfile> roster,
  String? me,
) {
  if (me == null) return null;
  for (final m in roster) {
    if (m.userId == me &&
        m.isActive &&
        m.isAskedAbout &&
        m.leaveRequestedBy != me) {
      return m;
    }
  }
  return null;
}
