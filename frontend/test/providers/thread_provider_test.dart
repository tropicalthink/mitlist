import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/thread_provider.dart';
import 'package:mitlist/storage/app_database.dart';

/// The thread questions (plans/072 law 8): is everything for this dinner,
/// these chore supplies, ticked? Answered from the device's own lists.
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  Future<void> list(String id, String groupId) => db.upsertListsRows([
        ListsTableCompanion(
          id: drift.Value(id),
          groupId: drift.Value(groupId),
          name: const drift.Value('Groceries'),
          type: const drift.Value('shopping'),
          createdAt: drift.Value(DateTime.utc(2026)),
          updatedAt: drift.Value(DateTime.utc(2026)),
        ),
      ]);

  Future<void> line(String id,
          {String listId = 'l1',
          String? meal,
          String? chore,
          bool checked = false}) =>
      db.into(db.listItemsTable).insertOnConflictUpdate(ListItemsTableCompanion(
            id: drift.Value(id),
            listId: drift.Value(listId),
            name: drift.Value(id),
            quantity: const drift.Value(1),
            unit: const drift.Value(''),
            checked: drift.Value(checked),
            position: const drift.Value(0),
            forMealPlanId: drift.Value(meal),
            forChoreId: drift.Value(chore),
            createdAt: drift.Value(DateTime.utc(2026)),
            updatedAt: drift.Value(DateTime.utc(2026)),
          ));

  Future<void> tick(String id, [bool checked = true]) =>
      (db.update(db.listItemsTable)..where((t) => t.id.equals(id)))
          .write(ListItemsTableCompanion(checked: drift.Value(checked)));

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)]);
    await list('l1', 'g1');
    await list('l2', 'g1');
    await list('other', 'g2');
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<ThreadTallies> tallies() async {
    // Let the watch see the latest write.
    await Future<void>.delayed(Duration.zero);
    return container.read(threadTalliesProvider('g1').future);
  }

  test('counts a meal\'s lines across the household\'s lists', () async {
    await line('tortillas', meal: 'tacos');
    await line('limes', listId: 'l2', meal: 'tacos', checked: true);
    await line('sponge', chore: 'dishes');
    await line('elsewhere', listId: 'other', meal: 'tacos');
    await line('loose');
    final t = await tallies();
    expect(t.meal('tacos'), const LinkTally(total: 2, ticked: 1));
    expect(t.meal('tacos').allTicked, isFalse);
    expect(t.chore('dishes'), const LinkTally(total: 1, ticked: 0));
    expect(t.meal('nothing').allTicked, isFalse,
        reason: 'no line, no thread: it says nothing');
  });

  test('answers again when a line is ticked, and only for that meal', () async {
    await line('tortillas', meal: 'tacos');
    await line('rice', meal: 'curry');
    const key = (groupId: 'g1', mealPlanId: 'tacos');
    await container.read(threadTalliesProvider('g1').future);
    final told = <LinkTally?>[];
    final sub = container.listen(
        mealLinesProvider(key), (_, next) => told.add(next.valueOrNull));
    addTearDown(sub.close);
    expect(sub.read().value, const LinkTally(total: 1, ticked: 0));

    await tick('rice');
    await pumpEventQueue();
    expect(told, isEmpty,
        reason: 'ticking curry\'s rice does not wake the tacos');

    await tick('tortillas');
    await pumpEventQueue();
    expect(told, [const LinkTally(total: 1, ticked: 1)]);
    expect(sub.read().value?.allTicked, isTrue);
  });

  test('a later dinner is in only once the earlier dinners\' lines are',
      () async {
    await line('onions', meal: 'wednesday');
    await line('paneer', meal: 'friday', checked: true);
    var t = await tallies();
    expect(t.meal('friday').allTicked, isTrue);
    expect(t.mealAllIn('friday', earlier: ['wednesday']), isFalse);
    await tick('onions');
    t = await tallies();
    expect(t.mealAllIn('friday', earlier: ['wednesday', 'monday']), isTrue);
  });

  test('chore supplies answer under the chore\'s local or server id', () async {
    await line('bleach', chore: 'server-chore', checked: true);
    await line('gloves', chore: 'local-chore', checked: true);
    final t = await tallies();
    expect(
        t.chore('local-chore',
            resolveId: (id) => id == 'local-chore' ? 'server-chore' : id),
        const LinkTally(total: 2, ticked: 2));
    final c = container
        .read(choreSuppliesProvider((groupId: 'g1', choreId: 'server-chore')));
    expect(c.value?.allTicked, isTrue);
  });
}
