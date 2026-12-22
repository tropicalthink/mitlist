import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';

/// A shopping trip's expense and the lines it pays for, when some of them
/// have not reached the server yet. A line the expense does not name is
/// charged again by the list's next "Generate expense"; an expense that goes
/// out again with other lines is refused under its key although the server
/// has it.
const _listId = 'list-1';
const _firstServerItem = '44444444-4444-4444-8444-444444444441';

/// Remembers the key of every try.
class _Finance extends FakeFinanceService {
  final keys = <String?>[];

  @override
  Future<Expense> createExpense(CreateExpenseRequest req,
      {String? idempotencyKey}) {
    keys.add(idempotencyKey);
    return super.createExpense(req, idempotencyKey: idempotencyKey);
  }
}

void main() {
  late AppDatabase db;
  late FakeListService listsRemote;
  late _Finance financeRemote;
  late ListRepository lists;
  late FinanceRepository money;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    listsRemote = FakeListService()
      ..serverItemIdPrefix = '44444444-4444-4444-8444-44444444444';
    financeRemote = _Finance();
    lists = ListRepository(db: db, remote: listsRemote, autoSync: false);
    money = FinanceRepository(db: db, remote: financeRemote, autoSync: false);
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

  Future<String> lineMadeHere(String name) async {
    await lists.createItemOfflineFirst(
        _listId, CreateListItemRequest(name: name, priceCents: 250));
    return (await db.getItemsByListOnce(_listId)).single.id;
  }

  Future<void> tripExpense(List<String> lines) =>
      money.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: 'g1',
        payerId: 'me',
        amount: 250,
        baseAmount: 250,
        description: 'Groceries',
        date: DateTime.utc(2026, 12, 20),
        listItemIds: lines,
      ));

  Future<void> retryNow() => db.customUpdate(
      'UPDATE outbox_ops SET attempt_count = 0, last_attempt_at = NULL');

  test('waits for a line still on its way, then names it', () async {
    await tripExpense([await lineMadeHere('Milk')]);

    await money.drainOutboxOnce();
    expect(financeRemote.createCalls, isEmpty,
        reason: 'sent now, the server never learns what it paid for');

    await lists.drainOutboxOnce();
    await money.drainOutboxOnce();
    expect(financeRemote.createCalls.single.listItemIds, [_firstServerItem]);
  });

  test('waits for a price still on its way', () async {
    await lineMadeHere('Milk');
    await lists.drainOutboxOnce();
    await lists.updateItemOfflineFirst(_listId, _firstServerItem,
        const UpdateListItemRequest(priceCents: 300));
    await tripExpense([_firstServerItem]);

    await money.drainOutboxOnce();
    expect(financeRemote.createCalls, isEmpty,
        reason: 'the server charges only lines it knows the price of');

    await lists.drainOutboxOnce();
    await money.drainOutboxOnce();
    expect(financeRemote.createCalls.single.listItemIds, [_firstServerItem]);
  });

  test('a line the server refused does not hold the expense', () async {
    await tripExpense([await lineMadeHere('Milk')]);
    await db.customUpdate(
        "UPDATE outbox_ops SET attempt_count = 99 WHERE type = 'createItem'");
    await money.drainOutboxOnce();
    expect(financeRemote.createCalls.single.listItemIds, isEmpty);
  });

  test('a second try after a lost answer is the same request', () async {
    await tripExpense([await lineMadeHere('Milk')]);
    // The line failed for good, so the expense goes without it...
    await db.customUpdate(
        "UPDATE outbox_ops SET attempt_count = 99 WHERE type = 'createItem'");
    financeRemote.throwOnCreate = Exception('no answer');
    await money.drainOutboxOnce();
    expect(financeRemote.createCalls, hasLength(1));

    // ...then a Retry saves the line, before the expense is tried again.
    await retryNow();
    await lists.drainOutboxOnce();
    await retryNow();
    await money.drainOutboxOnce();

    expect(financeRemote.createCalls, hasLength(2));
    expect(financeRemote.keys.toSet(), hasLength(1));
    expect(financeRemote.createCalls.last.toJson(),
        financeRemote.createCalls.first.toJson(),
        reason: 'another body under the same key is refused');
  });
}
