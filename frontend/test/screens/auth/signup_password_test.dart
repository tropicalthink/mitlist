import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/signup_screen.dart';
import 'package:mitlist/services/auth_service.dart';

/// Covers the registration password rules (the complexity policy, and that
/// it is not reachable past the form), the single password field with its
/// show/hide button (plans/048 stage 6), and that a successful registration
/// asks for the emailed code on the same screen.
///
/// The default auth service override throws deliberately — every password
/// case here must be rejected by client-side validation before any network
/// call is attempted. If one of them ever fails with `UnimplementedError`,
/// the form let a bad password through to the API.
Future<void> _pumpSignup(
  WidgetTester tester, {
  AuthService? authService,
  SignupMode signup = SignupMode.open,
  String initialLocation = '/signup',
}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/signup',
        name: 'signup',
        builder: (context, state) => const SignupScreen(),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const SizedBox.shrink(),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProviderAsync.overrideWith(
          (ref) async =>
              authService ??
              (throw UnimplementedError('network must not be used')),
        ),
        // Password-only: no provider buttons, so the form is unfolded from
        // the first frame and these cases reach it without a tap.
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: false,
            passwordReset: true,
            signup: signup,
          ),
        ),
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

Future<void> _fillForm(WidgetTester tester, {required String password}) async {
  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), 'Ada Lovelace');
  await tester.enterText(fields.at(1), 'ada@example.com');
  await tester.enterText(fields.at(2), password);
  await tester.pump();
}

