import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:uuid/uuid.dart';

import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import 'area_week.dart';
import 'chore_catalog.dart';
import 'cleaning_plan.dart';
import 'cleaning_rooms.dart';

/// What is done in an area, or could be.
class DraftPart {
  DraftPart(this.id, this.title, {this.on = true});

  final String id;
  final String title;
  bool on;
}

/// An area of a plan that is being written.
class DraftArea {
  DraftArea({
    required this.id,
    required this.name,
    this.room,
    this.category,
    required this.parts,
  });

  final String id;
  final String name;

  /// The [CleaningRoom] it is, if any.
  final String? room;
  final String? category;

  /// In their order, those that are off among them.
  final List<DraftPart> parts;

  List<DraftPart> get has => [
        for (final part in parts)
          if (part.on) part,
      ];
}

/// A cleaning plan as it is written: a new one is there from the start, made
/// from what the household's zones, chores and people say, and one that runs
/// is changed from the next swap on. Pure, so that what a home gets can be
/// tried without a screen.
class CleaningDraft {
  CleaningDraft._({
    required this.id,
    required this.groupId,
    required this.lang,
    required this.living,
    required this.chores,
    required this.away,
    required this.today,
    required this.zones,
    required this.areas,
    this.was,
    this.every = 1,
    this.day = DateTime.monday,
    this.share = false,
    this.everyone = true,
    Set<String> who = const {},
  }) : who = {...who};

  /// A new plan for the people [living] there, in the order they moved in.
  factory CleaningDraft.fresh({
    required String groupId,
    required String lang,
    required List<String> living,
    required List<CurrentChore> chores,
    List<String> zones = const [],
    List<MemberAway> away = const [],
    required DateTime today,
  }) {
    final draft = CleaningDraft._(
      id: _uuid.v4(),
      groupId: groupId,
      lang: lang,
      living: living,
      chores: chores,
      away: away,
      today: DateTime(today.year, today.month, today.day),
      zones: zones,
      areas: [],
      who: {...living},
    );
    // The household's own words first, then what most homes have, before
    // all what is cleaned there every week already.
    final own = [
      for (final zone in zones)
        if (_isPlace(zone)) zone,
    ];
    final weekly = {
      for (final c in draft._weekly) ...CleaningRoom.ofChore(c.chore.name),
    };
    final rooms = [
      ...CleaningRoom.all.where((r) => weekly.contains(r.id)),
      ...CleaningRoom.all.where((r) => !weekly.contains(r.id)),
    ];
    final n = living.length;
    final most = n < 3 ? 4 : math.min(n, math.max(8, own.length));
    for (final zone in own) {
      if (draft.areas.length < most) draft.add(zone);
    }
    for (final room in rooms) {
      if (draft.areas.length < most && !draft._has(room.id)) {
        draft.add(room.nameIn(lang));
      }
    }
    return draft;
  }

  /// [plan], to be changed.
  factory CleaningDraft.of(
    CleaningPlan plan, {
    required String lang,
    required List<String> living,
    required List<CurrentChore> chores,
    List<String> zones = const [],
    required DateTime now,
  }) =>
      CleaningDraft._(
        id: plan.id,
        groupId: plan.groupId,
        lang: lang,
        living: living,
        chores: chores,
        away: plan.away,
        today: plan.today(now),
        zones: zones,
        was: plan,
        every: plan.everyWeeks,
        day: plan.swapsOn.weekday,
        share: plan.share,
        everyone: plan.everyone,
        who: plan.everyone ? {...living} : {...plan.people},
        areas: [
          for (final area in plan.areas)
            if (chores.firstWhereOrNull((c) => c.chore.id == area.id)
                case final row?)
              _asWas(row, lang),
        ],
      );

  static DraftArea _asWas(CurrentChore row, String lang) {
    final room = CleaningRoom.of(row.chore.name);
    return DraftArea(
      id: row.chore.id,
      name: row.chore.name,
      room: room?.id,
      category: row.chore.category,
      parts: _offering(room, lang, [
        for (final part in row.subtasks ?? const <ChoreSubtask>[])
          DraftPart(part.id, part.title),
      ]),
    );
  }

