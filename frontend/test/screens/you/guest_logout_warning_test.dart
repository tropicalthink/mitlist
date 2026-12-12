import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/you/account_screen.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../frontend_flows_test.dart' show FakeNotificationService;
import 'support/guest_account_harness.dart';

/// A guest account has no password and no provider behind it: once logged
/// out, nobody can sign back into it. Log out says so before it happens and
/// offers to make the account real instead.
class _LeavingGuest extends GuestAuth {
  int logouts = 0;

  @override
  Future<void> logout() async => logouts++;
}

Future<GoRouter> _pump(WidgetTester tester, _LeavingGuest auth) async {
  await tester.binding.setSurfaceSize(const Size(1200, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final router = GoRouter(initialLocation: '/you', routes: [
    GoRoute(path: '/you', builder: (_, __) => const AccountScreen()),
    GoRoute(
      path: '/welcome',
      name: 'welcome',
      builder: (_, __) => const Text('WELCOME'),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((ref) => true),
      cachedGroupsProvider.overrideWith((ref) async => const []),
      appDatabaseProvider.overrideWithValue(db),
      authServiceProviderAsync.overrideWith((ref) async => auth),
      notificationServiceProviderAsync
          .overrideWith((ref) async => FakeNotificationService()),
      oauthProvidersProvider.overrideWith((ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: true,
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
  await settle(tester);
  return router;
}

String _location(GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.toString();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a guest tapping Log out is asked first and stays signed in',
      (tester) async {
    final auth = _LeavingGuest();
    final router = await _pump(tester, auth);

    await tapText(tester, 'Log out');

    expect(find.text('Log out anyway'), findsOneWidget);
    expect(auth.logouts, 0);
    expect(_location(router), '/you');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Log out anyway signs the guest out', (tester) async {
    final auth = _LeavingGuest();
    final router = await _pump(tester, auth);

    await tapText(tester, 'Log out');
    await tapText(tester, 'Log out anyway');

    expect(auth.logouts, 1);
    expect(_location(router), '/welcome');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Create account opens the upgrade instead of signing out',
      (tester) async {
    final auth = _LeavingGuest();
    final router = await _pump(tester, auth);

    await tapText(tester, 'Log out');
    await tapText(tester, 'Create account');

    expect(find.text('Create your account'), findsOneWidget,
        reason: 'the email upgrade sheet is open');
    expect(auth.logouts, 0);
    expect(_location(router), '/you');
    await tester.pump(const Duration(seconds: 10));
  });
}
