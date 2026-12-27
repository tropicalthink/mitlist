import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'config/api_config.dart';
import 'providers/app_link_provider.dart';
import 'providers/home_widgets_provider.dart' show widgetBridgeProvider;
import 'providers/auth_provider.dart';
import 'providers/group_provider.dart' show cachedGroupsProvider;
import 'providers/oauth_provider.dart' show serverProvidersAnswerProvider;
import 'widgets/mitlist_bottom_nav.dart';
import 'widgets/reading_width.dart';
import 'widgets/shell_branch_switcher.dart';
import 'providers/household_live_provider.dart';
import 'providers/nav_badge_provider.dart';
import 'providers/app_areas_provider.dart';
import 'providers/initial_sync_provider.dart';
import 'providers/outbox_provider.dart' show outboxCoordinatorProvider;
import 'providers/grocery_provider.dart' show groceryGraphSyncProvider;
import 'services/error_reporter.dart';
import 'services/read_tabs_ahead.dart' deferred as ahead;
import 'services/tabs_ahead.dart' show AheadReader;
import 'utils/active_group_context.dart';
import 'utils/app_link_intent.dart';
import 'utils/server_link.dart';
import 'utils/handover_code.dart';
import 'utils/browser_back.dart';
import 'utils/route_history.dart';
import 'utils/shell_tab_load.dart';
import 'utils/when_quiet.dart';

import 'moments/moments_page.dart';
import 'l10n/app_localizations.dart';
import 'models/recipe_edit_start.dart';
import 'pages/app_pages.dart';
import 'router_redirect.dart';
import 'screens/auth/join_landing_screen.dart';
import 'screens/auth/session_bootstrap_screen.dart';
import 'pages/welcome_page.dart';
import 'screens/lists/list_detail_screen.dart';
import 'screens/page_not_found_screen.dart';
import 'screens/pinwall/pinwall_board_page.dart';
import 'utils/loaded_prefs.dart';
import 'utils/silent_failure.dart';
import 'widgets/side_nav.dart';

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

/// A page outside the first screen, by its route name (pages/app_pages.dart).
/// A tab that lays itself out in columns on a wide window.
GoRouterPageBuilder _widePage(GoRouterWidgetBuilder builder) =>
    (context, state) => MaterialPage<void>(
          key: state.pageKey,
          name: state.name,
          arguments: widePage,
          child: builder(context, state),
        );

GoRouterWidgetBuilder _page(PageArea area, String name) =>
    (context, state) => areaPage(area, name, state);

