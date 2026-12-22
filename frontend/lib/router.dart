import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/app_link_provider.dart';
import 'providers/home_widgets_provider.dart' show widgetBridgeProvider;
import 'providers/auth_provider.dart';
import 'providers/group_provider.dart' show cachedGroupsProvider;
import 'widgets/mitlist_bottom_nav.dart';
import 'widgets/reading_width.dart';
import 'widgets/shell_branch_switcher.dart';
import 'providers/household_live_provider.dart';
import 'providers/nav_badge_provider.dart';
import 'providers/app_areas_provider.dart';
import 'providers/outbox_provider.dart' show outboxCoordinatorProvider;
import 'providers/grocery_provider.dart' show groceryGraphSyncProvider;
import 'services/error_reporter.dart';
import 'utils/active_group_context.dart';
import 'utils/app_link_intent.dart';
import 'utils/browser_back.dart';
import 'utils/route_history.dart';
import 'utils/shell_tab_load.dart';

import 'screens/home/groups_list_screen.dart';
import 'screens/lists/lists_screen.dart';
import 'screens/chores/chores_screen.dart';
import 'screens/money/expenses_screen.dart';
import 'screens/money/former_household_money_screen.dart';
import 'screens/money/recurring_expenses_screen.dart';
import 'screens/calendar/calendar_screen.dart';
import 'screens/you/about_screen.dart';
import 'screens/you/account_screen.dart';
import 'screens/you/household_settings_screen.dart';
import 'screens/you/feature_board_detail_screen.dart';
import 'screens/you/feature_board_screen.dart';
import 'screens/you/weekly_summary_screen.dart';
import 'screens/you/home_assistant_connections_screen.dart';
import 'screens/you/shared_calendars_screen.dart';
import 'screens/you/widgets_screen.dart';
import 'screens/you/your_data_screen.dart';
import 'moments/moments_page.dart';
import 'screens/auth/welcome_screen.dart';
import 'screens/premium/premium_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/reset_password_screen.dart';
import 'screens/auth/signup_screen.dart';
import 'screens/auth/verify_email_screen.dart';
import 'screens/auth/onboarding_screen.dart';
import 'screens/auth/oauth_callback_screen.dart';
import 'screens/auth/session_bootstrap_screen.dart';
import 'screens/auth/join_landing_screen.dart';
import 'screens/home/household_hub_screen.dart';
import 'screens/pinwall/pinwall_board_screen.dart';
import 'screens/home/activity_feed_screen.dart';
import 'screens/lists/list_detail_screen.dart';
import 'screens/share_target_screen.dart';
import 'screens/notifications/notifications_screen.dart';
import 'screens/notifications/notification_preferences_screen.dart';
import 'screens/recipes/recipes_screen.dart';
import 'screens/recipes/recipe_creation_screen.dart';
import 'screens/recipes/recipe_detail_screen.dart';
import 'screens/recipes/shared_recipe_screen.dart';
import 'screens/recipes/cook_mode_screen.dart';
import 'screens/recipes/cookbooks_screen.dart';
import 'screens/recipes/cookbook_detail_screen.dart';
import 'screens/recipes/cookbook_add_recipes_screen.dart';
import 'models/feature_board_models.dart';
import 'models/recipe_models.dart';
import 'screens/meal_plans/meal_plan_screen.dart';
import 'screens/page_not_found_screen.dart';
import 'screens/shopping/shopping_trip_screen.dart';
import 'screens/scanner/scanner_screen.dart';
import 'l10n/app_localizations.dart';
import 'router_redirect.dart';
import 'utils/loaded_prefs.dart';
import 'utils/silent_failure.dart';

final currentGroupIdProvider =
    StateNotifierProvider<CurrentGroupIdNotifier, String?>(
  (ref) => CurrentGroupIdNotifier(),
);

class CurrentGroupIdNotifier extends StateNotifier<String?> {
  CurrentGroupIdNotifier() : super(loadedPrefs?.getString(_key)) {
    _loadFuture = _load();
  }

  static const _key = 'current_group_id';

  late final Future<void> _loadFuture;
  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;

