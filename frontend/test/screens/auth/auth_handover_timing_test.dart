import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/login_screen.dart';
import 'package:mitlist/screens/auth/onboarding_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/frame_clock.dart';

class _SignInAuthService implements AuthService {
  @override
  Future<TokenPair> login(LoginRequest request,
          {bool rememberMe = true}) async =>
      const TokenPair(accessToken: 'a', refreshToken: 'r');

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _app(Widget home, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

/// How long the auth flow holds a person between "it worked" and the app.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a successful sign-in hands over to the app within 250 ms',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late ProviderContainer container;
    await tester.pumpWidget(_app(
      Builder(builder: (context) {
        container = ProviderScope.containerOf(context);
        return const LoginScreen();
      }),
      [
        authServiceProviderAsync
            .overrideWith((ref) async => _SignInAuthService()),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    ));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.enterText(find.byType(TextField).at(0), 'me@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'secret123');
    await tester.tap(find.text('Sign in'));
    final ms = await pumpUntil(tester, () => container.read(authStateProvider));
    // ignore: avoid_print
    print('A3 sign-in to signed-in state: $ms ms');
    expect(ms, lessThanOrEqualTo(266));
  });

  group('onboarding choices', () {
    late AppDatabase db;
    setUp(() {
      db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
    });
    tearDown(() => db.close());

    bool landed(WidgetTester tester) =>
        find.text('Create a household').evaluate().isNotEmpty &&
        !tester.binding.hasScheduledFrame;

    testWidgets('land within 300 ms when the cached membership answers',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_app(const OnboardingScreen(), [
        cachedGroupsProvider.overrideWith((ref) async => const <Group>[]),
        appDatabaseProvider.overrideWithValue(db),
      ]));
      final ms = await pumpUntil(tester, () => landed(tester));
      // ignore: avoid_print
      print('A3 onboarding, cached membership: $ms ms');
      // The 300 ms entrance starts on the screen's first frame.
      expect(ms, lessThanOrEqualTo(350));
    });

    testWidgets(
        'land within 300 ms for a new account while the network never answers',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final never = Completer<List<Group>>();
      addTearDown(() => never.complete(const []));
      await tester.pumpWidget(_app(const OnboardingScreen(), [
        cachedGroupsProvider.overrideWith((ref) => never.future),
        appDatabaseProvider.overrideWithValue(db),
        newAccountProvider.overrideWith((ref) => true),
      ]));
      final ms = await pumpUntil(tester, () => landed(tester));
      // ignore: avoid_print
      print('A3 onboarding, new account on a dead network: $ms ms');
      // The 300 ms entrance starts on the screen's first frame.
      expect(ms, lessThanOrEqualTo(350));
    });
  });
}
