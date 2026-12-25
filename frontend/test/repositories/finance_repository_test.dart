import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

/// Build a minimal CreateExpenseRequest pointing to [groupId].
CreateExpenseRequest _req({
  String groupId = 'group-1',
  String payerId = 'payer-1',
  int amount = 2500, // $25.00 in cents
  int? baseAmount,
  double fxRate = 1.0,
  String currency = 'USD',
}) =>
    CreateExpenseRequest(
      groupId: groupId,
      payerId: payerId,
      amount: amount,
      baseAmount: baseAmount ?? amount,
      fxRate: fxRate,
      description: 'Groceries',
      category: 'food',
      currency: currency,
      notes: '',
      date: DateTime.utc(2026, 1, 15),
    );

void main() {
  group('FinanceRepository —', () {
    late AppDatabase db;
    late FakeFinanceService remote;
    late FinanceRepository repo;

    setUp(() {
      db = _memoryDb();
      remote = FakeFinanceService();
      repo = FinanceRepository(db: db, remote: remote, autoSync: false);
    });

    tearDown(() => db.close());

    // -------------------------------------------------------------------------
    // Case 1: createExpenseOfflineFirst while "online" (API succeeds immediately)
    // -------------------------------------------------------------------------
    test(
        'createExpenseOfflineFirst: local row written, outbox op deleted after successful drain',
        () async {
      final result = await repo.createExpenseOfflineFirst(_req());
      await repo.drainOutboxOnce();

      // Local row exists with the temp id initially returned.
      expect(result.amount, equals(2500));
      expect(result.description, equals('Groceries'));

      // After successful drain the temp row is replaced by the server row.
      final expenses = await db.getExpensesByGroupOnce('group-1');
      expect(expenses.length, equals(1));
      expect(expenses.first.id, equals(remote.serverExpenseId),
          reason: 'server ID should replace temp ID after drain');

      // Outbox should be empty after successful sync.
      final opCount = await db.outboxCount();
      expect(opCount, equals(0),
          reason: 'createExpense op should be deleted after successful sync');

      // API was called exactly once.
      expect(remote.createCalls.length, equals(1));
      expect(remote.createCalls.first.amount, equals(2500));
    });

    // -------------------------------------------------------------------------
    // Case 2: createExpenseOfflineFirst while API throws
    // -------------------------------------------------------------------------
    test(
        'createExpenseOfflineFirst: local row still written when API throws; op stays with attempt_count=1',
        () async {
      remote.throwOnCreate = fakeDioException(statusCode: 500);

      final result = await repo.createExpenseOfflineFirst(_req());
      await repo.drainOutboxOnce();
      expect(result.amount, equals(2500),
          reason: 'should return the locally created expense');

      // Local row is present (the temp id row).
      final expenses = await db.getExpensesByGroupOnce('group-1');
      expect(expenses.length, equals(1));

      // Op remains in outbox.
      final ops = await db.getOutboxBatch(limit: 10);
      final createOps = ops.where((o) => o.type == 'createExpense').toList();
      expect(createOps.length, equals(1),
          reason: 'op should remain after failed API call');

      // attempt_count should be incremented to 1.
      expect(createOps.first.attemptCount, equals(1));

      // last_error should be set.
      expect(createOps.first.lastError, isNotNull);

      // idempotency_key should be set.
      expect(createOps.first.idempotencyKey, startsWith('createExpense:'),
          reason: 'idempotency_key should be stored with the op');
    });

    // -------------------------------------------------------------------------
    // Case 3: drain after API recovers
    // -------------------------------------------------------------------------
    test(
        'drainOutboxOnce after recovery: op completed and deleted; no duplicate expense',
        () async {
      // First call: API throws.
      remote.throwOnCreate = fakeDioException(statusCode: 500);
      await repo.createExpenseOfflineFirst(_req());
      await repo.drainOutboxOnce(); // consumes the one-shot throw (attempt 1)

      // Verify op is stuck.
      expect(await db.outboxCount(), equals(1));

      // We need to clear the backoff to let the op retry immediately.
      // getOutboxBatchByTypes has a 5s minBackoff; we work around it by
      // inserting a new op with a past lastAttemptAt via raw customUpdate.
      //
      // KNOWN BUG: There is no public API to reset lastAttemptAt for a retry
      // in tests; the 5-second minBackoff in getOutboxBatchByTypes means a
      // real recovery cannot be tested without either sleeping or accessing
      // the DB internals. We directly reset lastAttemptAt below.
      await db.customUpdate(
        'UPDATE outbox_ops SET last_attempt_at = NULL',
        updates: {db.outboxOps},
      );

      // Second call: API succeeds.
      await repo.drainOutboxOnce();

      // Op deleted.
      expect(await db.outboxCount(), equals(0),
          reason: 'op should be deleted after successful retry');

      // No duplicate: exactly one expense row.
      final expenses = await db.getExpensesByGroupOnce('group-1');
      expect(expenses.length, equals(1));
      expect(expenses.first.id, equals(remote.serverExpenseId));

      // API was called twice total (once fail, once succeed).
      expect(remote.createCalls.length, equals(2));
    });

    // -------------------------------------------------------------------------
    // Case 3b: foreign-currency expense survives the outbox round-trip
    // -------------------------------------------------------------------------
    test(
        'createExpenseOfflineFirst: foreign currency baseAmount/fxRate survive enqueue then drain',
        () async {
      // €100.00 at 1.10 → $110.00 base.
      final result = await repo.createExpenseOfflineFirst(_req(
        amount: 10000,
        baseAmount: 11000,
        fxRate: 1.10,
        currency: 'EUR',
      ));

      // Optimistic local row carries the converted base amount + rate.
      expect(result.amount, equals(10000));
      expect(result.baseAmount, equals(11000));
      expect(result.fxRate, equals(1.10));
      expect(result.currency, equals('EUR'));

      // The enqueued JSON payload (drained via _syncCreateExpense) must rebuild
      // the request with the FX fields intact and forward them to the API.
      await repo.drainOutboxOnce();

      expect(remote.createCalls.length, equals(1));
      final sent = remote.createCalls.first;
      expect(sent.amount, equals(10000));
      expect(sent.baseAmount, equals(11000),
          reason: 'base_amount must survive the outbox enqueue→drain cycle');
      expect(sent.fxRate, equals(1.10),
          reason: 'fx_rate must survive the outbox enqueue→drain cycle');
      expect(sent.currency, equals('EUR'));

      // Persisted server row keeps the converted amount.
      final expenses = await db.getExpensesByGroupOnce('group-1');
      expect(expenses.length, equals(1));
      expect(expenses.first.baseAmount, equals(11000));
      expect(expenses.first.fxRate, equals(1.10));
    });

    // -------------------------------------------------------------------------
    // Case 4a: updateExpenseOfflineFirst enqueues correct op type
    // -------------------------------------------------------------------------
    test('updateExpenseOfflineFirst: correct op type enqueued', () async {
      // First create a real expense in the DB.
      const expenseId = 'exp-server-001';
      await db.upsertExpensesRows([
        ExpensesTableCompanion(
          id: const drift.Value('exp-server-001'),
          groupId: const drift.Value('group-1'),
          payerId: const drift.Value('payer-1'),
          amount: const drift.Value(1000),
          description: const drift.Value('Lunch'),
          category: const drift.Value('food'),
          currency: const drift.Value('USD'),
          notes: const drift.Value(''),
          date: drift.Value(DateTime.utc(2026, 1, 10)),
          createdAt: drift.Value(DateTime.utc(2026, 1, 10)),
        )
      ]);

      await repo.updateExpenseOfflineFirst(
        expenseId,
        const UpdateExpenseRequest(amount: 1500, description: 'Updated lunch'),
      );
      await repo.drainOutboxOnce();

      expect(remote.updateCalls.length, equals(1),
          reason: 'update API should be called during drain');

      // All ops should be cleared.
      expect(await db.outboxCount(), equals(0));
    });

    // -------------------------------------------------------------------------
    // "You owe" stays right through a write: the row carries splits at once
    // and keeps them through the server's answer, older servers included.
    // -------------------------------------------------------------------------
    group('splits through a write —', () {
      Split split(String userId, int amount) => Split(
            id: 'split-$userId',
            expenseId: 'exp-owe',
            userId: userId,
            amount: amount,
            isSettled: userId == 'me',
            createdAt: DateTime.utc(2026, 1, 10),
          );

      Future<void> seedDinner() => db.upsertExpensesRows([
            ExpensesTableCompanion(
              id: const drift.Value('exp-owe'),
              groupId: const drift.Value('group-1'),
              payerId: const drift.Value('me'),
              amount: const drift.Value(10000),
              baseAmount: const drift.Value(10000),
              description: const drift.Value('Dinner'),
              category: const drift.Value('food'),
              currency: const drift.Value('USD'),
              notes: const drift.Value(''),
              date: drift.Value(DateTime.utc(2026, 1, 10)),
              createdAt: drift.Value(DateTime.utc(2026, 1, 10)),
              splitsJson: drift.Value(jsonEncode([
                split('me', 5000).toJson(),
                split('mate', 5000).toJson(),
              ])),
            ),
          ]);

      Future<Expense> row(String id) async =>
          (await repo.getExpensesByGroupOnce('group-1'))
              .singleWhere((e) => e.id == id);

      test('a row\'s shares are decoded once, however often it is read',
          () async {
        await seedDinner();

        final first = (await row('exp-owe')).splits!;
        final again = (await row('exp-owe')).splits!;
        expect(first.map((s) => s.userId), ['me', 'mate']);
        // Money reads every expense several times as it opens.
        expect(identical(first, again), isTrue);

        // Other shares are other text, and read anew.
        await repo.updateExpenseOfflineFirst(
            'exp-owe', const UpdateExpenseRequest(amount: 9000));
        expect(
            (await row('exp-owe')).splits!.map((s) => s.amount), [4500, 4500]);
      });

      test('an amount edit shows the new share before it is sent', () async {
        await seedDinner();

        await repo.updateExpenseOfflineFirst(
            'exp-owe', const UpdateExpenseRequest(amount: 9000));

        final edited = await row('exp-owe');
        expect(edited.netFor('mate'), -4500);
        expect(edited.netFor('me'), 4500);
      });

      test('an older server\'s answer leaves the share standing', () async {
        await seedDinner();
        await repo.updateExpenseOfflineFirst(
            'exp-owe', const UpdateExpenseRequest(amount: 9000));

        await repo.drainOutboxOnce();

        expect(remote.updateCalls, hasLength(1));
        expect((await row('exp-owe')).netFor('mate'), -4500);
      });

      test('the server\'s splits replace the app\'s', () async {
        await seedDinner();
        remote.answerSplits = [split('me', 3000), split('mate', 6000)];
        await repo.updateExpenseOfflineFirst(
            'exp-owe', const UpdateExpenseRequest(amount: 9000));

        await repo.drainOutboxOnce();

        expect((await row('exp-owe')).netFor('mate'), -6000);
      });

      test('leaving someone out of an edit shows at once and is sent',
          () async {
        await seedDinner();

        await repo.updateExpenseOfflineFirst(
          'exp-owe',
          const UpdateExpenseRequest(
            splitMode: 'equal',
            splits: [CreateExpenseSplitRequest(userId: 'me')],
          ),
        );

        final edited = await row('exp-owe');
        expect(edited.netFor('mate'), 0);
        expect(edited.netFor('me'), 0);
        expect(await repo.loadExpenseSplits('exp-owe'),
            [isA<Split>().having((s) => s.userId, 'userId', 'me')],
            reason:
                'the details show the queued split, not the server\'s old one');

        await repo.drainOutboxOnce();

        final sent = remote.updateCalls.single.req;
        expect(sent.splitMode, 'equal');
        expect(sent.splits?.map((s) => s.userId), ['me']);
        expect((await row('exp-owe')).netFor('mate'), 0);
      });

      test('a new amount with exact shares sends and shows those shares',
          () async {
        await seedDinner();

        await repo.updateExpenseOfflineFirst(
          'exp-owe',
          const UpdateExpenseRequest(
            amount: 8000,
            splitMode: 'amount',
            splits: [
              CreateExpenseSplitRequest(userId: 'me', amount: 2000),
              CreateExpenseSplitRequest(userId: 'mate', amount: 6000),
            ],
          ),
        );

        expect((await row('exp-owe')).netFor('mate'), -6000);
        await repo.drainOutboxOnce();
        expect(remote.updateCalls.single.req.splits?.map((s) => s.amount),
            [2000, 6000]);
      });

      test('a new expense says who owes before and after it syncs', () async {
        final created = await repo.createExpenseOfflineFirst(
          CreateExpenseRequest(
            groupId: 'group-1',
            payerId: 'me',
            amount: 2500,
            baseAmount: 2500,
            description: 'Groceries',
            category: 'food',
            currency: 'USD',
            date: DateTime.utc(2026, 1, 15),
            splitUserIds: const ['me', 'mate'],
          ),
        );
        expect((await row(created.id)).netFor('mate'), -1250);

        await repo.drainOutboxOnce();

        expect((await row(remote.serverExpenseId)).netFor('mate'), -1250);
      });
    });

    // -------------------------------------------------------------------------
    // Case 4b: deleteExpenseOfflineFirst enqueues correct op type
    // -------------------------------------------------------------------------
    test(
        'deleteExpenseOfflineFirst: local row removed and deleteExpense op enqueued then deleted',
        () async {
      const expenseId = 'exp-del-001';
      await db.upsertExpensesRows([
        ExpensesTableCompanion(
          id: const drift.Value(expenseId),
          groupId: const drift.Value('group-1'),
          payerId: const drift.Value('payer-1'),
          amount: const drift.Value(500),
          description: const drift.Value('Coffee'),
          category: const drift.Value('food'),
          currency: const drift.Value('USD'),
          notes: const drift.Value(''),
          date: drift.Value(DateTime.utc(2026, 1, 12)),
          createdAt: drift.Value(DateTime.utc(2026, 1, 12)),
        )
      ]);

      await repo.deleteExpenseOfflineFirst(expenseId);
      await repo.drainOutboxOnce();

      // Local row is gone.
      final expenses = await db.getExpensesByGroupOnce('group-1');
      expect(expenses.where((e) => e.id == expenseId), isEmpty,
          reason: 'local row should be deleted immediately');

      // Delete was sent to API.
      expect(remote.deleteCalls.contains(expenseId), isTrue);

      // Op cleaned up.
      expect(await db.outboxCount(), equals(0));
    });

    // -------------------------------------------------------------------------
    // Case 4c: deleteExpenseOfflineFirst while API throws — op remains
    // -------------------------------------------------------------------------
    test(
        'deleteExpenseOfflineFirst: when API throws, op remains with attempt_count=1',
        () async {
      const expenseId = 'exp-del-fail';
      await db.upsertExpensesRows([
        ExpensesTableCompanion(
          id: const drift.Value(expenseId),
          groupId: const drift.Value('group-1'),
          payerId: const drift.Value('payer-1'),
          amount: const drift.Value(300),
          description: const drift.Value('Tea'),
          category: const drift.Value('food'),
          currency: const drift.Value('USD'),
          notes: const drift.Value(''),
          date: drift.Value(DateTime.utc(2026, 1, 13)),
          createdAt: drift.Value(DateTime.utc(2026, 1, 13)),
        )
      ]);

      // Make delete throw by overriding noSuchMethod via a custom fake —
      // FakeFinanceService.deleteExpense does not throw by default, but we
      // can add a flag via a local subclass.
      final throwingRemote = _ThrowingDeleteFinanceService();
      final throwingRepo =
          FinanceRepository(db: db, remote: throwingRemote, autoSync: false);

      await throwingRepo.deleteExpenseOfflineFirst(expenseId);
      await throwingRepo.drainOutboxOnce();

      final ops = await db.getOutboxBatch(limit: 10);
      final deleteOps = ops.where((o) => o.type == 'deleteExpense').toList();
      expect(deleteOps.length, equals(1));
      expect(deleteOps.first.attemptCount, equals(1));
      expect(deleteOps.first.lastError, isNotNull);
    });
  });

  // Plan 006 part 1. Expenses were last-write-wins: an offline edit draining
  // after someone else's edit silently overwrote it, with no conflict and no
  // trace — and unlike a list item, a clobbered expense costs somebody money.
  group('FinanceRepository expense conflicts —', () {
    late AppDatabase db;
    late FakeFinanceService remote;
    late FinanceRepository repo;
    const expenseId = 'exp-1';
    final base = DateTime.utc(2026, 1, 10, 12);

    setUp(() async {
      db = _memoryDb();
      remote = FakeFinanceService();
      repo = FinanceRepository(db: db, remote: remote, autoSync: false);
      await db.upsertExpensesRows([
        ExpensesTableCompanion.insert(
          id: expenseId,
          groupId: 'group-1',
          payerId: 'payer-1',
          amount: 2500,
          description: 'Groceries',
          category: 'food',
          currency: 'USD',
          notes: '',
          date: DateTime.utc(2026, 1, 10),
          createdAt: DateTime.utc(2026, 1, 10),
          updatedAt: drift.Value(base),
        )
      ]);
    });

    tearDown(() => db.close());

    test('an offline edit carries the server base it was made against',
        () async {
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(amount: 3000));

      final op = (await db.getOutboxOpsByType('updateExpense')).single;
      final payload = jsonDecode(op.payloadJson) as Map<String, dynamic>;
      expect(
          DateTime.parse(payload['expectedUpdatedAt'] as String), base.toUtc());
    });

    test('a chained edit sends no base', () async {
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(amount: 3000));
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(amount: 3100));

      final ops = await db.getOutboxOpsByType('updateExpense');
      final second = jsonDecode(ops.last.payloadJson) as Map<String, dynamic>;
      expect(second['expectedUpdatedAt'], isNull,
          reason: 'the chain is all ours — the local base would self-conflict');
    });

    test('a row with no known server version falls back to last-write-wins',
        () async {
      await db.upsertExpensesRows([
        ExpensesTableCompanion.insert(
          id: 'exp-local',
          groupId: 'group-1',
          payerId: 'payer-1',
          amount: 100,
          description: 'Local only',
          category: 'food',
          currency: 'USD',
          notes: '',
          date: DateTime.utc(2026, 1, 10),
          createdAt: DateTime.utc(2026, 1, 10),
        )
      ]);

      await repo.updateExpenseOfflineFirst(
          'exp-local', const UpdateExpenseRequest(amount: 200));

      final op = (await db.getOutboxOpsByType('updateExpense')).single;
      final payload = jsonDecode(op.payloadJson) as Map<String, dynamic>;
      expect(payload['expectedUpdatedAt'], isNull,
          reason: 'no server version means nothing to conflict against');
    });

    test('a 409 becomes a resolvable conflict instead of a silent clobber',
        () async {
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(amount: 3000));

      remote.throwOnUpdate = fakeDioException(statusCode: 409, data: {
        'error': 'conflict',
        'current': {
          'id': expenseId,
          'group_id': 'group-1',
          'payer_id': 'payer-1',
          'amount': 4200,
          'description': 'Groceries (theirs)',
          'category': 'food',
          'currency': 'USD',
          'notes': '',
          'date': '2026-01-10T00:00:00Z',
          'created_at': '2026-01-10T00:00:00Z',
          'updated_at': '2026-01-11T00:00:00Z',
        },
      });

      await repo.drainOutboxOnce();

      expect(await db.conflictCount(), 1);
      final conflict = (await db.getConflicts()).single;
      expect(conflict.entityType, 'updateExpense');
      expect(conflict.serverPayloadJson, contains('theirs'));
      expect(await db.getOutboxOpById(conflict.id), isNull,
          reason: 'the conflicting op stops retrying');
    });

    test('an edit of an expense a housemate deleted is dropped, not failed',
        () async {
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(amount: 3000));
      remote.throwOnUpdate = fakeDioException(statusCode: 404);

      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0,
          reason: 'nothing left to retry or to show as failed');
      expect(await db.conflictCount(), 0);
      expect(await db.getExpensesByGroupOnce('group-1'), isEmpty);
    });

    test('"use theirs" replaces the local row with the server version',
        () async {
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(amount: 3000));
      remote.throwOnUpdate = fakeDioException(statusCode: 409, data: {
        'error': 'conflict',
        'current': {
          'id': expenseId,
          'group_id': 'group-1',
          'payer_id': 'payer-1',
          'amount': 4200,
          'description': 'Theirs',
          'category': 'food',
          'currency': 'USD',
          'notes': '',
          'date': '2026-01-10T00:00:00Z',
          'created_at': '2026-01-10T00:00:00Z',
          'updated_at': '2026-01-11T00:00:00Z',
        },
      });
      await repo.drainOutboxOnce();

      await repo.resolveConflictAcceptServer((await db.getConflicts()).single);

      final expenses = await repo.getExpensesByGroupOnce('group-1');
      final row = expenses.firstWhere((e) => e.id == expenseId);
      expect(row.amount, 4200);
      expect(row.description, 'Theirs');
      expect(await db.conflictCount(), 0);
    });

    test('"use theirs" still says what I owe when the answer has no splits',
        () async {
      await db.upsertExpensesRows([
        ExpensesTableCompanion(
          id: const drift.Value(expenseId),
          groupId: const drift.Value('group-1'),
          payerId: const drift.Value('payer-1'),
          amount: const drift.Value(2500),
          description: const drift.Value('Groceries'),
          category: const drift.Value('food'),
          currency: const drift.Value('USD'),
          notes: const drift.Value(''),
          date: drift.Value(DateTime.utc(2026, 1, 10)),
          createdAt: drift.Value(DateTime.utc(2026, 1, 10)),
          updatedAt: drift.Value(base),
          splitsJson: drift.Value(jsonEncode([
            for (final who in ['me', 'payer-1'])
              Split(
                id: 'split-$who',
                expenseId: expenseId,
                userId: who,
                amount: 1250,
                isSettled: false,
                createdAt: DateTime.utc(2026, 1, 10),
              ).toJson(),
          ])),
        )
      ]);
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(description: 'Mine'));
      remote.throwOnUpdate = fakeDioException(statusCode: 409, data: {
        'error': 'conflict',
        'current': {
          'id': expenseId,
          'group_id': 'group-1',
          'payer_id': 'payer-1',
          'amount': 2500,
          'description': 'Theirs',
          'category': 'food',
          'currency': 'USD',
          'notes': '',
          'date': '2026-01-10T00:00:00Z',
          'created_at': '2026-01-10T00:00:00Z',
          'updated_at': '2026-01-11T00:00:00Z',
        },
      });
      await repo.drainOutboxOnce();
      await repo.resolveConflictAcceptServer((await db.getConflicts()).single);

      final row = (await repo.getExpensesByGroupOnce('group-1')).single;
      expect(row.description, 'Theirs');
      expect(row.netFor('me'), -1250);
    });

    test('"keep mine" re-queues the edit rebased on the server version',
        () async {
      await repo.updateExpenseOfflineFirst(
          expenseId, const UpdateExpenseRequest(amount: 3000));
      remote.throwOnUpdate = fakeDioException(statusCode: 409, data: {
        'error': 'conflict',
        'current': {
          'id': expenseId,
          'group_id': 'group-1',
          'payer_id': 'payer-1',
          'amount': 4200,
          'description': 'Theirs',
          'category': 'food',
          'currency': 'USD',
          'notes': '',
          'date': '2026-01-10T00:00:00Z',
          'created_at': '2026-01-10T00:00:00Z',
          'updated_at': '2026-01-11T00:00:00Z',
        },
      });
      await repo.drainOutboxOnce();

      await repo.resolveConflictKeepLocal((await db.getConflicts()).single);

      final requeued = (await db.getOutboxOpsByType('updateExpense')).single;
      expect(requeued.idempotencyKey, isNotNull,
          reason: 'a retry of the request must not apply the edit twice');
      final payload = jsonDecode(requeued.payloadJson) as Map<String, dynamic>;
      expect(payload['patch']['amount'], 3000, reason: 'my edit survives');
      expect(payload['expectedUpdatedAt'], '2026-01-11T00:00:00Z',
          reason: 'rebased on their version so it no longer conflicts');
      expect(await db.conflictCount(), 0);
    });
  });

  group('FinanceRepository settlements —', () {
    late AppDatabase db;
    late FakeFinanceService remote;
    late FinanceRepository repo;
    const groupId = 'group-1';

    setUp(() {
      db = _memoryDb();
      remote = FakeFinanceService();
      repo = FinanceRepository(db: db, remote: remote, autoSync: false);
    });

    tearDown(() => db.close());

    Future<Settlement> record() => repo.recordSettlementOfflineFirst(
          groupId: groupId,
          req: const CreateSettlementRequest(
            fromUserId: 'me',
            toUserId: 'them',
            amount: 2500,
          ),
          createdBy: 'me',
        );

    test('recording queues it and shows it as pending immediately', () async {
      final local = await record();

      expect(local.isLocal, isTrue);
      expect(local.status, SettlementStatus.pending,
          reason: 'a recorded settlement is unconfirmed until the '
              'counterparty responds — offline changes nothing about that');

      final cached = await repo.getSettlementsOnce(groupId);
      expect(cached, hasLength(1));
      expect(cached.single.id, local.id);
      expect(await db.outboxCount(), equals(1));
    });

    test('offline load falls back to the cache instead of throwing', () async {
      await record();
      // remote.settlements stays null → listSettlements throws.

      final loaded = await repo.loadSettlements(groupId);

      expect(loaded, hasLength(1), reason: 'the tab must still render offline');
    });

    test('a server refresh does not erase a still-queued settlement', () async {
      final local = await record();
      remote.settlements = const [];

      final loaded = await repo.loadSettlements(groupId);

      expect(loaded.map((s) => s.id), contains(local.id));
    });

    test('draining replaces the local row with the server one', () async {
      final local = await record();

      await repo.drainOutboxOnce();

      final cached = await repo.getSettlementsOnce(groupId);
      expect(cached, hasLength(1), reason: 'no duplicate after sync');
      expect(cached.single.id, 'server-settlement-1');
      expect(cached.single.isLocal, isFalse,
          reason: 'only a server id makes confirm/decline reachable');
      expect(cached.map((s) => s.id), isNot(contains(local.id)));
      expect(await db.outboxCount(), equals(0));
    });

    test('cancelling an unsynced settlement drops the op without a request',
        () async {
      final local = await record();

      await repo.cancelLocalSettlement(groupId, local.id);

      expect(await repo.getSettlementsOnce(groupId), isEmpty);
      expect(await db.outboxCount(), equals(0));
      expect(remote.settlementCreateCalls, isEmpty,
          reason: 'there is nothing on the server to cancel');
    });

    test('discarding a dead-lettered settlement removes the phantom row',
        () async {
      final local = await record();

      await db.deleteLocalEntity('settlement', local.id);

      expect(await repo.getSettlementsOnce(groupId), isEmpty);
    });
  });

  _offlineGroups();
}

