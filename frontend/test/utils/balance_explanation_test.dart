import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/utils/balance_explanation.dart';

void main() {
  Split split(String user, int amount) => Split(
        id: 's-$user',
        expenseId: 'e',
        userId: user,
        amount: amount,
        isSettled: false,
        createdAt: DateTime.utc(2026, 1, 1),
      );

  Expense expense(String id, String payer, int amount, Map<String, int> owed,
          DateTime date) =>
      Expense(
        id: id,
        groupId: 'g',
        payerId: payer,
        amount: amount,
        baseAmount: amount,
        fxRate: 1,
        description: id,
        category: 'other',
        currency: 'EUR',
        notes: '',
        date: date,
        createdAt: date,
        splits: [for (final e in owed.entries) split(e.key, e.value)],
      );

  Settlement payment(String from, String to, int amount,
          SettlementStatus status, DateTime at) =>
      Settlement(
        id: 'p-$from-$to-$amount',
        groupId: 'g',
        fromUserId: from,
        toUserId: to,
        amount: amount,
        status: status,
        createdBy: from,
        createdAt: at,
      );

  int sumCounted(BalanceExplanation x) =>
      x.lines.where((l) => !l.waiting).fold(0, (sum, l) => sum + l.effect);

  test('every expense and confirmed payment, newest first, adding up', () {
    // Sam paid 30 for dinner split three ways; I paid 12 for bread split
    // with Sam; I paid Ana 5 and she confirmed. My balance: -10 + 6 + 5 = 1.
    final x = explainBalance(
      userId: 'me',
      balance: 100,
      expenses: [
        expense('Dinner', 'sam', 3000, {'me': 1000, 'sam': 1000, 'ana': 1000},
            DateTime(2026, 3, 2)),
        expense(
            'Bread', 'me', 1200, {'me': 600, 'sam': 600}, DateTime(2026, 3, 1)),
      ],
      settlements: [
        payment(
            'me', 'ana', 500, SettlementStatus.confirmed, DateTime(2026, 3, 3)),
        payment(
            'me', 'sam', 999, SettlementStatus.pending, DateTime(2026, 3, 4)),
        payment(
            'sam', 'me', 999, SettlementStatus.declined, DateTime(2026, 3, 4)),
      ],
    );

    expect(x.lines.map((l) => (l.kind, l.effect)), [
      (BalanceLineKind.paid, 500),
      (BalanceLineKind.expense, -1000),
      (BalanceLineKind.expense, 600),
    ]);
    expect(x.lines[1].otherUserId, 'sam');
    expect(sumCounted(x), 100);
  });

  test('what the device does not hold is one earlier line', () {
    final x = explainBalance(
      userId: 'me',
      balance: -2500,
      expenses: [
        expense('Rent', 'sam', 2000, {'me': 1000, 'sam': 1000},
            DateTime(2026, 3, 1)),
      ],
      settlements: const [],
    );

    expect(x.lines.last.kind, BalanceLineKind.earlier);
    expect(x.lines.last.effect, -1500);
    expect(sumCounted(x), -2500);
  });

  test('an expense only on this device is shown but not counted', () {
    final x = explainBalance(
      userId: 'me',
      balance: 0,
      expenses: [
        expense('Pizza', 'sam', 2000, {'me': 1000, 'sam': 1000},
            DateTime(2026, 3, 5)),
      ],
      settlements: const [],
      waitingExpenseIds: {'Pizza'},
    );

    expect(x.lines.single.waiting, isTrue);
    expect(sumCounted(x), 0);
  });

  test('expenses that leave me even, or do not name me, are left out', () {
    final x = explainBalance(
      userId: 'me',
      balance: 0,
      expenses: [
        expense('Solo', 'me', 800, {'me': 800}, DateTime(2026, 3, 1)),
        expense('Theirs', 'sam', 800, {'sam': 400, 'ana': 400},
            DateTime(2026, 3, 1)),
      ],
      settlements: const [],
    );

    expect(x.lines, isEmpty);
  });

  test('past the line limit the oldest join the earlier line', () {
    final x = explainBalance(
      userId: 'me',
      balance: -300,
      maxLines: 2,
      expenses: [
        for (var d = 1; d <= 3; d++)
          expense(
              'E$d', 'sam', 200, {'me': 100, 'sam': 100}, DateTime(2026, 3, d)),
      ],
      settlements: const [],
    );

    expect(x.lines.map((l) => l.title), ['E3', 'E2', '']);
    expect(x.lines.last.effect, -100);
    expect(sumCounted(x), -300);
  });
}
