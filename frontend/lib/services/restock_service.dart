import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../storage/app_database.dart';
import 'canonical_display.dart';
import 'household_prior_service.dart';
import 'learning_service.dart';
import 'restock_model.dart';
import 'scan/everyday_groceries.dart';

/// Why an item is offered, for the words under it.
enum RestockReason {
  /// Its own rhythm says it is time.
  due,

  /// Bought regularly, though not quite due (only while a list is written).
  usual,

  /// Bought together with what is on the list.
  goesWith,

  /// Bought around this time last year.
  lastYear,
}

class RestockSuggestion {
  const RestockSuggestion({
    required this.canonicalItemId,
    required this.name,
    required this.intervalDays,
    required this.daysSince,
    this.reason = RestockReason.usual,
  });

  final String canonicalItemId;

  /// As this household writes it.
  final String name;

  /// How long what was last bought usually lasts.
  final int intervalDays;

  final int daysSince;
  final RestockReason reason;
}

/// What the household probably needs, from what it bought ([RestockModel]).
class RestockService {
  RestockService(
    this._db, {
    required HouseholdPriorService prior,
    LearningService? learning,
    RestockTuning tuning = const RestockTuning(),
  })  : _prior = prior,
        _learning = learning ?? LearningService(_db),
        _tuning = tuning;

  final AppDatabase _db;
  final HouseholdPriorService _prior;
  final LearningService _learning;
  final RestockTuning _tuning;
  final Map<String, _Read> _read = {};

  @visibleForTesting
  HouseholdPriorService get priorService => _prior;

  /// What is running low, surest first. Only what it is fairly sure of:
  /// nothing at all is a good answer.
  Future<List<RestockSuggestion>> due({
    required String groupId,
    Set<String> currentItemNames = const {},
    Set<String> currentCanonicalIds = const {},
    int limit = 8,
  }) =>
      _offer(
        groupId: groupId,
        names: currentItemNames,
        ids: currentCanonicalIds,
        from: _tuning.offerFrom,
        limit: limit,
      );

  /// What may go on the list next, while it is being written: less strict
  /// than [due], and what goes with the items already there counts.
  Future<List<RestockSuggestion>> next({
    required String groupId,
    Set<String> currentItemNames = const {},
    Set<String> currentCanonicalIds = const {},
    List<String> listContextIds = const [],
    int limit = 8,
  }) =>
      _offer(
        groupId: groupId,
        names: currentItemNames,
        ids: currentCanonicalIds,
        context: listContextIds,
        from: _tuning.nextFrom,
        limit: limit,
      );

  Future<List<RestockSuggestion>> _offer({
    required String groupId,
    required Set<String> names,
    required Set<String> ids,
    List<String> context = const [],
    required double from,
    required int limit,
  }) async {
    if (limit <= 0) return const [];
    final read = await _readHousehold(groupId);
    if (read.model.outlooks.isEmpty) return const [];
    final prior = context.isEmpty ? null : await _prior.baseContext(groupId);
    final waved = await _learning.wavedAway(groupId);

    final onList = {for (final name in names) name.toLowerCase().trim()};
    final listed = context.toSet();
    final offers = <(double, RestockSuggestion)>[];
    for (final MapEntry(key: id, value: outlook)
        in read.model.outlooks.entries) {
      if (ids.contains(id)) continue;
      if (_quiet(waved[id], outlook, read.model.now)) continue;
      var chance = outlook.chance;
      var together = false;
      if (prior != null) {
        final pull =
            _prior.featuresFor(id, prior, listContextIds: listed).cooccurrence;
        if (pull > 0) {
          final odds = chance / math.max(1 - chance, 1e-6) * math.exp(pull);
          together = chance < from;
          chance = odds / (1 + odds);
        }
      }
      if (chance < from) continue;
      final name = read.names[id];
      // Nothing to call it by: an item only another phone has heard of.
      if (name == null || onList.contains(name.toLowerCase())) continue;
      final every = math.max(1, outlook.everyDays.round());
      offers.add((
        chance,
        RestockSuggestion(
          canonicalItemId: id,
          name: name,
          intervalDays: every,
          daysSince: outlook.daysSince,
          reason: together
              ? RestockReason.goesWith
              : outlook.lastYear
                  ? RestockReason.lastYear
                  : outlook.daysSince >= every
                      ? RestockReason.due
                      : RestockReason.usual,
        ),
      ));
    }
    offers.sort((a, b) {
      final order = b.$1.compareTo(a.$1);
      return order != 0
          ? order
          : a.$2.canonicalItemId.compareTo(b.$2.canonicalItemId);
    });
    return [for (final (_, offer) in offers.take(limit)) offer];
  }

  /// Waved away since it was last bought: quiet for as long as it usually
  /// lasts, and as long again for every further time.
  static bool _quiet(List<DateTime>? waves, RestockOutlook of, DateTime now) {
    if (waves == null) return false;
    final since = [
      for (final at in waves)
        if (now.difference(at).inHours < of.daysSince * 24) at,
    ];
    if (since.isEmpty) return false;
    final days = math.max(3, of.everyDays) * since.length;
    return now.difference(since.last).inHours < days * 24;
  }

  /// The household's rhythms, read again only when something was bought or
  /// learned, or some time has passed.
  Future<_Read> _readHousehold(String groupId) async {
    final now = _prior.now();
    final revision = '$groceryDisplayLang:'
        '${await _db.getGroupPurchaseRevision(groupId)}';
    final known = _read[groupId];
    if (known != null &&
        known.revision == revision &&
        now.difference(known.model.now).abs() < const Duration(minutes: 15)) {
      return known;
    }
    final history =
        await _db.getPurchasesForRestock(groupId: groupId, now: now);
    final items = await _db.getCanonicalItemsByIds(history.keys);
    final written = await _db.getHouseholdWords(groupId);
    final read = _Read(
      revision,
      RestockModel(
        now: now,
        history: {for (final e in history.entries) e.key: e.value.bought},
        since: {
          for (final e in history.entries) e.value.first
        }.fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a),
        shelfOf: {for (final item in items) item.id: item.category},
        tuning: _tuning,
      ),
      {
        for (final item in items)
          item.id: _capitalize(written[item.id] ??
              everydayName(item.id, groceryDisplayLang) ??
              canonicalDisplayName(item)),
      },
    );
    _read[groupId] = read;
    return read;
  }

  static String _capitalize(String value) =>
      value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);
}

class _Read {
  const _Read(this.revision, this.model, this.names);
  final String revision;
  final RestockModel model;

  /// Every item that can be named, as the household calls it.
  final Map<String, String> names;
}
