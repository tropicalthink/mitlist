import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/screens/shopping/shopping_trip_screen.dart';
import 'package:mitlist/screens/you/account_screen.dart';

import '../support/fake_network.dart';
import '../support/offline_app.dart';

// plans/058: how long each tab leaves a person waiting for what it showed
// last time, on the networks a supermarket has. Each case uses the app once
// on a good network (so it has a saved copy), then opens it again cold.

typedef _Screen = ({String name, Widget Function() build, String content});

final List<_Screen> _screens = [
  (
    name: 'Home',
    build: () => const HouseholdHubScreen(),
    content: Household.note
  ),
  (
    name: 'Lists',
    build: () => const ListsScreen(),
    content: Household.listName
  ),
  (
    name: 'List detail',
    build: () => const ListDetailScreen(
        listId: Household.listId, initialListName: Household.listName),
    content: Household.itemName
  ),
  (
    name: 'Shopping trip',
    build: () => const ShoppingTripScreen(),
    content: Household.itemName
  ),
  (
    name: 'Money',
    build: () => const ExpensesScreen(),
    content: Household.expense
  ),
  (name: 'Chores', build: () => const ChoresScreen(), content: Household.chore),
  (
    name: 'Recipes',
    build: () => const RecipesScreen(),
    content: Household.recipe
  ),
  (
    name: 'Calendar',
    build: () => const CalendarScreen(),
    content: Household.chore
  ),
  (name: 'You', build: () => const AccountScreen(), content: Household.name),
];

typedef _Condition = ({String name, FakeLink link, bool online});

const List<_Condition> _conditions = [
  (name: 'offline', link: NoRoute(), online: false),
  (
    name: 'slow 5 s',
    link: Healthy(latency: Duration(seconds: 5)),
    online: true
  ),
  (name: 'hang', link: Hang(), online: true),
  // Recorded, not yet held to the bar: an HTML page answering a JSON read
  // empties some screens until the API client refuses such pages (plans/058,
  // workstream B).
  (name: 'captive portal', link: CaptivePortal(), online: true),
];

void main() {
  setUp(OfflineApp.setUpPlatform);

  for (final screen in _screens) {
    for (final condition in _conditions) {
      testWidgets('${screen.name}, ${condition.name}', (tester) async {
        final app = OfflineApp();
        await app.seed(tester, screen.build());
        final seen = app.net.requests.length;

        app.net.link = condition.link;
        app.connectivity.setOnline(condition.online);
        await app.open(tester, screen.build());
        final found = find.text(screen.content);
        final t = await timeUntilFound(tester, found,
            max: const Duration(seconds: 40));
        final spinner = OfflineApp.spinning(tester);
        final error = OfflineApp.showsError(tester);
        final bannerAtContent = OfflineApp.bannerText(tester);
        await tester.pump(const Duration(seconds: 35));
        // The frame after: what the last one scheduled (a scroll) has run.
        await tester.pump();
        final bannerLater = OfflineApp.bannerText(tester);
        final contentLater = found.evaluate().isNotEmpty;
        final errorLater = OfflineApp.showsError(tester);
        final unrouted = app.net.requests
            .skip(seen)
            .where((r) => !app.net.routes.containsKey(r.path))
            .map((r) => r.path)
            .toSet();
        // ignore: avoid_print
        print('AUDIT|${screen.name}|${condition.name}'
            '|content=${t == null ? 'never' : '${t.inMilliseconds}ms'}'
            '|kept=$contentLater|spinner=$spinner|error=$error/$errorLater'
            '|banner=$bannerAtContent -> $bannerLater'
            '|requests=${app.net.requests.length - seen}'
            '|unrouted=$unrouted');
        // The saved copy paints within a second and stays; nothing says
        // "error" about a network that is slow, gone or behind a sign-in
        // page.
        expect(t, lessThanOrEqualTo(const Duration(seconds: 1)));
        expect(contentLater, isTrue);
        expect(error, isFalse);
        expect(errorLater, isFalse);
        expect(bannerAtContent, isNot(contains("Couldn't")));
        expect(bannerLater, isNot(contains("Couldn't")));
        await app.dispose(tester);
      });
    }
  }
}