Future<void> _submit(WidgetTester tester) async {
  // The solid button variant renders its label uppercased.
  await tester.tap(find.text('Create account'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

class _FakeAuthService implements AuthService {
  _FakeAuthService({
    this.result = const RegistrationResult(verificationRequired: true),
  });

  final RegistrationResult result;
  RegisterRequest? registered;
  bool loginCalled = false;

  @override
  Future<RegistrationResult> register(
    RegisterRequest request, {
    bool rememberMe = true,
  }) async {
    registered = request;
    return result;
  }

  /// The account cannot sign in before its email is confirmed, so sign-up
  /// must never try.
  @override
  Future<TokenPair> login(
    LoginRequest request, {
    bool rememberMe = true,
  }) {
    loginCalled = true;
    throw StateError('sign-up must not sign in before the code step');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Records what the code step sends back: the sign-up it resends and the
/// sign-up it proves.
class _CodeStepAuthService extends _FakeAuthService {
  _CodeStepAuthService()
      : super(
          result: RegistrationResult.fromJson({
            'verification_required': true,
            'claim': 'claim-of-this-sign-up',
          }),
        );

  String? resentClaim;
  String? verifiedClaim;

  @override
  Future<void> resendEmailVerification(String email, {String? claim}) async {
    resentClaim = claim;
  }

  @override
  Future<TokenPair> verifyEmail(
    String token, {
    bool rememberMe = true,
    String? claim,
  }) async {
    verifiedClaim = claim;
    return const TokenPair(accessToken: 'access', refreshToken: 'refresh');
  }
}

void main() {
  testWidgets(
      'one password field, with a show/hide button instead of a '
      'confirmation field', (tester) async {
    await _pumpSignup(tester);
    expect(find.text('CONFIRM PASSWORD'), findsNothing);
    // name, email, password
    expect(find.byType(TextField), findsNWidgets(3));

    final password = find.byType(TextField).at(2);
    expect(tester.widget<TextField>(password).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<TextField>(password).obscureText, isFalse);
    expect(find.byTooltip('Hide password'), findsOneWidget);
  });

  testWidgets('states the one rule: at least 10 characters', (tester) async {
    await _pumpSignup(tester);
    expect(find.text('At least 10 characters'), findsOneWidget);
  });

  testWidgets('blocks 9 characters, however mixed', (tester) async {
    final auth = _FakeAuthService();
    await _pumpSignup(tester, authService: auth);
    await _fillForm(tester, password: 'Pa0!aaaaa');
    await _submit(tester);

    expect(
        find.text('Password must be at least 10 characters.'), findsOneWidget);
    expect(auth.registered, isNull);
  });

  testWidgets('accepts 10 plain characters', (tester) async {
    final auth = _FakeAuthService();
    await _pumpSignup(tester, authService: auth);
    await _fillForm(tester, password: 'plainwords');
    await _submit(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(auth.registered?.password, 'plainwords');
  });

  testWidgets(
      'a valid registration asks for the emailed code on the same '
      'screen', (tester) async {
    final auth = _FakeAuthService();
    await _pumpSignup(tester, authService: auth);
    await _fillForm(tester, password: 'Passw0rd!!');
    await _submit(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(auth.registered?.email, 'ada@example.com');
    expect(auth.registered?.password, 'Passw0rd!!');
    expect(find.text('Enter the code we emailed to ada@example.com.'),
        findsOneWidget);
    expect(auth.loginCalled, isFalse);
  });

  testWidgets(
      'the code step resends and proves only the sign-up this screen '
      'made', (tester) async {
    final auth = _CodeStepAuthService();
    await _pumpSignup(tester, authService: auth);
    await _fillForm(tester, password: 'Passw0rd!!');
    await _submit(tester);
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(
        find.textContaining(RegExp('send a new code', caseSensitive: false)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(auth.resentClaim, 'claim-of-this-sign-up',
        reason: 'a resend must name this sign-up, not just the address');

    await tester.enterText(find.byType(TextField).last, 'ABCD2345');
    await tester.tap(find.text('Verify'));
    await tester.pump(const Duration(seconds: 1));
    expect(auth.verifiedClaim, 'claim-of-this-sign-up',
        reason: 'a code typed here must only prove this sign-up');
  });

  testWidgets(
      'a server without email signs the new account in instead of '
      'asking for a code', (tester) async {
    final auth = _FakeAuthService(
      result: const RegistrationResult(
        verificationRequired: false,
        session: TokenPair(accessToken: 'access', refreshToken: 'refresh'),
      ),
    );
    await _pumpSignup(tester, authService: auth);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SignupScreen)),
    );
    container.read(authStateProvider.notifier).state = false;

    await _fillForm(tester, password: 'Passw0rd!!');
    await _submit(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(auth.registered?.email, 'ada@example.com');
    expect(find.text('Enter the code we emailed to ada@example.com.'),
        findsNothing);
    expect(auth.loginCalled, isFalse);
    expect(container.read(authStateProvider), isTrue);
    expect(container.read(pendingAuthNavigationProvider), '/onboarding');
  });

  test('a token answer to register is a signed-in registration', () {
    final signedIn = RegistrationResult.fromJson({
      'access_token': 'a',
      'refresh_token': 'r',
      'user': null,
    });
    expect(signedIn.verificationRequired, isFalse);
    expect(signedIn.session?.accessToken, 'a');

    final pending = RegistrationResult.fromJson({
      'verification_required': true,
      'message': 'if the address can be registered, a code has been sent',
    });
    expect(pending.verificationRequired, isTrue);
    expect(pending.session, isNull);
  });

  group('sign-up modes (SIGNUP_MODE)', () {
    testWidgets('a closed server says so instead of offering the form',
        (tester) async {
      await _pumpSignup(tester, signup: SignupMode.closed);
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.authSignupClosedTitle), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('an invite-only server without an invite says how to get in',
        (tester) async {
      await _pumpSignup(tester, signup: SignupMode.invite);
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.authSignupInviteTitle), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('with an invite the form is there and sends the code',
        (tester) async {
      final auth = _FakeAuthService();
      await _pumpSignup(
        tester,
        authService: auth,
        signup: SignupMode.invite,
        initialLocation: '/signup?invite=ABCD2345',
      );
      await _fillForm(tester, password: 'Passw0rd!!');
      await _submit(tester);
      expect(auth.registered?.toJson()['invite_code'], 'ABCD2345');
    });
  });
}
