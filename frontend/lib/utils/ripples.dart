import 'dart:convert';

import '../models/activity_models.dart';

/// A change to the whole household (plans/072 law 9): told once in each
/// feature it changes, in that feature's own words, the first time the
/// person opens it after the change.
enum RippleKind { join, leave, away, merge, rename, currency, timeZone }

/// The places a ripple can be told. [household] is the roster in household
/// settings.
enum RippleFeature { home, lists, chores, money, calendar, kitchen, household }

/// The features each kind of change actually changes; never the others.
/// Someone new is in the list's roster, the chore rota, the repeating
/// bills and the who's-around card; someone leaving, the same; time away
/// moves chore turns and shows on the calendar; "That was me" re-inks
/// everything the guest touched, meals included; the household's name is
/// Home's; its currency is Money's; its time zone moves chore days,
/// calendar days and the day repeating bills arrive. Someone new, and a
/// merge, also show in the household's roster; a merge re-inks Home's feed.
const Map<RippleKind, Set<RippleFeature>> rippleFeatures = {
  RippleKind.join: {
    RippleFeature.lists,
    RippleFeature.chores,
    RippleFeature.money,
    RippleFeature.calendar,
    RippleFeature.household,
  },
  RippleKind.leave: {
    RippleFeature.lists,
    RippleFeature.chores,
    RippleFeature.money,
    RippleFeature.calendar,
  },
  RippleKind.away: {RippleFeature.chores, RippleFeature.calendar},
  RippleKind.merge: {
    RippleFeature.home,
    RippleFeature.lists,
    RippleFeature.chores,
    RippleFeature.money,
    RippleFeature.calendar,
    RippleFeature.kitchen,
    RippleFeature.household,
  },
  RippleKind.rename: {RippleFeature.home},
  RippleKind.currency: {RippleFeature.money},
  RippleKind.timeZone: {
    RippleFeature.chores,
    RippleFeature.calendar,
    RippleFeature.money,
  },
};

/// One household change. [id] comes from the server's feed
/// (`household_changes`, memberships), so every phone agrees what happened;
/// a household edit that changed several things is one ripple per thing.
class Ripple {
  const Ripple({
    required this.id,
    required this.kind,
    required this.at,
    this.actorId,
    this.personId,
    this.personName,
    this.otherId,
    this.from,
    this.until,
    this.householdName,
    this.rejoined = false,
  });

  final String id;
  final RippleKind kind;
  final DateTime at;

  /// Who made the change.
  final String? actorId;

  /// Who it is about: who joined, left, went away, or (a merge) who the
  /// lost guest turned out to be.
  final String? personId;
  final String? personName;

  /// A merge's guest, whose marks are now [personId]'s.
  final String? otherId;

  /// Time away: its first and last day.
  final DateTime? from;
  final DateTime? until;

  /// A rename: the household's name now.
  final String? householdName;

  /// A join by someone who lived there before (the feed's `rejoined`):
  /// their ink is not new to the house.
  final bool rejoined;

  Set<RippleFeature> get features => rippleFeatures[kind] ?? const {};

  @override
  bool operator ==(Object other) => other is Ripple && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Ripple(${kind.name} $id)';
}

/// The feed asks that bring every ripple kind (GET /activity's include),
/// kept to the household's own news (`household_only`). An older server
/// ignores what it does not know and sends the whole feed, which
/// [ripplesFromFeed] filters.
const rippleFeedInclude =
    'household,member_merge,member_left,member_away,household_only';

/// The ripples in [events] (newest first, as the feed sends them) that
/// concern [me]: not my own doing, not about me. A merge is the exception:
/// the person whose guest it was sees their old marks become theirs too.
List<Ripple> ripplesFromFeed(List<ActivityLogModel> events,
    {required String? me}) {
  final out = <Ripple>[];
  for (final e in events) {
    final ripples = _ripplesOf(e);
    for (final r in ripples) {
      if (me != null &&
          r.kind != RippleKind.merge &&
          (r.actorId == me || r.personId == me)) {
        continue;
      }
      out.add(r);
    }
  }
  return out;
}

