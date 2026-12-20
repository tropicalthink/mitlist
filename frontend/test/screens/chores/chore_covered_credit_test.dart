import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';

import 'support/chores_harness.dart';

// 064 T2: a turn a housemate did for someone is credited to whoever did it.
void main() {
  final h = ChoresHarness();

  ChoreAssignment doneTurn(String owner, {String? by}) {
    final at = DateTime.now().subtract(const Duration(hours: 2));
    return ChoreAssignment(
      id: 'done-1',
      choreId: 'c1',
      userId: owner,
      status: 'completed',
      dueDate: at,
      assignedAt: at.subtract(const Duration(days: 7)),
      completedAt: at,
      completedBy: by,
    );
  }

  Future<void> openLedger(WidgetTester tester) async {
    await tester.tap(find.textContaining(h.l10n.choreDoneRecently));
    await h.settle(tester);
  }

  testWidgets('Done recently names who did it, and whose turn it was',
      (tester) async {
    await h.pump(tester, chores: [
      houseChore('c1', 'Clean the bathroom',
          assignee: theoId, last: doneTurn(aylinId, by: theoId)),
    ]);
    await openLedger(tester);

    expect(
      find.textContaining(RegExp(r'^Theo Laurent · ' 'for Aylin · ')),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp(r'^Aylin Demir · ')), findsNothing);
  });

  testWidgets('a turn done by its own person reads as before', (tester) async {
    await h.pump(tester, chores: [
      houseChore('c1', 'Clean the bathroom',
          assignee: theoId, last: doneTurn(aylinId, by: aylinId)),
    ]);
    await openLedger(tester);

    expect(find.textContaining(RegExp(r'^Aylin Demir · ')), findsOneWidget);
    expect(find.textContaining('for '), findsNothing);
  });

  testWidgets('an older server that does not say who did it credits the turn',
      (tester) async {
    await h.pump(tester, chores: [
      houseChore('c1', 'Clean the bathroom',
          assignee: theoId, last: doneTurn(aylinId)),
    ]);
    await openLedger(tester);

    expect(find.textContaining(RegExp(r'^Aylin Demir · ')), findsOneWidget);
  });

  testWidgets('ticking a housemate\'s turn says you covered for them',
      (tester) async {
    await h.pump(tester, chores: [
      houseChore('c1', 'Clean the bathroom', assignee: aylinId),
    ]);

    await tester
        .tap(find.bySemanticsLabel(h.l10n.choreMarkDone('Clean the bathroom')));
    await h.settle(tester);
    // The stamp, the next turn, then the row settles into the ledger.
    await tester.pump(const Duration(seconds: 3));
    await h.settle(tester);
    await openLedger(tester);

    expect(
      find.textContaining(RegExp('^${h.l10n.choreLedgerYou} · for Aylin · ')),
      findsOneWidget,
    );
  });
}
