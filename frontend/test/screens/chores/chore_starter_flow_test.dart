import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/chores/chore_starter_screen.dart';

import 'support/chores_harness.dart';

// 064 T1: a household's chores set up in two taps. Before, each chore was
// one form (a typed name, the schedule fold opened, a rhythm picked) and
// a suggestion made a one-off chore: about 130 taps and keys for ten.
void main() {
  final h = ChoresHarness();

  testWidgets('an empty Chores tab sets up the home in two taps',
      (tester) async {
    await h.pump(tester, chores: const []);

    var taps = 0;
    await tester.tap(find.text(h.l10n.choreStarterOpen));
    taps++;
    await h.settle(tester);
    expect(find.byType(ChoreStarterScreen), findsOneWidget);

    await tester.tap(find.text(h.l10n.choreStarterAdd(4)));
    taps++;
    await h.settle(tester);

    expect(taps, 2);
    final created = h.repo.created;
    expect(created, hasLength(4));
    for (final chore in created) {
      expect(chore.frequency, isNot('none'), reason: chore.name);
      expect(chore.category, isNotNull, reason: chore.name);
    }
    expect(created.map((c) => c.name), contains('Take out the bins'));
    // The rooms became the household's zones, once.
    expect(h.groups.savedZones, hasLength(1));
    expect(h.groups.savedZones.single,
        containsAll(['Kitchen', 'Bathroom', 'Living room']));
    expect(find.byType(ChoreStarterScreen), findsNothing);
    expect(find.text(h.l10n.choreStarterAdded(4)), findsOneWidget);
  });

  testWidgets('a chore can be ticked off the set before adding',
      (tester) async {
    await h.pump(tester, chores: const []);
    await tester.tap(find.text(h.l10n.choreStarterOpen));
    await h.settle(tester);

    await tester.tap(find.text('Take out the bins'));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Clean the windows'), 200);
    await tester.tap(find.text('Clean the windows'));
    await tester.pump();
    await tester.tap(find.text(h.l10n.choreStarterAdd(4)));
    await h.settle(tester);

    final names = h.repo.created.map((c) => c.name).toList();
    expect(names, isNot(contains('Take out the bins')));
    expect(names, contains('Clean the windows'));
  });

  testWidgets('chores the household already has are not offered again',
      (tester) async {
    await h.pump(tester, chores: [houseChore('c1', 'Müll rausbringen')]);

    await tester.tap(find.byTooltip(h.l10n.commonOptions));
    await h.settle(tester);
    await tester.tap(find.text(h.l10n.choreStarterOpen));
    await h.settle(tester);

    expect(find.text('Take out the bins'), findsNothing);
    expect(find.text(h.l10n.choreStarterAdd(3)), findsOneWidget);
  });

  testWidgets('German at 360 wide: the page and its button fit',
      (tester) async {
    await h.pump(
      tester,
      chores: const [],
      locale: const Locale('de'),
      size: const Size(360, 740),
    );
    await tester.tap(find.text(h.l10n.choreStarterOpen));
    await h.settle(tester);

    expect(find.text('Müll rausbringen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
