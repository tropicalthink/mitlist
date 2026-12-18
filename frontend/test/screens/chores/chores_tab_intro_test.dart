import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/tab_intro_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/chores_harness.dart';

// D-79: the Chores tab teaches itself on a first visit with one sentence and
// one real action: choosing whose turn the bins are makes a real repeating
// chore that rotates among the household, starting with that person.
void main() {
  final h = ChoresHarness();
  const intro = ValueKey('chores-tab-intro');
  final doneKey = TabIntroStore.key(TabIntro.chores, aylinId, choresGroupId);

  testWidgets(
      'first visit, no chores: choosing a housemate makes the bins rotate, '
      'starting with them, and the line is gone', (tester) async {
    await h.pump(tester, chores: const [], userId: aylinId);

    expect(find.byKey(intro), findsOneWidget);
    expect(find.text(h.l10n.tabIntroChoresTurns), findsOneWidget);
    // The line says it once: the empty state keeps only its ways in.
    expect(find.text(h.l10n.choreNoChoresTitle), findsNothing);
    expect(find.text(h.l10n.choreStarterOpen), findsOneWidget);
    // The reader first, as "You".
    final you = find.descendant(
        of: find.byKey(intro), matching: find.text(h.l10n.activityYou));
    final theo =
        find.descendant(of: find.byKey(intro), matching: find.text('Theo'));
    expect(you, findsOneWidget);
    expect(theo, findsOneWidget);
    expect(tester.getTopLeft(you).dx, lessThan(tester.getTopLeft(theo).dx));

    await tester.tap(theo);
    await h.settle(tester);

    final created = h.repo.created.single;
    expect(created.name, 'Take out the bins');
    expect(created.frequency, 'weekly');
    expect(created.periodConfig, hasLength(1));
    expect(created.assignmentType, 'round-robin');
    expect(created.assignmentConfig, [theoId, aylinId]);
    expect(created.groupId, choresGroupId);
    expect(find.text(h.l10n.tabIntroChoresAdded('Take out the bins', 'Theo')),
        findsOneWidget);
    expect(find.byKey(intro), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(doneKey), isTrue);
  });

  testWidgets('choosing yourself says you go first', (tester) async {
    await h.pump(tester, chores: const [], userId: aylinId);
    await tester.tap(find.descendant(
        of: find.byKey(intro), matching: find.text(h.l10n.activityYou)));
    await h.settle(tester);

    expect(h.repo.created.single.assignmentConfig, [aylinId, theoId]);
    expect(find.text(h.l10n.tabIntroChoresAddedYou('Take out the bins')),
        findsOneWidget);
  });

  testWidgets('alone: the bins in one tap', (tester) async {
    await h.pump(tester, chores: const [], userId: aylinId, solo: true);

    expect(find.text(h.l10n.tabIntroChoresSolo), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chores-tab-intro-bins')));
    await h.settle(tester);

    final created = h.repo.created.single;
    expect(created.name, 'Take out the bins');
    expect(created.frequency, 'weekly');
    // Everyone who lives here, as many as join later.
    expect(created.assignmentConfig, isEmpty);
    expect(find.byKey(intro), findsNothing);
  });

  testWidgets('Not now puts it away for good and the empty state returns',
      (tester) async {
    await h.pump(tester, chores: const [], userId: aylinId);

    await tester.tap(find.byTooltip(h.l10n.commonNotNow));
    await h.settle(tester);

    expect(find.byKey(intro), findsNothing);
    expect(find.text(h.l10n.choreNoChoresTitle), findsOneWidget);
    expect(h.repo.created, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(doneKey), isTrue);
  });

  testWidgets('a household with chores never sees it, even once emptied',
      (tester) async {
    await h.pump(
      tester,
      chores: [houseChore('c1', 'Do the dishes')],
      userId: aylinId,
    );

    expect(find.byKey(intro), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(doneKey), isTrue);
  });

  testWidgets('not without knowing who reads it', (tester) async {
    await h.pump(tester, chores: const []);
    expect(find.byKey(intro), findsNothing);
    expect(find.text(h.l10n.choreNoChoresTitle), findsOneWidget);
  });

  testWidgets('German at 360 wide: the line and its choices fit',
      (tester) async {
    await h.pump(
      tester,
      chores: const [],
      userId: aylinId,
      locale: const Locale('de'),
      size: const Size(360, 740),
    );
    expect(find.text(h.l10n.tabIntroChoresTurns), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
