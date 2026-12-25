import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/grocery_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

/// What a list line is for (plans/072 threads): the line keeps its meal or
/// chore on the device; the server is told only ids it knows, and only when
/// it takes links.
const _meal = '11111111-1111-4111-8111-111111111111';
const _chore = '22222222-2222-4222-8222-222222222222';
const _listId = 'list-1';

/// Lets something else write just after the queued adds were read.
class _Interrupted extends AppDatabase {
  _Interrupted()
      : super(drift.DatabaseConnection(NativeDatabase.memory(),
            closeStreamsSynchronously: true));
  void Function()? afterRead;

  @override
  Future<List<OutboxOp>> getOutboxOpsByTypes(List<String> types) async {
    final ops = await super.getOutboxOpsByTypes(types);
    final then = afterRead;
    if (then != null) {
      afterRead = null;
      then();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    return ops;
  }
}

final _groceries = ListsTableCompanion(
  id: const drift.Value(_listId),
  groupId: const drift.Value('g1'),
  name: const drift.Value('Groceries'),
  type: const drift.Value('shopping'),
  createdAt: drift.Value(DateTime.utc(2026)),
  updatedAt: drift.Value(DateTime.utc(2026)),
);

class _NoGrocery implements GroceryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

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
    await db.upsertListsRows([_groceries]);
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

  test('a screen that still says the id a meal or chore had here', () async {
    // They synced while the recipe and the chore's supplies stood open.
    db
      ..noteSyncedId('local-meal-3', _meal)
      ..noteSyncedId('local-chore-3', _chore);
    await repo.createItemOfflineFirst(
        _listId,
        const CreateListItemRequest(
            name: 'Coriander', forMealPlanId: 'local-meal-3'));
    await repo.addItemAmountOfflineFirst(_listId,
        name: 'Limes', amount: 2, forMealPlanId: 'local-meal-3');
    await repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'Sponge'));
    await repo.updateItemOfflineFirst(_listId, (await row('Sponge')).id,
        const UpdateListItemRequest(forChoreId: 'local-chore-3'));
    expect((await row('Coriander')).forMealPlanId, _meal);
    expect((await row('Limes')).forMealPlanId, _meal);
    expect((await row('Sponge')).forChoreId, _chore);

    await repo.drainOutboxOnce();
    expect(remote.createItemCalls.first.req.forMealPlanId, _meal);
    expect(remote.addItemAmountCalls.single.req.forMealPlanId, _meal);
    expect(remote.updateItemCalls.single.req.forChoreId, _chore);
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

  test('a chore that syncs as the line is about to go out still reaches it',
      () async {
    const local = 'local-chore-1';
    await db.close();
    final slow = _Interrupted();
    db = slow;
    await db.upsertListsRows([_groceries]);
    repo = ListRepository(db: db, remote: remote, autoSync: false)
      ..itemLinksLookup = () async => links;
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Sponge', forChoreId: local));

    // The chore repository, in a drain of its own beside this one.
    final outside = Zone.current;
    late Future<void> choreSync;
    slow.afterRead = () => choreSync = outside.run(() async {
          await db.rewriteOutboxPayloadIds(oldId: local, newId: _chore);
          await ListRepository.adoptLinkTarget(db, oldId: local, newId: _chore);
        });
    await repo.drainOutboxOnce();
    await choreSync;
    await repo.drainOutboxOnce();

    expect(
        [
          for (final call in remote.createItemCalls) call.req.forChoreId,
          for (final call in remote.updateItemCalls) call.req.forChoreId,
        ].nonNulls,
        [_chore]);
  });

  test('an add that may have landed goes again as it was sent', () async {
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Basil', forMealPlanId: _meal));
    remote.throwOnCreateItem = Exception('no answer');
    await repo.drainOutboxOnce();

    // Opened again, and the server's features cannot be asked yet.
    repo = ListRepository(db: db, remote: remote, autoSync: false)
      ..itemLinksLookup = () async => null;
    await db.resetFailedOutboxOps(
        id: (await db.getOutboxOpsByType('createItem')).single.id);
    await repo.drainOutboxOnce();
    expect(remote.createItemCalls, hasLength(2));
    expect(remote.createItemCalls.last.req.toJson(),
        remote.createItemCalls.first.req.toJson(),
        reason: 'another body under the same key is refused');
  });

  test('a line sent before the server could be asked gets its link after',
      () async {
    links = null;
    await repo.createItemOfflineFirst(_listId,
        const CreateListItemRequest(name: 'Basil', forMealPlanId: _meal));
    await repo.drainOutboxOnce();
    expect(remote.createItemCalls.single.req.forMealPlanId, isNull,
        reason: 'the line never waits for its link');

    links = true;
    await repo.drainOutboxOnce();
    expect(remote.updateItemCalls.single.req.toJson(),
        {'for_meal_plan_id': _meal});
    await repo.drainOutboxOnce();
    expect(remote.updateItemCalls, hasLength(1));
  });

  test('a line already there, linked before the server could be asked',
      () async {
    await repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'Bleach'));
    await repo.drainOutboxOnce();
    repo = ListRepository(db: db, remote: remote, autoSync: false)
      ..itemLinksLookup = () async => links;
    links = null;
    await repo.updateItemOfflineFirst(_listId, (await row('Bleach')).id,
        const UpdateListItemRequest(forChoreId: _chore));
    await repo.drainOutboxOnce();
    expect(remote.updateItemCalls, isEmpty);

    links = true;
    await repo.drainOutboxOnce();
    expect(
        remote.updateItemCalls.single.req.toJson(), {'for_chore_id': _chore});
  });

  test('a server that could not be asked is asked at the next sync', () async {
    Map<String, dynamic>? answer;
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      listServiceProviderAsync.overrideWith((ref) async => remote),
      groceryRepositoryProvider.overrideWith((ref) async => _NoGrocery()),
      serverProvidersAnswerProvider.overrideWith((ref) async => answer),
    ]);
    addTearDown(container.dispose);
    final asked =
        (await container.read(listRepositoryProvider.future)).itemLinksLookup!;
    // The app opened without a connection, and synced twice in vain.
    expect(await asked(), isNull);
    expect(await asked(), isNull);
    answer = {'item_links': true};
    expect(await asked(), isTrue);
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
