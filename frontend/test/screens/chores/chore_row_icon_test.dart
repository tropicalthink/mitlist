import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/chores_harness.dart';

// 064: a chore row shows what kind of chore it is, worked out on the device
// from its name (or its zone), and nothing for a chore the app cannot read.
void main() {
  final h = ChoresHarness();

  Finder rowIcon(String title, IconData icon) => find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(InkWell),
        ),
        matching: find.byIcon(icon),
      );

  testWidgets('each chore row carries its chore\'s icon', (tester) async {
    await h.pump(tester, chores: [
      houseChore('c1', 'Take out the bins'),
      houseChore('c2', 'Staubsaugen'),
      houseChore('c3', 'Deep clean', category: 'Bathroom'),
      houseChore('c4', 'Call the landlord'),
    ]);

    expect(rowIcon('Take out the bins', Icons.delete_outline), findsOneWidget);
    expect(rowIcon('Staubsaugen', Icons.cleaning_services_outlined),
        findsOneWidget);
    // Nothing in the name, so the zone says it.
    expect(rowIcon('Deep clean', Icons.bathtub_outlined), findsOneWidget);
    // Nothing to go on: no made-up icon.
    for (final icon in [
      Icons.home_outlined,
      Icons.delete_outline,
      Icons.cleaning_services_outlined,
    ]) {
      expect(rowIcon('Call the landlord', icon), findsNothing);
    }
  });

  testWidgets(
      'the icon is decoration: the row reads the same to a screen reader',
      (tester) async {
    final handle = tester.ensureSemantics();
    await h.pump(tester, chores: [houseChore('c1', 'Take out the bins')]);

    final named = [
      for (final node in find.semantics.byPredicate((_) => true).evaluate())
        if (!node.isMergedIntoParent)
          if (node.getSemanticsData().label case final label
              when label.contains('bins'))
            label,
    ];
    // The tick box, then the row, each named once.
    expect(named, hasLength(2));
    expect(named.last, startsWith('Take out the bins'));
    handle.dispose();
  });
}
