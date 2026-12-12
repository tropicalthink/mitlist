import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A list item change the server refused (a 4xx: not allowed, say) changed
// nothing there. It waits in the sync sheet for Retry or Discard, and
// meanwhile the list shows the item as the server holds it, as chores, notes
// and expenses do (refused_edit_shows_server_copy_test.dart). An item added
// on this device has no server copy: it shows even when its add was refused.
// A Retry that gets through shows the change again.

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

const _groupId = 'group-1';

Exception _forbidden(String path) {
  final options = RequestOptions(path: path);
  return apiException(DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: 403),
    type: DioExceptionType.badResponse,
  ));
}

/// The list endpoints, holding the items, refusing every item write while
/// [refuse] is set.
class _Items extends ListServer {
  bool refuse = true;
  final items = <String, ListItem>{};

  @override
  Future<List<ListItem>> listItems(String listId,
          {int limit = 50, int offset = 0}) async =>
      items.values
          .where((i) => i.listId == listId)
          .skip(offset)
          .take(limit)
          .toList();

  @override
  Future<ListItem> createItem(String listId, CreateListItemRequest req,
      {String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/lists/$listId/items');
    final item = await super.createItem(listId, req);
    return items[item.id] = item;
  }

  @override
  Future<ListItem> updateItem(
      String listId, String itemId, UpdateListItemRequest req,
      {String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/lists/$listId/items/$itemId');
    return items[itemId] =
        req.applyTo(items[itemId]!, at: DateTime.utc(2026, 3, 1));
  }

  @override
  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/lists/$listId/items/$itemId');
    items.remove(itemId);
  }

  @override
  Future<Map<String, dynamic>> clearItems(String listId,
      {bool onlyChecked = false, String? idempotencyKey}) async {
    if (refuse) throw _forbidden('/lists/$listId/items/clear');
    final gone = [
      for (final i in items.values)
        if (i.listId == listId && (!onlyChecked || i.checked)) i.id,
    ];
    gone.forEach(items.remove);
    return {'deleted': gone.length, 'deleted_ids': gone};
  }
}

void main() {
  late AppDatabase db;
  late _Items remote;
  late ListRepository lists;
  late String listId;

  setUp(() async {
    db = _memoryDb();
    remote = _Items();
    lists = ListRepository(db: db, remote: remote, autoSync: false);
    listId = (await remote.createList(
            const CreateListRequest(groupId: _groupId, name: 'Weekend')))
        .id;
    await lists.refreshLists(_groupId);
    remote.items['server-oat'] = ListItem(
      id: 'server-oat',
      listId: listId,
      name: 'Oat milk',
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      createdAt: DateTime.utc(2026, 2, 1),
      updatedAt: DateTime.utc(2026, 2, 1),
    );
    await lists.refreshItems(listId);
  });

  tearDown(() async {
    lists.dispose();
    await db.close();
  });

  Future<List<String>> names() async =>
      [for (final i in await lists.getItemsByListOnce(listId)) i.name];

  /// Sends the queue; the server refuses the one change in it.
  Future<void> refused() async {
    await lists.drainOutboxOnce();
    expect(await db.outboxFailedCount(), 1, reason: 'in the sync sheet');
  }

  /// Retry on the failed change, as the sync sheet's Retry does, and the
  /// drain that sends it.
  Future<void> retry() async {
    remote.refuse = false;
    await db.resetFailedOutboxOps();
    await lists.drainOutboxOnce();
    expect(await db.outboxCount(), 0,
        reason: 'the retried change went through');
  }

  test('a refused rename shows the server name; a Retry shows the new one',
      () async {
    await lists.updateItemOfflineFirst(
        listId, 'server-oat', const UpdateListItemRequest(name: 'Soy milk'));
    expect(await names(), ['Soy milk'], reason: 'shown while on its way');
    await refused();

    await lists.refreshItems(listId);
    expect(await names(), ['Oat milk']);

    await retry();
    expect(await names(), ['Soy milk']);
  });

  test('a refused delete shows the item again; a Retry takes it away',
      () async {
    await lists.deleteItemOfflineFirst(listId, 'server-oat');
    expect(await names(), isEmpty, reason: 'gone while on its way');
    await refused();

    await lists.refreshItems(listId);
    expect(await names(), ['Oat milk']);

    await retry();
    expect(await names(), isEmpty);
    await lists.refreshItems(listId);
    expect(await names(), isEmpty);
  });

  test('a refused clear shows the items again; a Retry clears them', () async {
    await lists.clearItemsOfflineFirst(listId, onlyChecked: false);
    expect(await names(), isEmpty, reason: 'cleared while on its way');
    await refused();

    await lists.refreshItems(listId);
    expect(await names(), ['Oat milk']);

    await retry();
    expect(await names(), isEmpty);
  });

  test('an item added here whose add was refused still shows', () async {
    await lists.createItemOfflineFirst(
        listId, const CreateListItemRequest(name: 'Bread'));
    await refused();

    await lists.refreshItems(listId);
    expect(await names(), unorderedEquals(['Oat milk', 'Bread']));

    await retry();
    await lists.refreshItems(listId);
    expect(await names(), unorderedEquals(['Oat milk', 'Bread']));
  });
}
