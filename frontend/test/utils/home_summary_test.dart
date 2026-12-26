import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/utils/home_summary.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = 'user-1';
final _now = DateTime(2026, 3, 10, 12);

CurrentChore _chore(
  String id, {
  required DateTime? due,
  bool mine = true,
  String status = 'pending',
  bool active = true,
}) =>
    CurrentChore(
      chore: Chore(
        id: id,
        groupId: _groupId,
        name: 'Chore $id',
        description: null,
        rotationType: 'none',
        frequency: 'weekly',
        isActive: active,
        createdAt: _now,
        updatedAt: _now,
      ),
      pendingAssignment: ChoreAssignment(
        id: 'a-$id',
        choreId: id,
        userId: mine ? _me : 'user-2',
        dueDate: due,
        status: status,
        assignedAt: _now,
        completedAt: null,
      ),
      dueStatus: 'due',
      assignedToMe: mine,
    );

BalanceEntry _balance(String userId, int total) => BalanceEntry(
      userId: userId,
      displayName: userId,
      paid: total > 0 ? total : 0,
      owed: total < 0 ? -total : 0,
      total: total,
    );

ReimbursementSuggestion _owe(String from, String to, int amount) =>
    ReimbursementSuggestion(
      fromUserId: from,
      fromDisplayName: from,
      toUserId: to,
      toDisplayName: to,
      amount: amount,
    );

ItemList _list(String id, {bool archived = false}) => ItemList(
      id: id,
      groupId: _groupId,
      name: 'List $id',
      type: 'shopping',
      isArchived: archived,
      createdAt: _now,
      updatedAt: _now,
    );

void main() {
  // On the night clocks go back (25 October 2026 in Europe) the day has 25
  // hours: "tomorrow" is the next midnight, not 24 hours after this one. Run
  // under TZ=Europe/Amsterdam to cover it; in UTC every day is 24 hours.
  test('a chore due late on a 25-hour day is still due today', () {
    final now = DateTime(2026, 10, 25, 12);
    final lateTonight = DateTime(2026, 10, 25, 23, 30);
    final result = choresOnMe([_chore('late', due: lateTonight)], now);
    expect(result.dueToday.map((c) => c.chore.id), ['late']);
  });

  group('choresOnMe', () {
    test('splits the caller\'s chores into overdue (oldest first) and today',
        () {
      final result = choresOnMe([
        _chore('late', due: _now.subtract(const Duration(days: 1))),
        _chore('later', due: _now.subtract(const Duration(days: 4))),
        _chore('today', due: DateTime(2026, 3, 10, 18)),
        _chore('tomorrow', due: DateTime(2026, 3, 11, 9)),
        _chore('theirs', due: _now, mine: false),
        _chore('done', due: _now, status: 'completed'),
        _chore('undated', due: null),
      ], _now);

      expect(result.overdue.map((c) => c.chore.id), ['later', 'late']);
      expect(result.dueToday.map((c) => c.chore.id), ['today']);
    });

    // A paused chore is off the Chores tab, so Needs you, the nav badge and
    // the board's chore row (all counted here) leave it out too.
    test('leaves paused chores out', () {
      final result = choresOnMe([
        _chore('paused late',
            due: _now.subtract(const Duration(days: 2)), active: false),
        _chore('paused today', due: DateTime(2026, 3, 10, 18), active: false),
        _chore('today', due: DateTime(2026, 3, 10, 18)),
      ], _now);

      expect(result.overdue, isEmpty);
      expect(result.dueToday.map((c) => c.chore.id), ['today']);
    });
  });

  group('myBalance', () {
    test('is the caller\'s own entry, not the household sum', () {
      final summary = FinanceSummary(
        balances: [_balance(_me, -1250), _balance('user-2', 1250)],
        reimbursements: const [],
      );
      expect(myBalance(summary, _me), (cents: -1250, hasExpenses: true));
    });

    test('tells "nothing recorded" from "square"', () {
      expect(
        myBalance(
          const FinanceSummary(balances: [], reimbursements: []),
          _me,
        ),
        (cents: 0, hasExpenses: false),
      );
      expect(
        myBalance(
          FinanceSummary(balances: [_balance('user-2', 0)], reimbursements: []),
          _me,
        ),
        (cents: 0, hasExpenses: true),
      );
    });
  });

  group('largestDebt', () {
    final summary = FinanceSummary(
      balances: const [],
      reimbursements: [
        _owe(_me, 'sam', 500),
        _owe(_me, 'alex', 1200),
        _owe('sam', 'alex', 9000),
      ],
    );

    test('is the biggest payment the caller makes', () {
      expect(largestDebt(summary, const [], _me)?.toUserId, 'alex');
    });

    test('skips a pair already waiting for confirmation', () {
      final pending = Settlement(
        id: 's-1',
        groupId: _groupId,
        fromUserId: _me,
        toUserId: 'alex',
        amount: 1200,
        status: SettlementStatus.pending,
        createdBy: _me,
        createdAt: _now,
      );
      expect(largestDebt(summary, [pending], _me)?.toUserId, 'sam');
    });

    test('is null for a caller who owes nothing', () {
      expect(largestDebt(summary, const [], 'alex'), isNull);
      expect(largestDebt(summary, const [], null), isNull);
    });
  });

  group('openListItems', () {
    test('sums open items over active lists', () {
      final result = openListItems(
        [_list('a'), _list('b'), _list('gone', archived: true), _list('c')],
        {
          'a': (open: 2, total: 5, touched: null),
          'b': (open: 7, total: 7, touched: null),
          'gone': (open: 40, total: 40, touched: null),
        },
      );
      expect(result.open, 9);
      expect(result.total, 12);
    });

    test('the list in use is the one last touched, not the fullest', () {
      final result = openListItems(
        [_list('party'), _list('groceries'), _list('done')],
        {
          'party': (open: 112, total: 150, touched: DateTime.utc(2030, 3, 1)),
          'groceries': (open: 6, total: 40, touched: DateTime.utc(2030, 6, 1)),
          // Everything ticked: nothing left to open it for.
          'done': (open: 0, total: 9, touched: DateTime.utc(2030, 6, 2)),
        },
      );
      expect(result.inUse?.id, 'groceries');
      expect(result.inUseOpen, 6);
    });

    test('no list is in use when everything is ticked off', () {
      final result = openListItems(
          [_list('a')], {'a': (open: 0, total: 3, touched: null)});
      expect(result.inUse, isNull);
      expect(result.total, 3);
    });
  });

  group('remindersLaterToday', () {
    PinwallPost post(String id, DateTime? remindAt) => PinwallPost(
          id: id,
          groupId: _groupId,
          userId: _me,
          content: id,
          createdAt: _now,
          remindAt: remindAt,
        );

    test('keeps today\'s upcoming reminders, soonest first', () {
      final result = remindersLaterToday([
        post('past', DateTime(2026, 3, 10, 9)),
        post('evening', DateTime(2026, 3, 10, 19)),
        post('afternoon', DateTime(2026, 3, 10, 15)),
        post('tomorrow', DateTime(2026, 3, 11, 8)),
        post('none', null),
      ], _now);
      expect(result.map((p) => p.id), ['afternoon', 'evening']);
    });
  });
}