final routerProvider = Provider<GoRouter>((ref) {
  ref.watch(authBootstrapListenerProvider);
  // The page someone signed out on. The next to sign in here may be someone
  // else (a guest going to their own account), to whom it says "gone".
  var signedOut = false;
  String? leftBehind;
  ref.listen<bool>(authStateProvider, (previous, next) {
    leftBehind = null;
    signedOut = !next && previous == true && !ref.read(sessionLostProvider);
    if (next && ref.read(sessionLostProvider)) {
      ref.read(sessionLostProvider.notifier).state = false;
    }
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
      // A link that names another mitlist server asks about it first.
      final connect = connectRedirect(
        state.uri,
        isWeb: ApiConfig.isWeb,
        webAppUrl: () =>
            webAppUrlOf(ref.read(serverProvidersAnswerProvider).valueOrNull),
      );
      if (connect != null) return connect;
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
      if (signedOut) leftBehind ??= resume;
      if (resume != null &&
          resume != leftBehind &&
          ref.read(pendingAuthNavigationProvider) == null) {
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
          child: ReadingWidth(child: WelcomePage()),
        ),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: _page(PageArea.account, 'login'),
      ),
      GoRoute(
        path: '/signup',
        name: 'signup',
        builder: _page(PageArea.account, 'signup'),
      ),
      GoRoute(
        // Landing for the link in the sign-up email. Reachable signed out
        // (a new account) and signed in (a guest proving their address), so
        // router_redirect lists it as an auth route and never bounces it.
        path: '/verify',
        name: 'verifyEmail',
        builder: _page(PageArea.account, 'verifyEmail'),
      ),
      GoRoute(
        // Landing for the link in the password reset email. Saving the new
        // password signs the person in.
        path: '/reset-password',
        name: 'resetPassword',
        builder: _page(PageArea.account, 'resetPassword'),
      ),
      GoRoute(
        // A link or QR code of another mitlist server; on a self-hosted
        // server's web app, that code itself. Signed in or not, so
        // router_redirect lists it as public.
        path: '/connect',
        name: 'connect',
        builder: _page(PageArea.account, 'connect'),
      ),
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        builder: _page(PageArea.account, 'onboarding'),
      ),
      GoRoute(
        path: '/auth/callback',
        name: 'oauthCallback',
        builder: _page(PageArea.account, 'oauthCallback'),
      ),
      GoRoute(
        path: '/share-target',
        name: 'shareTarget',
        builder: _page(PageArea.lists, 'shareTarget'),
      ),
      GoRoute(
        // Public: a shared recipe renders for signed-out visitors too, so
        // router_redirect exempts this prefix from the /welcome bounce.
        path: '/r/:token',
        name: 'sharedRecipe',
        parentNavigatorKey: _rootNavigatorKey,
        builder: _page(PageArea.kitchen, 'sharedRecipe'),
      ),
      GoRoute(
        // The paywall, one household at a time. Above the shell rather than
        // inside a branch: it is a flow of its own, and the bottom bar would
        // invite someone to wander off halfway through it.
        path: '/premium/:groupId',
        name: 'premium',
        parentNavigatorKey: _rootNavigatorKey,
        builder: _page(PageArea.you, 'premium'),
      ),
      GoRoute(
        path: '/join/:code',
        name: 'joinLanding',
        parentNavigatorKey: _rootNavigatorKey,
        // The same link carries a person to their other device.
        builder: (context, state) => isHandoverPath(state.uri.path)
            ? _page(PageArea.account, 'handover')(context, state)
            : JoinLandingScreen(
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
                pageBuilder: _widePage(_page(PageArea.home, 'home')),
                routes: [
                  GoRoute(
                    path: 'groups',
                    name: 'groupsList',
                    builder: _page(PageArea.home, 'groupsList'),
                  ),
                  // The whole household feed (Home's "See all"); ?group=
                  // picks the household, default the active one.
                  GoRoute(
                    path: 'activity',
                    name: 'activityFeed',
                    builder: _page(PageArea.home, 'activityFeed'),
                  ),
                  // The whole pinwall; a note's reminder opens it on that
                  // note (?note=<id>).
                  GoRoute(
                    path: 'pinwall',
                    name: 'pinwallBoard',
                    pageBuilder: (context, state) => pinwallBoardPage(
                      key: state.pageKey,
                      child: areaPage(PageArea.home, 'pinwallBoard', state),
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
                builder: _page(PageArea.chores, 'chores'),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _recipesNavKey,
            routes: [
              GoRoute(
                path: '/recipes',
                name: 'recipes',
                builder: _page(PageArea.kitchen, 'recipes'),
                routes: [
                  GoRoute(
                    path: 'create',
                    name: 'recipeCreate',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: _page(PageArea.kitchen, 'recipeCreate'),
                  ),
                  GoRoute(
                    path: 'meal-plan',
                    name: 'mealPlan',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: _page(PageArea.kitchen, 'mealPlan'),
                  ),
                  GoRoute(
                    path: 'cookbooks',
                    name: 'cookbooks',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: _page(PageArea.kitchen, 'cookbooks'),
                    routes: [
                      GoRoute(
                        path: ':collectionId',
                        name: 'cookbookDetail',
                        parentNavigatorKey: _rootNavigatorKey,
                        builder: _page(PageArea.kitchen, 'cookbookDetail'),
                        routes: [
                          GoRoute(
                            path: 'add',
                            name: 'cookbookAddRecipes',
                            parentNavigatorKey: _rootNavigatorKey,
                            builder:
                                _page(PageArea.kitchen, 'cookbookAddRecipes'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(
                    path: ':recipeId',
                    name: 'recipeDetail',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: _page(PageArea.kitchen, 'recipeDetail'),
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
                        builder: _page(PageArea.kitchen, 'recipeEdit'),
                      ),
                      GoRoute(
                        path: 'cook',
                        name: 'recipeCook',
                        parentNavigatorKey: _rootNavigatorKey,
                        builder: _page(PageArea.kitchen, 'recipeCook'),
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
                builder: _page(PageArea.money, 'money'),
                routes: [
                  GoRoute(
                    path: 'recurring',
                    name: 'recurringExpenses',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: _page(PageArea.money, 'recurringExpenses'),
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
                pageBuilder: _widePage(_page(PageArea.lists, 'lists')),
                routes: [
                  GoRoute(
                    path: 'shopping-trip',
                    name: 'shoppingTrip',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: _page(PageArea.lists, 'shoppingTrip'),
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
        builder: _page(PageArea.calendar, 'calendar'),
      ),
      // Root-level on purpose. The weekly digest notification opens this from
      // the inbox, which also lives outside the stateful shell; a shell-branch
      // route pushed from there duplicates the branch navigator GlobalKeys.
      GoRoute(
        path: '/weekly-summary/:groupId',
        name: 'weeklySummary',
        builder: _page(PageArea.you, 'weeklySummary'),
      ),
      GoRoute(
        path: '/you',
        name: 'you',
        builder: _page(PageArea.you, 'you'),
        routes: [
          // Household settings: a page, reachable from You, Home's household
          // menu and anything that says "settings", "members" or "invite".
          GoRoute(
            path: 'household',
            name: 'householdSettings',
            builder: _page(PageArea.you, 'householdSettings'),
          ),
          // Your data: exports, product events, OCR training, deleting the
          // account. About and support: premium, feedback, terms, version.
          GoRoute(
            path: 'data',
            name: 'yourData',
            builder: _page(PageArea.you, 'yourData'),
          ),
          GoRoute(
            path: 'handover',
            name: 'handoverCode',
            builder: _page(PageArea.you, 'handoverCode'),
          ),
          GoRoute(
            path: 'about',
            name: 'about',
            builder: _page(PageArea.you, 'about'),
          ),
          GoRoute(
            // For the person who runs a self-hosted server, from About.
            path: 'server',
            name: 'serverStatus',
            builder: _page(PageArea.you, 'serverStatus'),
          ),
          GoRoute(
            path: 'notifications',
            name: 'notifications',
            builder: _page(PageArea.you, 'notifications'),
          ),
          GoRoute(
            path: 'notification-preferences',
            name: 'notificationPreferences',
            builder: _page(PageArea.you, 'notificationPreferences'),
          ),
          GoRoute(
            path: 'feature-board',
            name: 'featureBoard',
            builder: _page(PageArea.you, 'featureBoard'),
            routes: [
              GoRoute(
                path: ':id',
                name: 'featureBoardItem',
                builder: _page(PageArea.you, 'featureBoardItem'),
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
            builder: _page(PageArea.you, 'widgets'),
          ),
          // A page the app dropped, which the third tips email still links to
          // in people's inboxes: the list, where the store is chosen.
          GoRoute(
            path: 'shopping-locations',
            redirect: (context, state) => '/lists',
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
            builder: _page(PageArea.you, 'sharedCalendars'),
          ),
          // A former member's money with a household they left (D-82).
          GoRoute(
            path: 'former-money',
            name: 'formerHouseholdMoney',
            builder: _page(PageArea.money, 'formerHouseholdMoney'),
          ),
          GoRoute(
            path: 'integrations/home-assistant',
            name: 'homeAssistantConnections',
            builder: _page(PageArea.you, 'homeAssistantConnections'),
            routes: [
              GoRoute(
                path: 'new',
                name: 'homeAssistantConnectionNew',
                builder: _page(PageArea.you, 'homeAssistantConnectionNew'),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/scanner',
        name: 'scanner',
        builder: _page(PageArea.scanner, 'scanner'),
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

  /// What the other tabs open with is read once this screen is done: after
  /// the launch refresh, when nothing has been drawn for a moment.
  WhenQuiet? _aheadSoon;
  AheadReader? _aheadReader;

  void _readAhead([Duration quiet = const Duration(milliseconds: 400)]) {
    _aheadSoon?.cancel();
    _aheadSoon = null;
    final status = ref.read(initialSyncProvider);
    if (status != InitialSyncStatus.done &&
        status != InitialSyncStatus.failed) {
      return;
    }
    _aheadSoon = WhenQuiet(quiet: quiet, () async {
      try {
        await ahead.loadLibrary();
      } catch (_) {
        return; // Its file did not arrive: every tab reads for itself.
      }
      if (!mounted) return;
      final reader = _aheadReader ??= ahead.TabsAheadReader(
        ProviderScope.containerOf(context, listen: false),
        // Not in the middle of what is being done.
        onStale: () => _readAhead(const Duration(seconds: 5)),
      );
      // MaterialLocalizations counts from Sunday, 0; the reader from Monday, 1.
      final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
      await reader.read(firstWeekday: first == 0 ? DateTime.sunday : first);
    });
  }

  @override
  void dispose() {
    _aheadSoon?.cancel();
    _aheadReader?.close();
    super.dispose();
  }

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
    _readAhead();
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
    ref
      ..listen(initialSyncProvider, (_, __) => _readAhead())
      ..listen(currentGroupIdProvider, (_, __) => _readAhead());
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

    final side = SideNav.fits(context);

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
        // The same widgets round the tabs at every width: they are kept when
        // the window is made wider or narrower.
        body: Row(
          children: [
            if (side)
              SideNav(
                currentIndex: branches.indexOf(current),
                onTap: (i) => _onTap(branches[i]),
                items: [for (final b in branches) allItems[b]],
              ),
            Expanded(
              key: const ValueKey('tabs'),
              child: BesideSideNav(
                child: Visibility.maintain(
                  visible: _restoring == null,
                  child: ShellBranchSwitcher(
                    index: widget.navigationShell.currentIndex,
                    animate: _navMotionArmed,
                    child: widget.navigationShell,
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: side
            ? null
            : MitlistBottomNav(
                currentIndex: branches.indexOf(current),
                animate: _navMotionArmed,
                onTap: (i) => _onTap(branches[i]),
                items: [for (final b in branches) allItems[b]],
              ),
      ),
    );
  }
}
