import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';

// An expense saved on this device and deleted again before it was sent will
// never be on the server. The note pinned about it and the line its receipt
// ticked were still sent naming it, by an id only this device knew, and the
// line went on saying "Ticked by the receipt".

const _listId = 'list-1';

void main() {
  late AppDatabase db;
  late FakeListService listServer;
  late ListRepository lists;
  late FinanceRepository money;
  late PinwallRepository board;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    listServer = FakeListService();
    lists = ListRepository(db: db, remote: listServer, autoSync: false)
      ..receiptInkLookup = () async => true;
    money = FinanceRepository(
        db: db, remote: FakeFinanceService(), autoSync: false);
    board = PinwallRepository(
        db: db, remote: FakePinwallService(), onLocalWrite: () {});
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

  test(
      'nothing queued names an expense that was deleted before it was sent, '
      'and the line it ticked says so no more', () async {
    await lists.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'Milk'));
    await lists.drainOutboxOnce();
    final milk = (await db.getItemsByListOnce(_listId)).single.id;

    final receipt = await money.createExpenseOfflineFirst(CreateExpenseRequest(
      groupId: 'g1',
      payerId: 'me',
      amount: 250,
      baseAmount: 250,
      description: 'Groceries',
      date: DateTime.utc(2026, 12, 20),
    ));
    await lists.completeItemsOfflineFirst({
      _listId: [milk]
    }, tickedByExpenseId: receipt.id);
    await board.createPostOfflineFirst('g1',
        content: 'Who pays this?',
        userId: 'me',
        linkedEntityType: 'expense',
        linkedEntityId: receipt.id);

    await money.deleteExpenseOfflineFirst(receipt.id);

    final line = (await db.getItemsByListOnce(_listId)).single;
    expect(line.checked, isTrue, reason: 'the tick stays');
    expect(line.tickedByExpenseId, isNull);
    final queued = await db.select(db.outboxOps).get();
    expect([
      for (final op in queued)
        if (op.payloadJson.contains(receipt.id)) op.type
    ], isEmpty);
    // The note keeps its words and goes out unlinked.
    final note = queued.singleWhere((op) => op.type == 'createPinwallPost');
    expect(note.payloadJson, contains('Who pays this?'));
    expect((await board.getPostsOnce('g1')).single.linkedEntityId, isNull);
  });

  test('a line ticked by a receipt whose expense is already deleted again',
      () async {
    await lists.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'Milk'));
    await lists.drainOutboxOnce();
    final milk = (await db.getItemsByListOnce(_listId)).single.id;
    final receipt = await money.createExpenseOfflineFirst(CreateExpenseRequest(
      groupId: 'g1',
      payerId: 'me',
      amount: 250,
      baseAmount: 250,
      description: 'Groceries',
      date: DateTime.utc(2026, 12, 20),
    ));

    // Another tab deletes it before this one gets to the list.
    await money.deleteExpenseOfflineFirst(receipt.id);
    await lists.completeItemsOfflineFirst({
      _listId: [milk]
    }, tickedByExpenseId: receipt.id);

    final line = (await db.getItemsByListOnce(_listId)).single;
    expect(line.checked, isTrue, reason: 'it was bought all the same');
    expect(line.tickedByExpenseId, isNull);
    await lists.drainOutboxOnce();
    expect(listServer.updateItemCalls.single.req.toJson(),
        isNot(contains('ticked_by_expense_id')));
  });
}
