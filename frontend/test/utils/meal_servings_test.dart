import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/calendar_models.dart';
import 'package:mitlist/utils/meal_servings.dart';

// Who is home for a meal, from the calendars the household shares.
// Run: flutter test test/utils/meal_servings_test.dart

final _day = DateTime(2026, 12, 14);

CalendarEvent _busy(String userId, DateTime start, DateTime end,
        {bool free = false}) =>
    CalendarEvent(
      id: '$userId-${start.toIso8601String()}',
      type: CalendarEventType.externalEvent,
      title: '',
      date: start,
      groupId: 'g',
      external: CalendarExternalEvent(
        userId: userId,
        startsAt: start.toUtc(),
        endsAt: end.toUtc(),
        allDay: false,
        busyOnly: true,
        free: free,
      ),
    );

CalendarEvent _allDay(String userId, DateTime day) => CalendarEvent(
      id: '$userId-all-${day.toIso8601String()}',
      type: CalendarEventType.externalEvent,
      title: '',
      date: day,
      groupId: 'g',
      external: CalendarExternalEvent(
        userId: userId,
        startsAt: DateTime.utc(day.year, day.month, day.day),
        endsAt: DateTime.utc(day.year, day.month, day.day + 1),
        allDay: true,
        busyOnly: true,
        free: false,
      ),
    );

DateTime _at(int hour, [int minute = 0]) =>
    DateTime(_day.year, _day.month, _day.day, hour, minute);

const _roster = ['mira', 'jonas', 'lea', 'tom'];

void main() {
  test('a house of 40, three away and a former member\'s calendar', () {
    final roster = [for (var i = 0; i < 40; i++) 'm$i'];
    final home = mealHome(
        _day,
        'dinner',
        [
          _busy('m1', _at(17), _at(23)),
          _busy('m2', _at(17), _at(23)),
          _allDay('m3', _day),
          _busy('m5', _at(12), _at(13)),
          // Left the household; their shared calendar no longer speaks for it.
          _allDay('gone', _day),
        ],
        roster);
    expect(home!.count, 37);
    expect(home.away, ['m1', 'm2', 'm3']);
    expect(newMealServings(home, usual: 40), 37);
    expect(newMealServings(home, usual: 6), 6);
  });

  group('who is home for dinner', () {
    final cases = <({
      String name,
      List<CalendarEvent> events,
      List<String> roster,
      List<String>? home,
      List<String>? away,
    })>[
      (
        name: 'all home: the sharers are free that evening',
        events: [
          _busy('mira', _at(9), _at(17)),
          _busy('jonas', _at(8), _at(12))
        ],
        roster: _roster,
        home: _roster,
        away: [],
      ),
      (
        name: 'one away all evening',
        events: [_busy('jonas', _at(17), _at(23, 30))],
        roster: _roster,
        home: ['mira', 'lea', 'tom'],
        away: ['jonas'],
      ),
      (
        name: 'one away all day (an all-day event)',
        events: [_allDay('lea', _day)],
        roster: _roster,
        home: ['mira', 'jonas', 'tom'],
        away: ['lea'],
      ),
      (
        name: 'away until 18:30 is home for dinner',
        events: [_busy('jonas', _at(9), _at(18, 30))],
        roster: _roster,
        home: _roster,
        away: [],
      ),
      (
        name: 'busy for most of dinnertime is away',
        events: [_busy('jonas', _at(17), _at(20))],
        roster: _roster,
        home: ['mira', 'lea', 'tom'],
        away: ['jonas'],
      ),
      (
        name: 'nobody shares a calendar: unknown, never "everyone home"',
        events: [],
        roster: _roster,
        home: null,
        away: null,
      ),
      (
        name: 'a member with no calendar counts as home',
        events: [_busy('mira', _at(18), _at(22))],
        roster: ['mira', 'jonas'],
        home: ['jonas'],
        away: ['mira'],
      ),
      (
        name: 'an event marked free still says the person shares',
        events: [_busy('mira', _at(18), _at(22), free: true)],
        roster: ['mira', 'jonas'],
        home: ['mira', 'jonas'],
        away: [],
      ),
      (
        name: 'a day away the day before does not count',
        events: [_allDay('lea', DateTime(2026, 12, 13))],
        roster: _roster,
        home: _roster,
        away: [],
      ),
      (
        name: 'roster not known yet: unknown',
        events: [_busy('jonas', _at(17), _at(23))],
        roster: [],
        home: null,
        away: null,
      ),
    ];
    for (final c in cases) {
      test(c.name, () {
        final home = mealHome(_day, 'dinner', c.events, c.roster);
        if (c.home == null) {
          expect(home, isNull);
          return;
        }
        expect(home, isNotNull);
        expect(home!.home, c.home);
        expect(home.away, c.away);
        expect(home.count, c.home!.length);
        expect(home.householdSize, c.roster.length);
      });
    }
  });

  test("the meal's own hours decide: at work for lunch, home for dinner", () {
    final events = [_busy('jonas', _at(9), _at(17))];
    expect(mealHome(_day, 'lunch', events, _roster)!.away, ['jonas']);
    expect(mealHome(_day, 'dinner', events, _roster)!.away, isEmpty);
  });

  group('servings for a new meal', () {
    MealHome? homeOf(int home, int away) => mealHome(
          _day,
          'dinner',
          [
            for (var i = 0; i < away; i++) _busy('m$i', _at(17), _at(23)),
            // Someone sharing who is home, so the answer is known.
            _busy('m$away', _at(8), _at(9)),
          ],
          [for (var i = 0; i < home + away; i++) 'm$i'],
        );

    test('never more than the people home', () {
      expect(newMealServings(homeOf(3, 1), usual: 4), 3);
      expect(newMealServings(homeOf(1, 3), usual: 4), 1);
    });

    test('the household\'s usual servings when they fit who is home', () {
      // A house that cooks for two keeps cooking for two when three are home.
      expect(newMealServings(homeOf(3, 1), usual: 2), 2);
      expect(newMealServings(homeOf(4, 0), usual: 2), 2);
    });

    test('the people home when there is no usual yet', () {
      expect(newMealServings(homeOf(3, 1), usual: null), 3);
    });

    test('the usual servings when unknown', () {
      expect(newMealServings(null, usual: 2), 2);
      expect(newMealServings(null, usual: null), isNull);
    });

    test('nobody home falls back to the usual servings', () {
      final home = mealHome(_day, 'dinner', [_allDay('a', _day)], ['a']);
      expect(home!.count, 0);
      expect(newMealServings(home, usual: 2), 2);
    });
  });
}
