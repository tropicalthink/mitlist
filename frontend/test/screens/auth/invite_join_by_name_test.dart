import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A server that makes guests and remembers what the new guest asked for.
class _Auth implements AuthService {
  String? guestInvite;
  bool guestCreated = false;
  UpdateUserRequest? named;

  @override
  Future<TokenPair> createGuest({
    bool rememberMe = true,
    String? inviteCode,
    String? firstName,
    String? language,
    String? timeZone,
  }) async {
    guestCreated = true;
    guestInvite = inviteCode;
    return TokenPair(
      accessToken: 'a',
      refreshToken: 'r',
      user: User(
        id: '22222222-2222-2222-2222-222222222222',
        email: 'guest_1@mitlist.local',
        firstName: 'Brave',
        lastName: 'Guest',
        isActive: true,
        isVerified: true,
        isGuest: true,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
  }

  @override
  Future<User> updateMe(UpdateUserRequest request) async {
    named = request;
    return User(
      id: '22222222-2222-2222-2222-222222222222',
      email: 'guest_1@mitlist.local',
      firstName: request.firstName ?? 'Brave',
      lastName: request.lastName ?? 'Guest',
      isActive: true,
      isVerified: true,
      isGuest: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Groups implements GroupService {
  _Groups({this.expired = false});
  final bool expired;

  @override
  Future<PublicInvitePreview> previewInvitePublic(String code) async =>
      PublicInvitePreview(
        householdName: 'Flat 3B',
        inviterName: 'Sam',
        memberCount: 3,
        status: expired ? InviteStatus.expired : InviteStatus.valid,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

typedef _Providers = OAuthProviderAvailability;

_Providers _server({bool guest = true, SignupMode signup = SignupMode.open}) =>
    (
      google: true,
      apple: false,
      password: true,
      guest: guest,
      passwordReset: true,
      signup: signup,
    );

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required _Auth auth,
  _Groups? groups,
  _Providers? server,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    initialLocation: '/welcome?invite=sunny-taco',
    routes: [
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
    ],
  );
  addTearDown(router.dispose);
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => auth),
        groupServiceProviderAsync
            .overrideWith((ref) async => groups ?? _Groups()),
        oauthProvidersProvider.overrideWith((ref) async => server ?? _server()),
      ],
      child: Builder(builder: (context) {
        container = ProviderScope.containerOf(context);
        return MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        );
      }),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'an invitee joins with just a name: a guest is made with the invite, '
      'named, and sent to the household without a second yes', (tester) async {
    final auth = _Auth();
    final container = await _pump(tester, auth: auth);

    expect(find.text('Sam invited you'), findsOneWidget);
    expect(find.text('Join Flat 3B'), findsOneWidget);
    expect(find.text('Your name'), findsOneWidget);
    // No account needed for this door, and the page says so.
    expect(
      find.text('No email or password needed. You can add them later.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '  Ada Lovelace ');
    await tester.pump();
    await tester.ensureVisible(find.text('Join Flat 3B'));
    await tester.tap(find.text('Join Flat 3B'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(auth.guestCreated, isTrue);
    expect(auth.guestInvite, 'SUNNY-TACO');
    expect(auth.named?.firstName, 'Ada');
    expect(auth.named?.lastName, 'Lovelace');
    expect(container.read(authStateProvider), isTrue);
    expect(container.read(isGuestProvider), isTrue);
    expect(container.read(pendingAuthNavigationProvider),
        '/join/SUNNY-TACO?accept=1');
  });

  // An omitted last name kept the guest's generated one: "Sam Guest".
  testWidgets('a one-word name clears the last name', (tester) async {
    final auth = _Auth();
    await _pump(tester, auth: auth);
    await tester.enterText(find.byType(TextField), 'Ada');
    await tester.pump();
    await tester.ensureVisible(find.text('Join Flat 3B'));
    await tester.tap(find.text('Join Flat 3B'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(auth.named?.firstName, 'Ada');
    expect(auth.named?.lastName, '');
  });

  testWidgets('Join waits for a name', (tester) async {
    final auth = _Auth();
    await _pump(tester, auth: auth);
    await tester.ensureVisible(find.text('Join Flat 3B'));
    await tester.tap(find.text('Join Flat 3B'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(auth.guestCreated, isFalse);
  });

  testWidgets('Google is one tap in, and an account stays one tap away',
      (tester) async {
    await _pump(tester, auth: _Auth());
    expect(find.text("Continue with Google"), findsOneWidget);
    expect(find.text('Sign in to join'), findsOneWidget);
    // A form for a new account is not a door here: the name is (D-79).
    expect(find.text('Create account to join'), findsNothing);
  });

  testWidgets('a server without guests keeps the account doors only',
      (tester) async {
    await _pump(tester, auth: _Auth(), server: _server(guest: false));
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Create account to join'), findsOneWidget);
    expect(find.text('Sign in to join'), findsOneWidget);
  });

  testWidgets('a closed server offers no name door', (tester) async {
    await _pump(tester,
        auth: _Auth(), server: _server(signup: SignupMode.closed));
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('an expired invite offers no name door', (tester) async {
    await _pump(tester, auth: _Auth(), groups: _Groups(expired: true));
    expect(find.text('This invite has expired'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
