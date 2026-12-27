import 'package:go_router/go_router.dart';

typedef NotificationGroupSwitcher = Future<void> Function(String groupId);

/// Route names that live inside the app's `StatefulShellRoute`.
///
/// These can only be reached with `go`, never `push`. The notification inbox is
/// a root-level route (`/you/notifications`) sitting *above* the shell, so
/// pushing a branch route from there builds a second `StatefulShellRoute` while
/// the first is still mounted. Both claim the same branch `navigatorKey`
/// GlobalKeys and the framework throws:
///
///   'package:flutter/src/widgets/navigator.dart': Failed assertion:
///   '!keyReservation.contains(key)': is not true.
///   A GlobalKey was used multiple times inside one widget's child list.
///
/// Keep this in sync with the branches in `router.dart`.
const _shellRouteNames = {
  'home',
  'pinwallBoard',
  'chores',
  'recipes',
  'recipeDetail',
  'mealPlan',
  'money',
  'recurringExpenses',
  'lists',
  'listDetail',
};

/// Resolves the shared notification payload contract for inbox, FCM, and other
/// Flutter entry points. Returns false when the payload has no safe target.
Future<bool> navigateNotificationPayload(
  GoRouter router,
  Map<String, dynamic> payload, {
  required bool preserveInbox,
  NotificationGroupSwitcher? switchGroup,
}) async {
  final screen = payload['screen'] as String?;
  final id = payload['id'] as String?;
  final groupId = payload['group_id'] as String?;

  if (groupId != null && groupId.isNotEmpty && switchGroup != null) {
    await switchGroup(groupId);
  }

  void open(
    String name, {
    Map<String, String> pathParameters = const {},
    Map<String, String> queryParameters = const {},
  }) {
    // preserveInbox asks for a push so back returns to the notification list,
    // but a shell-branch destination cannot be pushed at all — see
    // [_shellRouteNames]. Those always go.
    if (preserveInbox && !_shellRouteNames.contains(name)) {
      router.pushNamed(name,
          pathParameters: pathParameters, queryParameters: queryParameters);
    } else {
      router.goNamed(name,
          pathParameters: pathParameters, queryParameters: queryParameters);
    }
  }

  switch (screen) {
    // The one chore's turn opens over the tab; with several due, the tab
    // says them all.
    case 'choreDetail':
      open('chores', queryParameters: {
        if (id != null &&
            id.isNotEmpty &&
            !'${payload['copy']}'.contains('chores_today'))
          'item': id,
      });
    // Money opens on the tab the notification is about; the item makes a
    // later notification switch the tab again while Money stays open.
    case 'expenseDetail':
      open('money', queryParameters: {
        'tab': 'timeline',
        if (id != null && id.isNotEmpty) 'item': id,
      });
    case 'settlements':
      open('money', queryParameters: {
        'tab': 'settlements',
        if (id != null && id.isNotEmpty) 'item': id,
      });
    case 'listDetail':
      if (id == null || id.isEmpty) return false;
      open('listDetail', pathParameters: {'listId': id});
    case 'recipeDetail':
      if (id == null || id.isEmpty) return false;
      open('recipeDetail', pathParameters: {'recipeId': id});
    case 'mealPlan':
      open('mealPlan');
    case 'householdHub':
      // A note's reminder opens the board on that note: Home shows only the
      // newest two.
      if (payload['entity_type'] == 'pinwall_post' &&
          id != null &&
          id.isNotEmpty) {
        open('pinwallBoard', queryParameters: {'note': id});
      } else {
        open('home');
      }
    case 'recurringExpenses':
      open('recurringExpenses');
    case 'weeklySummary':
      // The summary is per-household, so a payload without a group has nothing
      // to show. Fall back to the hub rather than opening an empty screen.
      if (groupId == null || groupId.isEmpty) {
        open('home');
        return true;
      }
      open('weeklySummary', pathParameters: {'groupId': groupId});
    default:
      return false;
  }
  return true;
}

/// Whether the page at [here] is already showing what a notification tells,
/// as it happens: the list things were added to, the meal plan, or, when
/// someone joined, a page of that household that greets them. A reminder is
/// always shown: someone asked for it. The service worker's `isOnScreen`
/// (web/service_worker.js) says the same for web pushes.
bool notificationIsOnScreen(
  Uri here,
  Map<String, dynamic> payload, {
  String? household,
}) {
  final group = payload['group_id'];
  if (household != null && group != null && group != household) return false;
  if ('${payload['copy']}'.contains('list_reminder')) return false;
  final id = payload['id'];
  return switch (payload['screen']) {
    'listDetail' => here.path == '/lists/$id',
    'mealPlan' => here.path == '/recipes/meal-plan',
    'householdHub' when payload['entity_type'] == 'member' =>
      here.path == '/home' || here.path.startsWith('/lists/'),
    _ => false,
  };
}