// Offline audit: every money action must work offline, and nothing queued
// may be lost or misdirected when it finally syncs.
void _offlineGroups() {
  late AppDatabase db;
  late _OfflineFinanceService remote;
  late FinanceRepository repo;
  const groupId = 'group-1';

  setUp(() {
    db = _memoryDb();
    remote = _OfflineFinanceService();
    repo = FinanceRepository(db: db, remote: remote, autoSync: false);
  });

  tearDown(() => db.close());

  Expense serverExpense(String id, {int amount = 1000, String? description}) =>
      Expense(
        id: id,
        groupId: groupId,
        payerId: 'payer-1',
        amount: amount,
        baseAmount: amount,
        description: description ?? 'Server $id',
        category: 'food',
        currency: 'USD',
        date: DateTime.utc(2026, 1, 10),
        createdAt: DateTime.utc(2026, 1, 10),
        updatedAt: DateTime.utc(2026, 1, 10),
      );

  Future<void> clearBackoff() => db.customUpdate(
        'UPDATE outbox_ops SET last_attempt_at = NULL',
        updates: {db.outboxOps},
      );

  group('FinanceRepository offline expenses —', () {
    test('a refresh keeps queued work and still lands other members\' changes',
        () async {
      await db.upsertExpensesRows([
        for (final e in [
          serverExpense('kept'),
          serverExpense('edited-by-me'),
          serverExpense('deleted-by-me'),
          serverExpense('deleted-on-server'),
        ])
          ExpensesTableCompanion.insert(
            id: e.id,
            groupId: e.groupId,
            payerId: e.payerId,
            amount: e.amount,
            description: e.description,
            category: e.category,
            currency: e.currency,
            notes: e.notes,
            date: e.date,
            createdAt: e.createdAt,
          ),
      ]);
      final local = await repo.createExpenseOfflineFirst(_req());
      await repo.updateExpenseOfflineFirst(
          'edited-by-me', const UpdateExpenseRequest(description: 'Mine'));
      await repo.deleteExpenseOfflineFirst('deleted-by-me');

      remote.expenses = [
        serverExpense('kept', description: 'Renamed by Sam'),
        serverExpense('edited-by-me', amount: 4200),
        serverExpense('deleted-by-me'),
        serverExpense('new-from-sam'),
      ];
      await repo.refreshGroup(groupId);

      final byId = {
        for (final e in await repo.getExpensesByGroupOnce(groupId)) e.id: e
      };
      expect(byId.keys,
          unorderedEquals([local.id, 'kept', 'edited-by-me', 'new-from-sam']));
      expect(byId['kept']!.description, 'Renamed by Sam',
          reason: 'a refresh must not overwrite server edits with stale rows');
      expect(byId['edited-by-me']!.description, 'Mine',
          reason: 'the queued edit is re-applied on the fresh server row');
      expect(byId['edited-by-me']!.amount, 4200);
    });

    test('a refresh racing the sync keeps the expense that just synced',
        () async {
      final local = await repo.createExpenseOfflineFirst(_req());
      // The GET reads the server before the queued POST lands, and the sync
      // finishes while that response is still on its way back.
      remote.onList = () => repo.drainOutboxOnce();

      await repo.refreshGroup(groupId);

      final ids = (await repo.getExpensesByGroupOnce(groupId)).map((e) => e.id);
      expect(remote.createCalls, hasLength(1), reason: 'the server has it');
      expect(ids, [remote.serverExpenseId],
          reason: 'a refresh must never remove a row the server has');
      expect(ids, isNot(contains(local.id)));
    });

    test(
        'an edit and a delete that sync while the GET is in flight are not '
        'undone by its older answer', () async {
      await db.upsertExpensesRows([
        for (final e in [serverExpense('edited'), serverExpense('deleted')])
          ExpensesTableCompanion.insert(
            id: e.id,
            groupId: e.groupId,
            payerId: e.payerId,
            amount: e.amount,
            description: e.description,
            category: e.category,
            currency: e.currency,
            notes: e.notes,
            date: e.date,
            createdAt: e.createdAt,
          ),
      ]);
      await repo.updateExpenseOfflineFirst(
          'edited', const UpdateExpenseRequest(description: 'Mine'));
      await repo.deleteExpenseOfflineFirst('deleted');
      // The server is read before either op lands; both sync before its
      // answer arrives.
      remote.expenses = [serverExpense('edited'), serverExpense('deleted')];
      remote.onList = () => repo.drainOutboxOnce();

      await repo.refreshGroup(groupId);

      final byId = {
        for (final e in await repo.getExpensesByGroupOnce(groupId)) e.id: e
      };
      expect(remote.deleteCalls, ['deleted']);
      expect(byId.keys, ['edited']);
      expect(byId['edited']!.description, 'Mine');
    });

    test(
        'a refresh of the newest page keeps the older history and drops what '
        'the server deleted inside the page', () async {
      // e0 is the oldest expense, e119 the newest; the server lists newest
      // first.
      Expense dated(int i) {
        final day = DateTime.utc(2026, 1, 1).add(Duration(days: i));
        return Expense(
          id: 'e$i',
          groupId: groupId,
          payerId: 'payer-1',
          amount: 1000,
          baseAmount: 1000,
          description: 'Expense $i',
          category: 'food',
          currency: 'USD',
          date: day,
          createdAt: day,
          updatedAt: day,
        );
      }

      await db.upsertExpensesRows([
        for (var i = 0; i < 120; i++)
          ExpensesTableCompanion.insert(
            id: 'e$i',
            groupId: groupId,
            payerId: 'payer-1',
            amount: 1000,
            description: 'Expense $i',
            category: 'food',
            currency: 'USD',
            notes: '',
            date: dated(i).date,
            createdAt: dated(i).createdAt,
          ),
      ]);
      // A housemate deleted e100; the newest 50 now reach back to e69.
      remote.expenses = [
        for (var i = 119; i >= 69; i--)
          if (i != 100) dated(i),
      ];

      await repo.refreshGroup(groupId, limit: 50);

      final ids = {
        for (final e in await repo.getExpensesByGroupOnce(groupId)) e.id
      };
      expect(ids, hasLength(119));
      expect(ids, containsAll(['e0', 'e68', 'e69', 'e119']));
      expect(ids, isNot(contains('e100')));
    });

    test('a refresh that cannot reach the server leaves the cache alone',
        () async {
      final local = await repo.createExpenseOfflineFirst(_req());
      remote.offline = true;

      await expectLater(repo.refreshGroup(groupId), throwsA(anything));

      final rows = await repo.getExpensesByGroupOnce(groupId);
      expect(rows.map((e) => e.id), [local.id]);
    });

    test('deleting an expense that never synced sends nothing', () async {
      final local = await repo.createExpenseOfflineFirst(_req());
      await repo.updateExpenseOfflineFirst(
          local.id, const UpdateExpenseRequest(amount: 999));

      await repo.deleteExpenseOfflineFirst(local.id);
      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0);
      expect(remote.createCalls, isEmpty);
      expect(remote.updateCalls, isEmpty);
      expect(remote.deleteCalls, isEmpty);
      expect(await repo.getExpensesByGroupOnce(groupId), isEmpty);
    });

    test('an edit queued against the temp id is sent to the server id',
        () async {
      final local = await repo.createExpenseOfflineFirst(_req());
      await repo.updateExpenseOfflineFirst(
          local.id, const UpdateExpenseRequest(description: 'Pizza'));

      await repo.drainOutboxOnce();

      expect(remote.updateCalls.single.id, remote.serverExpenseId);
      expect(await db.outboxCount(), 0);
      final rows = await repo.getExpensesByGroupOnce(groupId);
      expect(rows.single.id, remote.serverExpenseId);
    });

    test('a write through a stale temp id after the sync hits the server id',
        () async {
      final local = await repo.createExpenseOfflineFirst(_req());
      await repo.drainOutboxOnce();

      // A sheet opened before the sync still holds the temp id.
      await repo.deleteExpenseOfflineFirst(local.id);
      await clearBackoff();
      await repo.drainOutboxOnce();

      expect(remote.deleteCalls, [remote.serverExpenseId]);
      expect(await repo.getExpensesByGroupOnce(groupId), isEmpty);
    });

    test('deleted while its create was in flight: the server copy is deleted',
        () async {
      late String tempId;
      remote.onCreate = () => repo.deleteExpenseOfflineFirst(tempId);
      tempId = (await repo.createExpenseOfflineFirst(_req())).id;

      await repo.drainOutboxOnce();
      expect(await repo.getExpensesByGroupOnce(groupId), isEmpty,
          reason: 'the row must not come back once the POST returns');

      await clearBackoff();
      await repo.drainOutboxOnce();
      expect(remote.deleteCalls, [remote.serverExpenseId]);
      expect(await db.outboxCount(), 0);
    });

    test('custom splits survive the outbox round-trip', () async {
      await repo.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: groupId,
        payerId: 'a',
        amount: 1000,
        baseAmount: 1000,
        description: 'Dinner',
        date: _date,
        splitMode: 'amount',
        splits: const [
          CreateExpenseSplitRequest(userId: 'a', amount: 300),
          CreateExpenseSplitRequest(userId: 'b', amount: 700),
        ],
      ));

      await repo.drainOutboxOnce();

      final sent = remote.createCalls.single;
      expect(sent.splitMode, 'amount');
      expect(sent.splits.map((s) => s.amount), [300, 700]);
    });

    test('splits of an unsynced expense are computed on the device', () async {
      final local = await repo.createExpenseOfflineFirst(CreateExpenseRequest(
        groupId: groupId,
        payerId: 'b',
        amount: 1000,
        baseAmount: 1000,
        description: 'Dinner',
        date: _date,
        splitUserIds: const ['c', 'a', 'b'],
      ));

      final splits = await repo.loadExpenseSplits(local.id);

      expect(remote.splitCalls, isEmpty, reason: 'no request for a temp id');
      expect(splits.map((s) => s.userId), ['a', 'b', 'c']);
      expect(splits.map((s) => s.amount), [334, 333, 333],
          reason: 'same remainder rule as the server');
      expect(splits.map((s) => s.isSettled), [false, true, false],
          reason: "the payer's own share is born settled");
      expect(
          await repo.loadExpenseReceipts(groupId: groupId, expenseId: local.id),
          isEmpty);
    });

    Expense dinner(int share) => Expense(
          id: 'dinner',
          groupId: groupId,
          payerId: 'a',
          amount: share * 2,
          baseAmount: share * 2,
          description: 'Dinner',
          category: 'food',
          currency: 'EUR',
          notes: '',
          date: _date,
          createdAt: _date,
          updatedAt: _date,
          splits: [
            for (final who in ['a', 'b'])
              Split(
                id: 'split-$who',
                expenseId: 'dinner',
                userId: who,
                amount: share,
                isSettled: false,
                createdAt: _date,
              ),
          ],
        );

    test('offline, the splits are the newest the list brought', () async {
      remote.expenses = [dinner(800)];
      await repo.refreshGroup(groupId);
      remote.offline = true;

      final splits = await repo.loadExpenseSplits('dinner');

      expect(splits.map((s) => s.amount), [800, 800]);
    });

    test('taking the other version of an expense reads the balance again',
        () async {
      remote.expenses = [dinner(800)];
      await repo.refreshGroup(groupId);
      await repo.updateExpenseOfflineFirst(
          'dinner', const UpdateExpenseRequest(amount: 1800));
      remote.throwOnUpdate = fakeDioException(statusCode: 409, data: {
        'error': 'conflict',
        'current': dinner(1000).toJson(),
      });
      await repo.drainOutboxOnce();
      remote.summaryCalls.clear();

      await repo.resolveConflictAcceptServer((await db.getConflicts()).single);
      await pumpEventQueue();

      expect(remote.summaryCalls, [groupId]);
    });

    test('balances are re-fetched once a queued expense syncs', () async {
      await repo.createExpenseOfflineFirst(_req());
      await repo.drainOutboxOnce();

      expect(remote.summaryCalls, [groupId]);
      expect(await repo.getSummaryOnce(groupId), isNotNull);
    });
  });

  group('FinanceRepository offline recurring expenses —', () {
    RecurringExpense rule(String id, {bool active = true, DateTime? nextDue}) =>
        RecurringExpense(
          id: id,
          groupId: groupId,
          payerId: 'payer-1',
          amount: 5000,
          description: 'Rent $id',
          category: 'housing',
          currency: 'EUR',
          frequency: 'monthly',
          nextDue: nextDue ?? DateTime.utc(2026, 2, 1),
          isActive: active,
          createdAt: DateTime.utc(2026, 1, 1),
          splitMode: 'equal',
          splitInputs: const [RecurringSplitInput(userId: 'payer-1')],
        );

    CreateRecurringExpenseRequest createReq() => CreateRecurringExpenseRequest(
          groupId: groupId,
          payerId: 'payer-1',
          amount: 1500,
          description: 'Internet',
          currency: 'EUR',
          nextDue: DateTime.utc(2026, 2, 3),
          splitMode: 'equal',
          splitInputs: const [RecurringSplitInput(userId: 'payer-1')],
        );

    test('the list renders offline from the stored copy with queued changes',
        () async {
      remote.recurring = [rule('r1'), rule('r2')];
      await repo.loadRecurringExpenses(groupId); // online once
      remote.offline = true;

      await repo.updateRecurringExpenseOfflineFirst(
          groupId, 'r1', const UpdateRecurringExpenseRequest(isActive: false));
      await repo.deleteRecurringExpenseOfflineFirst(groupId, 'r2');
      final local = await repo.createRecurringExpenseOfflineFirst(createReq());

      final items = await repo.loadRecurringExpenses(groupId);

      expect(items.map((r) => r.id), ['r1', local.id]);
      expect(items.first.isActive, isFalse, reason: 'paused offline');
      expect(local.isLocal, isTrue);
    });

    // The server sends next_due as the household's midnight in UTC
    // (Berlin's 15 December is 2026-12-14T23:00:00Z). Under TZ=Europe/Berlin
    // the day itself slips; isUtc shows the same fault in any zone.
    test('offline, a rule and a queued new due day keep their days', () async {
      remote.recurring = [
        rule('r1', nextDue: DateTime(2026, 12, 15).toUtc()),
        rule('r2'),
      ];
      await repo.loadRecurringExpenses(groupId); // online once
      remote.offline = true;
      final newDay = DateTime(2026, 12, 20);
      final patch = UpdateRecurringExpenseRequest(nextDue: newDay);
      await repo.updateRecurringExpenseOfflineFirst(groupId, 'r2', patch);

      final byId = {
        for (final r in await repo.loadRecurringExpenses(groupId)) r.id: r
      };

      expect(DateUtils.dateOnly(byId['r1']!.nextDue), DateTime(2026, 12, 15));
      expect(byId['r1']!.nextDue.isUtc, isFalse);
      expect(DateUtils.dateOnly(byId['r2']!.nextDue), DateTime(2026, 12, 20));
      expect(byId['r2']!.nextDue.isUtc, isFalse);
    });

    test('a rule created offline syncs, and edits queued on it follow',
        () async {
      remote.offline = true;
      final local = await repo.createRecurringExpenseOfflineFirst(createReq());
      await repo.updateRecurringExpenseOfflineFirst(
          groupId, local.id, const UpdateRecurringExpenseRequest(amount: 1600));
      expect((await repo.loadRecurringExpenses(groupId)).single.amount, 1600,
          reason: 'shown with the queued edit even though never loaded online');

      remote.offline = false;
      await clearBackoff();
      await repo.drainOutboxOnce();

      expect(remote.recurringCreates.single.description, 'Internet');
      expect(remote.recurringUpdates.single.$1, 'server-rule-1',
          reason: 'the edit went to the server id, not the temp id');
      expect(await db.outboxCount(), 0);
      final stored = await repo.getRecurringExpensesOnce(groupId);
      expect(stored!.map((r) => r.id), ['server-rule-1']);
    });

    test('a bill paid on the 31st tells the server so', () async {
      await repo
          .createRecurringExpenseOfflineFirst(CreateRecurringExpenseRequest(
        groupId: groupId,
        payerId: 'payer-1',
        amount: 1500,
        description: 'Rent',
        currency: 'EUR',
        nextDue: DateTime(2026, 2, 28),
        anchorDay: 31,
        splitMode: 'equal',
        splitInputs: const [RecurringSplitInput(userId: 'payer-1')],
      ));
      await repo.drainOutboxOnce();

      expect(remote.recurringCreates.single.anchorDay, 31);
    });

    test('deleting a rule that never synced sends nothing', () async {
      final local = await repo.createRecurringExpenseOfflineFirst(createReq());
      await repo.deleteRecurringExpenseOfflineFirst(groupId, local.id);
      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0);
      expect(remote.recurringCreates, isEmpty);
      expect(remote.recurringDeletes, isEmpty);
    });

    test('an edit of a rule a housemate deleted is dropped, not failed',
        () async {
      remote.recurring = [rule('r1'), rule('r2')];
      await repo.loadRecurringExpenses(groupId);
      remote.updateRecurringNotFound = true;

      await repo.updateRecurringExpenseOfflineFirst(
          groupId, 'r1', const UpdateRecurringExpenseRequest(isActive: false));
      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0,
          reason: 'nothing left to retry or to show as failed');
      expect((await repo.getRecurringExpensesOnce(groupId))!.map((r) => r.id),
          ['r2']);
    });

    test('a queued delete drains, and "already gone" counts as done', () async {
      remote.recurring = [rule('r1')];
      await repo.loadRecurringExpenses(groupId);
      remote.deleteRecurringNotFound = true;

      await repo.deleteRecurringExpenseOfflineFirst(groupId, 'r1');
      await repo.drainOutboxOnce();

      expect(remote.recurringDeletes, ['r1']);
      expect(await db.outboxCount(), 0);
      expect(await repo.getRecurringExpensesOnce(groupId), isEmpty);
    });
  });

  group('FinanceRepository offline settlement cancel —', () {
    Settlement server(String id,
            {SettlementStatus status = SettlementStatus.pending}) =>
        Settlement(
          id: id,
          groupId: groupId,
          fromUserId: 'me',
          toUserId: 'them',
          amount: 2500,
          status: status,
          createdBy: 'me',
          createdAt: DateTime.utc(2026, 1, 1),
        );

    test('cancelling queues the DELETE and hides the row through refreshes',
        () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);

      await repo.cancelSettlementOfflineFirst(groupId, 's1');
      expect(await repo.getSettlementsOnce(groupId), isEmpty);

      // A refresh that lands before the drain must not bring it back.
      expect(await repo.loadSettlements(groupId), isEmpty);

      await repo.drainOutboxOnce();
      expect(remote.cancelledSettlements, ['s1']);
      expect(await db.outboxCount(), 0);
    });

    Future<SettlementStatus> cachedStatus() async =>
        (await repo.getSettlementsOnce(groupId)).single.status;

    test(
        'confirming shows before the server hears of it, and a refresh '
        'does not undo it', () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);

      await repo.respondToSettlementOfflineFirst(groupId, 's1', approve: true);
      expect(remote.respondCalls, isEmpty);
      expect(await cachedStatus(), SettlementStatus.confirmed);

      // The server still says pending until the answer is sent.
      await repo.loadSettlements(groupId);
      expect(await cachedStatus(), SettlementStatus.confirmed);

      await repo.drainOutboxOnce();
      expect(remote.respondCalls, ['confirm:s1']);
      expect(await db.outboxCount(), 0);
      expect(await cachedStatus(), SettlementStatus.confirmed);
    });

    test('a payment just confirmed is not suggested again', () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);
      await repo.respondToSettlementOfflineFirst(groupId, 's1', approve: true);

      // Confirmed here, but the balances on this device still show the debt.
      expect(
          (await repo.getSettlementsOnce(groupId)).single.coversDebt, isTrue);
      await repo.loadSettlements(groupId);
      expect(
          (await repo.getSettlementsOnce(groupId)).single.coversDebt, isTrue);

      // Sent, and the balances read again: a debt after this is a new one.
      await repo.drainOutboxOnce();
      expect(
          (await repo.getSettlementsOnce(groupId)).single.coversDebt, isFalse);
    });

    test('an answer made offline waits and goes out on the next drain',
        () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);
      remote.respondError = DioException(
        requestOptions: RequestOptions(path: '/offline'),
        type: DioExceptionType.connectionError,
      );

      await repo.respondToSettlementOfflineFirst(groupId, 's1', approve: false);
      await repo.drainOutboxOnce();
      expect(await cachedStatus(), SettlementStatus.declined);
      expect(await db.outboxCount(), 1);

      remote.respondError = null;
      await clearBackoff();
      await repo.drainOutboxOnce();
      expect(remote.respondCalls, ['decline:s1', 'decline:s1']);
      expect(await db.outboxCount(), 0);
    });

    test('answering a payment its sender cancelled drops it, not fails',
        () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);
      remote.respondError = fakeDioException(statusCode: 404);

      await repo.respondToSettlementOfflineFirst(groupId, 's1', approve: true);
      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0,
          reason: 'nothing left to retry or to show as failed');
      expect(await repo.getSettlementsOnce(groupId), isEmpty);
    });

    test(
        'an answer already given on another device is dropped and the '
        'payment shows as answered', () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);
      await repo.respondToSettlementOfflineFirst(groupId, 's1', approve: false);
      // The person's other phone confirmed it before this answer went out.
      remote.settlements = [server('s1', status: SettlementStatus.confirmed)];
      remote.respondError = fakeDioException(statusCode: 409);

      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0,
          reason: 'nothing left to retry or to show as failed');
      expect(await cachedStatus(), SettlementStatus.confirmed);
    });

    test(
        'a cancel the other person answered first is dropped and the answer '
        'shows', () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);
      await repo.cancelSettlementOfflineFirst(groupId, 's1');
      // They confirmed before the cancel went out.
      remote.settlements = [server('s1', status: SettlementStatus.confirmed)];
      remote.cancelError = fakeDioException(statusCode: 409);

      await repo.drainOutboxOnce();

      expect(await db.outboxCount(), 0,
          reason: 'nothing left to retry or to show as failed');
      expect(await cachedStatus(), SettlementStatus.confirmed);
    });

    test('a refused cancel does not hide the payment for good', () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);
      await repo.cancelSettlementOfflineFirst(groupId, 's1');
      remote.cancelError = fakeDioException(statusCode: 403);

      await repo.drainOutboxOnce();
      final op = (await db.getOutboxOpsByType('cancelSettlement')).single;
      expect(op.attemptCount, greaterThanOrEqualTo(kOutboxMaxAttempts));

      expect((await repo.loadSettlements(groupId)).map((s) => s.id), ['s1']);
    });

    test(
        'a refused answer puts the payment back and stays as a failed '
        'change to retry', () async {
      remote.settlements = [server('s1')];
      await repo.loadSettlements(groupId);
      // The server refuses the answer.
      remote.respondError = fakeDioException(statusCode: 403);

      await repo.respondToSettlementOfflineFirst(groupId, 's1', approve: true);
      await repo.drainOutboxOnce();

      expect(await cachedStatus(), SettlementStatus.pending);
      final op = (await db.getOutboxOpsByType('respondSettlement')).single;
      expect(op.attemptCount, greaterThanOrEqualTo(kOutboxMaxAttempts));
      expect(op.lastError, isNotNull);
      // A refresh does not lay the refused answer over the server's row.
      await repo.loadSettlements(groupId);
      expect(await cachedStatus(), SettlementStatus.pending);
    });
  });
}

