import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/receipt_purchase_matcher.dart';
import 'package:mitlist/services/scan/static_embedding_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/grocery_reference_database.dart';

import '../support/fakes.dart';
import 'household_sim.dart';

/// The shipped catalog and embedder, opened once for a run.
class SimBrain {
  SimBrain._(this.reference, this.embedder);
  final GroceryReferenceDatabase reference;
  final StaticEmbeddingService embedder;

  static SimBrain open() {
    final dir = Directory.systemTemp.createTempSync('sim-ref');
    final path = '${dir.path}/grocery_ref.sqlite';
    File(path).writeAsBytesSync(gzip.decode(
        File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync()));
    Map<String, dynamic> json(String name) =>
        jsonDecode(File('assets/grocery/$name').readAsStringSync())
            as Map<String, dynamic>;
    final vocab = json('embedder_vocab.json');
    final catalog = json('catalog_vectors.json');
    List<Float32List> rows(Map<String, dynamic> of) => [
          for (final row in of['vectors_int8'] as List)
            Float32List.fromList([
              for (final v in row as List)
                (v as num) * (of['scale'] as num).toDouble(),
            ]),
        ];
    final embedder = StaticEmbeddingService()
      ..seedForTest(
        vocab: (vocab['vocab'] as List).cast<String>(),
        vocabVectors: rows(vocab),
        itemIds: (catalog['item_ids'] as List).cast<String>(),
        catalogVectors: rows(catalog),
      );
    return SimBrain._(GroceryReferenceDatabase.open(path), embedder)
      .._dir = dir;
  }

  late Directory _dir;
  void close() => _dir.deleteSync(recursive: true);
}

/// What a person would have felt over the replayed year.
class SimScore {
  int households = 0;
  int days = 0;

  /// On shopping days, before the list is written.
  int trips = 0, tripsWithOffer = 0;
  int shown = 0, shownRight = 0; // the first three
  int offered = 0, offeredRight = 0; // all of them

  /// Of the wrong ones among the first three, those needed on the shop after.
  int early = 0;
  int needed = 0, neededOffered = 0; // things it has seen bought twice

  /// Checked every day: offers of what was bought a moment ago.
  int dailyShown = 0, tooSoon = 0;

  /// The day of the first offer that was right, per household.
  final firstUseful = <int>[];

  /// Days a dropped thing was still offered after it would have been due.
  final linger = <int>[];

  /// While the list is written: of the first three next items offered, how
  /// many went on this list later; and of what was still to come, how much
  /// was among the five.
  int nextShown = 0, nextRight = 0, nextLeft = 0, nextFound = 0;

  double get precision => _of(shownRight, shown);
  double get offeredPrecision => _of(offeredRight, offered);
  double get recall => _of(neededOffered, needed);
  double get tooSoonRate => _of(tooSoon, dailyShown);
  double get nextPrecision => _of(nextRight, nextShown);
  double get nextRecall => _of(nextFound, nextLeft);
  double get lingerMean =>
      linger.isEmpty ? 0 : linger.fold(0, (a, b) => a + b) / linger.length;
  int get firstUsefulMedian {
    if (firstUseful.isEmpty) return -1;
    final sorted = [...firstUseful]..sort();
    return sorted[sorted.length ~/ 2];
  }

  static double _of(int part, int whole) => whole == 0 ? 0 : part / whole;

  void add(SimScore o) {
    households += o.households;
    days += o.days;
    trips += o.trips;
    tripsWithOffer += o.tripsWithOffer;
    shown += o.shown;
    shownRight += o.shownRight;
    offered += o.offered;
    early += o.early;
    offeredRight += o.offeredRight;
    needed += o.needed;
    neededOffered += o.neededOffered;
    dailyShown += o.dailyShown;
    tooSoon += o.tooSoon;
    firstUseful.addAll(o.firstUseful);
    linger.addAll(o.linger);
    nextShown += o.nextShown;
    nextRight += o.nextRight;
    nextLeft += o.nextLeft;
    nextFound += o.nextFound;
  }

  String line(String name) {
    String pct(double v) => '${(v * 100).toStringAsFixed(1)}%'.padLeft(6);
    return '${name.padRight(28)} '
        'right@3 ${pct(precision)} (${'$shownRight/$shown'.padLeft(9)}) '
        'or a shop early ${pct(_of(shownRight + early, shown))} '
        'all ${pct(offeredPrecision)} '
        'found ${pct(recall)} (${'$neededOffered/$needed'.padLeft(9)}) '
        'trips+ ${pct(_of(tripsWithOffer, trips))} '
        'soon ${pct(tooSoonRate)} '
        'first d$firstUsefulMedian '
        'linger ${lingerMean.toStringAsFixed(1)}d/${linger.length} '
        'next@3 ${pct(nextPrecision)} next@5 ${pct(nextRecall)}';
  }
}

