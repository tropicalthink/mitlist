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
/// does not count them yet, so neither does the sum. [countedExpenses] and
/// [countedSettlements] are, by id, what the summary still counts in place
/// of this device's unsynced edits, deletes and payment answers: those count
/// as the server has them, and the change is a waiting line of its own. At
/// most [maxLines] lines are listed one by one; older ones join the earlier
/// line.
BalanceExplanation explainBalance({
  required String userId,
  required int balance,
  required List<Expense> expenses,
  required List<Settlement> settlements,
  Set<String> waitingExpenseIds = const {},
  Map<String, Expense> countedExpenses = const {},
  Map<String, Settlement> countedSettlements = const {},
  int maxLines = 60,
}) {
  final waiting = <BalanceLine>[];
  final counted = <BalanceLine>[];

  BalanceLine? expenseLine(Expense e, {int? effect, bool waiting = false}) {
    final net = effect ?? e.netFor(userId);
    if (net == null || net == 0) return null;
    return BalanceLine(
      kind: BalanceLineKind.expense,
      effect: net,
      title: e.description,
      otherUserId: e.payerId,
      date: e.date,
      waiting: waiting,
    );
  }

  void add(BalanceLine? line) {
    if (line != null) (line.waiting ? waiting : counted).add(line);
  }

  final listed = <String>{};
  for (final e in expenses) {
    listed.add(e.id);
    final before = countedExpenses[e.id];
    final now = e.netFor(userId);
    final then = before?.netFor(userId);
    if (before == null || now == null || then == null) {
      add(expenseLine(e, waiting: waitingExpenseIds.contains(e.id)));
      continue;
    }
    add(expenseLine(before));
    add(expenseLine(e, effect: now - then, waiting: true));
  }
  // Deleted here, still counted there until the delete syncs.
  for (final before in countedExpenses.values) {
    if (listed.contains(before.id)) continue;
    final then = before.netFor(userId);
    if (then == null) continue;
    add(expenseLine(before));
    add(expenseLine(before, effect: -then, waiting: true));
  }

  BalanceLine? paymentLine(Settlement s, {int? effect, bool waiting = false}) {
    final confirmed = s.status == SettlementStatus.confirmed;
    if (s.fromUserId == userId) {
      final e = effect ?? (confirmed ? s.amount : 0);
      if (e == 0) return null;
      return BalanceLine(
        kind: BalanceLineKind.paid,
        effect: e,
        otherUserId: s.toUserId,
        date: s.respondedAt ?? s.createdAt,
        waiting: waiting,
      );
    } else if (s.toUserId == userId) {
      final e = effect ?? (confirmed ? -s.amount : 0);
      if (e == 0) return null;
      return BalanceLine(
        kind: BalanceLineKind.received,
        effect: e,
        otherUserId: s.fromUserId,
        date: s.respondedAt ?? s.createdAt,
        waiting: waiting,
      );
    }
    return null;
  }

  int paymentEffect(Settlement s) => paymentLine(s)?.effect ?? 0;

  for (final s in settlements) {
    final before = countedSettlements[s.id];
    if (before == null) {
      add(paymentLine(s));
      continue;
    }
    add(paymentLine(before));
    final change = paymentEffect(s) - paymentEffect(before);
    if (change != 0) add(paymentLine(s, effect: change, waiting: true));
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
