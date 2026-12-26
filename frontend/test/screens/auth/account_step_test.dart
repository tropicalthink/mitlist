import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/signup_screen.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth implements AuthService {
  final verified = <String>[];

  @override
  Future<RegistrationResult> register(RegisterRequest request,
          {bool rememberMe = true}) async =>
      const RegistrationResult(verificationRequired: true, claim: 'c1');

  @override
  Future<TokenPair> verifyEmail(String token,
      {bool rememberMe = true, String? claim}) async {
    verified.add(token);
    return TokenPair(
      accessToken: 'a',
      refreshToken: 'r',
      user: User(
        id: 'u1',
        email: 'ada@example.com',
        firstName: 'Ada',
        lastName: 'Lovelace',
        isActive: true,
        isVerified: true,
        isGuest: false,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<_Auth> _pump(WidgetTester tester, String location,
    {bool guest = true}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final auth = _Auth();
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
          path: '/welcome',
          name: 'welcome',
          builder: (c, s) => const WelcomeScreen()),
      GoRoute(
          path: '/signup',
          name: 'signup',
          builder: (c, s) => const SignupScreen()),
      GoRoute(
          path: '/login',
          name: 'login',
          builder: (c, s) => const Scaffold(body: Text('LOGIN'))),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authServiceProviderAsync.overrideWith((ref) async => auth),
      // A server without guest_start: the account-first welcome (D-79).
      serverProvidersAnswerProvider.overrideWith((ref) async => {}),
      oauthProvidersProvider.overrideWith((ref) async => (
            google: true,
            apple: true,
            password: true,
            guest: guest,
            passwordReset: true,
            signup: SignupMode.open,
          )),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.pumpAndSettle();
  return auth;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label).first);
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Get started opens the account step', (tester) async {
    await _pump(tester, '/welcome');
    await _tap(tester, 'Get started');
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('the account step offers a guest start when the server has one',
      (tester) async {
    await _pump(tester, '/signup');
    expect(find.text('Continue as guest'), findsOneWidget);
  });

  testWidgets(
      'email is one of the account doors; the guest start is a quiet line',
      (tester) async {
    await _pump(tester, '/signup');
    final email = tester.widget<AppButton>(
        find.widgetWithText(AppButton, 'Sign up with email'));
    final google = tester.widget<AppButton>(
        find.widgetWithText(AppButton, 'Continue with Google'));
    expect(email.variant, google.variant);
    expect(email.size, google.size);

    final guest = tester
        .widget<AppButton>(find.widgetWithText(AppButton, 'Continue as guest'));
    expect(guest.variant, AppButtonVariant.ghost);
    expect(guest.size, AppButtonSize.sm);
    expect(find.text('Just looking?'), findsOneWidget);
    // Nothing on the account step shouts: no solid button before the form.
    expect(
        tester
            .widgetList<AppButton>(find.byType(AppButton))
            .where((b) => b.variant == AppButtonVariant.solid),
        isEmpty);
  });

  testWidgets('the code step says what to do and verifies once the code is in',
      (tester) async {
    final auth = await _pump(tester, '/signup?email=1');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ada Lovelace');
    await tester.enterText(fields.at(1), 'ada@example.com');
    await tester.enterText(fields.at(2), 'correct horse battery');
    await _tap(tester, 'Create account');

    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.text('Create your account'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'abcd 2345');
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(auth.verified, ['ABCD2345']);
  });

  testWidgets('a mistyped address is corrected without starting over',
      (tester) async {
    await _pump(tester, '/signup?email=1');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ada Lovelace');
    await tester.enterText(fields.at(1), 'ada@exmaple.com');
    await tester.enterText(fields.at(2), 'correct horse battery');
    await _tap(tester, 'Create account');
    await _tap(tester, 'Use a different address');

    expect(find.text('Create your account'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'ada@exmaple.com'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Ada Lovelace'), findsOneWidget);
  });

  testWidgets('a short code waits for Verify', (tester) async {
    final auth = await _pump(tester, '/signup?email=1');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ada Lovelace');
    await tester.enterText(fields.at(1), 'ada@example.com');
    await tester.enterText(fields.at(2), 'correct horse battery');
    await _tap(tester, 'Create account');
    await tester.enterText(find.byType(TextField).first, 'ABCD');
    await tester.pumpAndSettle();
    expect(auth.verified, isEmpty);
  });
}
