import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

// A checked line was bought last time. An amount added by name (a recipe's
// ingredients, "2 Zwiebel" in the composer) goes to the open line of that
// name, or to a new open line, never onto the ticked-off one.
void main() {
  const listId = 'list-zwiebel';
  late AppDatabase db;
  late FakeListService remote;
  late ListRepository repo;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    remote = FakeListService();
    repo = ListRepository(db: db, remote: remote, autoSync: false);
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value(listId),
        groupId: const drift.Value('group-1'),
        name: const drift.Value('Einkauf'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026, 1, 1)),
        updatedAt: drift.Value(DateTime.utc(2026, 1, 1)),
      ),
    ]);
  });

  tearDown(() => db.close());

  Future<void> zwiebel(String id,
          {required bool checked, required int position}) =>
      db.upsertListItemsRows([
        ListItemsTableCompanion(
          id: drift.Value(id),
          listId: const drift.Value(listId),
          name: const drift.Value('Zwiebel'),
          quantity: const drift.Value(1.0),
          unit: const drift.Value(''),
          checked: drift.Value(checked),
          position: drift.Value(position),
          createdAt: drift.Value(DateTime.utc(2026, 1, 2)),
          updatedAt: drift.Value(DateTime.utc(2026, 1, 2)),
        ),
      ]);

  Future<Map<String, ({double quantity, bool checked})>> rows() async => {
        for (final r in await repo.getItemsByListOnce(listId))
          r.id: (quantity: r.quantity, checked: r.checked),
      };

  test('the amount goes to the open line, not the bought one', () async {
    await zwiebel('bought', checked: true, position: 0);
    await zwiebel('open', checked: false, position: 1);

    final added = await repo.addItemAmountOfflineFirst(listId,
        name: 'Zwiebel', amount: 2);

    expect(added.id, 'open');
    expect(await rows(), {
      'bought': (quantity: 1.0, checked: true),
      'open': (quantity: 3.0, checked: false),
    });
  });

  test('with only a bought line, a new open line is made', () async {
    await zwiebel('bought', checked: true, position: 0);

    final added = await repo.addItemAmountOfflineFirst(listId,
        name: 'Zwiebel', amount: 2);

    expect(added.id, isNot('bought'));
    expect(await rows(), {
      'bought': (quantity: 1.0, checked: true),
      added.id: (quantity: 2.0, checked: false),
    });
  });
}
