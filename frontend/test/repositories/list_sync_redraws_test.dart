import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

const _groupId = 'group-1';
const _listId = 'list-1';

Future<AppDatabase> _seed({int items = 40}) async {
  final db = AppDatabase(DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  await db.upsertListsRows([
    for (final id in [_listId, 'list-2'])
      ListsTableCompanion(
        id: Value(id),
        groupId: const Value(_groupId),
        name: Value('List $id'),
        type: const Value('shopping'),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
  ]);
  await db.upsertListItemsRows([
    for (var i = 0; i < items; i++)
      ListItemsTableCompanion(
        id: Value('item-$i'),
        listId: const Value(_listId),
        name: Value('thing $i'),
        quantity: const Value(1.0),
        unit: const Value(''),
        checked: const Value(false),
        position: Value(i),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
  ]);
  return db;
}

/// Counts what a screen watching [stream] would redraw.
class _Redraws {
  _Redraws(Stream<Object?> stream) {
    _sub = stream.listen((_) => count++);
  }
  late final StreamSubscription<Object?> _sub;
  int count = 0;
  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    count = 0;
  }

  Future<void> cancel() => _sub.cancel();
}

void main() {
  test(
      'syncing a visit redraws the open list and the overview once per request',
      () async {
    final db = await _seed();
    final remote = FakeListService();
    final repo = ListRepository(db: db, remote: remote, autoSync: false);
    for (var i = 0; i < 12; i++) {
      await repo.createItemOfflineFirst(
          _listId, CreateListItemRequest(name: 'new $i'));
    }
    for (var i = 0; i < 8; i++) {
      await repo.updateItemOfflineFirst(
          _listId, 'item-$i', const UpdateListItemRequest(checked: true));
    }
    final listScreen = _Redraws(repo.watchItemsByList(_listId));
    final overview = _Redraws(repo.watchListsByGroup(_groupId));
    final badges = _Redraws(db.watchItemCountsByGroup(_groupId));
    final syncBanner = _Redraws(db.watchOutboxCount());
    for (final r in [listScreen, overview, badges, syncBanner]) {
      await r.settle();
    }

    await repo.drainOutboxOnce();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // 20 changes, one request: one redraw each, not one per change.
    expect(listScreen.count, 1);
    expect(overview.count, lessThanOrEqualTo(1));
    expect(badges.count, 1);
    expect(syncBanner.count, 1);
    final rows = await repo.getItemsByListOnce(_listId);
    expect(rows.where((r) => r.name.startsWith('new ')).map((r) => r.id),
        everyElement(startsWith('server-item-')));
    expect(rows.where((r) => r.checked), hasLength(8));
    final card = (await repo.getListsByGroupOnce(_groupId))
        .firstWhere((l) => l.id == _listId);
    expect(card.itemCount, 52);
    for (final r in [listScreen, overview, badges, syncBanner]) {
      await r.cancel();
    }
    await db.close();
  });

  test('a tick below the card\'s lines leaves the lists overview alone',
      () async {
    final db = await _seed();
    final repo =
        ListRepository(db: db, remote: FakeListService(), autoSync: false);
    // The card's lines are written with the first change, as a synced list's are.
    await repo.updateItemOfflineFirst(
        _listId, 'item-30', const UpdateListItemRequest(checked: true));
    final listScreen = _Redraws(repo.watchItemsByList(_listId));
    final overview = _Redraws(repo.watchListsByGroup(_groupId));
    await listScreen.settle();
    await overview.settle();

    await repo.updateItemOfflineFirst(
        _listId, 'item-7', const UpdateListItemRequest(checked: true));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(listScreen.count, 1);
    expect(overview.count, 0);
    expect(
        (await repo.getItemsByListOnce(_listId))
            .firstWhere((i) => i.id == 'item-7')
            .checked,
        isTrue);

    // Renaming one of the first lines changes the card's preview.
    await repo.updateItemOfflineFirst(
        _listId, 'item-0', const UpdateListItemRequest(name: 'oat milk'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final card = (await repo.getListsByGroupOnce(_groupId))
        .firstWhere((l) => l.id == _listId);
    expect(card.itemPreview.first, 'oat milk');
    expect(overview.count, 1);
    await listScreen.cancel();
    await overview.cancel();
    await db.close();
  });

  test('the card shows what is still open, ticked lines only when all are',
      () async {
    final db = await _seed(items: 6);
    final repo =
        ListRepository(db: db, remote: FakeListService(), autoSync: false);
    Future<List<String>> card() async =>
        (await repo.getListsByGroupOnce(_groupId))
            .firstWhere((l) => l.id == _listId)
            .itemPreview;
    Future<void> tick(int i, bool checked) => repo.updateItemOfflineFirst(
        _listId, 'item-$i', UpdateListItemRequest(checked: checked));

    await tick(1, true);
    expect(await card(), ['thing 0', 'thing 2', 'thing 3', 'thing 4']);
    await tick(1, false);
    expect(await card(), ['thing 0', 'thing 1', 'thing 2', 'thing 3']);
    for (var i = 0; i < 5; i++) {
      await tick(i, true);
    }
    expect(await card(), ['thing 5']);
    await tick(5, true);
    expect(await card(), ['thing 0', 'thing 1', 'thing 2', 'thing 3']);
    await db.close();
  });

  test('an item ticked on another list is refused', () async {
    final db = await _seed();
    final repo =
        ListRepository(db: db, remote: FakeListService(), autoSync: false);
    await expectLater(
      () => repo.updateItemOfflineFirst(
          'list-2', 'item-3', const UpdateListItemRequest(checked: true)),
      throwsStateError,
    );
    expect(await db.select(db.outboxOps).get(), isEmpty);
    await db.close();
  });
}