  static const _uuid = Uuid();

  /// As many as the server takes.
  static const int mostAreas = 30;
  static const int mostParts = 40;

  final String id;
  final String groupId;
  final String lang;
  final List<String> living;
  final List<CurrentChore> chores;
  final List<MemberAway> away;
  final DateTime today;
  final List<String> zones;

  /// The plan as it runs; null for a new one.
  final CleaningPlan? was;

  final List<DraftArea> areas;
  int every;

  /// The day everybody swaps, `DateTime.monday` to `sunday`.
  int day;
  bool share;
  bool everyone;

  /// Who is in it, where not everyone is.
  final Set<String> who;

  /// The chores that say the same stay beside the plan.
  bool keep = false;

  // ---- Its areas -------------------------------------------------------------

  /// A zone that is cleaned by turns: not a bedroom, the laundry or a pet.
  static bool _isPlace(String zone) =>
      CleaningRoom.of(zone) != null ||
      !const {ChoreRoom.bedroom, ChoreRoom.laundry, ChoreRoom.pets}
          .contains(ChoreCatalog.roomOfZone(zone));

  static String _same(String name) => name.trim().toLowerCase();

  bool _has(String room) => areas.any((a) => a.room == room);

  /// What can be added with a press: the household's own zones, then rooms.
  List<String> get offered {
    final there = {for (final a in areas) _same(a.name)};
    return [
      for (final zone in zones)
        if (_isPlace(zone) && there.add(_same(zone))) zone,
      for (final room in CleaningRoom.all)
        if (!_has(room.id) &&
            !zones.any((z) => CleaningRoom.of(z)?.id == room.id) &&
            there.add(_same(room.nameIn(lang))))
          room.nameIn(lang),
    ];
  }

  /// Adds the area called [name] with what is usually done there; one that is
  /// there already is answered as it is.
  DraftArea? add(String name) {
    final called = name.trim();
    if (called.isEmpty || areas.length >= mostAreas) return null;
    for (final area in areas) {
      if (_same(area.name) == _same(called)) return area;
    }
    final room = CleaningRoom.of(called);
    // What the household wrote down for its own chore says it better.
    final own = room == null
        ? null
        : _weekly
            .where((c) => CleaningRoom.ofChore(c.chore.name).first == room.id)
            .map((c) => c.subtasks)
            .firstWhereOrNull((parts) => parts?.isNotEmpty ?? false);
    final area = DraftArea(
      id: _uuid.v4(),
      name: called,
      room: room?.id,
      category: zones.firstWhereOrNull((z) => _same(z) == _same(called)) ??
          (room == null
              ? null
              : zones
                  .firstWhereOrNull((z) => CleaningRoom.of(z)?.id == room.id)),
      parts: _offering(room, lang, [
        for (final title in own?.map((p) => p.title) ??
            room?.partsIn(lang) ??
            const <String>[])
          DraftPart(_uuid.v4(), title),
      ]),
    );
    areas.add(area);
    return area;
  }

  static List<DraftPart> _offering(
      CleaningRoom? room, String lang, List<DraftPart> parts) {
    final there = {for (final part in parts) _same(part.title)};
    return [
      ...parts,
      for (final title in [...?room?.partsIn(lang), ...?room?.moreIn(lang)])
        if (there.add(_same(title))) DraftPart(_uuid.v4(), title, on: false),
    ];
  }

  void remove(DraftArea area) => areas.remove(area);

  /// One more thing to do in [area].
  void addPart(DraftArea area, String title) {
    final called = title.trim();
    if (called.isEmpty || area.has.length >= mostParts) return;
    for (final part in area.parts) {
      if (_same(part.title) == _same(called)) {
        part.on = true;
        return;
      }
    }
    area.parts.add(DraftPart(_uuid.v4(), called));
  }

  // ---- The chores that say the same ------------------------------------------

  /// Chores that come round every week or two and are nobody's own.
  Iterable<CurrentChore> get _weekly => chores.where((c) =>
      c.chore.isActive &&
      !c.isArea &&
      c.chore.frequency == 'weekly' &&
      c.chore.periodInterval <= 2 &&
      c.chore.assignmentConfig.length != 1 &&
      CleaningRoom.ofChore(c.chore.name).isNotEmpty);

