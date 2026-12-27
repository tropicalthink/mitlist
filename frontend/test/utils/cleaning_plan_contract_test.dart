import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/cleaning_models.dart';
import 'package:mitlist/utils/cleaning_plan.dart';

/// The app and the server hand the areas of a cleaning plan out alike:
/// contracts/cleaning/weeks_v1.json, which the server's rules wrote.
void main() {
  final contract =
      jsonDecode(File('../contracts/cleaning/weeks_v1.json').readAsStringSync())
          as Map<String, dynamic>;
  Iterable<Map<String, dynamic>> cases(String section) =>
      (contract[section] as List).cast<Map<String, dynamic>>();

  List<String> ids(Object? raw) =>
      [for (final n in (raw as List?) ?? const []) '$n'];
  List<List<String>> held(Object? raw) =>
      [for (final a in (raw as List?) ?? const []) ids(a)];
  DateTime day(Object? raw) => DateTime.parse(raw as String);
  List<(DateTime, DateTime)> days(Object? raw) => [
        for (final d in (raw as List?) ?? const [])
          (day((d as List).first), day(d.last)),
      ];

  test('holders', () {
    for (final c in cases('holders')) {
      expect(
        cleaningHolders([
          for (var i = 0; i < (c['people'] as int); i++) '$i'
        ], c['areas'] as int, c['week'] as int, share: c['share'] as bool),
        held(c['want']),
        reason: jsonEncode(c),
      );
    }
  });

  test('swapped, covered and settled', () {
    for (final c in cases('swapped')) {
      expect(
        cleaningSwapped(held(c['holders']), [
          for (final s in held(c['swaps'])) (s.first, s.last),
        ]),
        held(c['want']),
        reason: jsonEncode(c),
      );
    }
    for (final c in cases('covered')) {
      final got = cleaningCovered(
          held(c['holders']), ids(c['people']), ids(c['away']).toSet(),
          settled: (c['settled'] as List?)?.cast<bool>());
      expect(got.now, held(c['want']), reason: jsonEncode(c));
      expect([for (final id in got.covering) id ?? '-1'], ids(c['covering']),
          reason: jsonEncode(c));
    }
    for (final c in cases('settled')) {
      final got = cleaningSettled(
          ids(c['people']), ids(c['living']), held(c['have']),
          share: c['share'] as bool);
      expect(got.people, ids(c['want']), reason: jsonEncode(c));
      expect(got.changed, c['changed'], reason: jsonEncode(c));
    }
  });

  test('days', () {
    for (final c in cases('away_most')) {
      expect(cleaningAwayMost(days(c['days']), day(c['from']), day(c['until'])),
          c['want'],
          reason: jsonEncode(c));
    }
    int weekday(Object? day) => day == 0 ? DateTime.sunday : day as int;
    for (final c in cases('first_week')) {
      final got = cleaningFirstWeek(
          day(c['today']), weekday(c['day']), c['every'] as int);
      expect((got.on, got.swaps), (day(c['on']), day(c['swaps'])),
          reason: jsonEncode(c));
    }
    for (final c in cases('swaps_on')) {
      expect(
          cleaningSwapsOn(day(c['swaps']), day(c['today']), weekday(c['day'])),
          day(c['want']),
          reason: jsonEncode(c));
    }
    for (final c in cases('passed')) {
      final got =
          cleaningPassed(day(c['swaps']), day(c['today']), c['every'] as int);
      expect(got.weeks, c['weeks'], reason: jsonEncode(c));
      expect(got.on == null ? '' : cleaningDate(got.on!), c['on'],
          reason: jsonEncode(c));
    }
    for (final c in cases('week_turn')) {
      expect(cleaningTurnId(c['area'] as String, day(c['on'])), c['want']);
    }
  });

  test('whole weeks', () {
    for (final c in cases('weeks')) {
      // The server sends the order with everybody who came or went in it.
      final people = ids(c['people']);
      final areas = c['areas'] as int, share = c['share'] as bool;
      final living = ids(c['living']);
      final chosen = c['everyone'] == true
          ? living
          : living.where(people.contains).toList();
      final settled = cleaningSettled(
          people,
          chosen.isEmpty ? living : chosen,
          cleaningHolders(people, areas, (c['next_no'] as int) - 1,
              share: share),
          share: share);
      final plan = CleaningPlan(
        id: 'p',
        groupId: 'g',
        everyWeeks: c['every'] as int,
        share: share,
        people: settled.people,
        nextNo: settled.changed ? 0 : c['next_no'] as int,
        weekOn: day(c['swaps']),
        swapsOn: day(c['swaps']),
        areas: [for (var i = 0; i < areas; i++) CleaningArea(id: 'a$i')],
        swaps: [
          for (final MapEntry(:key, :value)
              in ((c['swapped'] as Map?) ?? const {}).entries)
            CleaningSwap(
                id: 's',
                weekOn: day(key),
                a: ids(value).first,
                b: ids(value).last),
        ],
        away: [
          for (final MapEntry(:key, :value)
              in ((c['away'] as Map?) ?? const {}).entries)
            MemberAway(
                userId: '$key',
                startsOn: day((value as List).first),
                endsOn: day(value.last)),
        ],
      );
      final week = plan.week(c['ahead'] as int);
      expect(week.on, day(c['on']), reason: jsonEncode(c));
      expect(week.until, day(c['until']), reason: jsonEncode(c));
      expect(week.holders.values.toList(), held(c['want']),
          reason: jsonEncode(c));
      expect([
        for (final a in plan.areas) week.covering[a.id] ?? '-1'
      ], ids(c['covering']), reason: jsonEncode(c));
      expect(CleaningPlan.fromJson(plan.toJson()), plan);
    }
  });
}
