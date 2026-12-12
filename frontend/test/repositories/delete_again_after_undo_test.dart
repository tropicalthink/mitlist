import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// Deleting an item, undoing that and deleting it again must delete it on the
// server. The server keeps each idempotency key with its request for 7 days
// and answers a repeat with the first answer: a second delete of the same
// item under the first one's key is answered "deleted" and deletes nothing,
// so the item comes back for everyone at the next refresh.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _listId = 'list-1';

ListItem _item(String id, String name) => ListItem(
      id: id,
      listId: _listId,
      name: name,
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      createdAt: DateTime.utc(2026, 1, 5),
      updatedAt: DateTime.utc(2026, 1, 5),
    );

/// A list's items behind the server's idempotency middleware.
class _Items extends ListServer {
  final items = <String, ListItem>{};
  final _deleted = <String, ListItem>{};

  /// Item ids the server put back, in order.
  final restored = <String>[];

  @override
  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    await server.write<Object?>(
        '/lists/$listId/items/$itemId', idempotencyKey, {'delete': itemId},
        () async {
      final item = items.remove(itemId);
      if (item != null) _deleted[itemId] = item;
      return null;
    });
  }

  @override
  Future<ListItem> restoreItem(String listId, String itemId,
          {String? idempotencyKey}) =>
      server.write('/lists/$listId/items/$itemId/restore', idempotencyKey,
          {'restore': itemId}, () async {
        final item = _deleted.remove(itemId) ?? items[itemId];
        if (item == null) {
          throw notFound('/lists/$listId/items/$itemId/restore');
        }
        restored.add(itemId);
        return items[itemId] = item;
      });
}

void main() {
  late AppDatabase db;
  late _Items remote;
  late ListRepository repo;
  final milk = _item('i-milk', 'Milk');
  final bread = _item('i-bread', 'Bread');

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
    for (final item in [milk, bread]) {
      remote.items[item.id] = item;
      await db.upsertListItemsRows([
        ListItemsTableCompanion(
          id: drift.Value(item.id),
          listId: const drift.Value(_listId),
          name: drift.Value(item.name),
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

  test('an item deleted, put back and deleted again is gone from the server',
      () async {
    await repo.deleteItemOfflineFirst(_listId, milk.id);
    await repo.drainOutboxOnce();
    expect(remote.items.keys, [bread.id]);

    await repo.restoreItemsOfflineFirst(_listId, [milk]);
    await repo.drainOutboxOnce();
    expect(remote.items.keys, unorderedEquals([milk.id, bread.id]));

    await repo.deleteItemOfflineFirst(_listId, milk.id);
    await repo.drainOutboxOnce();

    expect(remote.items.keys, [bread.id]);
    expect(await db.outboxCount(), 0);
  });

  test(
      'redoing a delete whose undo has not gone out deletes the item without '
      'putting it back first', () async {
    await repo.deleteItemOfflineFirst(_listId, milk.id);
    await repo.drainOutboxOnce();

    await repo.restoreItemsOfflineFirst(_listId, [milk]); // undo
    await repo.deleteItemOfflineFirst(_listId, milk.id); // redo
    await repo.drainOutboxOnce();

    expect(remote.items.keys, [bread.id]);
    expect(remote.restored, isEmpty,
        reason: 'housemates never see the item come back');
    expect(await db.outboxCount(), 0);
  });
}
