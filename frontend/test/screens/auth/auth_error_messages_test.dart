import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/pending_oauth.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/login_screen.dart';
import 'package:mitlist/screens/auth/oauth_callback_screen.dart';
import 'package:mitlist/screens/auth/signup_screen.dart';
import 'package:mitlist/screens/auth/verify_email_screen.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/sheets/email_verification_sheet.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the server answers with [status] and [body], as the auth service
/// hands it to a screen.
Exception _answer(int status, Map<String, dynamic> body) {
  final options = RequestOptions(path: '/auth');
  return apiException(DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: status,
      data: body,
    ),
  ));
}

/// No answer at all: offline, or the connection dropped.
Exception _offline() => apiException(DioException(
      requestOptions: RequestOptions(path: '/auth'),
      type: DioExceptionType.connectionError,
    ));

/// Every call fails with [failure].
class _FailingAuth implements AuthService {
  _FailingAuth(this.failure);

  final Exception failure;

  @override
  Future<TokenPair> login(LoginRequest request, {bool rememberMe = true}) =>
      Future.error(failure);

  @override
  Future<TokenPair> confirmPasswordReset(String token, String newPassword,
          {bool rememberMe = true}) =>
      Future.error(failure);

  @override
  Future<RegistrationResult> register(RegisterRequest request,
          {bool rememberMe = true}) =>
      Future.error(failure);

  @override
  Future<TokenPair> verifyEmail(String token,
          {bool rememberMe = true, String? claim}) =>
      Future.error(failure);

  @override
  Future<TokenPair> completeOAuthCallback({
    required String provider,
    required String code,
    required String redirectUri,
    required String state,
    String? idToken,
    bool rememberMe = true,
  }) =>
      Future.error(failure);

  @override
  PendingOAuth? get pendingOAuth => null;

  @override
  Future<String?> consumePendingOAuthNavigation() async => null;

