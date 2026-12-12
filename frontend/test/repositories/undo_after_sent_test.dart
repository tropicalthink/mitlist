import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';
import '../support/unanswered_server.dart';

// Undo takes back only what never left the device. A delete, a clear or a
// purchase whose request went out may have landed even when its answer was
// lost: undo must leave it queued and ask the server to restore the row
// (a purchase stays counted), not withdraw it and leave the server's copy
// deleted for good.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _listId = 'list-1';

ListItem _item(String id, String name, {String? canonicalItemId}) => ListItem(
      id: id,
      listId: _listId,
      name: name,
      quantity: 1,
      unit: '',
      canonicalItemId: canonicalItemId,
      checked: false,
      position: 0,
      createdAt: DateTime.utc(2026, 1, 5),
      updatedAt: DateTime.utc(2026, 1, 5),
    );

/// A list server holding items, whose next request runs and then loses its
/// answer.
class _Items extends FakeListService {
  final items = <String, ListItem>{};
  final _deleted = <String, ListItem>{};
  final purchases = <String>{};
  bool loseNextAnswer = false;

  void _maybeLoseAnswer(String path) {
    if (!loseNextAnswer) return;
    loseNextAnswer = false;
    throw answerLost(path);
  }

  @override
  Future<List<ListOpOutcome>> sendListOps(List<ListOp> ops) async {
    final outcomes = await super.sendListOps(ops);
    _maybeLoseAnswer('/lists/ops');
    return outcomes;
  }

  @override
  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    await super.deleteItem(listId, itemId, idempotencyKey: idempotencyKey);
    final item = items.remove(itemId);
    if (item != null) _deleted[itemId] = item;
  }

  @override
  Future<Map<String, dynamic>> clearItems(String listId,
      {bool onlyChecked = false, String? idempotencyKey}) async {
    await super.clearItems(listId,
        onlyChecked: onlyChecked, idempotencyKey: idempotencyKey);
    final ids = [
      for (final item in items.values)
        if (item.listId == listId && (!onlyChecked || item.checked)) item.id
    ];
    for (final id in ids) {
      _deleted[id] = items.remove(id)!;
    }
    return {'deleted': ids.length, 'deleted_ids': ids};
  }

  @override
  Future<ListItem> restoreItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    await super.restoreItem(listId, itemId, idempotencyKey: idempotencyKey);
    final item = _deleted.remove(itemId) ?? items[itemId];
    if (item == null) throw notFound('/lists/$listId/items/$itemId/restore');
    return items[itemId] = item;
  }

  @override
  Future<void> recordGroceryPurchases(
      String groupId, List<Map<String, dynamic>> events,
      {String? idempotencyKey}) async {
    await super.recordGroceryPurchases(groupId, events,
        idempotencyKey: idempotencyKey);
    purchases.add(idempotencyKey ?? '');
    _maybeLoseAnswer('/groceries/purchases');
  }
}

void main() {
  late AppDatabase db;
  late _Items remote;
  late ListRepository repo;

  setUp(() async {
    db = _memoryDb();
    remote = _Items();
    repo = ListRepository(db: db, remote: remote, autoSync: false);
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value(_listId),
        groupId: const drift.Value('group-1'),
        name: const drift.Value('Groceries'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026, 1, 1)),
        updatedAt: drift.Value(DateTime.utc(2026, 1, 1)),
      ),
    ]);
    final now = DateTime.utc(2026, 1, 1);
    await db.upsertCanonicalItems([
      CanonicalItemsTableCompanion.insert(
        id: 'milk',
        groupId: '__global__',
        nameEn: const drift.Value('milk'),
        isGlobal: const drift.Value(true),
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    for (final item in [
      _item('i-milk', 'Milk', canonicalItemId: 'milk'),
      _item('i-bread', 'Bread'),
    ]) {
      remote.items[item.id] = item;
      await db.upsertListItemsRows([
        ListItemsTableCompanion(
          id: drift.Value(item.id),
          listId: const drift.Value(_listId),
          name: drift.Value(item.name),
          canonicalItemId: drift.Value(item.canonicalItemId),
          quantity: const drift.Value(1.0),
          unit: const drift.Value(''),
          checked: const drift.Value(false),
          position: const drift.Value(0),
          createdAt: drift.Value(item.createdAt),
          updatedAt: drift.Value(item.updatedAt),
        ),
      ]);
    }
  });

  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  test(
      'undoing a delete whose answer was lost puts the item back on the server',
      () async {
    final milk = _item('i-milk', 'Milk', canonicalItemId: 'milk');
    await repo.deleteItemOfflineFirst(_listId, milk.id);
    remote.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.items.keys, ['i-bread']);

    await repo.restoreItemsOfflineFirst(_listId, [milk]);
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.items.keys, containsAll(['i-milk', 'i-bread']));
    expect(await db.outboxCount(), 0);
  });

  test(
      'undoing a clear whose answer was lost puts the items back on the server',
      () async {
    final cleared =
        await repo.clearItemsOfflineFirst(_listId, onlyChecked: false);
    remote.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.items, isEmpty);

    await repo.restoreItemsOfflineFirst(_listId, cleared.items,
        clearOpId: cleared.opId);
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.items.keys, unorderedEquals(['i-milk', 'i-bread']));
    expect(await db.outboxCount(), 0);
  });

  test('undoing a tick whose purchase went out unanswered keeps it counted',
      () async {
    final tickedAt = DateTime.now();
    await repo.updateItemOfflineFirst(
        _listId, 'i-milk', const UpdateListItemRequest(checked: true));
    // The tick's update goes through; the purchase's answer is lost.
    await repo.sendListOpsNow(_listId);
    remote.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.purchases, hasLength(1));

    final withdrawn =
        await repo.withdrawQueuedPurchases(['i-milk'], since: tickedAt);

    expect(withdrawn, 0);
    expect(await db.select(db.purchaseHistoryTable).get(), hasLength(1),
        reason: 'the server counts it, so this device does too');
  });
}
