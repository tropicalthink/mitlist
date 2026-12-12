import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/group_models.dart';

import 'support/chores_harness.dart';

// D-62: a temporary member's last day is said quietly on the Chores tab.
void main() {
  final h = ChoresHarness();
  final chores = [houseChore('c1', 'Clean the bathroom', assignee: aylinId)];
  final today = DateUtils.dateOnly(DateTime.now());

  testWidgets('a housemate leaving soon is said with the day', (tester) async {
    final last = today.add(const Duration(days: 3));
    await h.pump(tester, chores: chores, load: const [], moreMembers: [
      GroupMemberProfile(
          userId: 'lea',
          displayName: 'Lea Brandt',
          role: 'member',
          leavesOn: last),
    ]);
    expect(
      find.text(
          h.l10n.memberStaySet('Lea', DateFormat.MMMd('en').format(last))),
      findsOneWidget,
    );
  });

  testWidgets('a last day weeks away is not mentioned yet', (tester) async {
    await h.pump(tester, chores: chores, load: const [], moreMembers: [
      GroupMemberProfile(
          userId: 'lea',
          displayName: 'Lea Brandt',
          role: 'member',
          leavesOn: today.add(const Duration(days: 40))),
    ]);
    expect(find.textContaining('leaves on'), findsNothing);
  });
}
