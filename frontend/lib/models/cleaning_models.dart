import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../utils/calendar_days.dart';
import '../utils/cleaning_plan.dart';
import 'chore_models.dart';

/// The plan of the household whose [chores] these are, null without one.
CleaningPlan? cleaningPlanOf(Iterable<CurrentChore> chores) {
  for (final c in chores) {
    if (c.cleaningPlanJson case final json?) {
      return _read[json] ??= CleaningPlan.fromJson(json);
    }
  }
  return null;
}

/// Read once for all who ask while the same chores are on screen.
final _read = Expando<CleaningPlan>();

/// A household's cleaning plan (plans/076) as the server tells it. Its areas
/// are chores; who has them this week are their turns, and the weeks to come
/// are worked out here ([week]).
@immutable
class CleaningPlan {
  const CleaningPlan({
    required this.id,
    required this.groupId,
    this.everyWeeks = 1,
    this.share = false,
    this.everyone = true,
    required this.people,
    this.nextNo = 1,
    required this.weekOn,
    required this.swapsOn,
    this.swapsAt,
    required this.areas,
    this.swaps = const [],
    this.away = const [],
  });

  factory CleaningPlan.fromJson(Map<String, dynamic> json) => CleaningPlan(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        everyWeeks: (json['every_weeks'] as num?)?.toInt() ?? 1,
        share: json['share'] as bool? ?? false,
        everyone: json['everyone'] as bool? ?? true,
        people: _ids(json['people']),
        nextNo: (json['next_no'] as num?)?.toInt() ?? 0,
        weekOn: DateTime.parse(json['week_on'] as String),
        swapsOn: DateTime.parse(json['swaps_on'] as String),
        swapsAt: DateTime.tryParse('${json['swaps_at']}'),
        areas: [
          for (final a in _maps(json['areas']))
            CleaningArea(
              id: a['id'] as String,
              undone: a['undone'] as bool? ?? false,
              left: _ids(a['left']),
            ),
        ],
        swaps: [
          for (final s in _maps(json['swaps'])) CleaningSwap.fromJson(s),
        ],
        away: [for (final a in _maps(json['away'])) MemberAway.fromJson(a)],
      );

  static List<String> _ids(Object? raw) =>
      raw is List ? raw.whereType<String>().toList() : const [];

  static Iterable<Map<String, dynamic>> _maps(Object? raw) => raw is List
      ? raw.whereType<Map>().map((m) => m.cast<String, dynamic>())
      : const [];

  final String id;
  final String groupId;
  final int everyWeeks;

  /// Two people share an area where there are fewer areas than people; else
  /// some have the week off.
  final bool share;

  /// Whoever lives there is in it, or only [people].
  final bool everyone;

  /// The order for the weeks from [swapsOn] on, the first of which is week
  /// number [nextNo] (`cleaningHolders`).
  final List<String> people;
  final int nextNo;

  /// The open week, from [weekOn] up to, not including, [swapsOn], and the
  /// moment that day begins in the household.
  final DateTime weekOn;
  final DateTime swapsOn;
  final DateTime? swapsAt;
  final List<CleaningArea> areas;
  final List<CleaningSwap> swaps;