DateTime get _date => DateTime.utc(2026, 1, 15);

/// [FakeFinanceService] with the reads and recurring/settlement writes the
/// offline paths use, and a switch that makes every call fail like a device
/// with no connection.
class _OfflineFinanceService extends FakeFinanceService {
  bool offline = false;
  List<Expense> expenses = [];
  List<RecurringExpense> recurring = [];
  bool deleteRecurringNotFound = false;
  bool updateRecurringNotFound = false;
  Future<void> Function()? onCreate;

  /// Runs once after the next [listExpenses] has read the server's rows and
  /// before its response arrives, like a write landing while a GET is in
  /// flight.
  Future<void> Function()? onList;

  final List<String> splitCalls = [];
  final List<String> summaryCalls = [];
  final List<CreateRecurringExpenseRequest> recurringCreates = [];
  final List<(String, UpdateRecurringExpenseRequest)> recurringUpdates = [];
  final List<String> recurringDeletes = [];
  final List<String> cancelledSettlements = [];
  Exception? cancelError;

  void _check() {
    if (offline) {
      throw DioException(
        requestOptions: RequestOptions(path: '/offline'),
        type: DioExceptionType.connectionError,
      );
    }
  }

  @override
  Future<Expense> createExpense(CreateExpenseRequest req,
      {String? idempotencyKey}) async {
    _check();
    final hook = onCreate;
    onCreate = null;
    if (hook != null) await hook();
    return super.createExpense(req, idempotencyKey: idempotencyKey);
  }