  /// Awaits hydration from SharedPreferences before resolving group context.
  Future<void> ensureLoaded() => _loadFuture;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getString(_key);
    _isLoaded = true;
  }

  Future<void> set(String? groupId) async {
    await ensureLoaded();
    final prefs = await SharedPreferences.getInstance();
    if (groupId != null) {
      await prefs.setString(_key, groupId);
    } else {
      await prefs.remove(_key);
    }
    state = groupId;
  }
}

/// Acts on what a link from outside the app asked for besides its route: a
/// widget's household, an expense sheet to open. Runs from the redirect, so
/// state changes are deferred to after this navigation.
void _applyAppLinkIntent(Ref ref, AppLinkIntent intent) {
  final groupId = intent.groupId;
  if (groupId != null && groupId != ref.read(currentGroupIdProvider)) {
    final known = ref.read(cachedGroupsProvider).valueOrNull;
    if (known == null || known.any((g) => g.id == groupId)) {
      unawaited(ref.read(currentGroupIdProvider.notifier).set(groupId));
    }
  }
  if (intent.openExpenseSheet) {
    Future.microtask(() => ref
        .read(pendingExpenseDraftProvider.notifier)
        .state = PendingExpenseDraft(initialAmount: intent.initialAmount));
  }
}

/// Triggers [GoRouter] redirect re-evaluation without recreating the router.
class _RouterRefreshListenable extends ChangeNotifier {
  _RouterRefreshListenable(Ref ref) {
    ref.listen(authStateProvider, (_, __) => notifyListeners());
    ref.listen(authBootstrapProvider, (_, __) => notifyListeners());
    ref.listen(pendingAuthNavigationProvider, (_, __) => notifyListeners());
  }
}

final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// Root navigator key for UI that lives above the Navigator (the offline
/// banner in MaterialApp.builder) and needs a context *inside* it to be able
/// to open sheets and dialogs.
GlobalKey<NavigatorState> get rootNavigatorKey => _rootNavigatorKey;

final _homeNavKey = GlobalKey<NavigatorState>(debugLabel: 'home');
final _listsNavKey = GlobalKey<NavigatorState>(debugLabel: 'lists');
final _choresNavKey = GlobalKey<NavigatorState>(debugLabel: 'chores');
final _moneyNavKey = GlobalKey<NavigatorState>(debugLabel: 'money');
final _recipesNavKey = GlobalKey<NavigatorState>(debugLabel: 'recipes');

const _sessionBootstrapPath = sessionBootstrapPath;

Future<void> _reconcileActiveGroupAfterAuth(Ref ref) async {
  await ref.read(currentGroupIdProvider.notifier).ensureLoaded();
  try {
    final groups = await ref.read(cachedGroupsProvider.future);
    final resolved = resolveActiveGroupId(
      groups,
      ref.read(currentGroupIdProvider),
    );
    if (resolved != ref.read(currentGroupIdProvider)) {
      await ref.read(currentGroupIdProvider.notifier).set(resolved);
    }
  } catch (e, st) {
    reportSilentFailure(e, st);
  }
}

/// The first launch's list is one page from the cold start (`/welcome`) to
/// the real list (`?start=1`): the same key and kind of page, so the
/// navigator updates it in place instead of pushing a new one. Nothing slides
/// or blinks, and the add line keeps the keyboard: a pushed page cannot take
/// focus on its first frame, so a keystroke there would be lost.
const _firstListPageKey = ValueKey<String>('first-list-page');