/// What a predictor offered: the app's id of a thing, how long ago it was
/// bought and how long it lasts.
typedef SimOffer = ({String id, int since, int every});

/// Something that offers things, scored on its own over a shared year.
class SimPredictor {
  SimPredictor({required this.due, required this.next});

  /// Before the list is written.
  final Future<List<SimOffer>> Function(String groupId) due;

  /// While it is, with [ids] and [names] on it already.
  final Future<List<SimOffer>> Function(
      String groupId, Set<String> ids, Set<String> names) next;

  final score = SimScore();
  final lastOffered = <String, int>{};

  static SimPredictor of(RestockService restock) => SimPredictor(
        due: (groupId) async =>
            offers(await restock.due(groupId: groupId, limit: 40)),
        next: (groupId, ids, names) async => offers(await restock.next(
          groupId: groupId,
          currentItemNames: names,
          currentCanonicalIds: ids,
          listContextIds: ids.toList(),
          limit: 5,
        )),
      );

  static List<SimOffer> offers(List<RestockSuggestion> from) => [
        for (final o in from)
          (id: o.canonicalItemId, since: o.daysSince, every: o.intervalDays),
      ];
}

typedef SimPredictors = Map<String, SimPredictor> Function(
    AppDatabase db, HouseholdPriorService prior);

/// Lives [h]'s year through the app's own database, repository, resolver and
/// predictor, day by day, and scores what it offered against the cupboard.
Future<SimScore> replayHousehold(SimHousehold h, SimBrain brain) async =>
    (await replayWith(
      h,
      brain,
      (db, prior) => {'': SimPredictor.of(RestockService(db, prior: prior))},
    ))
        .values
        .single;

/// As [replayHousehold], for several predictors over the same year.
Future<Map<String, SimScore>> replayWith(
  SimHousehold h,
  SimBrain brain,
  SimPredictors predictors, {
  void Function(String line)? trace,
}) async {
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  try {
    return await _Replay(h, brain, db, trace, predictors).run();
  } finally {
    await db.close();
  }
}

class _Replay {
  _Replay(this.h, SimBrain brain, this.db, this.trace, SimPredictors make) {
    db.attachReference(brain.reference);
    final prior = HouseholdPriorService(db, clock: () => clock.now());
    resolver = CanonicalResolverService(db,
        embedder: brain.embedder, useEnsemble: true, prior: prior);
    linker = CanonicalLinkService(resolver);
    predictors = make(db, prior);
    repo = ListRepository(db: db, remote: FakeListService(), autoSync: false);
  }

  final SimHousehold h;
  final AppDatabase db;
  final void Function(String)? trace;
  late final CanonicalResolverService resolver;
  late final CanonicalLinkService linker;
  late final Map<String, SimPredictor> predictors;
  late final ListRepository repo;

  /// Which simulated thing the app means by a canonical id: whatever was
  /// written when it linked.
  final itemOf = <String, String>{};
  final linked = <String, String?>{};
  final rowOf = <String, String>{}; // list:name → row kept from last time
  final lateTicks = <int, List<(String, String, SimLine)>>{};
  final receipts = <int, List<(DateTime, List<SimLine>)>>{};

  /// Purchases the app has on record, per thing, and the last true purchase.
  final recorded = <String, int>{};
  final lastBought = <String, int>{};

  static const _listNames = ['l0', 'l1', 'l2'];

  DateTime at(int day, int hour, [int minute = 0]) =>
      h.start.add(Duration(days: day, hours: hour, minutes: minute));

  Future<T> on<T>(DateTime when, Future<T> Function() body) =>
      withClock(Clock.fixed(when), body);

