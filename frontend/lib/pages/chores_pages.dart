import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../screens/chores/chores_screen.dart';

Widget choresPage(String name, GoRouterState state) => switch (name) {
      'chores' => ChoresScreen(item: state.uri.queryParameters['item']),
      _ => throw ArgumentError.value(name, 'name'),
    };
