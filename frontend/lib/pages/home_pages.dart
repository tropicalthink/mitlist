import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../screens/home/activity_feed_screen.dart';
import '../screens/home/groups_list_screen.dart';
import '../screens/home/household_hub_screen.dart';
import '../screens/pinwall/pinwall_board_screen.dart';

Widget homePage(String name, GoRouterState state) => switch (name) {
      'home' => const HouseholdHubScreen(),
      'groupsList' => const GroupsListScreen(),
      'activityFeed' => ActivityFeedScreen(
          groupId: state.uri.queryParameters['group'],
          currentUserId: state.extra is String ? state.extra as String : null,
        ),
      'pinwallBoard' => PinwallBoardRoute(
          focusPostId: state.uri.queryParameters['note'],
        ),
      _ => throw ArgumentError.value(name, 'name'),
    };
