import 'package:uuid/uuid.dart';

import 'calendar_days.dart';

// A household's cleaning plan (plans/076): everyone has an area for the week,
// then all swap. What is here says who has which area when, as the server
// works it out (choreschedule/cleaning.go); contracts/cleaning/weeks_v1.json
// holds the two to each other. Pure: people and areas are only told apart.

/// Who has each of [areas] areas in week number [week], of [people] in their
/// order. Everybody moves one area on each week.
///
/// With fewer areas than people some have the week off, as far apart as the
/// numbers allow; with [share] nobody has: whoever would, joins somebody, and
/// after each time round somebody else. With more areas than people each has
/// some.
List<List<String>> cleaningHolders(List<String> people, int areas, int week,
    {required bool share}) {
  final n = people.length, m = areas;
  final out = List.generate(m, (_) => <String>[]);
  if (n == 0 || m == 0) return out;
  if (share && m < n) {
    // See the server's Holders for why the rounds move on like this.
    final round = (week - week % m) ~/ m;
    final (on, row) = n % m == 0 ? (0, 1) : (m == 2 ? 2 : 1, 0);
    for (final (j, id) in people.indexed) {
      final at = (j + on * round) % n;
      out[(at + week + row * round * (at ~/ m)) % m].add(id);
    }
    return out;
  }
  for (var i = 0; i < m; i++) {
    final at = m < n ? i * n ~/ m : i;
    out[i].add(people[(at - week) % n]);
  }
  return out;
}

/// [holders] once each pair of [swaps] has changed places, in their order.
List<List<String>> cleaningSwapped(
  List<List<String>> holders,
  Iterable<(String, String)> swaps,
) =>
    [
      for (final held in holders)
        [
          for (final id in held)
            swaps.fold(
                id, (at, s) => at == s.$1 ? s.$2 : (at == s.$2 ? s.$1 : at)),
        ],
    ];

/// Every area whose holders are all away goes to one of [people] who is
/// home: whoever has least that week, the earlier on a tie, so first of all
/// somebody with the week off. `covering[i]` is whom area i is covered for.
/// An area of [settled] (one that is done, or was given by hand) stays, and
/// with nobody home everything does.
({List<List<String>> now, List<String?> covering}) cleaningCovered(
  List<List<String>> holders,
  List<String> people,
  Set<String> away, {
  List<bool>? settled,
}) {
  final covering = List<String?>.filled(holders.length, null);
  final has = <String, int>{};
  final now = [
    for (final (i, held) in holders.indexed)
      [
        for (final id in held)
          if (!away.contains(id) || (settled?[i] ?? false)) id,
      ],
  ];
  for (final id in now.expand((held) => held)) {
    has[id] = (has[id] ?? 0) + 1;
  }
  for (final (i, held) in holders.indexed) {
    if (now[i].isNotEmpty || held.isEmpty) continue;
    final to = cleaningLightest(people, has, away);
    if (to == null) {
      now[i] = [...held];
      continue;
    }
    now[i] = [to];
    covering[i] = held.first;
    has[to] = (has[to] ?? 0) + 1;
  }
  return (now: now, covering: covering);
}

/// Who of [people] has least, the earlier on a tie; null when all are away.
String? cleaningLightest(
    List<String> people, Map<String, int> has, Set<String> away) {
  String? who;
  for (final id in people) {
    if (away.contains(id)) continue;
    if (who == null || (has[id] ?? 0) < (has[who] ?? 0)) who = id;
  }
  return who;
}

/// Whether somebody away on [days] (first and last, both included) is gone
/// for more than half of the days from [from] up to, not including, [until].
bool cleaningAwayMost(
    Iterable<(DateTime, DateTime)> days, DateTime from, DateTime until) {
  var gone = 0;
  final all = daysBetween(from, until);
  for (var i = 0; i < all; i++) {
    final day = addDays(from, i);
    if (days.any((d) => !day.isBefore(d.$1) && !day.isAfter(d.$2))) gone++;
  }
  return gone * 2 > all;
}

/// The order for the weeks from the next swap on, once [living] live there (in
/// the order they moved in): who left is out, who is new comes in at the end,
/// and it is turned so that as few as possible keep an area of [have], who
/// has each now. `changed` is false when nobody came or went.
({List<String> people, bool changed}) cleaningSettled(
  List<String> people,
  List<String> living,
  List<List<String>> have, {
  required bool share,
}) {
  final order = <String>{
    for (final id in people)
      if (living.contains(id)) id,
  };
  final stay = order.length;
  order.addAll(living);
  if (stay == people.length && order.length == stay) {
    return (people: people, changed: false);
  }
  return (
    people: cleaningTurned(order.toList(), have, share: share),
    changed: true
  );
}

/// [people] turned round to the place where, in week number 0, as few as
/// possible keep an area of [have].
List<String> cleaningTurned(List<String> people, List<List<String>> have,
    {required bool share}) {
  var best = people;
  int? kept;
  for (var r = 0; r < people.length; r++) {
    final order = [...people.skip(r), ...people.take(r)];
    var keep = 0;
    for (final (i, held)
        in cleaningHolders(order, have.length, 0, share: share).indexed) {
      keep += held.where(have[i].contains).length;
    }
    if (kept == null || keep < kept) (best, kept) = (order, keep);
  }
  return best;
}

/// The first week of a plan made on [today], of a household that swaps on
/// [day] (`DateTime.monday` to `sunday`) every so many weeks: from the last
/// such day, so that this week counts. Where fewer than three days of it are
/// left it is a longer one, which starts today.
({DateTime on, DateTime swaps}) cleaningFirstWeek(
    DateTime today, int day, int every) {
  final on = addDays(today, -((today.weekday - day) % 7));
  final swaps = addDays(on, 7 * (every < 1 ? 1 : every));
  if (daysBetween(today, swaps) < 3) {
    return (on: addDays(today, 0), swaps: addDays(swaps, 7));
  }
  return (on: on, swaps: swaps);
}

/// When a week that was to end on [swaps] ends once the household swaps on
/// [day]: the nearest such day that is still to come.
DateTime cleaningSwapsOn(DateTime swaps, DateTime today, int day) {
  var on = addDays(swaps, (day - swaps.weekday + 3) % 7 - 3);
  while (daysBetween(today, on) <= 0) {
    on = addDays(on, 7);
  }
  return on;
}

/// How many weeks of [every] weeks began from [swaps] up to [today], and when
/// the last of them did: 0 while today is before it.
({int weeks, DateTime? on}) cleaningPassed(
    DateTime swaps, DateTime today, int every) {
  var weeks = 0;
  DateTime? on;
  for (var next = swaps;
      daysBetween(next, today) >= 0;
      next = addDays(next, 7 * (every < 1 ? 1 : every))) {
    weeks++;
    on = next;
  }
  return (weeks: weeks, on: on);
}

/// The id of the turn at [area] in the week that starts on [on]: the same
/// wherever it is worked out, so a phone without a connection knows it.
String cleaningTurnId(String area, DateTime on) =>
    const Uuid().v5(area, cleaningDate(on));

/// A day as the plan writes it.
String cleaningDate(DateTime day) => '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';
