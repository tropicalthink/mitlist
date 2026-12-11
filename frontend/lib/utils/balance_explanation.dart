import '../models/finance_models.dart';

/// One line of "how my balance adds up": something that moved it, and by
/// how much, in the household currency's minor units (positive: it raised
/// what the household owes this person).
enum BalanceLineKind { expense, paid, received, earlier }

class BalanceLine {
  const BalanceLine({
    required this.kind,
    required this.effect,
    this.title = '',
    this.otherUserId,
    this.date,
    this.waiting = false,
  });

  final BalanceLineKind kind;
  final int effect;

  /// The expense's description; empty for payments and [BalanceLineKind.earlier].
  final String title;

  /// Who paid the expense, or the other person in a payment.
  final String? otherUserId;
  final DateTime? date;

  /// Only on this device so far: shown, not yet part of the balance.
  final bool waiting;
}

class BalanceExplanation {
  const BalanceExplanation({required this.balance, required this.lines});

  /// The balance being explained, as the household's summary states it.
  final int balance;

  /// Newest first. The lines that are not [BalanceLine.waiting] add up to
  /// [balance] exactly: what the device does not hold in detail is one
  /// [BalanceLineKind.earlier] line.
  final List<BalanceLine> lines;
}

/// Explains [balance], [userId]'s balance in the household, with the
/// balance's own math: an expense moves it by what that person paid minus
/// their split ([Expense.netFor]); a confirmed payment they made raises it,
/// one they received lowers it; pending and declined payments do not count.
///
/// [waitingExpenseIds] are expenses still only on this device: the summary
/// does not count them yet, so neither does the sum. At most [maxLines]
/// lines are listed one by one; older ones join the earlier line.
BalanceExplanation explainBalance({
  required String userId,
  required int balance,
  required List<Expense> expenses,
  required List<Settlement> settlements,
  Set<String> waitingExpenseIds = const {},
  int maxLines = 60,
}) {
  final waiting = <BalanceLine>[];
  final counted = <BalanceLine>[];
  for (final e in expenses) {
    final net = e.netFor(userId);
    if (net == null || net == 0) continue;
    final line = BalanceLine(
      kind: BalanceLineKind.expense,
      effect: net,
      title: e.description,
      otherUserId: e.payerId,
      date: e.date,
      waiting: waitingExpenseIds.contains(e.id),
    );
    (line.waiting ? waiting : counted).add(line);
  }
  for (final s in settlements) {
    if (s.status != SettlementStatus.confirmed) continue;
    if (s.fromUserId == userId) {
      counted.add(BalanceLine(
        kind: BalanceLineKind.paid,
        effect: s.amount,
        otherUserId: s.toUserId,
        date: s.respondedAt ?? s.createdAt,
      ));
    } else if (s.toUserId == userId) {
      counted.add(BalanceLine(
        kind: BalanceLineKind.received,
        effect: -s.amount,
        otherUserId: s.fromUserId,
        date: s.respondedAt ?? s.createdAt,
      ));
    }
  }
  int newestFirst(BalanceLine a, BalanceLine b) => b.date!.compareTo(a.date!);
  waiting.sort(newestFirst);
  counted.sort(newestFirst);

  final shown = counted.take(maxLines).toList();
  final shownSum = shown.fold<int>(0, (sum, l) => sum + l.effect);
  final earlier = balance - shownSum;
  return BalanceExplanation(balance: balance, lines: [
    ...waiting,
    ...shown,
    if (earlier != 0)
      BalanceLine(kind: BalanceLineKind.earlier, effect: earlier),
  ]);
}