  /// Who of the household is away when.
  final List<MemberAway> away;

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'every_weeks': everyWeeks,
        'share': share,
        'everyone': everyone,
        'people': people,
        'next_no': nextNo,
        'week_on': cleaningDate(weekOn),
        'swaps_on': cleaningDate(swapsOn),
        if (swapsAt != null) 'swaps_at': swapsAt!.toUtc().toIso8601String(),
        'areas': [
          for (final a in areas)
            {
              'id': a.id,
              if (a.undone) 'undone': true,
              if (a.left.isNotEmpty) 'left': a.left,
            },
        ],
        'swaps': [for (final s in swaps) s.toJson()],
        'away': [
          for (final a in away)
            {
              'user_id': a.userId,
              'starts_on': cleaningDate(a.startsOn),
              'ends_on': cleaningDate(a.endsOn),
            },
        ],
      };

  CleaningPlan copyWith({
    int? everyWeeks,
    bool? share,
    bool? everyone,
    List<String>? people,
    int? nextNo,
    DateTime? weekOn,
    DateTime? swapsOn,
    DateTime? swapsAt,
    List<CleaningArea>? areas,
    List<CleaningSwap>? swaps,
  }) =>
      CleaningPlan(
        id: id,
        groupId: groupId,
        everyWeeks: everyWeeks ?? this.everyWeeks,
        share: share ?? this.share,
        everyone: everyone ?? this.everyone,
        people: people ?? this.people,
        nextNo: nextNo ?? this.nextNo,
        weekOn: weekOn ?? this.weekOn,
        swapsOn: swapsOn ?? this.swapsOn,
        // Another day begins that much later.
        swapsAt: swapsAt ??
            (swapsOn == null
                ? this.swapsAt
                : this
                    .swapsAt
                    ?.add(Duration(days: daysBetween(this.swapsOn, swapsOn)))),
        areas: areas ?? this.areas,
        swaps: swaps ?? this.swaps,
        away: away,
      );

  CleaningArea? area(String id) => areas.firstWhereOrNull((a) => a.id == id);

  /// The household's date at [now], which is not the phone's while it is in
  /// another part of the world.
  DateTime today(DateTime now) {
    final at = swapsAt?.toUtc();
    if (at == null) return DateTime(now.year, now.month, now.day);
    final there = now.toUtc().add(
        DateTime.utc(swapsOn.year, swapsOn.month, swapsOn.day).difference(at));
    return DateTime(there.year, there.month, there.day);
  }

  /// The week that is [ahead] weeks after the open one: 1 is the next.
  CleaningWeek week(int ahead) {
    final length = 7 * (everyWeeks < 1 ? 1 : everyWeeks);
    final on = addDays(swapsOn, (ahead - 1) * length);
    final until = addDays(on, length);
    final (:now, :covering) = cleaningCovered(
      cleaningSwapped(
        cleaningHolders(people, areas.length, nextNo + ahead - 1, share: share),
        [
          for (final s in swaps)
            if (s.weekOn == on && people.contains(s.a) && people.contains(s.b))
              (s.a, s.b),
        ],
      ),
      people,
      awayIn(on, until),
    );
    return CleaningWeek(
      on: on,
      until: until,
      holders: {for (final (i, a) in areas.indexed) a.id: now[i]},
      covering: {
        for (final (i, a) in areas.indexed)
          if (covering[i] != null) a.id: covering[i]!,
      },
    );
  }

  /// Who of [people] is at home from [from] to [until] and has none of the
  /// areas somebody [holds].
  List<String> offIn(
      Iterable<List<String>> holds, DateTime from, DateTime until) {
    final busy = {for (final who in holds) ...who};
    final gone = awayIn(from, until);
    return [
      for (final id in people)
        if (!busy.contains(id) && !gone.contains(id)) id,
    ];
  }

  /// Who of [people] is away for most of the days from [from] to [until].
  Set<String> awayIn(DateTime from, DateTime until) => {
        for (final id in people)
          if (cleaningAwayMost([
            for (final a in away)
              if (a.userId == id) (a.startsOn, a.endsOn),
          ], from, until))
            id,
      };

  @override
  bool operator ==(Object other) =>
      other is CleaningPlan &&
      const DeepCollectionEquality().equals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hash(id, weekOn, nextNo, areas.length);
}

/// An area of the plan, in its order.
@immutable
class CleaningArea {
  const CleaningArea(
      {required this.id, this.undone = false, this.left = const []});
  final String id;

  /// Whoever had it last week did not do it, and the parts they left.
  final bool undone;
  final List<String> left;
}

/// Two people who change places in the week that starts on [weekOn].
@immutable
class CleaningSwap {
  const CleaningSwap(
      {required this.id,
      required this.weekOn,
      required this.a,
      required this.b});

  factory CleaningSwap.fromJson(Map<dynamic, dynamic> json) => CleaningSwap(
        id: json['id'] as String,
        weekOn: DateTime.parse(json['week_on'] as String),
        a: json['a'] as String,
        b: json['b'] as String,
      );

  final String id;
  final DateTime weekOn;
  final String a;
  final String b;

  Map<String, dynamic> toJson() =>
      {'id': id, 'week_on': cleaningDate(weekOn), 'a': a, 'b': b};
}

/// Who has which area in one week of a plan, from [on] up to, not including,
/// [until].
@immutable
class CleaningWeek {
  const CleaningWeek({
    required this.on,
    required this.until,
    required this.holders,
    this.covering = const {},
  });
  final DateTime on;
  final DateTime until;

  /// By area; one nobody has yet is not in it.
  final Map<String, List<String>> holders;

  /// For whom an area is covered while they are away, by area.
  final Map<String, String> covering;

  /// The areas [who] has.
  List<String> of(String who) => [
        for (final MapEntry(:key, :value) in holders.entries)
          if (value.contains(who)) key,
      ];
}
