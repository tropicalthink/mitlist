import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';

// The server refused a new expense for good (its payer had just been
// removed from the household): it waits in the failed changes for Retry or
// Discard. Edited meanwhile, the edit was sent on its own, naming the
// expense by the id only this device knew; the server's "not found" was read
// as "a housemate deleted it", and the expense went from this device while
// its create still waited.

DioException _refused(int status) {
  final options = RequestOptions(path: '/expenses');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<void>(requestOptions: options, statusCode: status),
  );
}

void main() {
  late AppDatabase db;
  late FakeFinanceService server;
  late FinanceRepository money;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    server = FakeFinanceService();
    money = FinanceRepository(db: db, remote: server, autoSync: false);
  });

  tearDown(() => db.close());

  Future<Expense> refusedExpense() async {
    server.throwOnCreate = _refused(400);
    final made = await money.createExpenseOfflineFirst(CreateExpenseRequest(
      groupId: 'g1',
      payerId: 'someone-who-left',
      amount: 1200,
      baseAmount: 1200,
      description: 'Pizza',
      date: DateTime.utc(2026, 12, 20),
    ));
    await money.drainOutboxOnce();
    expect((await db.getFailedOutboxOps()).map((op) => op.type),
        ['createExpense']);
    return made;
  }

  test('an edit of an expense the server refused waits with it', () async {
    final made = await refusedExpense();

    await money.updateExpenseOfflineFirst(
        made.id, const UpdateExpenseRequest(description: 'Pizza for two'));
    server.throwOnUpdate = _refused(404);
    await money.drainOutboxOnce();

    expect(server.updateCalls, isEmpty,
        reason: 'the server has never heard of this expense');
    final kept = await money.getExpensesByGroupOnce('g1');
    expect(kept.map((e) => e.description), ['Pizza for two'],
        reason: 'it is still the person\'s to send again or drop');
    // Both wait for the person.
    expect((await db.getFailedOutboxOps()).map((op) => op.type),
        unorderedEquals(['createExpense', 'updateExpense']));
    expect(await db.outboxPendingCount(), 0);
  });

  test('once the create is sent again and taken, the edit follows', () async {
    final made = await refusedExpense();
    await money.updateExpenseOfflineFirst(
        made.id, const UpdateExpenseRequest(description: 'Pizza for two'));
    await money.drainOutboxOnce();
    expect(server.updateCalls, isEmpty);

    await db.resetFailedOutboxOps();
    await money.drainOutboxOnce();
    await money.drainOutboxOnce();

    expect(await db.select(db.outboxOps).get(), isEmpty);
    final sent = server.updateCalls.map((c) => c.id).toSet();
    expect(sent, isNot(contains(made.id)),
        reason: 'the edit names the expense by the id the server gave it');
  });
}
