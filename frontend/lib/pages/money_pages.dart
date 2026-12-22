import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../screens/money/expenses_screen.dart';
import '../screens/money/former_household_money_screen.dart';
import '../screens/money/recurring_expenses_screen.dart';

Widget moneyPage(String name, GoRouterState state) => switch (name) {
      'money' => ExpensesScreen(
          tab: state.uri.queryParameters['tab'],
          tabItem: state.uri.queryParameters['item'],
        ),
      'recurringExpenses' => const RecurringExpensesScreen(),
      // A former member's money with a household they left (D-82).
      'formerHouseholdMoney' => FormerHouseholdMoneyScreen(
          groupId: state.uri.queryParameters['id'] ?? '',
          householdName: state.uri.queryParameters['name'] ?? '',
          currency: state.uri.queryParameters['currency'] ?? 'USD',
        ),
      _ => throw ArgumentError.value(name, 'name'),
    };