  @override
  Future<void> clearPendingOAuth() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _de = Locale('de');

/// The server's refusal of a Google or Apple sign-in into an account whose
/// address nobody proved (`OAuthService`), and the German line for it.
const _unconfirmed = 'an account with this email already exists but its '
    'address was never confirmed; sign in with its email and password instead';
const _deUnconfirmed = 'Es gibt schon ein Konto mit dieser E-Mail-Adresse, '
    'aber die Adresse wurde nie bestätigt. Melde dich stattdessen mit E-Mail '
    'und Passwort an.';
final _l10n = lookupAppLocalizations(_de);

Future<void> _pump(WidgetTester tester, AuthService auth, Widget child,
    {SignupMode signup = SignupMode.open, GoRouter? router}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final overrides = [
    authServiceProviderAsync.overrideWith((ref) async => auth),
    oauthProvidersProvider.overrideWith((ref) async => (
          google: false,
          apple: false,
          password: true,
          guest: false,
          passwordReset: true,
          signup: signup,
        )),
  ];
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: router != null
        ? MaterialApp.router(
            locale: _de,
            theme: MitlistTheme.light,
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          )
        : MaterialApp(
            locale: _de,
            theme: MitlistTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: child,
          ),
  ));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _signIn(WidgetTester tester, AuthService auth) async {
  await _pump(tester, auth, const LoginScreen());
  await tester.enterText(find.byType(TextField).at(0), 'ada@example.com');
  await tester.enterText(find.byType(TextField).at(1), 'not her password');
  await tester.tap(find.text(_l10n.welcomeSignIn).last);
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('sign-in', () {
    testWidgets('a wrong password says so, in the reader\'s language',
        (tester) async {
      await _signIn(
          tester,
          _FailingAuth(_answer(400, {
            'error': 'validation_error',
            'message': 'invalid email or password',
          })));
      expect(find.text('E-Mail oder Passwort ist falsch.'), findsOneWidget);
    });

    testWidgets('too many tries says to wait, not to check the connection',
        (tester) async {
      await _signIn(
          tester,
          _FailingAuth(_answer(400, {
            'error': 'validation_error',
            'message': 'too many attempts, please wait and try again',
          })));
      expect(
          find.text('Zu viele Versuche. Warte ein paar Minuten und '
              'versuche es dann erneut.'),
          findsOneWidget);
    });

    testWidgets('the rate limiter\'s 429 says to wait too', (tester) async {
      await _signIn(
          tester, _FailingAuth(_answer(429, {'error': 'rate limit exceeded'})));
      expect(
          find.text('Zu viele Versuche. Warte ein paar Minuten und '
              'versuche es dann erneut.'),
          findsOneWidget);
    });

    testWidgets('offline says to check the connection', (tester) async {
      await _signIn(tester, _FailingAuth(_offline()));
      expect(find.text(_l10n.commonCheckConnection), findsOneWidget);
    });

    testWidgets('a wrong reset code says the code is wrong', (tester) async {
      await _pump(
          tester,
          _FailingAuth(_answer(400, {
            'error': 'validation_error',
            'message': 'invalid or expired token',
          })),
          const LoginScreen());
      await tester.tap(find.text(_l10n.authLoginForgotPassword));
      await _settle(tester);
      final fields = find.byType(TextField);
      final n = fields.evaluate().length;
      // The sheet's fields come last: email, code, password, confirmation.
      await tester.enterText(fields.at(n - 3), '123456');
      await tester.enterText(fields.at(n - 2), 'a long new password');
      await tester.enterText(fields.at(n - 1), 'a long new password');
      await tester.tap(find.text(_l10n.authLoginResetPasswordButton).last);
      await _settle(tester);
      expect(find.text(_l10n.authResetInvalidCode), findsOneWidget);
    });
  });

  testWidgets(
      'sign-up with an expired invite on an invite-only server explains the '
      'invite, not the connection', (tester) async {
    final router = GoRouter(
      initialLocation: '/signup?invite=OLDCODE',
      routes: [
        GoRoute(
            path: '/signup',
            name: 'signup',
            builder: (context, state) => const SignupScreen()),
        GoRoute(
            path: '/login',
            name: 'login',
            builder: (context, state) => const SizedBox.shrink()),
      ],
    );
    addTearDown(router.dispose);
    await _pump(
        tester,
        _FailingAuth(_answer(403, {
          'error': 'permission_denied',
          'message': 'new accounts on this server need an invite code',
        })),
        const SizedBox.shrink(),
        signup: SignupMode.invite,
        router: router);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ada Lovelace');
    await tester.enterText(fields.at(1), 'ada@example.com');
    await tester.enterText(fields.at(2), 'a long password');
    await tester.tap(find.text(_l10n.authSignupCreateAccount).last);
    await _settle(tester);
    expect(find.text(_l10n.authSignupInviteBody), findsOneWidget);
  });

  group('Google or Apple sign-in that failed', () {
    Future<void> callback(WidgetTester tester, String query) => _pump(
        tester,
        _FailingAuth(_offline()),
        OAuthCallbackScreen(
            uri: Uri.parse('https://app.example/auth/callback?$query')));

    testWidgets('cancelled at the provider says it was cancelled',
        (tester) async {
      await callback(tester, 'provider=google&error=access_denied');
      expect(find.text('Die Anmeldung wurde abgebrochen.'), findsOneWidget);
      expect(find.textContaining('access_denied'), findsNothing);
    });

    testWidgets('cancelled at Apple says it was cancelled', (tester) async {
      await callback(tester, 'provider=apple&error=user_cancelled_authorize');
      expect(find.text('Die Anmeldung wurde abgebrochen.'), findsOneWidget);
    });

    testWidgets('a server error names the provider, never the raw text',
        (tester) async {
      await callback(tester, 'provider=google&error=invalid+oauth+state');
      expect(
          find.text('Anmeldung mit Google fehlgeschlagen. Versuche es erneut '
              'oder melde dich anders an.'),
          findsOneWidget);
      expect(find.textContaining('oauth state'), findsNothing);
    });

    testWidgets('a closed server still says sign-up is closed', (tester) async {
      await callback(tester,
          'provider=google&error=new+accounts+are+closed+on+this+server');
      expect(find.text(_l10n.authSignupClosedBody), findsOneWidget);
    });

    testWidgets(
        'an account whose address was never confirmed says to use its '
        'password, never the raw text', (tester) async {
      await callback(
          tester,
          'provider=google&error='
          '${Uri.encodeQueryComponent(_unconfirmed)}');
      expect(
          find.text(_deUnconfirmed),
          findsOneWidget);
      expect(find.textContaining('never confirmed'), findsNothing);
    });

    testWidgets(
        'a Google account that signs in to someone else says so, never the '
        'raw text', (tester) async {
      await callback(
          tester,
          'provider=google&error=that+google+account+already+signs+in+to+'
          'another+mitlist+account');
      expect(
          find.text('Dieses Google-Konto gehört schon zu einem anderen '
              'mitlist-Konto. Versuche es mit einem anderen Google-Konto.'),
          findsOneWidget);
      expect(find.textContaining('already signs in'), findsNothing);
    });

    testWidgets(
        'the app\'s own callback request refused the same way says the same',
        (tester) async {
      await _pump(
          tester,
          _FailingAuth(_answer(409, {
            'error': 'conflict',
            'message': _unconfirmed,
          })),
          OAuthCallbackScreen(
              uri: Uri.parse(
                  'https://app.example/auth/callback?provider=google&code=c'
                  '&state=s')));
      expect(
          find.text(_deUnconfirmed),
          findsOneWidget);
      expect(find.textContaining('never confirmed'), findsNothing);
    });
  });

  group('the email code', () {
    Future<void> openSheet(WidgetTester tester, Exception failure) async {
      await _pump(
        tester,
        _FailingAuth(failure),
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showEmailVerificationSheet(
                  context: context, ref: ref, email: 'ada@example.com'),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).last, '123456');
      await tester.tap(find.text(_l10n.authVerifyButton).last);
      await _settle(tester);
    }

    testWidgets('offline says to check the connection, not that it expired',
        (tester) async {
      await openSheet(tester, _offline());
      expect(find.text(_l10n.commonCheckConnection), findsOneWidget);
      expect(find.text(_l10n.authVerifyInvalid), findsNothing);
    });

    testWidgets('a wrong code says it is invalid or expired', (tester) async {
      await openSheet(
          tester,
          _answer(400, {
            'error': 'validation_error',
            'message': 'invalid or expired verification code',
          }));
      expect(find.text(_l10n.authVerifyInvalid), findsOneWidget);
    });

    testWidgets('the emailed link, opened offline, says so', (tester) async {
      await _pump(tester, _FailingAuth(_offline()),
          const VerifyEmailScreen(token: '123456'));
      expect(find.text(_l10n.commonCheckConnection), findsOneWidget);
      expect(find.text(_l10n.authVerifyInvalid), findsNothing);
    });
  });
}
