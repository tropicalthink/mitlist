import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/utils/notification_navigation.dart';

void main() {
  testWidgets('routes every supported notification payload', (tester) async {
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(path: '/start', builder: (_, __) => const SizedBox()),
        GoRoute(
          path: '/home',
          name: 'home',
          builder: (_, __) => const SizedBox(),
          routes: [
            GoRoute(
              path: 'pinwall',
              name: 'pinwallBoard',
              builder: (_, __) => const SizedBox(),
            ),
          ],
        ),
        GoRoute(
            path: '/chores',
            name: 'chores',
            builder: (_, __) => const SizedBox()),
        GoRoute(
            path: '/money',
            name: 'money',
            builder: (_, __) => const SizedBox()),
        GoRoute(
            path: '/lists/:listId',
            name: 'listDetail',
            builder: (_, __) => const SizedBox()),
        GoRoute(
            path: '/recipes/:recipeId',
            name: 'recipeDetail',
            builder: (_, __) => const SizedBox()),
        GoRoute(
            path: '/meal-plan',
            name: 'mealPlan',
            builder: (_, __) => const SizedBox()),
        GoRoute(
            path: '/recurring',
            name: 'recurringExpenses',
            builder: (_, __) => const SizedBox()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    final cases = <Map<String, dynamic>, String>{
      {'screen': 'choreDetail'}: '/chores',
      {'screen': 'expenseDetail'}: '/money',
      {'screen': 'settlements'}: '/money',
      {'screen': 'listDetail', 'id': 'list-1'}: '/lists/list-1',
      {'screen': 'recipeDetail', 'id': 'recipe-1'}: '/recipes/recipe-1',
      {'screen': 'mealPlan'}: '/meal-plan',
      {'screen': 'householdHub'}: '/home',
      // A note's reminder opens the board, where every note is, not Home,
      // which shows only the newest two.
      {
        'screen': 'householdHub',
        'entity_type': 'pinwall_post',
        'id': 'post-1',
      }: '/home/pinwall',
      {'screen': 'recurringExpenses'}: '/recurring',
    };

    for (final entry in cases.entries) {
      expect(
        await navigateNotificationPayload(
          router,
          entry.key,
          preserveInbox: false,
        ),
        isTrue,
      );
      await tester.pump();
      expect(router.routeInformationProvider.value.uri.path, entry.value);
    }

    await navigateNotificationPayload(
      router,
      {'screen': 'householdHub', 'entity_type': 'pinwall_post', 'id': 'p-9'},
      preserveInbox: true,
    );
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.queryParameters['note'],
        'p-9');
    // Money opens on the tab the notification is about, whichever tab it was
    // last left on.
    await navigateNotificationPayload(
      router,
      {'screen': 'settlements', 'id': 's-1'},
      preserveInbox: false,
    );
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.queryParameters,
        {'tab': 'settlements', 'item': 's-1'});
    await navigateNotificationPayload(
      router,
      {'screen': 'expenseDetail', 'id': 'e-1'},
      preserveInbox: false,
    );
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.queryParameters,
        {'tab': 'timeline', 'item': 'e-1'});
  });

  testWidgets(
      'switches household before navigation and rejects unknown payloads',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/start',
      routes: [
        GoRoute(path: '/start', builder: (_, __) => const SizedBox()),
        GoRoute(
            path: '/home', name: 'home', builder: (_, __) => const SizedBox()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    String? selectedGroup;
    expect(
      await navigateNotificationPayload(
        router,
        {'screen': 'householdHub', 'group_id': 'group-2'},
        preserveInbox: false,
        switchGroup: (groupId) async => selectedGroup = groupId,
      ),
      isTrue,
    );
    expect(selectedGroup, 'group-2');
    expect(
      await navigateNotificationPayload(
        router,
        {'screen': 'unknown'},
        preserveInbox: false,
      ),
      isFalse,
    );
  });
}
