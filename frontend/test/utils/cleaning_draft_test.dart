import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/cleaning_models.dart';
import 'package:mitlist/utils/area_week.dart';
import 'package:mitlist/utils/calendar_days.dart';
import 'package:mitlist/utils/cleaning_draft.dart';
import 'package:mitlist/utils/cleaning_entries.dart';
import 'package:mitlist/utils/cleaning_rooms.dart';

// The plan a household gets before it has said a word, and what changing one
// that runs does to this week and the next (plans/076).
final _now = DateTime(2026, 3, 11, 15); // A Wednesday.

const _langs = ['en', 'de', 'fr', 'es', 'nl'];

List<String> _people(int n) => [for (var i = 0; i < n; i++) 'p$i'];

Map<String, dynamic> _chore(
  String name, {
  int every = 1,
  String frequency = 'weekly',
  List<String> only = const [],
  List<String> parts = const [],
  bool active = true,
}) =>
    {
      'chore': {
        'id': name,
        'group_id': 'g1',
        'name': name,
        'rotation_type': 'fixed',
        'frequency': frequency,
        'period_interval': every,
        'period_config': <String>[],
        'assignment_type': 'round-robin',
        'assignment_config': only,
        'is_active': active,
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      },
      'pending_assignment': null,
      'last_assignment': null,
      'due_status': 'later',
      'assigned_to_me': false,
      'marks': <dynamic>[],
      'subtasks': [
        for (final (i, part) in parts.indexed)
          {'id': '$name-$i', 'title': part, 'position': i},
      ],
    };

/// A home as this device keeps it.
class _Home {
  _Home(this.living,
      {this.zones = const [], List<Map<String, dynamic>>? chores})
      : entries = [...?chores];

  List<String> living;
  final List<String> zones;
  final List<dynamic> entries;

  List<CurrentChore> get chores => [
        for (final e in entries)
          CurrentChore.fromJson(
              (jsonDecode(jsonEncode(e)) as Map).cast<String, dynamic>()),
      ];

  CleaningPlan? get plan => cleaningPlanOf(chores);

  /// Who has what in the open week.
  Map<String, List<String>> get now => {
        for (final c in chores)
          if (c.isArea) c.chore.name: AreaWeek.of(c, plan, me: null).holders,
      };

  CleaningDraft write({String lang = 'en'}) => switch (plan) {
        final plan? => CleaningDraft.of(plan,
            lang: lang,
            living: living,
            chores: chores,
            zones: zones,
            now: _now),
        null => CleaningDraft.fresh(
            groupId: 'g1',
            lang: lang,
            living: living,
            chores: chores,
            zones: zones,
            today: _now),
      };

  Map<String, dynamic>? save(CleaningDraft draft) {
    final kept = keptOfCleaning(entries);
    _put(draft.id, draft.request, draft.show);
    return kept;
  }

  void undo(CleaningDraft draft, Map<String, dynamic>? kept) =>
      _put(draft.id, draft.undo, {...draft.showBefore, 'kept': kept!['kept']});

  void _put(
      String id, Map<String, dynamic> request, Map<String, dynamic> show) {
    // As it goes out: what is not JSON fails here.
    final payload = jsonDecode(jsonEncode(
        {'planId': id, 'groupId': 'g1', 'request': request, 'show': show}));
    expect(saveCleaningEntries(entries, (payload as Map).cast(), _now), isTrue);
  }
}

List<String> _names(CleaningDraft draft) =>
    [for (final a in draft.areas) a.name];

DraftArea _area(CleaningDraft draft, String name) =>
    draft.areas.firstWhere((a) => a.name == name);

