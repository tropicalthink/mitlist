import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, listRepositoryProvider;
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/screens/auth/onboarding_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/a11y.dart';

const _newGroupId = '33333333-3333-3333-3333-333333333333';

class _FakeGroupService implements GroupService {
  Group? created;
  String? joinedWith;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      const [];

  @override
  Future<Group> createGroup(CreateGroupRequest request) async {
    created = Group(
      id: _newGroupId,
      name: request.name,
      isPersonal: false,
      memberCount: 1,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    return created!;
  }

  @override
  Future<Group> joinGroup(JoinGroupRequest request) async {
    joinedWith = request.code;
    return Group(
      id: '44444444-4444-4444-4444-444444444444',
      name: 'Flat 3B',
      isPersonal: false,
      memberCount: 3,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<GroupInvite> inviteMember(
    String groupId,
    InviteMemberRequest request,
  ) async {
    return GroupInvite(
      id: 'invite-1',
      groupId: groupId,
      code: 'SUNNY-TACO',
      expiresAt: DateTime.utc(2027, 1, 1),
      usedBy: null,
      usedAt: null,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The household is made, but its answer to the first go is lost.
class _LostAnswer extends _FakeGroupService {
  final made = <Group>[];

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      List.of(made);

  @override
  Future<Group> createGroup(CreateGroupRequest request) async {
    final group = await super.createGroup(request);
    made.add(group);
    if (made.length == 1) throw Exception('connection closed');
    return group;
  }
}

/// A household with no lists yet: a joiner goes Home.
/// A household's lists: none until the onboarding makes its first one.
class _FirstList implements ListRepository {
  CreateListRequest? created;

  @override
  Future<int> refreshLists(String groupId,
          {int limit = 200, int offset = 0}) async =>
      0;

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async => const [];

  @override
  Future<ItemList> createListOfflineFirst(CreateListRequest request) async {
    created = request;
    return ItemList(
      id: 'local-groceries',
      groupId: request.groupId,
      name: request.name,
      type: 'shopping',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // A signed-in person, so the areas they pick are saved under their id.
    SharedPreferences.setMockInitialValues({'user_data': '{"id":"me-1"}'});
  });

  /// The screen under a router with a Home marker, a fake group service and
  /// an in-memory database (creating or joining seeds the household cache).
  Future<_FakeGroupService> pumpOnboarding(WidgetTester tester,
      {bool largeTextGerman = false}) async {
    if (largeTextGerman) {
      useSmallPhone(tester);
    } else {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }
    final service = _FakeGroupService();
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(
          path: '/onboarding',
          builder: (context, state) => const OnboardingScreen(),
        ),
        GoRoute(
          path: '/home',
          name: 'home',
          builder: (context, state) => const Scaffold(body: Text('HOME')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => const []),
          groupServiceProviderAsync.overrideWith((ref) async => service),
          appDatabaseProvider.overrideWithValue(db),
          listRepositoryProvider.overrideWith((ref) async => _NoLists()),
          // A server without guest_start: the household is named here.
          serverProvidersAnswerProvider.overrideWith((ref) async => {}),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: largeTextGerman ? MitlistTheme.light : null,
          locale: largeTextGerman ? a11yLocale : null,
          builder: largeTextGerman ? largeText : null,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return service;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// Name → create, leaving the invite beat on screen.
  Future<_FakeGroupService> createHousehold(WidgetTester tester) async {
    final service = await pumpOnboarding(tester);
    await tester.enterText(find.byType(TextField).first, 'Flat 4B');
    await tester.pumpAndSettle();
    await tap(tester, 'Create household');
    return service;
  }

  group('OnboardingScreen', () {
    for (final lost in [false, true]) {
      testWidgets(
          'on a guest_start server nothing is asked: Home and Groceries are '
          'made and the list opens${lost ? ', one household when its answer '
              'is lost' : ''}', (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final service = lost ? _LostAnswer() : _FakeGroupService();
        final lists = _FirstList();
        final db = AppDatabase(drift.DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ));
        addTearDown(db.close);
        final router = GoRouter(
          initialLocation: '/onboarding',
          routes: [
            GoRoute(
              path: '/onboarding',
              builder: (context, state) => const OnboardingScreen(),
            ),
            GoRoute(
              path: '/lists/:listId',
              builder: (context, state) => Scaffold(
                  body: Text('LIST ${state.pathParameters['listId']} '
                      '${state.uri.query}')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            cachedGroupsProvider.overrideWith((ref) async => const []),
            groupServiceProviderAsync.overrideWith((ref) async => service),
            appDatabaseProvider.overrideWithValue(db),
            listRepositoryProvider.overrideWith((ref) async => lists),
            serverProvidersAnswerProvider
                .overrideWith((ref) async => {'guest_start': true}),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Name your household'), findsNothing);
        expect(service.created?.name, 'Home');
        expect(lists.created?.name, 'Groceries');
        expect(find.text('LIST local-groceries add=1&start=1'), findsOneWidget);
        if (service is _LostAnswer) expect(service.made, hasLength(1));
      });
    }

    testWidgets('360 dp, 200 % text, German: fits, targets 44 dp, labelled',
        (tester) async {
      await pumpOnboarding(tester, largeTextGerman: true);
      await expectAccessibleTapTargets(tester);
      // The code alternative, opened in place.
      await tester.tap(find.text('Hast du einen Einladungscode?'));
      await tester.pumpAndSettle();
      await expectAccessibleTapTargets(tester);
    });

    testWidgets('holds the board until membership resolves, then shows choose',
        (tester) async {
      final groupsCompleter = Completer<List<Group>>();
      addTearDown(() {
        if (!groupsCompleter.isCompleted) {
          groupsCompleter.complete(const []);
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedGroupsProvider.overrideWith((ref) => groupsCompleter.future),
            serverProvidersAnswerProvider.overrideWith((ref) async => {}),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const OnboardingScreen(),
          ),
        ),
      );
      await tester.pump();

      // Membership unknown: the bare board holds, no create/join flash that
      // would have to be yanked away from an existing account.
      expect(find.text('Create household'), findsNothing);
      expect(find.text('Have an invite code?'), findsNothing);

      // Slow check: the hint paper appears rather than dead cork.
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('Opening your household…'), findsOneWidget);

      groupsCompleter.complete(const []);
      await tester.pumpAndSettle();

      expect(find.text('Opening your household…'), findsNothing);
      // Naming and creating on one screen, a code one quiet tap away.
      expect(find.text('Have an invite code?'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Create household'), findsOneWidget);
    });

    testWidgets('the code field hint reads as an example, not a filled code',
        (tester) async {
      await pumpOnboarding(tester);
      await tap(tester, 'Have an invite code?');
      final field = tester.widget<TextField>(find.byType(TextField).last);
      expect(field.decoration?.hintText, startsWith('e.g.'));
    });

    testWidgets('redirects to home when user already has a household',
        (tester) async {
      // Deliberately no `isPersonal`: the backend never serializes that field,
      // so this is what a real household looks like after `GET /groups`. The
      // old `isPersonal == false` check failed exactly this shape and re-ran
      // onboarding on every OAuth sign-in.
      final household = Group(
        id: '11111111-1111-1111-1111-111111111111',
        name: 'Flat 4B',
        memberCount: 2,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

      final router = GoRouter(
        initialLocation: '/onboarding',
        routes: [
          GoRoute(
            path: '/onboarding',
            builder: (context, state) => const OnboardingScreen(),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (context, state) =>
                const Scaffold(body: Text('HOME_MARKER')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedGroupsProvider.overrideWith((ref) async => [household]),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('HOME_MARKER'), findsOneWidget);
      expect(find.text('Create household'), findsNothing);
    });

    testWidgets('joining with a pasted link goes straight home',
        (tester) async {
      final service = await pumpOnboarding(tester);
      await tap(tester, 'Have an invite code?');

      // Whatever people were sent works: the link turns into its code.
      await tester.enterText(
        find.byType(TextField).last,
        'https://app.mitlist.me/join/sunny-taco',
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Join');

      expect(service.joinedWith, 'SUNNY-TACO');
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('a British device starts the household in pounds',
        (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('en', 'GB')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await pumpOnboarding(tester);

      expect(find.text('Currency: GBP'), findsOneWidget);
    });

    testWidgets('create flow: name, invite or later, then Home',
        (tester) async {
      final service = await pumpOnboarding(tester);

      expect(find.text('Name your household'), findsOneWidget);
      // The currency is a guess shown in a line, not a question.
      expect(find.text('Currency: USD'), findsOneWidget);
      await tap(tester, 'Change');
      expect(find.text('Currency: USD'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'Flat 4B');
      await tester.pumpAndSettle();
      await tap(tester, 'Create household');

      expect(service.created?.name, 'Flat 4B');
      expect(find.text('Bring in your flatmates'), findsOneWidget);
      // The code reads as one line, as it is typed.
      expect(find.text('SUNNY-TACO'), findsOneWidget);

      // Inviting can wait: Home's checklist asks again. "What will you use
      // mitlist for?" is no longer asked here (D-53): it is a quiet step on
      // Home's checklist, and until it is answered every area shows.
      await tap(tester, 'Later');

      expect(find.text('What will you use mitlist for?'), findsNothing);
      expect(find.text('HOME'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('app_areas:me-1'), isNull);
    });

    testWidgets('copying the link counts as inviting and says Continue',
        (tester) async {
      // A clipboard that accepts the copy.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await createHousehold(tester);
      expect(find.text('Later'), findsOneWidget);

      await tap(tester, 'Copy link');

      expect(find.text('Continue'), findsOneWidget);
    });
  });
}