  @override
  Future<List<Expense>> listExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    _check();
    final snapshot = List<Expense>.of(expenses);
    final hook = onList;
    onList = null;
    if (hook != null) await hook();
    return snapshot;
  }

  @override
  Future<FinanceSummary> getFinanceSummary(String groupId) async {
    _check();
    summaryCalls.add(groupId);
    return const FinanceSummary(balances: [], reimbursements: []);
  }

  @override
  Future<List<Split>> listExpenseSplits(String expenseId) async {
    splitCalls.add(expenseId);
    _check();
    return const [];
  }

  @override
  Future<List<Settlement>> listSettlements(String groupId,
      {int limit = 50, int offset = 0}) async {
    _check();
    return super.listSettlements(groupId, limit: limit, offset: offset);
  }

  @override
  Future<void> cancelSettlement(String settlementId,
      {String? idempotencyKey}) async {
    _check();
    cancelledSettlements.add(settlementId);
    final error = cancelError;
    if (error != null) throw error;
  }

  @override
  Future<List<RecurringExpense>> listRecurringExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    _check();
    return recurring;
  }

  @override
  Future<RecurringExpense> createRecurringExpense(
      CreateRecurringExpenseRequest req,
      {String? idempotencyKey}) async {
    _check();
    recurringCreates.add(req);
    return RecurringExpense(
      id: 'server-rule-${recurringCreates.length}',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      description: req.description,
      category: req.category,
      currency: req.currency ?? 'EUR',
      frequency: req.frequency,
      nextDue: req.nextDue,
      isActive: req.isActive,
      createdAt: DateTime.utc(2026, 1, 1),
      splitMode: req.splitMode,
      splitInputs: req.splitInputs,
    );
  }

  @override
  Future<RecurringExpense> updateRecurringExpense(
      String id, UpdateRecurringExpenseRequest req,
      {String? idempotencyKey}) async {
    _check();
    recurringUpdates.add((id, req));
    if (updateRecurringNotFound) throw fakeDioException(statusCode: 404);
    return RecurringExpense(
      id: id,
      groupId: 'group-1',
      payerId: 'payer-1',
      amount: req.amount ?? 0,
      description: 'Internet',
      category: 'other',
      currency: 'EUR',
      frequency: 'monthly',
      nextDue: DateTime.utc(2026, 2, 3),
      isActive: req.isActive ?? true,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<void> deleteRecurringExpense(String id,
      {String? idempotencyKey}) async {
    _check();
    recurringDeletes.add(id);
    if (deleteRecurringNotFound) throw fakeDioException(statusCode: 404);
  }
}

// ---------------------------------------------------------------------------
// Local helper: a FakeFinanceService whose deleteExpense always throws.
// ---------------------------------------------------------------------------
class _ThrowingDeleteFinanceService extends FakeFinanceService {
  @override
  Future<void> deleteExpense(String id, {String? idempotencyKey}) async {
    throw fakeDioException(statusCode: 500);
  }
}
