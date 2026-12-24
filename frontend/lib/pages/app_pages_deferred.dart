import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'account_pages.dart' deferred as account;
import 'calendar_pages.dart' deferred as calendar;
import 'chores_pages.dart' deferred as chores;
import 'home_pages.dart' deferred as home;
import 'kitchen_pages.dart' deferred as kitchen;
import 'lists_pages.dart' deferred as lists;
import 'money_pages.dart' deferred as money;
import 'scanner_pages.dart' deferred as scanner;
import 'you_pages.dart' deferred as you;
import 'deferred_page.dart';
import 'page_area.dart';

final _parts = {
  PageArea.home: AppPart('home', home.loadLibrary),
  PageArea.lists: AppPart('lists', lists.loadLibrary),
  PageArea.chores: AppPart('chores', chores.loadLibrary),
  PageArea.money: AppPart('money', money.loadLibrary),
  PageArea.kitchen: AppPart('kitchen', kitchen.loadLibrary),
  PageArea.calendar: AppPart('calendar', calendar.loadLibrary),
  PageArea.you: AppPart('you', you.loadLibrary),
  PageArea.account: AppPart('account', account.loadLibrary),
  PageArea.scanner: AppPart('scanner', scanner.loadLibrary),
};

/// The page of route [name]. In a browser each area is its own file, fetched
/// by [preloadAreasWhenIdle] or, if someone is quicker, when it is opened.
Widget areaPage(PageArea area, String name, GoRouterState state) =>
    DeferredPage(
      part: _parts[area]!,
      builder: () => switch (area) {
        PageArea.home => home.homePage(name, state),
        PageArea.lists => lists.listsPage(name, state),
        PageArea.chores => chores.choresPage(name, state),
        PageArea.money => money.moneyPage(name, state),
        PageArea.kitchen => kitchen.kitchenPage(name, state),
        PageArea.calendar => calendar.calendarPage(name, state),
        PageArea.you => you.youPage(name, state),
        PageArea.account => account.accountPage(name, state),
        PageArea.scanner => scanner.scannerPage(name, state),
      },
    );

/// Fetches [area] ahead of opening it.
Future<void> loadArea(PageArea area) => _parts[area]!.load();

/// Fetches the other areas one after another once the first screen has gone
/// quiet, so a tab is there when it is tapped. The likely ones come first.
Future<void> preloadAreasWhenIdle() => preloadParts([
      for (final area in PageArea.values) _parts[area]!,
    ]);
