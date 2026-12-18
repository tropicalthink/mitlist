import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, listRepositoryProvider;
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/auth/onboarding_screen.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Groups implements GroupService {
  CreateGroupRequest? created;
  String? joinedWith;

  @override
  Future<Group> createGroup(CreateGroupRequest request) async {
    created = request;
    return Group(
      id: '33333333-3333-3333-3333-333333333333',
      name: request.name,
      memberCount: 1,
      currency: request.currency,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<Group> joinGroup(JoinGroupRequest request) async {
    joinedWith = request.code;
    return Group(
      id: '44444444-4444-4444-4444-444444444444',
      name: 'Flat 3B',
      memberCount: 3,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<GroupInvite> inviteMember(String id, InviteMemberRequest r) async =>
      GroupInvite(
        id: 'i1',
        groupId: id,
        code: 'SUNNY-TACO',
        expiresAt: DateTime.utc(2027, 1, 1),
        usedBy: null,
        usedAt: null,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoLists implements ListRepository {
  @override
  Future<int> refreshLists(String groupId,
          {int limit = 200, int offset = 0}) async =>
      0;

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Auth implements AuthService {
  _Auth(this.me);
  final User? me;

  @override
  User? get cachedMe => me;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

User _user(String first, {bool guest = false}) => User(
      id: 'me-1',
      email: guest ? 'guest_1@mitlist.local' : 'ada@example.com',
      firstName: first,
      lastName: guest ? 'Guest' : 'Lovelace',
      isActive: true,
      isVerified: true,
      isGuest: guest,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

Future<_Groups> _pump(WidgetTester tester,
    {User? me, Locale device = const Locale('en', 'US'), Locale? app}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  tester.platformDispatcher.localeTestValue = device;
  tester.platformDispatcher.localesTestValue = [device];
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  final groups = _Groups();
  final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  addTearDown(db.close);
  final router = GoRouter(
    initialLocation: '/onboarding',
    routes: [
      GoRoute(path: '/onboarding', builder: (c, s) => const OnboardingScreen()),
      GoRoute(
          path: '/home',
          name: 'home',
          builder: (c, s) => const Scaffold(body: Text('HOME'))),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cachedGroupsProvider.overrideWith((ref) async => const []),
      groupServiceProviderAsync.overrideWith((ref) async => groups),
      authServiceProviderAsync
          .overrideWith((ref) async => _Auth(me ?? _user('Ada'))),
      appDatabaseProvider.overrideWithValue(db),
      listRepositoryProvider.overrideWith((ref) async => _NoLists()),
      serverProvidersAnswerProvider.overrideWith((ref) async => {}),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: app,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.pumpAndSettle();
  return groups;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

String _field(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField).first).controller!.text;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({
        'user_data': '{"id":"me-1"}',
      }));

  testWidgets(
      'creating takes one screen: the name comes suggested and Create makes it',
      (tester) async {
    final groups = await _pump(tester);

    expect(find.text('Name your household'), findsOneWidget);
    expect(find.text('Create a household'), findsNothing);
    expect(_field(tester), "Ada's home");

    await _tap(tester, 'Create household');
    expect(groups.created?.name, "Ada's home");
    expect(find.text('Bring in your flatmates'), findsOneWidget);
  });

  testWidgets('the suggestion is easy to replace', (tester) async {
    final groups = await _pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Flat 4B');
    await tester.pumpAndSettle();
    await _tap(tester, 'Create household');
    expect(groups.created?.name, 'Flat 4B');
  });

  testWidgets('the suggestion speaks the app language', (tester) async {
    await _pump(tester,
        device: const Locale('de', 'DE'), app: const Locale('de'));
    expect(_field(tester), 'Zuhause von Ada');
  });

  testWidgets("a guest's made-up name is not used for the household",
      (tester) async {
    await _pump(tester, me: _user('Brave', guest: true));
    expect(_field(tester), isEmpty);
  });

  testWidgets("the currency follows the device's region, not the language",
      (tester) async {
    final groups = await _pump(tester, device: const Locale('en', 'GB'));
    expect(find.text('Currency: GBP'), findsOneWidget);
    await _tap(tester, 'Create household');
    expect(groups.created?.currency, 'GBP');
  });

  testWidgets('a Swiss German device starts in francs', (tester) async {
    await _pump(tester,
        device: const Locale('de', 'CH'), app: const Locale('de'));
    expect(find.text('Währung: CHF'), findsOneWidget);
  });

  testWidgets('a code is the quiet alternative, and joining still goes home',
      (tester) async {
    final groups = await _pump(tester);
    expect(find.text('Have an invite code?'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await _tap(tester, 'Have an invite code?');
    await tester.enterText(
        find.byType(TextField).last, 'https://app.mitlist.me/join/sunny-taco');
    await tester.pumpAndSettle();
    await _tap(tester, 'Join');

    expect(groups.joinedWith, 'SUNNY-TACO');
    expect(find.text('HOME'), findsOneWidget);
  });
}
