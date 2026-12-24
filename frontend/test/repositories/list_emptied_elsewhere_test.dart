import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';

import '../support/fakes.dart';
import '../support/memory_db.dart';

const _groupId = '7b0d6a4e-3f1c-4c2a-9a51-0c6f4f1d2e01';
const _list = '1a2b3c4d-0000-4000-8000-000000000001';

ListItem _item(String id, String name) => ListItem(
      id: id,
      listId: _list,
      name: name,
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );

class _Server extends FakeListService {
  List<ListItem> items = [];

  /// An older server counts nothing.
  bool counts = true;

  @override
  Future<List<ItemList>> listLists(String groupId,
          {int limit = 50, int offset = 0}) async =>
      [
        ItemList(
          id: _list,
          groupId: _groupId,
          name: 'Groceries',
          type: 'shopping',
          itemCount: counts ? items.length : null,
          itemPreview: [if (counts) ...items.take(4).map((i) => i.name)],
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        ),
      ];

  @override
  Future<List<ListItem>> listItems(String listId,
          {int limit = 50, int offset = 0}) async =>
      items.skip(offset).take(limit).toList();
}

void main() {
  late _Server server;
  late ListRepository repo;

  setUp(() {
    final db = memoryDb();
    addTearDown(db.close);
    server = _Server()..items = [_item('a', 'Milk'), _item('b', 'Bread')];
    repo = ListRepository(db: db, remote: server, autoSync: false);
  });

  Future<ItemList> card() async =>
      (await repo.getListsByGroupOnce(_groupId)).single;

  test('a list emptied elsewhere loses its lines on the card, unopened',
      () async {
    await repo.refreshLists(_groupId);
    expect((await card()).itemPreview, ['Milk', 'Bread']);
    server.items = [];
    await repo.refreshLists(_groupId);
    expect((await card()).itemPreview, isEmpty);
    expect((await card()).itemCount, 0);
  });

  test('and inside, where it had been opened before', () async {
    await repo.refreshLists(_groupId);
    await repo.refreshItems(_list);
    server.items = [];
    await repo.refreshLists(_groupId);
    await repo.flushPendingSseRefreshes();
    expect((await card()).itemPreview, isEmpty);
    expect(await repo.getItemsByListOnce(_list), isEmpty);
  });

  test('a line on its way from here stays', () async {
    server.items = [];
    await repo.refreshLists(_groupId);
    await repo.createItemOfflineFirst(
        _list, const CreateListItemRequest(name: 'Eggs'));
    await repo.refreshLists(_groupId);
    expect((await card()).itemPreview, ['Eggs']);
    expect((await card()).itemCount, 1);
  });

  test('a server that counts nothing changes nothing', () async {
    server.counts = false;
    await repo.refreshLists(_groupId);
    await repo.refreshItems(_list);
    server.items = [];
    await repo.refreshLists(_groupId);
    expect((await card()).itemPreview, ['Milk', 'Bread']);
  });
}
