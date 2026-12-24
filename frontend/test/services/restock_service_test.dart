import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';

const _home = 'g1';

void main() {
  late AppDatabase db;
  late LearningService learning;
  late RestockService service;
  var today = DateTime(2026, 6, 10, 9);

  setUp(() {
    today = DateTime(2026, 6, 10, 9);
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    learning = LearningService(db);
    service = RestockService(
      db,
      prior: HouseholdPriorService(db, clock: () => today),
      learning: learning,
    );
  });
  tearDown(() => db.close());

  Future<void> item(String id, {String shelf = 'dairy'}) =>
      db.upsertCanonicalItems([
        CanonicalItemsTableCompanion.insert(
          id: id,
          groupId: _home,
          nameEn: Value(id),
          category: Value(shelf),
          createdAt: DateTime(2024),
          updatedAt: DateTime(2024),
        ),
      ]);

  /// [id] bought on each of [daysAgo].
  Future<void> buy(String id, List<int> daysAgo, {double quantity = 1}) async {
    await item(id);
    await db.upsertPurchaseHistory([
      for (final ago in daysAgo)
        PurchaseHistoryTableCompanion.insert(
          id: '$id-$ago-$quantity',
          groupId: _home,
          canonicalItemId: Value(id),
          quantity: Value(quantity),
          purchasedAt: today.subtract(Duration(days: ago)),
        ),
    ]);
  }

  List<int> every(int days, {required int times, required int last}) =>
      [for (var i = 0; i < times; i++) last + i * days];

  Future<List<String>> low() async => [
        for (final s in await service.due(groupId: _home)) s.canonicalItemId,
      ];

  group('running low', () {
    test('bought every week, last nine days ago, with the reason why',
        () async {
      await buy('milk', every(7, times: 12, last: 9));
      final milk = (await service.due(groupId: _home)).single;
      expect(milk.canonicalItemId, 'milk');
      expect(milk.name, 'Milk');
      expect(milk.reason, RestockReason.due);
      expect(milk.intervalDays, closeTo(7, 1));
      expect(milk.daysSince, 9);
    });

    test('not the day after it was bought, nor on one purchase', () async {
      await buy('milk', every(7, times: 12, last: 1));
      await buy('capers', [20]);
      expect(await low(), isEmpty);
    });

    test('says nothing to a household without a history', () async {
      expect(await low(), isEmpty);
    });

    test('a purchase is seen at once', () async {
      await buy('milk', every(7, times: 12, last: 9));
      expect(await low(), ['milk']);
      await buy('milk', [0]);
      expect(await low(), isEmpty);
    });

    test('what is on the list already is left out, by item and by name',
        () async {
      await buy('milk', every(7, times: 12, last: 9));
      expect(await service.due(groupId: _home, currentCanonicalIds: {'milk'}),
          isEmpty);
      expect(await service.due(groupId: _home, currentItemNames: {'milk'}),
          isEmpty);
    });

    test('a habit dropped is not offered for long', () async {
      await buy('yoghurt', every(7, times: 12, last: 70));
      await buy('bread', every(3, times: 40, last: 1));
      expect(await low(), isNot(contains('yoghurt')));
    });

    test('what comes back at this time of year, once', () async {
      await buy('bread', every(7, times: 75, last: 3));
      // Six weeks of strawberries a year ago, none since.
      await buy('strawberry', every(6, times: 7, last: 335));
      final offers = await service.due(groupId: _home);
      final berry = offers.where((s) => s.canonicalItemId == 'strawberry');
      expect(berry.single.reason, RestockReason.lastYear);

      today = today.add(const Duration(days: 120));
      expect(await low(), isNot(contains('strawberry')));
    });

    test('waved away it is quiet until it would be due again', () async {
      await buy('milk', every(7, times: 12, last: 9));
      expect(await low(), ['milk']);
      await withClock(
          Clock.fixed(today),
          () => learning.notNow(
              groupId: _home, userId: 'sam', canonicalItemId: 'milk'));
      expect(await low(), isEmpty);
      today = today.add(const Duration(days: 4));
      expect(await low(), isEmpty);
      today = today.add(const Duration(days: 5));
      expect(await low(), ['milk']);
    });
  });

  group('next on the list', () {
    test('a regular thing not quite due may be offered as usual', () async {
      await buy('milk', every(7, times: 20, last: 6));
      final next = await service.next(groupId: _home);
      expect(next.map((s) => s.canonicalItemId), contains('milk'));
      expect(next.first.reason, RestockReason.usual);
    });

    test('what goes with the list is offered, and says so', () async {
      await buy('milk', every(7, times: 20, last: 1));
      await buy('pesto', every(14, times: 8, last: 7));
      await buy('pasta', every(14, times: 8, last: 7));
      Future<RestockSuggestion?> pesto(List<String> list) async =>
          (await service.next(groupId: _home, listContextIds: list))
              .where((s) => s.canonicalItemId == 'pesto')
              .firstOrNull;
      expect(await pesto(const []), isNull);
      await db.upsertCooccurrence([
        ItemCooccurrenceTableCompanion.insert(
          groupId: _home,
          itemAId: 'pasta',
          itemBId: 'pesto',
          count: const Value(8),
          lastSeenAt: today,
        ),
      ]);
      expect((await pesto(['pasta']))?.reason, RestockReason.goesWith);
    });

    test('never more than asked for, surest first', () async {
      await buy('milk', every(7, times: 12, last: 9));
      await buy('bread', every(7, times: 12, last: 16));
      await buy('eggs', every(7, times: 12, last: 8));
      final all = await service.next(groupId: _home);
      expect(all, hasLength(3));
      final two = await service.next(groupId: _home, limit: 2);
      expect(two.map((s) => s.canonicalItemId),
          all.take(2).map((s) => s.canonicalItemId));
    });
  });
}
