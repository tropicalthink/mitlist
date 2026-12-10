import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

const _listId = 'list-1';

/// A server whose item listing is answered as it stood when the request
/// arrived, but only reaches the app once [release] is called: a GET in
/// flight while other requests go through.
class _SlowListingServer extends FakeListService {
  Completer<void>? _gate;
  final Map<String, ListItem> stored = {};

  void hold() => _gate = Completer<void>();
  void release() => _gate?.complete();

  @override
  Future<List<ListItem>> listItems(String listId,
      {int limit = 50, int offset = 0}) async {
    listItemsCalls++;
    final answer = stored.values.where((i) => i.listId == listId).toList();
    final gate = _gate;
    if (gate != null) await gate.future;
    return answer;
  }

  @override
  Future<ListItem> createItem(String listId, CreateListItemRequest req,
      {String? idempotencyKey}) async {
    final item =
        await super.createItem(listId, req, idempotencyKey: idempotencyKey);
    stored[item.id] = item;
    return item;
  }

  @override
  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    await super.deleteItem(listId, itemId, idempotencyKey: idempotencyKey);
    stored.remove(itemId);
  }
}

ListItem _item(String id, int position) => ListItem(
      id: id,
      listId: _listId,
      name: 'thing $id',
      quantity: 1,
      unit: '',
      checked: false,
      position: position,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late AppDatabase db;
  late _SlowListingServer server;
  late ListRepository repo;

  setUp(() async {
    db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    server = _SlowListingServer();
    repo = ListRepository(db: db, remote: server, autoSync: false);
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const Value(_listId),
        groupId: const Value('group-1'),
        name: const Value('Groceries'),
        type: const Value('shopping'),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
    ]);
    for (final item in [_item('a', 0), _item('b', 1)]) {
      server.stored[item.id] = item;
    }
    await repo.refreshItems(_listId);
  });

  tearDown(() => db.close());

  Future<List<String>> localIds() async =>
      [for (final item in await repo.getItemsByListOnce(_listId)) item.id];

  test('items added side by side each take their own place', () async {
    await Future.wait([
      repo.createItemOfflineFirst(
          _listId, const CreateListItemRequest(name: 'eggs')),
      repo.createItemOfflineFirst(
          _listId, const CreateListItemRequest(name: 'milk')),
      repo.addItemAmountOfflineFirst(_listId, name: 'flour', amount: 1),
    ]);

    final items = await repo.getItemsByListOnce(_listId);
    expect(items.map((i) => i.position).toSet(), hasLength(5),
        reason: 'every line has its own position');
    final list = await repo.getListOnce(_listId);
    expect(list!.itemCount, 5);
  });

  test('the same word added twice side by side makes one line of two',
      () async {
    await Future.wait([
      repo.addItemAmountOfflineFirst(_listId, name: 'flour', amount: 1),
      repo.addItemAmountOfflineFirst(_listId, name: 'flour', amount: 1),
    ]);

    final flour = (await repo.getItemsByListOnce(_listId))
        .where((i) => i.name == 'flour')
        .toList();
    expect(flour, hasLength(1));
    expect(flour.single.quantity, 2);
  });

  test('a refresh answered before an add synced keeps the added item',
      () async {
    final added = await repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'eggs'));
    server.hold();
    final refresh = repo.refreshItems(_listId);
    await pumpEventQueue();

    await repo.drainOutboxOnce();
    final serverId = repo.resolveItemId(added.id);
    expect(serverId, isNot(added.id), reason: 'precondition: the add synced');
    server.release();
    await refresh;

    expect(await localIds(), contains(serverId));
  });

  test('a refresh answered before a delete synced does not bring it back',
      () async {
    await repo.deleteItemOfflineFirst(_listId, 'a');
    server.hold();
    final refresh = repo.refreshItems(_listId);
    await pumpEventQueue();

    await repo.drainOutboxOnce();
    expect(server.deleteItemCalls, ['a'], reason: 'precondition: sent');
    server.release();
    await refresh;

    expect(await localIds(), isNot(contains('a')));
  });

  test('a refresh answered before a clear synced does not bring rows back',
      () async {
    server.stored['a'] = _item('a', 0).copyWithChecked(true);
    await repo.refreshItems(_listId);
    await repo.clearItemsOfflineFirst(_listId, onlyChecked: true);
    server.hold();
    final refresh = repo.refreshItems(_listId);
    await pumpEventQueue();

    await repo.drainOutboxOnce();
    expect(server.clearItemsCalls, hasLength(1), reason: 'precondition: sent');
    server.stored.remove('a');
    server.release();
    await refresh;

    expect(await localIds(), ['b']);
  });
}

extension on ListItem {
  ListItem copyWithChecked(bool checked) => ListItem(
        id: id,
        listId: listId,
        name: name,
        quantity: quantity,
        unit: unit,
        checked: checked,
        position: position,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
}