  Future<Map<String, SimScore>> run() async {
    setGroceryDisplayLang(h.profile.lang);
    for (final p in predictors.values) {
      p.score
        ..households = 1
        ..days = h.days;
    }
    await db.upsertListsRows([
      for (final id in _listNames.take(h.profile.lists))
        ListsTableCompanion.insert(
          id: id,
          groupId: h.groupId,
          name: 'Groceries',
          type: 'shopping',
          createdAt: h.start,
          updatedAt: h.start,
        ),
    ]);
    final byDay = {for (final t in h.trips) t.day: t};
    for (var day = 0; day < h.days; day++) {
      final trip = byDay[day];
      for (final p in predictors.values) {
        await _look(p, day, trip);
      }
      if (trip != null) await _shop(trip);
      for (final (list, row, line)
          in lateTicks.remove(day) ?? const <(String, String, SimLine)>[]) {
        await _tick(list, row, line, at(day, 20));
      }
      for (final (bought, lines)
          in receipts.remove(day) ?? const <(DateTime, List<SimLine>)>[]) {
        await _scan(lines, bought, at(day, 19));
      }
      // Everything queued went out.
      await db.delete(db.outboxOps).go();
    }
    for (final e in h.dropped.entries) {
      if ((recorded[e.key] ?? 0) < 3) continue;
      final due = (lastBought[e.key] ?? e.value) + h.paces[e.key]!.ceil();
      for (final p in predictors.values) {
        final last = p.lastOffered[e.key] ?? 0;
        p.score.linger.add(last > due ? last - due : 0);
      }
    }
    return {for (final p in predictors.entries) p.key: p.value.score};
  }

  /// What the running-low row holds in the morning, and whether it is right.
  Future<void> _look(SimPredictor p, int day, SimTrip? trip) async {
    final SimPredictor(:score, :lastOffered) = p;
    // The days between shops only matter for "I bought that yesterday" and
    // for a thing that should have gone: every second one will do.
    if (trip == null && day.isOdd) return;
    final offers = await on(at(day, 9), () => p.due(h.groupId));
    final things = [
      for (final o in offers) itemOf[o.id] ?? o.id,
    ];
    for (final thing in things.take(3)) {
      lastOffered[thing] = day;
      score.dailyShown++;
      final bought = lastBought[thing];
      if (bought != null && day - bought <= 2 && (h.paces[thing] ?? 99) >= 5) {
        score.tooSoon++;
      }
    }
    if (trip == null) return;
    final after = h.trips.where((t) => t.day > day).firstOrNull;
    // From the first day: offering nothing costs nothing.
    final wanted = {
      ...trip.needed,
      for (final l in trip.lines)
        if (!l.whim) l.item,
    };
    score.trips++;
    if (things.isNotEmpty) score.tripsWithOffer++;
    for (final (i, thing) in things.indexed) {
      final right = wanted.contains(thing);
      score.offered++;
      if (right) score.offeredRight++;
      if (i < 3) {
        score.shown++;
        if (!right && (after?.needed.contains(thing) ?? false)) score.early++;
        if (right) {
          score.shownRight++;
          if (score.firstUseful.isEmpty) score.firstUseful.add(day);
        }
      }
      trace?.call('$day ${i < 3 ? '*' : ' '} $thing '
          '${right ? 'right' : 'WRONG'} since ${offers[i].since} '
          'of ~${offers[i].every}, truly ${h.paces[thing]?.round()}');
    }
    for (final thing in trip.needed) {
      if ((recorded[thing] ?? 0) < 2) continue;
      score.needed++;
      if (things.contains(thing)) score.neededOffered++;
    }
  }

  Future<String?> _link(String name) async {
    if (linked[name] case final id?) return id;
    final id = await linker.resolveHighConfidence(name, h.groupId);
    return linked[name] = id;
  }

  Future<void> _shop(SimTrip trip) async {
    final written = <(String, String, SimLine)>[];
    final onList = <String>{}; // canonical ids
    final names = <String>{};
    for (final (i, line) in trip.lines.indexed) {
      final when = at(trip.day, 10, i);
      if (i >= 2 && i % 3 == 2) {
        for (final p in predictors.values) {
          await _next(p, trip, i, onList, names, when);
        }
      }
      await on(when, () async {
        final list = _listNames[line.list];
        final row = await _write(list, line);
        written.add((list, row, line));
      });
      final id = linked[line.renamedTo ?? line.name];
      if (id != null) onList.add(id);
      names.add((line.renamedTo ?? line.name).toLowerCase());
    }
    for (final (i, (list, row, line)) in written.indexed) {
      if (!line.whim || line.ticked) lastBought[line.item] = trip.day;
      if (!line.ticked) continue;
      if (line.lateDays > 0) {
        (lateTicks[trip.day + line.lateDays] ??= []).add((list, row, line));
        continue;
      }
      await _tick(list, row, line, at(trip.day, 17, i));
      if (line.reticked) {
        await on(at(trip.day, 18), () async {
          await repo.updateItemOfflineFirst(
              list, row, const UpdateListItemRequest(checked: false));
          await repo.updateItemOfflineFirst(
              list, row, const UpdateListItemRequest(checked: true));
        });
      }
    }
    if (trip.receipt) {
      (receipts[trip.day + 1] ??= []).add((at(trip.day, 17, 50), trip.lines));
    }
    if (!h.profile.keepsRows) {
      // Cleared after the shop; what is not ticked yet stays.
      await (db.delete(db.listItemsTable)..where((t) => t.checked.equals(true)))
          .go();
    }
  }

