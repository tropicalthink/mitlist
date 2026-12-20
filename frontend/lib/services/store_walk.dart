import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import '../utils/silent_failure.dart';

/// The order this household walks its shop in, by kind of item (produce,
/// bakery, dairy...), learned from the order things are ticked on a trip.
/// No one sets it up: after a trip the next one reads in walking order.
///
/// Each kind holds a place from 0 (first) to 1 (last). A new trip moves it
/// halfway towards where it was ticked this time, so one odd trip does not
/// undo the usual walk and a changed shop is learned within a few trips.
class StoreWalk {
  const StoreWalk([this.places = const {}]);

  final Map<String, double> places;

  bool get isEmpty => places.isEmpty;

  /// Learns from one trip: [kinds] are the ticked items' kinds in the order
  /// they were ticked ('' when unknown). Too short a trip teaches nothing.
  StoreWalk learn(List<String> kinds) {
    final known = [
      for (final k in kinds)
        if (k.isNotEmpty) k
    ];
    if (known.length < 3 || known.toSet().length < 2) return this;
    final sums = <String, double>{};
    final counts = <String, int>{};
    for (var i = 0; i < known.length; i++) {
      final at = i / (known.length - 1);
      sums[known[i]] = (sums[known[i]] ?? 0) + at;
      counts[known[i]] = (counts[known[i]] ?? 0) + 1;
    }
    final next = Map<String, double>.of(places);
    for (final kind in sums.keys) {
      final seen = sums[kind]! / counts[kind]!;
      final before = places[kind];
      next[kind] = before == null ? seen : (before + seen) / 2;
    }
    return StoreWalk(next);
  }

  /// [items] in walking order: known kinds by their place, the rest after
  /// them in the order they came.
  List<T> order<T>(List<T> items, String Function(T) kindOf) {
    if (isEmpty) return items;
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((a, b) {
      final pa = places[kindOf(a.$2)];
      final pb = places[kindOf(b.$2)];
      if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
      if (pa != null && pb == null) return -1;
      if (pa == null && pb != null) return 1;
      return a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  static String _key(String groupId) => 'store_walk:$groupId';

  static Future<StoreWalk> load(String groupId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(groupId));
      if (raw == null) return const StoreWalk();
      final map = (jsonDecode(raw) as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, (v as num).toDouble()));
      return StoreWalk(map);
    } catch (_) {
      return const StoreWalk();
    }
  }

  Future<void> save(String groupId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(groupId), jsonEncode(places));
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }
}

/// How often a shopper walking [shown] in order has to turn back: the
/// number of items whose kind comes earlier in [walk] than one already
/// passed. 0 is a list in walking order.
int walkBacktracks(List<String> shown, List<String> walk) {
  var furthest = -1;
  var back = 0;
  for (final kind in shown) {
    final at = walk.indexOf(kind);
    if (at < 0) continue;
    if (at < furthest) {
      back++;
    } else {
      furthest = at;
    }
  }
  return back;
}
