import 'dart:math' as math;

import 'package:mitlist/services/restock_model.dart';

import 'household_sim.dart';

/// The same households without the database: what was ticked goes straight to
/// the model. Hundreds of household-years in a minute, for tuning; the floors
/// are held by the real thing (prediction_quality_test.dart).
class FastScore {
  int shown = 0, right = 0, offered = 0, offeredRight = 0;
  int needed = 0, found = 0, soon = 0, daily = 0;
  int nextShown = 0, nextRight = 0, nextLeft = 0, nextFound = 0;
  final linger = <int>[], first = <int>[];

  /// How surprised the chances were by what was needed (log loss).
  double loss = 0;
  int judged = 0;
  double get surprise => judged == 0 ? 0 : loss / judged;

  double get precision => shown == 0 ? 0 : right / shown;
  double get allPrecision => offered == 0 ? 0 : offeredRight / offered;
  double get recall => needed == 0 ? 0 : found / needed;
  double get lingerMean =>
      linger.isEmpty ? 0 : linger.fold(0, (a, b) => a + b) / linger.length;
  double get nextPrecision => nextShown == 0 ? 0 : nextRight / nextShown;
  double get nextRecall => nextLeft == 0 ? 0 : nextFound / nextLeft;
  int get firstMedian =>
      first.isEmpty ? -1 : ([...first]..sort())[first.length ~/ 2];

  @override
  String toString() {
    String p(double v) => (v * 100).toStringAsFixed(1).padLeft(5);
    return 'right@3 ${p(precision)} ($shown) all ${p(allPrecision)} '
        'found ${p(recall)} ($needed) soon ${p(daily == 0 ? 0 : soon / daily)} '
        'first d$firstMedian linger ${lingerMean.toStringAsFixed(1)} '
        'next@3 ${p(nextPrecision)} next@8 ${p(nextRecall)} '
        'surprise ${surprise.toStringAsFixed(4)}';
  }
}

void fastReplay(SimHousehold h, RestockTuning tuning, FastScore score,
    {Map<String, String> shelfOf = const {}}) {
  final history = <String, List<Bought>>{};
  final pending = <int, List<(String, Bought)>>{};
  final lastBought = <String, int>{}, lastOffered = <String, int>{};
  DateTime at(int day, int hour) =>
      h.start.add(Duration(days: day, hours: hour));
  final trips = {for (final t in h.trips) t.day: t};
  var useful = false;

  RestockModel model(DateTime now) => RestockModel(
      now: now, history: history, shelfOf: shelfOf, tuning: tuning);
  List<String> offers(RestockModel m, double from, Set<String> not) {
    final ids = [
      for (final e in m.outlooks.entries)
        if (e.value.chance >= from && !not.contains(e.key)) e.key,
    ]..sort((a, b) => m.outlooks[b]!.chance.compareTo(m.outlooks[a]!.chance));
    return ids;
  }

  for (var day = 0; day < h.days; day++) {
    for (final (id, b) in pending.remove(day) ?? const <(String, Bought)>[]) {
      (history[id] ??= []).add(b);
    }
    final trip = trips[day];
    if (trip == null && day % 4 != 1) continue;
    final m = model(at(day, 9));
    if (trip != null) {
      for (final e in m.outlooks.entries) {
        if (e.value.times < 2) continue;
        final p = e.value.chance.clamp(0.01, 0.99);
        score.loss -= math.log(trip.needed.contains(e.key) ? p : 1 - p);
        score.judged++;
      }
    }
    final things = offers(m, tuning.offerFrom, const {}).take(12).toList();
    for (final id in things.take(3)) {
      lastOffered[id] = day;
      score.daily++;
      if (day - (lastBought[id] ?? -99) <= 2 && (h.paces[id] ?? 99) >= 5) {
        score.soon++;
      }
    }
    if (trip == null) continue;
    final wanted = {
      ...trip.needed,
      for (final l in trip.lines)
        if (!l.whim) l.item,
    };
    for (final (i, id) in things.indexed) {
      final right = wanted.contains(id);
      score.offered++;
      if (right) score.offeredRight++;
      if (i < 3) {
        score.shown++;
        if (right) {
          score.right++;
          if (!useful) score.first.add(day);
          useful = true;
        }
      }
    }
    for (final id in trip.needed) {
      if ((history[id]?.length ?? 0) < 2) continue;
      score.needed++;
      if (things.contains(id)) score.found++;
    }
    for (var i = 2; i < trip.lines.length; i += 3) {
      final on = {for (final l in trip.lines.take(i)) l.item};
      final left = {for (final l in trip.lines.skip(i)) l.item};
      final next = offers(m, tuning.nextFrom, on).take(8).toList();
      for (final id in next.take(3)) {
        score.nextShown++;
        if (left.contains(id)) score.nextRight++;
      }
      final knowable = left.where((t) => (history[t]?.length ?? 0) >= 2);
      score.nextLeft += knowable.length;
      score.nextFound += knowable.where(next.contains).length;
    }
    final seen = <String>{};
    for (final l in trip.lines) {
      if (!l.whim || l.ticked) lastBought[l.item] = day;
      final known = history.containsKey(l.item);
      if (l.ticked && l.lateDays > 0) {
        if (day + l.lateDays < h.days) {
          (pending[day + l.lateDays] ??= []).add((
            l.item,
            (at: at(day + l.lateDays, 20), quantity: l.written, unit: ''),
          ));
        }
      } else if (l.ticked || (trip.receipt && known)) {
        if (!seen.add(l.item)) continue;
        (history[l.item] ??= [])
            .add((at: at(day, 17), quantity: l.written, unit: ''));
      }
    }
  }
  for (final e in h.dropped.entries) {
    if ((history[e.key]?.length ?? 0) < 3) continue;
    final due = (lastBought[e.key] ?? e.value) + h.paces[e.key]!.ceil();
    final last = lastOffered[e.key] ?? 0;
    score.linger.add(last > due ? last - due : 0);
  }
}
