import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/router_redirect.dart';
import 'package:mitlist/screens/auth/join_landing_screen.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';

/// The join page as the app's router builds it: the path's code, and the
/// query's accept flag.
Future<void> _open(WidgetTester tester, String location, FakeGroupService fake,
    {InviteStatus status = InviteStatus.valid,
    void Function()? eachFrame}) async {
  fake.previewResult = InvitePreview(
    code: 'SUNNY-TACO',
    groupId: 'g1',
    groupName: 'Flat 3B',
    memberCount: 3,
    expiresAt: DateTime.utc(2030, 1, 1),
    status: status,
  );
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/join/:code',
        name: 'joinLanding',
        builder: (context, state) => JoinLandingScreen(
          code: state.pathParameters['code']!,
          autoAccept: state.uri.queryParameters['accept'] == '1',
        ),
      ),
      GoRoute(
        path: '/home',
        name: 'home',
        builder: (context, state) => const Scaffold(body: Text('HOME')),
      ),
    ],
  );
  addTearDown(router.dispose);
  final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  addTearDown(db.close);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((ref) => true),
      groupServiceProviderAsync.overrideWith((ref) async => fake),
      appDatabaseProvider.overrideWithValue(db),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  for (var i = 0; i < 12; i++) {
    eachFrame?.call();
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('signing in from an invite heads for the invite, already accepted', () {
    expect(acceptInvitePath('sunny-taco'), '/join/sunny-taco?accept=1');
    final result = resolveAppRedirect(const AppRedirectInput(
      location: '/login',
      queryParameters: {'invite': 'SUNNY-TACO'},
      authBootstrapLoading: false,
      authState: true,
    ));
    expect(result.redirect, '/join/SUNNY-TACO?accept=1');
  });

  testWidgets(
      'someone who said yes on the way in lands in the household without '
      'a second yes', (tester) async {
    final fake = FakeGroupService();
    await _open(tester, '/join/sunny-taco?accept=1', fake, eachFrame: () {
      // Nothing to read or press flashes by on the way in.
      expect(find.text('Decline'), findsNothing);
      expect(find.text('Flat 3B'), findsNothing);
    });

    expect(fake.joinCalls.single.code, 'SUNNY-TACO');
    expect(find.text('Accept invite'), findsNothing);
    expect(find.text("You're in."), findsOneWidget);
  });

  testWidgets('a link opened while signed in still asks first', (tester) async {
    final fake = FakeGroupService();
    await _open(tester, '/join/sunny-taco', fake);

    expect(fake.joinCalls, isEmpty);
    expect(find.text('Accept invite'), findsOneWidget);
  });

  testWidgets('an expired invite is not joined on the way in', (tester) async {
    final fake = FakeGroupService();
    await _open(tester, '/join/sunny-taco?accept=1', fake,
        status: InviteStatus.expired);

    expect(fake.joinCalls, isEmpty);
    expect(find.text('This invite has expired. Ask for a fresh one.'),
        findsOneWidget);
  });
}
