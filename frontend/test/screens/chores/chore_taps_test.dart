import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/widgets/app_button.dart';

import 'support/chores_harness.dart';

/// How many presses the common things take, from the tab as it opens. These
/// only go down. Setting up a home is held in chore_starter_flow_test.dart.
void main() {
  final h = ChoresHarness();
  var taps = 0;

  Future<void> open(WidgetTester tester) async {
    taps = 0;
    await h.pump(
      tester,
      userId: 'me',
      size: const Size(360, 1000),
      members: const [
        GroupMemberProfile(
            userId: 'me', displayName: 'Aylin Demir', role: 'member'),
        GroupMemberProfile(
            userId: theoId, displayName: 'Theo Laurent', role: 'member'),
      ],
      chores: [
        rhythmChore('bins', 'Bins', did: [('me', 14), (theoId, 6)]),
        rhythmChore('hall', 'Hall', who: theoId, did: [('me', 8)]),
      ],
    );
  }

  Future<void> press(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what.first);
    await tester.pump();
    await tester.tap(what.first);
    await h.settle(tester);
    taps++;
  }

  testWidgets('done in one, taken back in one more', (tester) async {
    await open(tester);
    await press(tester, find.byTooltip(h.l10n.choreMarkDone('Bins')));
    expect(h.repo.calls.last, 'complete bins');
    expect(taps, 1);
    await press(tester, find.text(h.l10n.commonUndo));
    expect(h.repo.calls.last, 'undo bins');
    expect(h.repo.undoneTurns, [null], reason: 'the one done here');
    expect(taps, 2);
  });

  // It named whichever turn this phone had finished last, which the server
  // refuses once a housemate did the next: nothing happened, and the toast
  // said it had.
  testWidgets('the sheet takes back the turn it shows, a housemate’s too',
      (tester) async {
    await h.pump(tester, userId: 'me', size: const Size(360, 1000), chores: [
      houseChore('bins', 'Bins',
          mine: true,
          last: ChoreAssignment(
              id: 'theos',
              choreId: 'bins',
              userId: theoId,
              status: 'completed',
              dueDate: null,
              assignedAt: DateTime.now().subtract(const Duration(days: 9)),
              completedAt: DateTime.now().subtract(const Duration(days: 2)))),
    ]);
    await press(tester, find.text('Bins'));
    await press(tester, find.text(h.l10n.choreDetailUndoLast));
    expect(h.repo.undoneTurns, ['theos']);
  });

  testWidgets('given, taken, another day, or theirs already: two',
      (tester) async {
    final ways = <(String, String, Finder Function())>[
      (
        'Bins',
        'hand bins $theoId',
        () => find.bySemanticsLabel(h.l10n.choreTurnTakesBy('Theo'))
      ),
      ('Hall', 'hand hall me', () => find.text(h.l10n.choreTurnTake)),
      ('Bins', 'move bins 1', () => find.text(h.l10n.choreTurnTomorrow)),
      ('Bins', 'move bins 7', () => find.text(h.l10n.choreTurnNextTime)),
      (
        'Bins',
        'complete bins by $theoId',
        () => find.bySemanticsLabel(h.l10n.choreTurnDidItBy('Theo'))
      ),
    ];
    for (final (row, call, button) in ways) {
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await press(tester, find.text(row));
      await press(tester, button());
      expect(h.repo.calls, contains(call));
      expect(taps, 2, reason: call);
    }
  });

  testWidgets('who did it last, and whose it is, in none', (tester) async {
    await open(tester);
    expect(find.text('Theo did it 6 days ago'), findsOneWidget);
    expect(find.text(h.l10n.choreSomeonesTurn('Theo')), findsOneWidget);
    expect(find.byKey(const ValueKey('chores-done-lately')), findsOneWidget);
    expect(taps, 0);
  });

  testWidgets('a chore of its own: its name, and two', (tester) async {
    await open(tester);
    await press(tester, find.byTooltip(h.l10n.choreAddChore));
    await tester.enterText(find.byType(TextField).first, 'Sort the post');
    await tester.pump();
    await press(tester, find.widgetWithText(AppButton, 'Add chore'));
    expect(h.repo.created.single.name, 'Sort the post');
    expect(h.repo.created.single.frequency, 'weekly');
    expect(h.repo.created.single.periodConfig, hasLength(1));
    expect(taps, 2);
  });
}