final routerProvider = Provider<GoRouter>((ref) {
  ref.watch(authBootstrapListenerProvider);
  ref.listen<bool>(authStateProvider, (previous, next) {
    if (!next && previous == true) {
      unawaited(ref.read(currentGroupIdProvider.notifier).set(null));
    } else if (next && previous != true) {
      unawaited(_reconcileActiveGroupAfterAuth(ref));
    }
  });
  final refreshListenable = _RouterRefreshListenable(ref);

  // In a browser the address names the page on screen, also one opened from
  // inside the app, so a reload stays on it and its link can be sent.
  GoRouter.optionURLReflectsImperativeAPIs = true;
  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: _sessionBootstrapPath,
    refreshListenable: refreshListenable,
    errorBuilder: (context, state) => const PageNotFoundScreen(),
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final authBootstrap = ref.read(authBootstrapProvider);
      // The backend returns the app state next to an OAuth handoff: in the
      // query for deep links, in the fragment for web.
      final callbackAppState = state.uri.queryParameters['app_state'] ??
          Uri.splitQueryString(state.uri.fragment)['app_state'];
      final pendingOAuth =
          ref.read(authServiceProviderAsync).valueOrNull?.pendingOAuth;
      final result = resolveAppRedirect(
        AppRedirectInput(
          location: state.uri.path,
          queryParameters: state.uri.queryParameters,
          authBootstrapLoading: authBootstrap.isLoading,
          authState: authState,
          pendingAuthNavigation: ref.read(pendingAuthNavigationProvider),
          requestedPathWithQuery:
              '${state.uri.path}${state.uri.hasQuery ? '?${state.uri.query}' : ''}',
          isOwnOAuthCallback:
              pendingOAuth?.isFinishedBy(callbackAppState) ?? false,
        ),
      );
      if (result.clearPendingAuth) {
        ref.read(pendingAuthNavigationProvider.notifier).state = null;
      }
      // An invite or other destination parked by a screen is more specific
      // than the route the visitor was bounced from; keep it.
      final resume = result.resumeAfterAuth;
      if (resume != null && ref.read(pendingAuthNavigationProvider) == null) {
        ref.read(pendingAuthNavigationProvider.notifier).state = resume;
      }
      if (result.redirect == null && authState) {
        final intent = AppLinkIntent.parse(state.uri);
        if (intent != null) {
          _applyAppLinkIntent(ref, intent);
          return intent.location;
        }
      }
      return result.redirect;
    },
    routes: [
      GoRoute(
        path: _sessionBootstrapPath,
        name: 'sessionBootstrap',
        builder: (context, state) => const SessionBootstrapScreen(),
      ),
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        pageBuilder: (context, state) => const NoTransitionPage<void>(
          key: _firstListPageKey,
          child: ReadingWidth(child: WelcomeScreen()),
        ),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/signup',
        name: 'signup',
        builder: (context, state) => const SignupScreen(),
      ),
      GoRoute(
        // Landing for the link in the sign-up email. Reachable signed out
        // (a new account) and signed in (a guest proving their address), so
        // router_redirect lists it as an auth route and never bounces it.
        path: '/verify',
        name: 'verifyEmail',
        builder: (context, state) =>
            VerifyEmailScreen(token: state.uri.queryParameters['token']),
      ),
      GoRoute(
        // Landing for the link in the password reset email. Saving the new
        // password signs the person in.
        path: '/reset-password',
        name: 'resetPassword',
        builder: (context, state) =>
            ResetPasswordScreen(token: state.uri.queryParameters['token']),
      ),
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/auth/callback',
        name: 'oauthCallback',
        builder: (context, state) => OAuthCallbackScreen(
          uri: state.uri,
        ),
      ),
      GoRoute(
        path: '/share-target',
        name: 'shareTarget',
        builder: (context, state) => ShareTargetScreen(
          initialText: state.uri.queryParameters['text'],
        ),
      ),
      GoRoute(
        // Public: a shared recipe renders for signed-out visitors too, so
        // router_redirect exempts this prefix from the /welcome bounce.
        path: '/r/:token',
        name: 'sharedRecipe',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => SharedRecipeScreen(
          token: state.pathParameters['token']!,
        ),
      ),
      GoRoute(
        // The paywall, one household at a time. Above the shell rather than
        // inside a branch: it is a flow of its own, and the bottom bar would
        // invite someone to wander off halfway through it.
        path: '/premium/:groupId',
        name: 'premium',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => PremiumScreen(
          groupId: state.pathParameters['groupId']!,
        ),
      ),
      GoRoute(
        path: '/join/:code',
        name: 'joinLanding',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => JoinLandingScreen(
          code: state.pathParameters['code']!,
          autoAccept: state.uri.queryParameters['accept'] == '1',
        ),
      ),
      StatefulShellRoute.indexedStack(
        // The bar and the pinwall board use the whole window; each tab's page
        // keeps to a width that reads well.
        pageBuilder: (context, state, navigationShell) => MaterialPage<void>(
          key: state.pageKey,
          arguments: fullWidthPage,
          child: _FocusOnceShown(
            child: BottomNavScaffold(navigationShell: navigationShell),
          ),
        ),
        branches: [
          StatefulShellBranch(
            navigatorKey: _homeNavKey,
            routes: [
              GoRoute(
                path: '/home',
                name: 'home',
                builder: (context, state) => const HouseholdHubScreen(),
                routes: [
                  GoRoute(
                    path: 'groups',
                    name: 'groupsList',
                    builder: (context, state) => const GroupsListScreen(),
                  ),
                  // The whole pinwall; a note's reminder opens it on that
                  // note (?note=<id>).
                  // The whole household feed (Home's "See all"); ?group=
                  // picks the household, default the active one.
                  GoRoute(
                    path: 'activity',
                    name: 'activityFeed',
                    builder: (context, state) => ActivityFeedScreen(
                      groupId: state.uri.queryParameters['group'],
                      currentUserId:
                          state.extra is String ? state.extra as String : null,
                    ),
                  ),
                  GoRoute(
                    path: 'pinwall',
                    name: 'pinwallBoard',
                    pageBuilder: (context, state) => PinwallBoardScreen.page(
                      key: state.pageKey,
                      focusPostId: state.uri.queryParameters['note'],
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _choresNavKey,
            routes: [
              GoRoute(
                path: '/chores',
                name: 'chores',
                builder: (context, state) => const ChoresScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _recipesNavKey,
            routes: [
              GoRoute(
                path: '/recipes',
                name: 'recipes',
                builder: (context, state) => const RecipesScreen(),
                routes: [
                  GoRoute(
                    path: 'create',
                    name: 'recipeCreate',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) {
                      final extra = extraAs<Map<Object?, Object?>>(state.extra);
                      return RecipeCreationScreen(
                        startManual: extra?['entryMode'] == 'manual',
                        startWithLink: extra?['entryMode'] == 'url',
                        initialTitle: extraAs(extra?['initialTitle']),
                        initialIngredients:
                            extraAs(extra?['initialIngredients']),
                        initialSteps: extraAs(extra?['initialSteps']),
                        initialUrl: state.uri.queryParameters['url'],
                        initialText: extraAs(extra?['importText']),
                      );
                    },
                  ),
                  GoRoute(
                    path: 'meal-plan',
                    name: 'mealPlan',
                    parentNavigatorKey: _rootNavigatorKey,
                    // ?date=yyyy-MM-dd opens that day's week; &add=1 opens
                    // its recipes to plan a meal (the calendar's links).
                    builder: (context, state) => MealPlanScreen(
                      initialDate: DateTime.tryParse(
                          state.uri.queryParameters['date'] ?? ''),
                      addOnOpen: state.uri.queryParameters['add'] == '1',
                    ),
                  ),
                  GoRoute(
                    path: 'cookbooks',
                    name: 'cookbooks',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const CookbooksScreen(),
                    routes: [
                      GoRoute(
                        path: ':collectionId',
                        name: 'cookbookDetail',
                        parentNavigatorKey: _rootNavigatorKey,
                        builder: (context, state) => CookbookDetailScreen(
                          collectionId: state.pathParameters['collectionId']!,
                          initial: extraAs(state.extra),
                        ),
                        routes: [
                          GoRoute(
                            path: 'add',
                            name: 'cookbookAddRecipes',
                            parentNavigatorKey: _rootNavigatorKey,
                            builder: (context, state) =>
                                CookbookAddRecipesScreen(
                              collectionId:
                                  state.pathParameters['collectionId']!,
                              excludedRecipeIds:
                                  extraAs<Set<String>>(state.extra) ?? const {},
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(
                    path: ':recipeId',
                    name: 'recipeDetail',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => RecipeDetailScreen(
                      recipeId: state.pathParameters['recipeId']!,
                      initial:
                          state.extra is Recipe ? state.extra as Recipe : null,
                      plannedServings: int.tryParse(
                        state.uri.queryParameters['servings'] ?? '',
                      ),
                      plannedMealId: state.uri.queryParameters['meal'],
                    ),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        name: 'recipeEdit',
                        parentNavigatorKey: _rootNavigatorKey,
                        // The form starts from what the detail page shows;
                        // opened any other way, go to that page instead.
                        redirect: (context, state) => state.extra
                                is RecipeEditStart
                            ? null
                            : '/recipes/${state.pathParameters['recipeId']}',
                        builder: (context, state) => RecipeCreationScreen(
                          editing: state.extra as RecipeEditStart,
                        ),
                      ),
                      GoRoute(
                        path: 'cook',
                        name: 'recipeCook',
                        parentNavigatorKey: _rootNavigatorKey,
                        builder: (context, state) {
                          final extra =
                              extraAs<Map<Object?, Object?>>(state.extra);
                          return CookModeScreen(
                            recipeId: state.pathParameters['recipeId']!,
                            recipe: extraAs(extra?['recipe']),
                            ingredients: extraAs(extra?['ingredients']),
                            steps: extraAs(extra?['steps']),
                            servings: extraAs(extra?['servings']),
                            mealPlanId: extraAs(extra?['mealPlanId']),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _moneyNavKey,
            routes: [
              GoRoute(
                path: '/money',
                name: 'money',
                builder: (context, state) => ExpensesScreen(
                  tab: state.uri.queryParameters['tab'],
                  tabItem: state.uri.queryParameters['item'],
                ),
                routes: [
                  GoRoute(
                    path: 'recurring',
                    name: 'recurringExpenses',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) =>
                        const RecurringExpensesScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _listsNavKey,
            routes: [
              GoRoute(
                path: '/lists',
                name: 'lists',
                builder: (context, state) => const ListsScreen(),
                routes: [
                  GoRoute(
                    path: 'shopping-trip',
                    name: 'shoppingTrip',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const ShoppingTripScreen(),
                  ),
                  GoRoute(
                    path: ':listId',
                    name: 'listDetail',
                    parentNavigatorKey: _rootNavigatorKey,
                    pageBuilder: (context, state) {
                      final listId = state.pathParameters['listId']!;
                      final extra = state.extra;
                      final args = extra is ListDetailRouteArgs ? extra : null;
                      final screen = ListDetailScreen(
                        listId: listId,
                        initialListName: args?.listName,
                        autoFocusTitle: args?.autoFocusTitle ?? false,
                        // `?add=1` is how widgets, Controls and app icon
                        // shortcuts ask for the composer (plans/047, C5).
                        autoFocusComposer: args?.autoFocusComposer ??
                            state.uri.queryParameters['add'] == '1',
                      );
                      // `?start=1`: the first launch's list taking over from
                      // the screen that already looked like it (D-79), so
                      // nothing slides in.
                      if (state.uri.queryParameters['start'] == '1') {
                        return NoTransitionPage<void>(
                            key: _firstListPageKey,
                            child: ReadingWidth(child: screen));
                      }
                      return MaterialPage<void>(
                          key: state.pageKey, child: screen);
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/calendar',
        name: 'calendar',
        builder: (context, state) => const CalendarScreen(),
      ),
      // Root-level on purpose. The weekly digest notification opens this from
      // the inbox, which also lives outside the stateful shell; a shell-branch
      // route pushed from there duplicates the branch navigator GlobalKeys.
      GoRoute(
        path: '/weekly-summary/:groupId',
        name: 'weeklySummary',
        builder: (context, state) => WeeklySummaryScreen(
          groupId: state.pathParameters['groupId']!,
        ),
      ),
      GoRoute(
        path: '/you',
        name: 'you',
        builder: (context, state) => const AccountScreen(),
        routes: [
          // Household settings: a page, reachable from You, Home's household
          // menu and anything that says "settings", "members" or "invite".
          GoRoute(
            path: 'household',
            name: 'householdSettings',
            builder: (context, state) => HouseholdSettingsScreen(
              groupId: state.uri.queryParameters['id'],
            ),
          ),
          // Your data: exports, product events, OCR training, deleting the
          // account. About and support: premium, feedback, terms, version.
          GoRoute(
            path: 'data',
            name: 'yourData',
            builder: (context, state) => const YourDataScreen(),
          ),
          GoRoute(
            path: 'about',
            name: 'about',
            builder: (context, state) => const AboutScreen(),
          ),
          GoRoute(
            path: 'notifications',
            name: 'notifications',
            builder: (context, state) => const NotificationsScreen(),
          ),
          GoRoute(
            path: 'notification-preferences',
            name: 'notificationPreferences',
            builder: (context, state) => const NotificationPreferencesScreen(),
          ),
          GoRoute(
            path: 'feature-board',
            name: 'featureBoard',
            builder: (context, state) => const FeatureBoardScreen(),
            routes: [
              GoRoute(
                path: ':id',
                name: 'featureBoardItem',
                builder: (context, state) => FeatureBoardDetailScreen(
                  requestId: state.pathParameters['id']!,
                  initialItem: state.extra is FeatureBoardItem
                      ? state.extra as FeatureBoardItem
                      : null,
                ),
              ),
            ],
          ),
          // Home screen widgets; also opened by mitlist:///you/widgets. Only
          // where the platform has widgets (not web or desktop).
          GoRoute(
            path: 'widgets',
            name: 'widgets',
            redirect: (context, state) =>
                ref.read(widgetBridgeProvider).isSupported ? null : '/you',
            builder: (context, state) => const WidgetsScreen(),
          ),
          // Plan 072's moments, played at every tempo: debug builds only.
          if (kDebugMode)
            GoRoute(
              path: 'moments',
              name: 'moments',
              builder: (context, state) => const MomentsPage(),
            ),
          // Shared household calendars: connect calendars, choose what each
          // household sees. A full page (more than a sheet's worth).
          GoRoute(
            path: 'calendars',
            name: 'sharedCalendars',
            builder: (context, state) => const SharedCalendarsScreen(),
          ),
          // A former member's money with a household they left (D-82).
          GoRoute(
            path: 'former-money',
            name: 'formerHouseholdMoney',
            builder: (context, state) => FormerHouseholdMoneyScreen(
              groupId: state.uri.queryParameters['id'] ?? '',
              householdName: state.uri.queryParameters['name'] ?? '',
              currency: state.uri.queryParameters['currency'] ?? 'USD',
            ),
          ),
          GoRoute(
            path: 'integrations/home-assistant',
            name: 'homeAssistantConnections',
            builder: (context, state) => const HomeAssistantConnectionsScreen(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'homeAssistantConnectionNew',
                builder: (context, state) =>
                    const HomeAssistantConnectionCreateScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/scanner',
        name: 'scanner',
        builder: (context, state) => Consumer(
          builder: (context, routeRef, _) {
            final preferred = routeRef.watch(currentGroupIdProvider);
            final groups = routeRef.watch(cachedGroupsProvider).asData?.value;
            return ScannerScreen(
              groupId: groups == null
                  ? preferred
                  : resolveActiveGroupId(groups, preferred),
            );
          },
        ),
      ),
    ],
  );

  if (kIsWeb) {
    final back =
        BrowserBack(router: router, rootNavigatorKey: _rootNavigatorKey);
    WidgetsBinding.instance.addObserver(back);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(back));
  }

  // Feed the feedback sheet's page attribution: record every location change
  // so submissions can report the screen the user was on (and came from).
  router.routerDelegate.addListener(() {
    final location = router.routerDelegate.currentConfiguration.uri.toString();
    RouteHistory.record(location);
    ErrorReporter()
        .noteRoute(router.routerDelegate.currentConfiguration.fullPath);
    // Leaving a screen ends its sync session. Read lazily so building the
    // router never waits on (or depends on) the outbox coordinator; it only
    // flushes when the location really changed and writes are queued.
    ref
        .read(outboxCoordinatorProvider)
        .valueOrNull
        ?.onLocationChanged(location);
  });

  return router;
});

/// What a page was opened with, when it is still that. In a browser it is not
/// after Back and Forward: the history keeps text only, so a page gets its
/// `extra` back as plain JSON or not at all, and loads its own data.
T? extraAs<T extends Object>(Object? extra) => extra is T ? extra : null;

const _lastShellTabKey = 'nav_last_tab_index';

/// Forgets the remembered bottom-nav tab so the next entry into the shell
/// lands on the hub.
///
/// Onboarding calls this before handing over: the shell restores the tab the
/// last session ended on, which silently overrode the explicit "go to the
/// board" navigation and dropped a freshly created household into whatever
/// tab happened to be last.
Future<void> resetLastShellTab() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setInt(_lastShellTabKey, 0);
}

/// The area a shell branch shows; null for Home (branch 0), which is always
/// in the bar. Branches follow [AppArea]'s order after Home.
AppArea? areaForShellBranch(int branch) =>
    branch <= 0 || branch > AppArea.values.length
        ? null
        : AppArea.values[branch - 1];

/// Forgets the remembered tab when it is [area]'s, so a cold start doesn't
/// reopen an area the person just took out of their bar.
Future<void> forgetLastShellTabIf(AppArea area) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getInt(_lastShellTabKey) ?? 0;
  if (areaForShellBranch(saved) == area) {
    await prefs.setInt(_lastShellTabKey, 0);
  }
}

/// Tabs built underneath a page that is already showing (the first launch's
/// list, a list opened from a link) keep their hands off the keyboard focus
/// until they are first on top: their navigators ask for it as they are
/// built, which took it from the add line being typed in. In a browser that
/// closes the field's connection, and the letters typed meanwhile are gone.
class _FocusOnceShown extends StatefulWidget {
  const _FocusOnceShown({required this.child});

  final Widget child;

  @override
  State<_FocusOnceShown> createState() => _FocusOnceShownState();
}

class _FocusOnceShownState extends State<_FocusOnceShown> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    // Not again once shown: a sheet over a tab gives its field back.
    if (!_shown) _shown = ModalRoute.isCurrentOf(context) ?? true;
    // A scope of its own: a navigator's pages also ask through the scope
    // they are in.
    return FocusScope(canRequestFocus: _shown, child: widget.child);
  }
}

/// Whether the shell may open the tab the last session ended on. Only when the
/// app was opened as such: an address in the browser ([openedAt], the
/// platform's first route: a reload, a bookmark, another tab) names its own
/// page, also when that page is Home.
bool restoresLastTab({required String openedAt, required int openedBranch}) =>
    openedBranch == 0 &&
    (openedAt.isEmpty || openedAt == Navigator.defaultRouteName);

class BottomNavScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;
  const BottomNavScaffold({super.key, required this.navigationShell});

  @override
  ConsumerState<BottomNavScaffold> createState() => _BottomNavScaffoldState();
}

class _BottomNavScaffoldState extends ConsumerState<BottomNavScaffold> {
  bool _restored = false;

  /// Nav motion stays off until the tab the user left on has been restored and
  /// painted. Otherwise every cold start opens on Home and then slides across
  /// to wherever they actually were, which is choreography nobody asked for.
  bool _navMotionArmed = false;

  /// The branch the shell was mounted on. Non-zero means something navigated
  /// here on purpose (a push notification, a deep link), and the last-tab
  /// restore below must not drag the user somewhere else.
  late final int _initialIndex = widget.navigationShell.currentIndex;

  late final bool _restores = restoresLastTab(
    openedAt: WidgetsBinding.instance.platformDispatcher.defaultRouteName,
    openedBranch: _initialIndex,
  );

  /// The tab [_restoreLastTab] is about to open: until it has, the bar marks
  /// that tab and Home stays unpainted, so a start does not flash Home.
  int? _restoring;

  @override
  void initState() {
    super.initState();
    final saved = loadedPrefs?.getInt(_lastShellTabKey) ?? 0;
    if (_restores && saved > 0 && saved < 5) _restoring = saved;
    _markCurrentTabVisited();
    _restoreLastTab();
  }

  @override
  void didUpdateWidget(covariant BottomNavScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Tab screens only start loading once their index is in
    // shellVisitedTabsProvider (see shell_tab_load.dart). _onTap marks it for
    // bar taps, but a branch change from go()/goNamed() — a notification tap,
    // a deep link, the hub's shortcuts — bypasses the bar entirely and used to
    // leave the destination on its skeleton until the user tapped away and
    // back. Mark every branch change, whoever caused it.
    if (widget.navigationShell.currentIndex !=
        oldWidget.navigationShell.currentIndex) {
      _markCurrentTabVisited();
    }
  }

  void _markCurrentTabVisited() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      markShellTabVisited(ref, widget.navigationShell.currentIndex);
    });
  }

  Future<void> _restoreLastTab() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getInt(_lastShellTabKey) ?? 0;
    if (!mounted || _restored) return;
    _restored = true;
    final onHome = _restores && widget.navigationShell.currentIndex == 0;
    if (onHome && saved != 0 && saved < 5) {
      widget.navigationShell.goBranch(saved);
      markShellTabVisited(ref, saved);
    }
    if (_restoring != null) setState(() => _restoring = null);
    _armNavMotion();
  }

  /// Arms nav motion one frame after the restore, so the restored tab paints
  /// in place first and only genuine navigation animates.
  void _armNavMotion() {
    if (_navMotionArmed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _navMotionArmed) return;
      setState(() => _navMotionArmed = true);
    });
  }

  void _onTap(int index) {
    // Tapping the tab you're already on pops that branch back to its root —
    // the standard escape hatch out of a detail page, and the only thing that
    // makes the press feedback on an active tab mean something.
    if (index == widget.navigationShell.currentIndex) {
      widget.navigationShell.goBranch(index, initialLocation: true);
      return;
    }
    markShellTabVisited(ref, index);
    widget.navigationShell.goBranch(index);
    SharedPreferences.getInstance()
        .then((p) => p.setInt(_lastShellTabKey, index));
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    if (groupId != null && groupId.isNotEmpty) {
      ref.watch(groceryGraphSyncProvider(groupId));
      ref.watch(householdLiveProvider(groupId));
    }
    final badgeData = ref.watch(navBadgeCountsProvider);
    final visibleAreas = ref.watch(visibleAreasProvider);
    final current = _restoring ?? widget.navigationShell.currentIndex;

    final l10n = AppLocalizations.of(context)!;

    // Home, then the areas this person uses. A branch reached some other way
    // (a notification, a deep link) keeps its tab while it is open, so the
    // bar never highlights a tab that isn't the screen on show.
    final allItems = [
      MitlistNavItem(iconName: 'home', label: l10n.navHome),
      MitlistNavItem(
        iconName: 'clipboardDocumentList',
        label: l10n.navChores,
        badgeCount: badgeData.choreCount,
      ),
      MitlistNavItem(iconName: 'restaurant', label: l10n.navKitchen),
      MitlistNavItem(
        iconName: 'banknotes',
        label: l10n.navMoney,
        badgeCount: badgeData.settlementCount,
      ),
      MitlistNavItem(iconName: 'listBullet', label: l10n.navLists),
    ];
    final branches = [
      for (var b = 0; b < allItems.length; b++)
        if (b == 0 ||
            b == current ||
            visibleAreas.contains(areaForShellBranch(b)))
          b,
    ];

    // Android back handling for the bottom-nav shell. Without this, pressing
    // system-back at the root of a tab falls through to the root navigator and
    // exits the app — on *any* tab, which reads as "back randomly quits the
    // app." Routes pushed inside a branch (e.g. list detail) are popped by
    // their own navigator first, so this only runs once a tab is at its root:
    // from a non-Home tab it returns to Home; from Home it lets the app exit.
    return PopScope(
      canPop: widget.navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _onTap(0);
      },
      child: Scaffold(
        body: Visibility.maintain(
          visible: _restoring == null,
          child: ShellBranchSwitcher(
            index: widget.navigationShell.currentIndex,
            animate: _navMotionArmed,
            child: widget.navigationShell,
          ),
        ),
        bottomNavigationBar: MitlistBottomNav(
          currentIndex: branches.indexOf(current),
          animate: _navMotionArmed,
          onTap: (i) => _onTap(branches[i]),
          items: [for (final b in branches) allItems[b]],
        ),
      ),
    );
  }
}
