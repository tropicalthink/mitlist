import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../models/feature_board_models.dart';
import '../screens/notifications/notification_preferences_screen.dart';
import '../screens/notifications/notifications_screen.dart';
import '../screens/premium/premium_screen.dart';
import '../screens/you/about_screen.dart';
import '../screens/you/account_screen.dart';
import '../screens/you/feature_board_detail_screen.dart';
import '../screens/you/feature_board_screen.dart';
import '../screens/you/handover_code_screen.dart';
import '../screens/you/home_assistant_connections_screen.dart';
import '../screens/you/household_settings_screen.dart';
import '../screens/you/server_screen.dart';
import '../screens/you/shared_calendars_screen.dart';
import '../screens/you/weekly_summary_screen.dart';
import '../screens/you/widgets_screen.dart';
import '../screens/you/your_data_screen.dart';

Widget youPage(String name, GoRouterState state) => switch (name) {
      'you' => const AccountScreen(),
      'householdSettings' =>
        HouseholdSettingsScreen(groupId: state.uri.queryParameters['id']),
      'yourData' => const YourDataScreen(),
      'handoverCode' => const HandoverCodeScreen(),
      'about' => const AboutScreen(),
      'serverStatus' => const ServerScreen(),
      'notifications' => const NotificationsScreen(),
      'notificationPreferences' => const NotificationPreferencesScreen(),
      'featureBoard' => const FeatureBoardScreen(),
      'featureBoardItem' => FeatureBoardDetailScreen(
          requestId: state.pathParameters['id']!,
          initialItem: state.extra is FeatureBoardItem
              ? state.extra as FeatureBoardItem
              : null,
        ),
      'widgets' => const WidgetsScreen(),
      'sharedCalendars' => const SharedCalendarsScreen(),
      'homeAssistantConnections' => const HomeAssistantConnectionsScreen(),
      'homeAssistantConnectionNew' =>
        const HomeAssistantConnectionCreateScreen(),
      'weeklySummary' =>
        WeeklySummaryScreen(groupId: state.pathParameters['groupId']!),
      'premium' => PremiumScreen(groupId: state.pathParameters['groupId']!),
      _ => throw ArgumentError.value(name, 'name'),
    };