  /// The chores the areas that are new in this draft say the same as.
  List<Chore> get same {
    final rooms = {
      for (final area in areas)
        if (was?.area(area.id) == null) area.room,
    };
    final there = {for (final area in areas) area.room};
    return [
      for (final c in _weekly)
        if (CleaningRoom.ofChore(c.chore.name).firstWhereOrNull(there.contains)
            case final room? when rooms.contains(room))
          c.chore,
    ];
  }

  // ---- Who is in it ----------------------------------------------------------

  /// Takes [id] in or out; the last one stays.
  void pick(String id) {
    if (everyone) pickAll();
    if (!who.remove(id)) {
      who.add(id);
    } else if (who.isEmpty) {
      who.add(id);
    }
    everyone = living.every(who.contains);
  }

  void pickAll() {
    everyone = true;
    who
      ..clear()
      ..addAll(living);
  }

  bool _in(String id) => everyone ? living.contains(id) : who.contains(id);

  /// There are more people than areas: some have a week off, or two share.
  bool get spare => areas.isNotEmpty && living.where(_in).length > areas.length;

  // ---- The plan --------------------------------------------------------------

  bool get _peopleChanged =>
      everyone != was!.everyone ||
      !everyone && !const SetEquality<String>().equals(who, {...was!.people});

  bool get _areasChanged => !const ListEquality<String>().equals(
      [for (final a in areas) a.id], [for (final a in was!.areas) a.id]);

  /// Something is another than it was, so the order is worked out anew.
  bool get _turned => _peopleChanged || _areasChanged || share != was!.share;

  /// Who has what in the open week, by area; nobody one that is new in a plan
  /// that runs.
  late final Map<String, List<String>> _have = {
    for (final c in chores)
      if (was?.area(c.chore.id) != null)
        c.chore.id: AreaWeek.of(c, was, me: null).holders,
  };

  /// The plan as it stands here.
  CleaningPlan get plan {
    final drawn = [
      for (final a in areas) was?.area(a.id) ?? CleaningArea(id: a.id),
    ];
    final was_ = was;
    if (was_ == null) {
      final first = cleaningFirstWeek(today, day, every);
      return CleaningPlan(
        id: id,
        groupId: groupId,
        everyWeeks: every,
        share: share,
        everyone: everyone,
        people: living.where(_in).toList(),
        weekOn: first.on,
        swapsOn: first.swaps,
        // The household's midnight, as far as this device knows.
        swapsAt: DateTime(first.swaps.year, first.swaps.month, first.swaps.day),
        areas: drawn,
        away: away,
      );
    }
    final order = [
      for (final id in was_.people)
        if (!_peopleChanged || _in(id)) id,
      if (_peopleChanged)
        for (final id in living)
          if (_in(id) && !was_.people.contains(id)) id,
    ];
    return was_.copyWith(
      everyWeeks: every,
      share: share,
      everyone: everyone,
      people: _turned
          ? cleaningTurned(
              order, [for (final a in areas) _have[a.id] ?? const []],
              share: share)
          : null,
      nextNo: _turned ? 0 : null,
      swapsOn: day == was_.swapsOn.weekday
          ? null
          : cleaningSwapsOn(was_.swapsOn, today, day),
      areas: drawn,
    );
  }

  /// Who has what until the next swap.
  Map<String, List<String>> now(CleaningPlan plan) {
    if (was != null) return {for (final a in areas) a.id: _have[a.id] ?? []};
    final from = today.isAfter(plan.weekOn) ? today : plan.weekOn;
    final holders = cleaningCovered(
      cleaningHolders(plan.people, areas.length, 0, share: share),
      plan.people,
      plan.awayIn(from, plan.swapsOn),
    ).now;
    return {for (final (i, a) in areas.indexed) a.id: holders[i]};
  }

  // ---- Saving it -------------------------------------------------------------

