import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

/// What a list line is for (plans/072 threads): the line keeps its meal or
/// chore on the device; the server is told only ids it knows, and only when
/// it takes links.
const _meal = '11111111-1111-4111-8111-111111111111';
const _chore = '22222222-2222-4222-8222-222222222222';
const _listId = 'list-1';

void main() {
  late AppDatabase db;
  late FakeListService remote;
  late ListRepository repo;
  bool? links = true;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    remote = FakeListService();
    links = true;
    repo = ListRepository(db: db, remote: remote, autoSync: false)
      ..itemLinksLookup = () async => links;
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value(_listId),
        groupId: const drift.Value('g1'),
        name: const drift.Value('Groceries'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026)),
        updatedAt: drift.Value(DateTime.utc(2026)),
      ),
    ]);
  });

  tearDown(() => db.close());

  Future<ListItemsTableData> row(String name) async =>
      (await db.getItemsByListOnce(_listId)).singleWhere((r) => r.name == name);

  test('a created line carries its meal to a server that takes links',
      () async {
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Basil', forMealPlanId: _meal));
    expect((await row('Basil')).forMealPlanId, _meal);

    await repo.drainOutboxOnce();
    expect(remote.createItemCalls.single.req.forMealPlanId, _meal);
    expect(
        remote.createItemCalls.single.req.toJson()['for_meal_plan_id'], _meal);
    // The server's copy has no link (the fake does not echo it): the line
    // keeps its own.
    expect((await row('Basil')).forMealPlanId, _meal);
  });

  test('an older server gets the line without the link; the device keeps it',
      () async {
    links = false;
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Sponge', forChoreId: _chore));
    await repo.drainOutboxOnce();
    expect(remote.createItemCalls.single.req.forChoreId, isNull);
    expect(remote.createItemCalls.single.req.toJson(),
        isNot(contains('for_chore_id')));
    expect((await row('Sponge')).forChoreId, _chore);
  });

  test('add amount carries the link and a line already for a meal keeps it',
      () async {
    await repo.addItemAmountOfflineFirst(_listId,
        name: 'Rice', amount: 1, unit: 'kg', forMealPlanId: _meal);
    await repo.addItemAmountOfflineFirst(_listId,
        name: 'Rice',
        amount: 1,
        unit: 'kg',
        forMealPlanId: '33333333-3333-4333-8333-333333333333');
    expect((await row('Rice')).forMealPlanId, _meal);
    await repo.drainOutboxOnce();
    expect(remote.addItemAmountCalls.first.req.forMealPlanId, _meal);
  });

  test(
      'a meal made on this device: the link waits, then follows it to the '
      'server once the meal syncs', () async {
    const local = 'local-meal-1';
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Tortillas', forMealPlanId: local));
    await repo.drainOutboxOnce();
    expect(remote.createItemCalls.single.req.forMealPlanId, isNull,
        reason: 'a local id means nothing to the server');
    expect((await row('Tortillas')).forMealPlanId, local);

    // The meal plan repository, as its create syncs.
    await db.rewriteOutboxPayloadIds(oldId: local, newId: _meal);
    await ListRepository.adoptLinkTarget(db, oldId: local, newId: _meal);
    expect((await row('Tortillas')).forMealPlanId, _meal);

    await repo.drainOutboxOnce();
    final patch = remote.updateItemCalls.single;
    expect(patch.req.forMealPlanId, _meal);
    expect(patch.req.toJson(), {'for_meal_plan_id': _meal});
  });

  test('a meal that syncs before the line goes out: the create carries it',
      () async {
    const local = 'local-meal-2';
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Limes', forMealPlanId: local));
    await db.rewriteOutboxPayloadIds(oldId: local, newId: _meal);
    await ListRepository.adoptLinkTarget(db, oldId: local, newId: _meal);
    await repo.drainOutboxOnce();
    expect(remote.createItemCalls.single.req.forMealPlanId, _meal);
    expect(remote.updateItemCalls, isEmpty);
  });

  test('a link-only edit is not sent to a server without links', () async {
    links = false;
    final item = await repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'Bleach'));
    await repo.drainOutboxOnce();
    final id = (await row('Bleach')).id;
    expect(id, isNot(item.id));
    await repo.updateItemOfflineFirst(
        _listId, id, const UpdateListItemRequest(forChoreId: _chore));
    await repo.drainOutboxOnce();
    expect(remote.updateItemCalls, isEmpty);
    expect(await db.outboxCount(), 0);
    expect((await row('Bleach')).forChoreId, _chore);
  });

  test('ticking keeps the link, whatever the server answers', () async {
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Basil', forMealPlanId: _meal));
    final id = (await row('Basil')).id;
    await repo.updateItemOfflineFirst(
        _listId, id, const UpdateListItemRequest(checked: true));
    await repo.drainOutboxOnce();
    // The fake server answers the tick with a copy that has no links.
    final r = (await db.getItemsByListOnce(_listId)).single;
    expect(r.checked, isTrue);
    expect(r.forMealPlanId, _meal);
  });
}