void main() {
  group('A new plan', () {
    test('is there for every household, whole and fair', () {
      for (final lang in _langs) {
        for (var n = 2; n <= 20; n++) {
          final home = _Home(_people(n));
          final draft = home.write(lang: lang);
          expect(_names(draft).toSet().length, draft.areas.length);
          expect(draft.areas.length, n < 3 ? 4 : n.clamp(3, 8), reason: '$n');
          expect(draft.areas.every((a) => a.has.isNotEmpty), isTrue);
          expect(draft.plan.people, home.living);
          expect(draft.plan.swapsOn.weekday, DateTime.monday);
          expect(draft.spare, n > 8);

          home.save(draft);
          // What the table said is what there is now.
          expect(home.plan!.people, draft.plan.people);
          expect(home.plan!.weekOn, draft.plan.weekOn);
          expect(home.plan!.swapsOn, draft.plan.swapsOn);
          expect([for (final a in home.plan!.areas) a.id],
              [for (final a in draft.areas) a.id]);
          expect(
            const DeepCollectionEquality().equals(home.now, {
              for (final a in draft.areas) a.name: draft.now(draft.plan)[a.id],
            }),
            isTrue,
          );
          expect(home.now.values.every((who) => who.length == 1), isTrue);
        }
      }
    });

    test('starts from the zones, without bedrooms and laundries', () {
      final draft = _Home(_people(3), zones: [
        'Küche',
        'Bad oben',
        'Schlafzimmer',
        'Waschküche',
        'Keller',
      ]).write(lang: 'de');
      expect(_names(draft), ['Küche', 'Bad oben', 'Keller']);
      expect(_area(draft, 'Bad oben').category, 'Bad oben');
      expect(_area(draft, 'Bad oben').has.map((p) => p.title),
          contains('Waschbecken'));
      expect(_area(draft, 'Keller').has, isEmpty);
      // What a zone says is not offered a second time.
      expect(draft.offered, isNot(contains('Küche')));
      expect(draft.offered, isNot(contains('Bad')));
      expect(draft.offered, containsAll(['Böden', 'Garten']));
    });

    test('takes the weekly chores that say the same, and what they have', () {
      final home = _Home(_people(3), chores: [
        _chore('Clean the kitchen', parts: ['Hob', 'Tiles']),
        _chore('Vacuum', every: 2),
        _chore('Clean the bathroom', every: 4),
        _chore('Bins'),
        _chore('Dishes', frequency: 'daily'),
        _chore('Water the plants', only: ['p1']),
        _chore('Clean the living room', active: false),
      ]);
      final draft = home.write();
      expect(_names(draft).take(2), ['Kitchen', 'Floors']);
      expect([for (final c in draft.same) c.name],
          ['Clean the kitchen', 'Vacuum']);
      expect(_area(draft, 'Kitchen').has.map((p) => p.title), ['Hob', 'Tiles']);
      expect(draft.request['takes'], ['Clean the kitchen', 'Vacuum']);
      draft.keep = true;
      expect(draft.request.containsKey('takes'), isFalse);
      draft.keep = false;
      // Without its area it stays.
      draft.remove(_area(draft, 'Floors'));
      expect([for (final c in draft.same) c.name], ['Clean the kitchen']);
    });

    test('can be told who is in it', () {
      final draft = _Home(_people(4)).write()..pick('p2');
      expect(draft.everyone, isFalse);
      expect(draft.plan.people, ['p0', 'p1', 'p3']);
      expect(draft.spare, isFalse);
      draft
        ..pick('p0')
        ..pick('p1')
        ..pick('p3');
      expect(draft.plan.people, ['p3'], reason: 'the last one stays');
      draft
        ..pick('p0')
        ..pick('p1')
        ..pick('p2');
      expect(draft.everyone, isTrue);
    });

    test('takes areas and subtasks of one’s own, each once', () {
      final draft = _Home(_people(2)).write();
      final before = draft.areas.length;
      expect(draft.add('  '), isNull);
      expect(draft.add('kitchen')!.name, 'Kitchen');
      expect(draft.areas.length, before);
      final cellar = draft.add(' Cellar ')!;
      expect(cellar.name, 'Cellar');
      draft
        ..addPart(cellar, 'Sweep')
        ..addPart(cellar, 'sweep ')
        ..addPart(_area(draft, 'Kitchen'), 'fridge');
      expect(cellar.has.map((p) => p.title), ['Sweep']);
      expect(
          _area(draft, 'Kitchen').has.map((p) => p.title),
          ['Worktops', 'Stove', 'Sink', 'Fridge', 'Bin']..sort((a, b) {
              final order = [
                for (final p in _area(draft, 'Kitchen').parts) p.title,
              ];
              return order.indexOf(a) - order.indexOf(b);
            }));
      for (var i = 0; i < 60; i++) {
        draft.add('Room $i');
      }
      expect(draft.areas.length, CleaningDraft.mostAreas);
    });
  });

  group('A plan that runs', () {
    _Home running(int people) {
      final home = _Home(_people(people));
      home.save(home.write());
      return home;
    }

    test('is not changed by looking at it', () {
      final draft = running(4).write();
      expect(draft.changed, isFalse);
      expect(draft.request, isEmpty);
    });

    test('keeps this week whatever is changed, and is fair from the next', () {
      final changes = <String, void Function(CleaningDraft)>{
        'one more': (d) => d.add('Cellar'),
        'one less': (d) => d.remove(d.areas.first),
        'two less, one more': (d) => d
          ..remove(d.areas.first)
          ..remove(d.areas.last)
          ..add('Cellar'),
        'without one': (d) => d.pick('p1'),
        'shared': (d) => d.share = true,
        'another day': (d) => d.day = DateTime.friday,
        'every two weeks': (d) => d.every = 2,
      };
      for (var n = 2; n <= 14; n++) {
        for (final MapEntry(key: what, value: change) in changes.entries) {
          final home = running(n);
          final was = home.now;
          final before = home.plan!;
          final draft = home.write();
          change(draft);
          expect(draft.changed, isTrue, reason: '$n $what');
          final kept = home.save(draft);
          final plan = home.plan!;
          expect(
              const DeepCollectionEquality()
                  .equals(plan.toJson(), draft.plan.toJson()),
              isTrue,
              reason: '$n $what: the table is what there will be');
          home.now.forEach((area, who) =>
              expect(who, was[area] ?? isEmpty, reason: '$n $what $area'));

          // Once round from the next swap: everybody the same, one more or
          // less, and nobody the same area twice in a row.
          final count = {for (final id in plan.people) id: 0};
          final had = {for (final id in plan.people) id: <String>{}};
          for (var week = 1; week <= plan.people.length; week++) {
            plan.week(week).holders.forEach((area, who) {
              for (final id in who) {
                count[id] = count[id]! + 1;
                had[id]!.add(area);
              }
            });
          }
          expect(count.values.max - count.values.min, lessThanOrEqualTo(1),
              reason: '$n $what $count');
          if (plan.people.length > 2 || plan.areas.length > 2) {
            expect(had.values.every((areas) => areas.length > 1), isTrue,
                reason: '$n $what');
          }

          home.undo(draft, kept);
          expect(
              const DeepCollectionEquality()
                  .equals(home.plan!.toJson(), before.toJson()),
              isTrue,
              reason: '$n $what: undone');
          expect(const DeepCollectionEquality().equals(home.now, was), isTrue,
              reason: '$n $what: undone');
        }
      }
    });

    test('says only what is another', () {
      final home = running(4);
      final draft = home.write();
      final kitchen = draft.areas.first;
      final gone = kitchen.has.first;
      gone.on = false;
      draft.addPart(kitchen, 'Tiles');
      expect(draft.request.keys, unorderedEquals(['areas', 'removed_parts']));
      expect(draft.request['areas'], hasLength(1));
      expect(draft.request['removed_parts'], [gone.id]);
      final kept = home.save(draft);
      List<String> parts() => [
            for (final p in home.chores
                .firstWhere((c) => c.chore.id == kitchen.id)
                .subtasks!)
              p.title,
          ];
      expect(parts(), contains('Tiles'));
      expect(parts(), isNot(contains(gone.title)));
      home.undo(draft, kept);
      expect(parts(), isNot(contains('Tiles')));
      expect(parts(), contains(gone.title));

      draft.every = 2;
      expect(draft.request['every_weeks'], 2);
      expect(draft.request.containsKey('people'), isFalse);
    });

    test('takes in only what a new area says the same as', () {
      final home = _Home(_people(3), zones: ['Kitchen', 'Bathroom', 'Hallway']);
      home.save(home.write());
      home.entries
          .addAll([_chore('Clean the kitchen'), _chore('Clean the garden')]);
      final draft = home.write();
      expect(draft.same, isEmpty, reason: 'it was kept separate');
      draft.add('Garden');
      expect([for (final c in draft.same) c.name], ['Clean the garden']);
    });

    test('the day everybody swaps moves on, never into the past', () {
      for (var day = 1; day <= 7; day++) {
        final home = running(3);
        final draft = home.write()..day = day;
        final plan = draft.plan;
        expect(plan.swapsOn.weekday, day);
        expect(plan.swapsOn.isAfter(DateTime(2026, 3, 11)), isTrue);
        expect(daysBetween(DateTime(2026, 3, 11), plan.swapsOn),
            lessThanOrEqualTo(11));
      }
    });
  });

  test('A room is known by its name, in any language', () {
    const said = {
      'Kitchen': 'kitchen',
      'Küche': 'kitchen',
      'Bad oben': 'bath',
      'Salle de bain': 'bath',
      'Gäste-WC': 'toilet',
      'Toilet': 'toilet',
      'Treppenhaus': 'stairs',
      'Trap': 'stairs',
      'Flur': 'hall',
      'Garten': 'garden',
      'Wohnzimmer': 'living',
      'Keller': null,
      '': null,
    };
    said.forEach(
        (name, id) => expect(CleaningRoom.of(name)?.id, id, reason: name));
    for (final room in CleaningRoom.all) {
      for (final lang in _langs) {
        expect(room.nameIn(lang), isNotEmpty);
        expect(CleaningRoom.of(room.nameIn(lang))?.id, room.id,
            reason: '${room.id} $lang');
        final parts = [...room.partsIn(lang), ...room.moreIn(lang)];
        expect(parts.toSet().length, parts.length);
      }
    }
  });
}