  /// What the server is told; nothing when nothing was changed.
  Map<String, dynamic> get request {
    final plan = this.plan;
    final takes = [for (final chore in taken) chore.id];
    final was = this.was;
    if (was == null) {
      return {
        'every_weeks': every,
        'share': share,
        'everyone': everyone,
        'people': plan.people,
        'next_no': plan.nextNo,
        'week_on': cleaningDate(plan.weekOn),
        'swaps_on': cleaningDate(plan.swapsOn),
        'areas': [for (final (i, a) in areas.indexed) _asked(a, i)],
        if (takes.isNotEmpty) 'takes': takes,
      };
    }
    final asked = [
      for (final (i, a) in areas.indexed)
        if (_areasChanged || _partsChanged(a)) _asked(a, i),
    ];
    final gone = [
      for (final a in was.areas)
        if (!areas.any((b) => b.id == a.id)) a.id,
    ];
    final parts = [
      for (final a in areas)
        for (final before in _partsBefore(a.id))
          if (!a.has.any((p) => p.id == before.id)) before.id,
    ];
    return {
      if (every != was.everyWeeks) 'every_weeks': every,
      if (share != was.share) 'share': share,
      if (everyone != was.everyone) 'everyone': everyone,
      if (_turned) 'people': plan.people,
      if (_turned) 'next_no': plan.nextNo,
      if (plan.swapsOn != was.swapsOn) 'swaps_on': cleaningDate(plan.swapsOn),
      if (asked.isNotEmpty) 'areas': asked,
      if (gone.isNotEmpty) 'removed_areas': gone,
      if (parts.isNotEmpty) 'removed_parts': parts,
      if (takes.isNotEmpty) 'takes': takes,
    };
  }

  /// The chores that rest once this is saved.
  List<Chore> get taken => keep ? const [] : same;

  /// What the device needs to show it before the server has answered.
  Map<String, dynamic> get show => _shows(plan);

  /// The same for [undo].
  Map<String, dynamic> get showBefore => _shows(was!);

  static Map<String, dynamic> _shows(CleaningPlan plan) => {
        if (plan.swapsAt case final at?)
          'swaps_at': at.toUtc().toIso8601String(),
        if (plan.away.isNotEmpty) 'away': plan.toJson()['away'],
      };

  /// The request that takes [request] back, once it was saved over [was].
  Map<String, dynamic> get undo {
    final before = was!;
    return {
      'every_weeks': before.everyWeeks,
      'share': before.share,
      'everyone': before.everyone,
      'people': before.people,
      'next_no': before.nextNo,
      'swaps_on': cleaningDate(before.swapsOn),
      'areas': [
        for (final (i, a) in before.areas.indexed)
          if (chores.firstWhereOrNull((c) => c.chore.id == a.id)
              case final row?)
            {
              'id': a.id,
              'name': row.chore.name,
              'category': row.chore.category,
              'position': i,
              'parts': [
                for (final (j, p) in _partsBefore(a.id).indexed)
                  {'id': p.id, 'title': p.title, 'position': j},
              ],
            },
      ],
      'removed_areas': [
        for (final a in areas)
          if (before.area(a.id) == null) a.id,
      ],
      'removed_parts': [
        for (final a in areas)
          if (before.area(a.id) != null)
            for (final part in a.has)
              if (!_partsBefore(a.id).any((p) => p.id == part.id)) part.id,
      ],
    };
  }

  /// Something was changed that a plan that runs does not say.
  bool get changed => request.isNotEmpty;

  List<ChoreSubtask> _partsBefore(String area) =>
      chores.firstWhereOrNull((c) => c.chore.id == area)?.subtasks ?? const [];

  bool _partsChanged(DraftArea area) => !const ListEquality<String>().equals(
      [for (final p in area.has) p.id],
      [for (final p in _partsBefore(area.id)) p.id]);

  Map<String, dynamic> _asked(DraftArea area, int at) => {
        'id': area.id,
        'name': area.name,
        'category': area.category,
        'position': at,
        'parts': [
          for (final (i, part) in area.has.indexed)
            {'id': part.id, 'title': part.title, 'position': i},
        ],
      };
}
