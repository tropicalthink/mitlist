import 'package:flutter/material.dart';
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

import '../support/a11y.dart';
import '../support/english_leaks.dart';
import '../support/fake_network.dart';
import '../support/offline_app.dart';

// plans/068: a household that uses mitlist in German, French, Spanish or Dutch
// never meets English or an English format on a main screen, and German (the
// longest) at 200 % text on a 360 dp phone neither overflows nor shrinks a
// tap target under 44 dp or leaves one unlabelled.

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

const _content = {
  Household.name,
  Household.listName,
  Household.itemName,
  Household.expense,
  Household.chore,
  Household.recipe,
  Household.note,
};

Future<void> _settle(WidgetTester tester, String content) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 250));
    if (find.text(content).evaluate().isNotEmpty) break;
  }
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(OfflineApp.setUpPlatform);

  for (final language in const ['de', 'fr', 'es', 'nl']) {
    final leaks = EnglishLeaks(language, content: _content);
    for (final screen in _screens) {
      testWidgets('${screen.name} speaks $language', (tester) async {
        final app = OfflineApp();
        app.net.link = const Healthy();
        app.connectivity.setOnline(true);
        await app.open(tester, screen.build(), locale: Locale(language));
        await _settle(tester, screen.content);
        final found = leaks.find(readableStrings(tester));
        // ignore: avoid_print
        print(
            'LEAKS|$language|${screen.name}|${found.length}|${found.join(' ;; ')}');
        expect(found, isEmpty);
        await app.dispose(tester);
      });
    }
  }

  for (final screen in _screens) {
    testWidgets('${screen.name} holds German at 200 % on 360 dp',
        (tester) async {
      final app = OfflineApp();
      app.net.link = const Healthy();
      app.connectivity.setOnline(true);
      final overflows = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.exceptionAsString();
        if (text.contains('overflowed')) {
          overflows.add(text.split('\n').first);
        } else {
          previous?.call(details);
        }
      };
      addTearDown(() => FlutterError.onError = previous);
      await app.open(tester, screen.build(),
          locale: a11yLocale, wrap: largeText, size: const Size(360, 800));
      await _settle(tester, screen.content);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      final targets = await iOSTapTargetGuideline.evaluate(tester);
      final labels = await labeledTapTargetGuideline.evaluate(tester);
      semantics.dispose();
      FlutterError.onError = previous;
      int count(Evaluation e) =>
          e.passed ? 0 : '\n'.allMatches(e.reason ?? '').length + 1;
      // ignore: avoid_print
      print('A11Y|${screen.name}|overflows=${overflows.length}'
              '|small=${count(targets)}|unlabelled=${count(labels)}'
              '|${overflows.join(' ;; ')}|${targets.reason ?? ''}|${labels.reason ?? ''}'
          .replaceAll('\n', ' / '));
      expect(overflows, isEmpty);
      expect(targets.passed, isTrue, reason: targets.reason);
      expect(labels.passed, isTrue, reason: labels.reason);
      await app.dispose(tester);
    });
  }
}
