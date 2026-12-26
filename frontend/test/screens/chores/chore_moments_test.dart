import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/moments/ink.dart';
import 'package:mitlist/moments/pieces/closing_line.dart';
import 'package:mitlist/moments/pieces/ink_stroke.dart';
import 'package:mitlist/utils/chore_turn.dart';

import 'support/chores_harness.dart';

/// Plan 072 on the Chores tab: a chore done is crossed off in the person's
/// ink where it stood; a housemate's is crossed off in theirs, without a
/// buzz; the week's last turn done says so once.
void main() {
  final h = ChoresHarness();

  /// The reader is nobody in particular ('me' only where a test says so);
  /// Aylin and Theo live there.
  Future<void> open(WidgetTester tester, List<CurrentChore> chores,
          {ThemeMode? mode, bool still = false, String? me = 'me'}) =>
      h.pump(tester,
          chores: chores,
          mode: mode,
          still: still,
          userId: me,
          size: const Size(390, 844));

  Future<void> frames(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Long enough for the stroke, the rest after it and the rewrite.
  Future<void> letGo(WidgetTester tester) => frames(tester, 60);

  /// Whose hand crosses [id] off.
  InkHand hand(WidgetTester tester, String id) => tester
      .widget<InkStroke>(find
          .descendant(of: h.mark(id), matching: find.byType(InkStroke))
          .first)
      .hand;

  /// [entry] with its open turn done by [by] just now, as a housemate's
  /// comes in.
  CurrentChore doneBy(CurrentChore entry, String by) =>
      doneNow(entry, by: by, now: DateTime.now());

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
        'one buzz for one\'s own, and nothing runs once it is over '
        '(${mode.name})', (tester) async {
      await open(
          tester,
          [
            rhythmChore('c1', 'Bins', did: [(theoId, 7)]),
            rhythmChore('c2', 'Hall'),
          ],
          mode: mode);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
          reason: 'the tab at rest schedules nothing');
      await tester.tap(h.mark('c1'));
      await tester.pump();
      expect(h.repo.calls, contains('complete c1'));
      expect(hand(tester, 'c1'), InkHand.of('me'));
      await frames(tester, 6);
      expect(h.haptics, hasLength(1));
      await letGo(tester);
      expect(h.haptics, hasLength(1));
      expect(tester.takeException(), isNull);
      // The toast's own time runs out too.
      await frames(tester, 60);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    });
  }

  testWidgets("a housemate's is crossed off in their ink, without a buzz",
      (tester) async {
    final bins = rhythmChore('c1', 'Bins', who: theoId, did: [('me', 7)]);
    final dishes = rhythmChore('c2', 'Dishes');
    await open(tester, [bins, dishes]);
    h.haptics.clear();

    h.repo.become([doneBy(bins, theoId), dishes]);
    await frames(tester, 6);

    expect(h.crossed(tester, 'c1'), isTrue, reason: 'where it stands');
    expect(hand(tester, 'c1'), InkHand.of(theoId));
    expect(h.haptics, isEmpty, reason: 'not the reader\'s hand');

    await letGo(tester);
    expect(h.note(tester).last, 'Theo did Bins.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a burst of a housemate’s lands without motion', (tester) async {
    final rows = [
      for (var i = 0; i < 8; i++)
        rhythmChore('c$i', 'Chore $i', who: theoId, did: [('me', 7)]),
    ];
    await open(tester, rows);
    h.haptics.clear();
    h.repo.become([for (final row in rows) doneBy(row, theoId)]);
    await tester.pump();
    await tester.pump();
    expect(h.note(tester).last, startsWith('Theo did Chore 0'));
    expect(h.haptics, isEmpty);
  });

  testWidgets('with reduced motion a housemate\'s is simply there',
      (tester) async {
    final bins = rhythmChore('c1', 'Bins', who: theoId, did: [('me', 7)]);
    await open(tester, [bins], still: true);
    h.repo.become([doneBy(bins, theoId)]);
    await tester.pump();
    await tester.pump();
    expect(h.note(tester).last, 'Theo did Bins.');
    await frames(tester, 40);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
  });

  testWidgets("the week's last turn put off, skipped or deleted is not done",
      (tester) async {
    final bins = rhythmChore('c1', 'Bins', who: theoId);
    final turn = bins.pendingAssignment!;
    CurrentChore moved({required String id, ChoreAssignment? last}) =>
        CurrentChore(
          chore: bins.chore,
          pendingAssignment: ChoreAssignment(
            id: id,
            choreId: 'c1',
            userId: turn.userId,
            status: 'pending',
            dueDate: turn.dueDate!.add(const Duration(days: 8)),
            assignedAt: turn.assignedAt,
            completedAt: null,
          ),
          lastAssignment: last,
          dueStatus: 'upcoming',
          assignedToMe: false,
          nextAssigneeUserId: theoId,
        );
    final after = <String, List<CurrentChore>>{
      'rescheduled': [moved(id: turn.id)],
      'skipped': [
        moved(
          id: 'a-next',
          last: ChoreAssignment(
            id: turn.id,
            choreId: 'c1',
            userId: turn.userId,
            status: 'skipped',
            dueDate: turn.dueDate,
            assignedAt: turn.assignedAt,
            completedAt: DateTime.now(),
          ),
        ),
      ],
      'deleted': [],
    };
    for (final MapEntry(key: how, value: rows) in after.entries) {
      await open(tester, [bins]);
      h.haptics.clear();
      h.repo.become(rows);
      await frames(tester, 10);
      expect(find.text(h.l10n.momentChoresWeekDone), findsNothing, reason: how);
      expect(h.haptics, isEmpty, reason: how);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("a housemate doing the week's last turn never buzzes (D-84)",
      (tester) async {
    final bins = rhythmChore('c1', 'Bins', who: aylinId);
    await open(tester, [bins], me: theoId);
    h.haptics.clear();
    h.repo.become([doneBy(bins, aylinId)]);
    await letGo(tester);
    expect(find.text(h.l10n.momentChoresWeekDone), findsOneWidget);
    expect(h.haptics, isEmpty);
  });

  testWidgets('the week\'s last turn done says so once', (tester) async {
    await open(tester, [rhythmChore('c1', 'Bins')]);
    expect(find.byType(ClosingLine), findsNothing,
        reason: 'never on the first read');

    await tester.tap(h.mark('c1'));
    await tester.pump();
    await frames(tester, 6);
    expect(find.byType(ClosingLine), findsNothing,
        reason: 'one thing at a time: the pen crosses it off first');

    await letGo(tester);
    expect(find.text(h.l10n.momentChoresWeekDone), findsOneWidget);
    await frames(tester, 80);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });
}
