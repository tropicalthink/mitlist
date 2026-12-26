import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/join_household_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GuestAuthService implements AuthService {
  _GuestAuthService({required this.user});

  final User user;
  bool guestCreated = false;

  @override
  Future<TokenPair> createGuest({
    bool rememberMe = true,
    String? inviteCode,
    String? firstName,
    String? language,
    String? timeZone,
  }) async {
    guestCreated = true;
    return TokenPair(
      accessToken: 'guest-access',
      refreshToken: 'guest-refresh',
      user: user,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A device whose guest the server signed out.
class _LostGuest implements AuthService {
  @override
  String? get localDataOwner => 'http://server old-guest';
  @override
  String? get lostGuestName => 'Sam';
  @override
  Future<bool> isAuthenticated() async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Answers the signed-out invite lookup; a null [result] fails it the way
/// an unknown code (404) or a dropped connection does.
class _PreviewGroupService implements GroupService {
  _PreviewGroupService(this.result);

  final PublicInvitePreview? result;
  Exception failure = Exception('invite not found');
  final List<String> calls = [];

  @override
  Future<PublicInvitePreview> previewInvitePublic(String code) async {
    calls.add(code);
    final preview = result;
    if (preview == null) throw failure;
    return preview;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The welcome screen opened from an invite link, with [service] behind the
/// preview lookup.
Future<void> _pumpInviteWelcome(
  WidgetTester tester,
  _PreviewGroupService service, {
  String? code = 'sunny-taco',
  AuthService? auth,
  Map<String, dynamic>? answer,
}) async {
  final router = GoRouter(
    initialLocation: code == null ? '/welcome' : '/welcome?invite=$code',
    routes: [
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => service),
        if (auth != null)
          authServiceProviderAsync.overrideWith((ref) async => auth),
        if (answer != null)
          serverProvidersAnswerProvider.overrideWith((ref) async => answer),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final guestUser = User(
    id: '22222222-2222-2222-2222-222222222222',
    email: 'guest@example.com',
    firstName: 'Guest',
    lastName: 'User',
    isActive: true,
    isVerified: false,
    isGuest: true,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('WelcomeScreen', () {
    testWidgets('preserves invite when navigating to login', (tester) async {
      final router = GoRouter(
        initialLocation: '/welcome?invite=SUNNY-TACO',
        routes: [
          GoRoute(
            path: '/welcome',
            name: 'welcome',
            builder: (context, state) => const WelcomeScreen(),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (context, state) => Scaffold(
              body: Text('login:${state.uri.queryParameters['invite']}'),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign in to join'));
      await tester.pumpAndSettle();

      expect(find.text('login:SUNNY-TACO'), findsOneWidget);
    });

    testWidgets('preserves invite when navigating to signup', (tester) async {
      final router = GoRouter(
        initialLocation: '/welcome?invite=SUNNY-TACO',
        routes: [
          GoRoute(
            path: '/welcome',
            name: 'welcome',
            builder: (context, state) => const WelcomeScreen(),
          ),
          GoRoute(
            path: '/signup',
            name: 'signup',
            builder: (context, state) => Scaffold(
              body: Text('signup:${state.uri.queryParameters['invite']}'),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create account to join'));
      await tester.pumpAndSettle();

      expect(find.text('signup:SUNNY-TACO'), findsOneWidget);
    });

    // The long-deferred "guest continue with invite" case (plans/048 stage
    // 7): re-deferred. An invitee is offered an account or sign-in, never a
    // guest door; whether a guest may join through an invite stays a product
    // question, and this pins today's answer.
    testWidgets('invite landing does not offer guest continue', (tester) async {
      final authService = _GuestAuthService(user: guestUser);
      final router = GoRouter(
        initialLocation: '/welcome?invite=SUNNY-TACO',
        routes: [
          GoRoute(
            path: '/welcome',
            name: 'welcome',
            builder: (context, state) => const WelcomeScreen(),
          ),
        ],
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProviderAsync.overrideWith((ref) async => authService),
          ],
          child: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return MaterialApp.router(
                routerConfig: router,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Continue as guest'), findsNothing);
      expect(find.text('Create account to join'), findsOneWidget);
      expect(find.text('Sign in to join'), findsOneWidget);
      expect(authService.guestCreated, isFalse);
      expect(container.read(authStateProvider), isFalse);
      expect(
        container.read(pendingAuthNavigationProvider),
        isNull,
      );
    });

    // A server without guest_start (D-79): the account step first.
    testWidgets('get started opens the account step', (tester) async {
      final router = GoRouter(
        initialLocation: '/welcome',
        routes: [
          GoRoute(
            path: '/welcome',
            name: 'welcome',
            builder: (context, state) => const WelcomeScreen(),
          ),
          GoRoute(
            path: '/signup',
            name: 'signup',
            builder: (context, state) => const Scaffold(body: Text('signup')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            serverProvidersAnswerProvider.overrideWith((ref) async => {}),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // This server makes no guests: no guest door.
      expect(find.text('Continue as guest'), findsNothing);

      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      expect(find.text('signup'), findsOneWidget);
    });

    testWidgets('an invite link on a guest_start server still shows the invite',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/welcome?invite=SUNNY-TACO',
        routes: [
          GoRoute(
            path: '/welcome',
            name: 'welcome',
            builder: (context, state) => const WelcomeScreen(),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            serverProvidersAnswerProvider
                .overrideWith((ref) async => {'guest_start': true}),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The invite is what they came for, not a list of their own.
      expect(find.text('What do you need?'), findsNothing);
      expect(find.text('SUNNY-TACO'), findsOneWidget);
    });

    testWidgets(
        'an invite that ran out asks for no account: a newer code, or a list '
        'of their own', (tester) async {
      await _pumpInviteWelcome(
        tester,
        _PreviewGroupService(const PublicInvitePreview(
          householdName: 'Flat 3B',
          memberCount: 3,
          status: InviteStatus.expired,
        )),
        answer: {'guest': true, 'guest_start': true, 'password': true},
      );
      expect(find.text('This invite has expired'), findsOneWidget);
      expect(find.text('SUNNY-TACO'), findsNothing);
      expect(find.text('Create account to join'), findsNothing);
      expect(find.text('Sign in to join'), findsNothing);
      expect(find.text('I have an account'), findsOneWidget);
      expect(find.text('Start a list of my own'), findsOneWidget);

      await tester.tap(find.text('I have a newer code'));
      await tester.pumpAndSettle();
      expect(find.byType(JoinHouseholdSheet), findsOneWidget);
    });

    testWidgets(
        'a closed server offers no list of their own to someone whose invite '
        'ran out', (tester) async {
      await _pumpInviteWelcome(
        tester,
        _PreviewGroupService(const PublicInvitePreview(
          householdName: 'Flat 3B',
          memberCount: 3,
          status: InviteStatus.expired,
        )),
        answer: {'guest': true, 'password': true, 'signup': 'invite'},
      );
      expect(find.text('I have a newer code'), findsOneWidget);
      expect(find.text('Start a list of my own'), findsNothing);
    });

    testWidgets(
        'a guest the server signed out hears how they get back in, not that '
        'they should sign in to an account they never had', (tester) async {
      await _pumpInviteWelcome(
        tester,
        _PreviewGroupService(null),
        code: null,
        auth: _LostGuest(),
        answer: {'guest': true, 'guest_start': true, 'password': true},
      );
      expect(find.text('Welcome back, Sam'), findsOneWidget);
      expect(find.text('Get started'), findsNothing);
      await tester.tap(find.text('Enter a code'));
      await tester.pumpAndSettle();
      expect(find.byType(JoinHouseholdSheet), findsOneWidget);
    });

    testWidgets('on a new invite their name is filled in', (tester) async {
      await _pumpInviteWelcome(
        tester,
        _PreviewGroupService(const PublicInvitePreview(
          householdName: 'Flat 3B',
          memberCount: 3,
          status: InviteStatus.valid,
        )),
        auth: _LostGuest(),
        answer: {'guest': true, 'guest_start': true, 'password': true},
      );
      expect(find.widgetWithText(TextField, 'Sam'), findsOneWidget);
    });

    testWidgets('have an account goes to login', (tester) async {
      final router = GoRouter(
        initialLocation: '/welcome',
        routes: [
          GoRoute(
            path: '/welcome',
            name: 'welcome',
            builder: (context, state) => const WelcomeScreen(),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (context, state) => const Scaffold(body: Text('login')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            serverProvidersAnswerProvider.overrideWith((ref) async => {}),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('I have an account'));
      await tester.pumpAndSettle();

      expect(find.text('login'), findsOneWidget);
    });
  });

  group('WelcomeScreen invite preview', () {
    testWidgets('names who sent the invite and where it leads', (tester) async {
      final service = _PreviewGroupService(const PublicInvitePreview(
        householdName: 'Flat 3B',
        inviterName: 'Sam',
        memberCount: 3,
        status: InviteStatus.valid,
      ));
      await _pumpInviteWelcome(tester, service);

      expect(service.calls, ['SUNNY-TACO']);
      expect(find.text('Sam invited you'), findsOneWidget);
      expect(find.text('to Flat 3B \u00b7 3 people'), findsOneWidget);
      expect(find.text("You're invited"), findsNothing);
      // The code and the two doors stay.
      expect(find.text('SUNNY-TACO'), findsOneWidget);
      expect(find.text('Create account to join'), findsOneWidget);
      expect(find.text('Sign in to join'), findsOneWidget);
    });

    testWidgets('without an inviter it still names the household',
        (tester) async {
      await _pumpInviteWelcome(
        tester,
        _PreviewGroupService(const PublicInvitePreview(
          householdName: 'Flat 3B',
          memberCount: 1,
          status: InviteStatus.valid,
        )),
      );

      expect(find.text("You're invited"), findsOneWidget);
      expect(find.text('Join Flat 3B to share lists, chores and money.'),
          findsOneWidget);
    });

    testWidgets('an expired invite says so', (tester) async {
      await _pumpInviteWelcome(
        tester,
        _PreviewGroupService(const PublicInvitePreview(
          householdName: 'Flat 3B',
          inviterName: 'Sam',
          memberCount: 3,
          status: InviteStatus.expired,
        )),
      );

      expect(find.text('This invite has expired'), findsOneWidget);
      expect(find.text('Ask Sam for a new link.'), findsOneWidget);
      expect(find.text('Sam invited you'), findsNothing);
      expect(find.text('Create account to join'), findsNothing);
    });

    testWidgets('a code the server does not know reads as expired',
        (tester) async {
      await _pumpInviteWelcome(
          tester,
          _PreviewGroupService(null)
            ..failure =
                const ApiException('invite not found', code: 'not_found'));

      expect(find.text('This invite has expired'), findsOneWidget);
    });

    testWidgets('a failed lookup keeps the generic invite', (tester) async {
      await _pumpInviteWelcome(tester, _PreviewGroupService(null));

      expect(find.text("You're invited"), findsOneWidget);
      expect(
        find.text('Join the household to share lists, chores, and money.'),
        findsOneWidget,
      );
      expect(find.text('Create account to join'), findsOneWidget);
    });
  });
}
