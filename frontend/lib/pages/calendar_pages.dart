import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../screens/calendar/calendar_screen.dart';

Widget calendarPage(String name, GoRouterState state) => switch (name) {
      'calendar' => const CalendarScreen(),
      _ => throw ArgumentError.value(name, 'name'),
    };
