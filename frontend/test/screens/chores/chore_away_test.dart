import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/chore_models.dart';

import 'support/chores_harness.dart';

// 064 part 2: who is away is said on the tab.
void main() {
  final h = ChoresHarness();
  final chores = [houseChore('c1', 'Clean the bathroom', assignee: aylinId)];
  final today = DateUtils.dateOnly(DateTime.now());

  testWidgets('a housemate away is said quietly, with when they are back',
      (tester) async {
    final back = today.add(const Duration(days: 9));
    await h.pump(tester, chores: chores, away: [
      MemberAway(userId: aylinId, startsOn: today, endsOn: back),
    ]);
    expect(
      find.text(
          h.l10n.choreAwayOne('Aylin', DateFormat.MMMd('en').format(back))),
      findsOneWidget,
    );
  });

  testWidgets('several away are named in one line', (tester) async {
    await h.pump(tester, chores: chores, away: [
      MemberAway(
          userId: aylinId,
          startsOn: today,
          endsOn: today.add(const Duration(days: 3))),
      MemberAway(
          userId: theoId,
          startsOn: today.subtract(const Duration(days: 2)),
          endsOn: today),
    ]);
    expect(find.text(h.l10n.choreAwayMany('Aylin, Theo')), findsOneWidget);
  });

  testWidgets('a housemate\'s trip that has not started is not said',
      (tester) async {
    await h.pump(tester, chores: chores, away: [
      MemberAway(
          userId: aylinId,
          startsOn: today.add(const Duration(days: 5)),
          endsOn: today.add(const Duration(days: 9))),
    ]);
    expect(find.textContaining('Aylin is away'), findsNothing);
  });

  testWidgets('"I\'m away" is offered only by a server with away mode',
      (tester) async {
    await h.pump(tester, chores: chores, away: const []);
    await tester.tap(find.byTooltip(h.l10n.commonOptions));
    await h.settle(tester);
    expect(find.text(h.l10n.choreAwayMenu), findsOneWidget);
  });

  testWidgets('an older server, without away mode, gets no "I\'m away"',
      (tester) async {
    await h.pump(
      tester,
      chores: chores,
    );
    final options = find.byTooltip(h.l10n.commonOptions);
    if (options.evaluate().isNotEmpty) await tester.tap(options);
    await h.settle(tester);
    expect(find.text(h.l10n.choreAwayMenu), findsNothing);
  });
}
