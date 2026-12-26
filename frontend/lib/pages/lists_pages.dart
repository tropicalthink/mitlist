import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../screens/lists/lists_screen.dart';
import '../screens/share_target_screen.dart';
import '../screens/shopping/shopping_trip_screen.dart';

/// The lists beside the list itself: ListDetailScreen is part of the first
/// screen, so the router builds it directly.
Widget listsPage(String name, GoRouterState state) => switch (name) {
      'lists' => const ListsScreen(),
      'shoppingTrip' => ShoppingTripScreen(
          startListId: state.uri.queryParameters['list'],
        ),
      'shareTarget' => ShareTargetScreen(
          initialText: state.uri.queryParameters['text'],
        ),
      _ => throw ArgumentError.value(name, 'name'),
    };
