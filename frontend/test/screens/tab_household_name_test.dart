import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';

import '../support/fake_network.dart';
import '../support/offline_app.dart';

/// A server where the person also lives in a second household, listed first
/// (the API lists newest first), so the name shown has to be the active one.
class _TwoHouseholds extends HouseholdServer {
  static const otherName = 'Seaside cottage';

  @override
  Map<String, FakeRoute> routes() => {
        ...super.routes(),
        'GET /groups': (_) => FakeReply.ok([
              {
                ...super.group,
                'id': '99999999-0000-0000-0000-000000000001',
                'name': otherName,
              },
              super.group,
            ]),
      };
}

typedef _Tab = ({String name, Widget Function() build});

final List<_Tab> _tabs = [
  (name: 'Lists', build: () => const ListsScreen()),
  (name: 'Chores', build: () => const ChoresScreen()),
  (name: 'Money', build: () => const ExpensesScreen()),
  (name: 'Calendar', build: () => const CalendarScreen()),
  (name: 'Kitchen', build: () => const RecipesScreen()),
];

Finder _inAppBar(String text) =>
    find.descendant(of: find.byType(AppBar), matching: find.text(text));

void main() {
  setUp(OfflineApp.setUpPlatform);

  for (final tab in _tabs) {
    testWidgets('${tab.name} names the active household for someone in two',
        (tester) async {
      final app = OfflineApp(server: _TwoHouseholds());
      app.net.link = const Healthy();
      await app.open(tester, tab.build());
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(_inAppBar(Household.name), findsOneWidget);
      expect(_inAppBar(_TwoHouseholds.otherName), findsNothing);
      expect(tester.takeException(), isNull);
      await app.dispose(tester);
    });

    testWidgets('${tab.name} adds nothing for someone in one household',
        (tester) async {
      final app = OfflineApp();
      app.net.link = const Healthy();
      await app.open(tester, tab.build());
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(_inAppBar(Household.name), findsNothing);
      await app.dispose(tester);
    });
  }
}
