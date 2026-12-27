import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;

import '../support/fakes.dart';

// Two tabs of a browser share the queue, so both may send the same change.
// One gets its answer, goes on, and sends the next edit of the same thing;
// the other's answer to the first arrives after that. Written down, it put
// the older words back in both tabs, and nothing read the thing again.

final _day = DateTime.utc(2026, 12, 20);

/// Answers a key it has seen with what it said the first time, as the server
/// does, and holds back the first answer to a change while [slow] is set.
class _Answers {
  Completer<void>? slow;
  final Map<String?, Object> _given = {};

  Future<T> of<T extends Object>(String? key, T Function() change) async {
    final answer = _given[key] ??= change();
    final wait = slow;
    slow = null;
    await wait?.future;
    return answer as T;
  }
}

class _Money extends FakeFinanceService {
  _Money(this.answers);

  final _Answers answers;
  var rule = RecurringExpense(
    id: 'rule-1',
    groupId: 'g1',
    payerId: 'me',
    amount: 1000,
    description: 'Rent v1',
    category: 'rent',
    currency: 'EUR',
    frequency: 'monthly',
    nextDue: _day,
    isActive: true,
    createdAt: _day,
  );

  @override
  Future<List<RecurringExpense>> listRecurringExpenses(String groupId,
          {int limit = 50, int offset = 0}) async =>
      [rule];

  @override
  Future<RecurringExpense> updateRecurringExpense(
          String id, UpdateRecurringExpenseRequest req,
          {String? idempotencyKey}) =>
      answers.of(
          idempotencyKey,
          () => rule = RecurringExpense.fromJson(
              {...rule.toJson(), 'description': req.description}));

  @override
  Future<Expense> updateExpense(String id, UpdateExpenseRequest req,
          {String? idempotencyKey}) =>
      answers.of(idempotencyKey, () => _expense(req.description!));

  @override
  Future<FinanceSummary> getFinanceSummary(String groupId) async =>
      throw Exception('not asked here');
}

/// Every edit in the same second, as quick ones are.
Expense _expense(String description) => Expense(
      id: 'expense-1',
      groupId: 'g1',
      payerId: 'me',
      amount: 1000,
      baseAmount: 1000,
      fxRate: 1,
      description: description,
      category: 'other',
      currency: 'EUR',
      notes: '',
      date: _day,
      createdAt: _day,
      updatedAt: _day,
    );

class _Chores implements ChoreService {
  _Chores(this.answers);

  final _Answers answers;
  var step = _step(false);

  static ChoreSubtask _step(bool completed) => ChoreSubtask(
        id: 'step-1',
        choreId: 'chore-1',
        title: 'Mop',
        completed: completed,
      );

  @override
  Future<List<CurrentChore>> listCurrentChores(String groupId,
          {int limit = 100, int offset = 0, int dueSoonDays = 7}) async =>
      [
        CurrentChore(
          chore: Chore(
            id: 'chore-1',
            groupId: groupId,
            name: 'Bathroom',
            rotationType: 'none',
            frequency: 'weekly',
            isActive: true,
            createdAt: _day,
            updatedAt: _day,
          ),
          dueStatus: 'due_today',
          assignedToMe: false,
          subtasks: [step],
        ),
      ];

  @override
  Future<ChoreSubtask> updateSubtask(String subtaskId,
          {String? title,
          bool? completed,
          int? position,
          String? assignmentId,
          DateTime? tickedAt,
          String? idempotencyKey}) =>
      answers.of(idempotencyKey, () => step = _step(completed!));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw Exception('not asked here');
}

void main() {
  late AppDatabase db;
  late _Answers answers;

  setUp(() {
    AppDatabase.tabsShareDatabase = true;
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    answers = _Answers();
  });

  tearDown(() async {
    AppDatabase.tabsShareDatabase = false;
    await db.close();
  });

  /// [edit] made and sent by both tabs, the answer to [slow] held back until
  /// the other has also sent [next].
  Future<void> cross({
    required Future<void> Function() edit,
    required Future<void> Function() next,
    required Future<void> Function() slow,
    required Future<void> Function() quick,
  }) async {
    await edit();
    final late = answers.slow = Completer<void>();
    final waiting = slow();
    while (answers.slow != null) {
      await Future<void>.delayed(Duration.zero);
    }
    await quick();
    await next();
    await quick();
    expect(await db.select(db.outboxOps).get(), isEmpty);
    late.complete();
    await waiting;
  }

  test('a repeating expense keeps its newest words', () async {
    final server = _Money(answers);
    final one = FinanceRepository(db: db, remote: server, autoSync: false);
    final two = FinanceRepository(db: db, remote: server, autoSync: false);
    await one.loadRecurringExpenses('g1');
    Future<void> say(String words) => two.updateRecurringExpenseOfflineFirst(
        'g1', 'rule-1', UpdateRecurringExpenseRequest(description: words));

    await cross(
      edit: () => say('Rent v2'),
      next: () => say('Rent v3'),
      slow: one.drainOutboxOnce,
      quick: two.drainOutboxOnce,
    );

    expect(server.rule.description, 'Rent v3');
    expect((await one.getRecurringExpensesOnce('g1'))!.single.description,
        'Rent v3');
  });

  test('an expense keeps its newest words', () async {
    final server = _Money(answers);
    final one = FinanceRepository(db: db, remote: server, autoSync: false);
    final two = FinanceRepository(db: db, remote: server, autoSync: false);
    await db.into(db.expensesTable).insert(ExpensesTableCompanion.insert(
          id: 'expense-1',
          groupId: 'g1',
          payerId: 'me',
          amount: 1000,
          description: 'Food v1',
          category: 'other',
          currency: 'EUR',
          notes: '',
          date: _day,
          createdAt: _day,
        ));
    Future<void> say(String words) => two.updateExpenseOfflineFirst(
        'expense-1', UpdateExpenseRequest(description: words));

    await cross(
      edit: () => say('Food v2'),
      next: () => say('Food v3'),
      slow: one.drainOutboxOnce,
      quick: two.drainOutboxOnce,
    );

    expect((await db.select(db.expensesTable).get()).single.description,
        'Food v3');
  });

  test('a step of a chore stays as it was last ticked', () async {
    final server = _Chores(answers);
    final one = ChoreRepository(db: db, remote: server, onLocalWrite: () {});
    final two = ChoreRepository(db: db, remote: server, onLocalWrite: () {});
    await one.refreshCurrentChores('g1');
    Future<CurrentChore> shown() async =>
        (await one.getCachedChore('g1', 'chore-1'))!;
    final chore = (await shown()).chore;

    await cross(
      edit: () => two.tickSubtaskOfflineFirst(chore, 'step-1', true),
      next: () => two.tickSubtaskOfflineFirst(chore, 'step-1', false),
      slow: one.drainOutboxOnce,
      quick: two.drainOutboxOnce,
    );

    expect(server.step.completed, isFalse);
    expect((await shown()).subtasks!.single.completed, isFalse);
  });
}
