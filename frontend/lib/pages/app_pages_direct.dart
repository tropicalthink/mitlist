import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'account_pages.dart';
import 'calendar_pages.dart';
import 'chores_pages.dart';
import 'home_pages.dart';
import 'kitchen_pages.dart';
import 'lists_pages.dart';
import 'money_pages.dart';
import 'scanner_pages.dart';
import 'you_pages.dart';
import 'page_area.dart';

/// The page of route [name]. Phones, desktops and tests: every screen is
/// already in the app.
Widget areaPage(PageArea area, String name, GoRouterState state) =>
    switch (area) {
      PageArea.home => homePage(name, state),
      PageArea.lists => listsPage(name, state),
      PageArea.chores => choresPage(name, state),
      PageArea.money => moneyPage(name, state),
      PageArea.kitchen => kitchenPage(name, state),
      PageArea.calendar => calendarPage(name, state),
      PageArea.you => youPage(name, state),
      PageArea.account => accountPage(name, state),
      PageArea.scanner => scannerPage(name, state),
    };

Future<void> loadArea(PageArea area) async {}

/// Nothing to fetch outside a browser.
Future<void> preloadAreasWhenIdle() async {}
