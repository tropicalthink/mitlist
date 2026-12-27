import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/screens/chores/chore_rows.dart';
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

  /// Held down: everything about its turn.
  Future<void> hold(WidgetTester tester, String id) async {
    await tester.longPress(h.mark(id));
    await h.settle(tester);
    taps++;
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
    await press(tester, h.mark('bins'));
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
    // Two days on it is no slip any more, and one of the rare things.
    await press(tester, find.byKey(const ValueKey('chore-turn-menu')));
    await press(tester, find.text(h.l10n.choreDetailUndoLast));
    expect(h.repo.undoneTurns, ['theos']);
  });

  testWidgets('done yesterday by mistake: open it, and one press more',
      (tester) async {
    taps = 0;
    await h.pump(
      tester,
      userId: 'me',
      size: const Size(360, 1000),
      chores: [
        rhythmChore('hall', 'Hall', due: 5, did: [('me', 1)]),
      ],
    );
    await press(tester, find.text('Hall'));
    await press(tester, find.text(h.l10n.choreDetailUndoLast));
    expect(h.repo.calls.last, 'undo hall');
    expect(taps, 2);
  });

  testWidgets('given, taken, another day, or theirs already: two',
      (tester) async {
    final ways = <(String, String, Finder Function())>[
      (
        'bins',
        'hand bins $theoId',
        () => find.bySemanticsLabel(h.l10n.choreTurnTakesBy('Theo'))
      ),
      ('hall', 'hand hall me', () => find.text(h.l10n.choreTurnTake)),
      ('bins', 'move bins 1', () => find.text(h.l10n.choreTurnTomorrow)),
      ('bins', 'move bins 7', () => find.text(h.l10n.choreTurnNextTime)),
      (
        'bins',
        'complete bins by $theoId',
        () => find.bySemanticsLabel(h.l10n.choreTurnDidItBy('Theo'))
      ),
    ];
    for (final (chore, call, button) in ways) {
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await hold(tester, chore);
      await press(tester, button());
      expect(h.repo.calls, contains(call));
      expect(taps, 2, reason: call);
    }
  });

  testWidgets('given or taken with one drag', (tester) async {
    for (final (chore, onto, call) in [
      ('bins', 'hall', 'hand bins $theoId'),
      ('hall', 'bins', 'hand hall me'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      final finger = await tester.startGesture(tester.getCenter(h.mark(chore)));
      await tester.pump(const Duration(milliseconds: 160));
      await finger.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await finger.moveTo(tester.getCenter(h.mark(onto)));
      await tester.pump(const Duration(milliseconds: 16));
      await finger.up();
      await h.settle(tester);
      expect(h.repo.calls, contains(call));
    }
  });

  testWidgets('whose it is in none, who did it last in one', (tester) async {
    await open(tester);
    expect(h.note(tester), ['You’ve got Bins today.', 'Theo’s got Hall.']);
    expect(taps, 0);
    await press(tester, find.text(h.l10n.choreDoneLatelyTitle));
    expect(find.text('Bins'), findsWidgets);
    expect(find.byType(ChoreDoneRow), findsNWidgets(3));
    expect(taps, 1);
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