List<Ripple> _ripplesOf(ActivityLogModel e) {
  Ripple member(RippleKind kind, String? person, String? name,
          {String? other,
          DateTime? from,
          DateTime? until,
          bool rejoined = false}) =>
      Ripple(
        id: e.id,
        kind: kind,
        at: e.createdAt,
        actorId: e.userId,
        personId: person,
        personName: name,
        otherId: other,
        from: from,
        until: until,
        rejoined: rejoined,
      );
  switch (e.action) {
    case 'member_joined':
      return [
        member(RippleKind.join, e.userId, e.title ?? e.userName,
            rejoined: e.context == 'rejoined'),
      ];
    case 'member_restored':
      return [
        member(RippleKind.join, e.targetUserId, e.title, rejoined: true),
      ];
    case 'member_left':
      return [member(RippleKind.leave, e.userId, e.title ?? e.userName)];
    case 'member_removed':
      return [member(RippleKind.leave, e.targetUserId, e.title)];
    case 'member_away':
      return [
        member(RippleKind.away, e.targetUserId ?? e.userId, e.title,
            from: DateTime.tryParse(e.context ?? ''), until: e.dueAt),
      ];
    case 'member_merged':
      return [
        Ripple(
          id: e.id,
          kind: RippleKind.merge,
          at: e.createdAt,
          actorId: e.userId,
          personId: e.userId,
          personName: e.userName,
          otherId: e.targetUserId,
        ),
      ];
    case 'household_edited':
      final fields = (e.context ?? '').split(',').map((f) => f.trim());
      return [
        for (final field in fields)
          if (_editKinds[field] case final kind?)
            Ripple(
              id: '${e.id}:$field',
              kind: kind,
              at: e.createdAt,
              actorId: e.userId,
              householdName: kind == RippleKind.rename ? e.title : null,
            ),
      ];
  }
  return const [];
}

const _editKinds = {
  'name': RippleKind.rename,
  'currency': RippleKind.currency,
  'time_zone': RippleKind.timeZone,
};

/// How long a ripple waits to be told: one older than this is history, not
/// news, and is no longer kept in the ledger.
const kRippleWindow = Duration(days: 30);

/// Which ripples a person has been told, per feature, in one household:
/// pref `ripple_seen:<userId>:<groupId>`. [since] is when the ledger began
/// (the first time the app read ripples there): changes before it are never
/// told, so a newcomer is not walked through the household's history.
class RippleLedger {
  RippleLedger({required this.since, Map<RippleFeature, Set<String>>? seen})
      : seen = seen ?? {};

  final DateTime since;
  final Map<RippleFeature, Set<String>> seen;

  static String prefKey(String userId, String groupId) =>
      'ripple_seen:$userId:$groupId';

  /// The ripples in [all] still to be told in [feature], oldest first.
  List<Ripple> unseen(Iterable<Ripple> all, RippleFeature feature,
      {required DateTime now}) {
    final told = seen[feature] ?? const <String>{};
    final cutoff = now.subtract(kRippleWindow);
    return [
      for (final r in all)
        if (r.features.contains(feature) &&
            !r.at.isBefore(since) &&
            !r.at.isBefore(cutoff) &&
            !told.contains(r.id))
          r,
    ]..sort((a, b) => a.at.compareTo(b.at));
  }

  /// This ledger with [ids] told in [feature]. Ids of ripples gone from
  /// [current] (older than the window) are let go.
  RippleLedger markSeen(RippleFeature feature, Iterable<String> ids,
      {Iterable<Ripple>? current}) {
    final next = {
      for (final e in seen.entries) e.key: {...e.value},
    };
    (next[feature] ??= {}).addAll(ids);
    if (current != null) {
      final live = {for (final r in current) r.id};
      for (final set in next.values) {
        set.retainWhere(live.contains);
      }
    }
    return RippleLedger(since: since, seen: next);
  }

  String encode() => jsonEncode({
        'since': since.toUtc().toIso8601String(),
        'seen': {
          for (final e in seen.entries)
            if (e.value.isNotEmpty) e.key.name: e.value.toList()..sort(),
        },
      });

  /// The ledger stored as [raw], or a new one starting [now] when there is
  /// none or it cannot be read.
  static RippleLedger decode(String? raw, {required DateTime now}) {
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final since = DateTime.parse(json['since'] as String);
        final seen = <RippleFeature, Set<String>>{};
        final raws = (json['seen'] as Map?) ?? const {};
        for (final f in RippleFeature.values) {
          final ids = raws[f.name];
          if (ids is List) seen[f] = {for (final id in ids) id.toString()};
        }
        return RippleLedger(since: since, seen: seen);
      } catch (_) {
        // Unreadable: start again from now rather than tell everything.
      }
    }
    return RippleLedger(since: now);
  }
}