  Future<String> _write(String list, SimLine line) async {
    final name = line.name;
    final kept = rowOf['$list:${line.renamedTo ?? name}'];
    if (h.profile.keepsRows && kept != null && line.renamedTo == null) {
      final row = (await db.getItemsByListOnce(list))
          .where((r) => r.id == kept)
          .firstOrNull;
      if (row != null && row.checked) {
        await repo.updateItemOfflineFirst(
            list,
            kept,
            UpdateListItemRequest(
                checked: false, quantity: line.written, unit: ''));
        return kept;
      }
    }
    final id = await _link(name);
    if (id != null) itemOf.putIfAbsent(id, () => line.item);
    final row = await repo.createItemOfflineFirst(
        list,
        CreateListItemRequest(
            name: name, quantity: line.written, canonicalItemId: id));
    if (line.renamedTo case final renamed?) {
      await repo.updateItemOfflineFirst(
          list, row.id, UpdateListItemRequest(name: renamed));
      final now = await _link(renamed);
      if (now != null) itemOf[now] = line.item;
      await repo.setCanonicalItemIdLocal(list, row.id, now);
    }
    rowOf['$list:${line.renamedTo ?? name}'] = row.id;
    return row.id;
  }

  Future<void> _tick(
      String list, String row, SimLine line, DateTime when) async {
    final before = await _purchases();
    await on(
        when,
        () => repo.updateItemOfflineFirst(
            list, row, const UpdateListItemRequest(checked: true)));
    final after = await _purchases();
    if (after > before) {
      recorded[line.item] = (recorded[line.item] ?? 0) + 1;
      final newest = await (db.select(db.purchaseHistoryTable)
            ..where((t) => t.listItemId.equals(row)))
          .get();
      for (final p in newest) {
        if (p.canonicalItemId case final id?) itemOf[id] = line.item;
      }
    }
  }

  Future<int> _purchases() async => (await db
          .customSelect('SELECT COUNT(*) AS n FROM purchase_history_table')
          .getSingle())
      .read<int>('n');

  Future<void> _scan(
      List<SimLine> lines, DateTime bought, DateTime when) async {
    final known = await db.getHouseholdCanonicalIds(h.groupId);
    final purchases = <ReceiptPurchase>[];
    final things = <String>[];
    for (final line in lines) {
      final id = await _link(line.renamedTo ?? line.name);
      if (id == null || !known.contains(id)) continue;
      purchases.add(ReceiptPurchase(
          canonicalItemId: id, name: line.name, quantity: line.amount));
      things.add(line.item);
    }
    final before = await _purchases();
    await on(
        when,
        () => repo.recordReceiptPurchases(
            groupId: h.groupId, purchases: purchases, purchasedAt: bought));
    if (await _purchases() > before) {
      for (final (i, thing) in things.indexed) {
        itemOf.putIfAbsent(purchases[i].canonicalItemId, () => thing);
        recorded[thing] = (recorded[thing] ?? 0) + 1;
      }
    }
  }

  /// The empty add line's offers with [written] lines on the list already.
  Future<void> _next(SimPredictor p, SimTrip trip, int written,
      Set<String> onList, Set<String> names, DateTime when) async {
    final score = p.score;
    final offers = await on(when, () => p.next(h.groupId, onList, names));
    final left = {for (final l in trip.lines.skip(written)) l.item};
    final things = [
      for (final o in offers) itemOf[o.id] ?? o.id,
    ];
    for (final thing in things.take(3)) {
      score.nextShown++;
      if (left.contains(thing)) score.nextRight++;
    }
    final knowable = left.where((t) => (recorded[t] ?? 0) >= 2).toSet();
    score.nextLeft += knowable.length;
    score.nextFound += knowable.intersection(things.toSet()).length;
  }
}
