import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';

import 'support/chores_harness.dart';

// 064 discoverability: how the work splits used to be only behind the options
// menu; it is now one line on the tab that opens the full split.
void main() {
  final h = ChoresHarness();
  final chores = [houseChore('c1', 'Clean the bathroom', assignee: aylinId)];

  testWidgets(
      'the tab says who did how much, busiest first, and opens the split',
      (tester) async {
    await h.pump(tester, chores: chores, load: const [
      ChoreLoadEntry(userId: theoId, completedCount: 3),
      ChoreLoadEntry(userId: aylinId, completedCount: 6),
    ]);

    final line = find.text(h.l10n.choreSplitLine('Aylin 6 · Theo 3'));
    expect(line, findsOneWidget);

    await tester.ensureVisible(line);
    await tester.tap(line);
    await h.settle(tester);
    expect(find.text(h.l10n.choreLoadTitle), findsOneWidget);
  });

  testWidgets(
      'nobody is listed with nothing done, and no line before anything is',
      (tester) async {
    await h.pump(tester, chores: chores, load: const [
      ChoreLoadEntry(userId: aylinId, completedCount: 2),
      ChoreLoadEntry(userId: theoId, completedCount: 0),
    ]);
    expect(find.text(h.l10n.choreSplitLine('Aylin 2')), findsOneWidget);
  });

  testWidgets('no line while nothing has been done', (tester) async {
    await h.pump(tester, chores: chores, load: const []);
    expect(find.textContaining(h.l10n.choreSplitLine('').trim()), findsNothing);
  });
}
