import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';

import 'support/chores_harness.dart';

// 064 part 2: the split counts effort, and who is away is said on the tab.
void main() {
  final h = ChoresHarness();
  final chores = [houseChore('c1', 'Clean the bathroom', assignee: aylinId)];
  final today = DateUtils.dateOnly(DateTime.now());

  testWidgets('the split reads in effort points, busiest first',
      (tester) async {
    await h.pump(tester, chores: chores, load: const [
      ChoreLoadEntry(userId: theoId, completedCount: 6, points: 9),
      ChoreLoadEntry(userId: aylinId, completedCount: 5, points: 14),
    ]);
    expect(find.text(h.l10n.choreSplitLinePoints('Aylin 14 · Theo 9')),
        findsOneWidget);
  });

  testWidgets('the full split shows points and chores', (tester) async {
    await h.pump(tester, chores: chores, load: const [
      ChoreLoadEntry(userId: aylinId, completedCount: 5, points: 14),
      ChoreLoadEntry(userId: theoId, completedCount: 6, points: 9),
    ]);
    final line = find.text(h.l10n.choreSplitLinePoints('Aylin 14 · Theo 9'));
    await tester.ensureVisible(line);
    await tester.tap(line);
    await h.settle(tester);

    expect(find.text(h.l10n.choreLoadPointsExplained), findsOneWidget);
    expect(
      find.textContaining(
          '${h.l10n.choreLoadPoints(14)} · ${h.l10n.choreLoadChores(5)}'),
      findsOneWidget,
    );
  });

  testWidgets('an older server, counting chores only, keeps the old line',
      (tester) async {
    await h.pump(tester, chores: chores, load: const [
      ChoreLoadEntry(userId: aylinId, completedCount: 6),
      ChoreLoadEntry(userId: theoId, completedCount: 3),
    ]);
    expect(
        find.text(h.l10n.choreSplitLine('Aylin 6 · Theo 3')), findsOneWidget);
  });

  // D-55: a big house names a few and counts the rest.
  testWidgets('in a big house the line names three, then how many more',
      (tester) async {
    final more = [
      for (var i = 0; i < 40; i++)
        GroupMemberProfile(
          userId: 'member-$i',
          displayName: 'Mate$i Person',
          role: 'member',
        ),
    ];
    await h.pump(tester, chores: chores, moreMembers: more, load: [
      for (var i = 0; i < 40; i++)
        ChoreLoadEntry(userId: 'member-$i', completedCount: 1, points: 40 - i),
    ]);
    expect(
      find.text(h.l10n.choreSplitLinePoints(
          'Mate0 40 · Mate1 39 · Mate2 38 · ${h.l10n.choreMorePeople(37)}')),
      findsOneWidget,
    );
  });

  testWidgets('a housemate away is said quietly, with when they are back',
      (tester) async {
    final back = today.add(const Duration(days: 9));
    await h.pump(tester, chores: chores, load: const [], away: [
      MemberAway(userId: aylinId, startsOn: today, endsOn: back),
    ]);
    expect(
      find.text(
          h.l10n.choreAwayOne('Aylin', DateFormat.MMMd('en').format(back))),
      findsOneWidget,
    );
  });

  testWidgets('several away are named in one line', (tester) async {
    await h.pump(tester, chores: chores, load: const [], away: [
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
    await h.pump(tester, chores: chores, load: const [], away: [
      MemberAway(
          userId: aylinId,
          startsOn: today.add(const Duration(days: 5)),
          endsOn: today.add(const Duration(days: 9))),
    ]);
    expect(find.textContaining('Aylin is away'), findsNothing);
  });

  testWidgets('"I\'m away" is offered only by a server with away mode',
      (tester) async {
    await h.pump(tester, chores: chores, load: const [], away: const []);
    await tester.tap(find.byTooltip(h.l10n.commonOptions));
    await h.settle(tester);
    expect(find.text(h.l10n.choreAwayMenu), findsOneWidget);
  });

  testWidgets('an older server, without away mode, gets no "I\'m away"',
      (tester) async {
    await h.pump(tester, chores: chores, load: const []);
    await tester.tap(find.byTooltip(h.l10n.commonOptions));
    await h.settle(tester);
    expect(find.text(h.l10n.choreHowItSplits), findsOneWidget);
    expect(find.text(h.l10n.choreAwayMenu), findsNothing);
  });
}
