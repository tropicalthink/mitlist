import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/notification_models.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/account_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/notifications/notification_preferences_screen.dart';
import 'package:mitlist/repositories/account_repository.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/notification_service.dart';
import 'package:mitlist/storage/app_database.dart';

class _PreferenceService implements NotificationService {
  _PreferenceService(this.preferences, {this.failUpdate = false});

  final List<NotificationPreferenceModel> preferences;
  final bool failUpdate;
  NotificationPreferenceModel? lastUpdated;

  @override
  Future<List<NotificationPreferenceModel>> getPreferences() async =>
      List.of(preferences);

  @override
  Future<void> updatePreference(NotificationPreferenceModel pref) async {
    if (failUpdate) {
      throw DioException(
        requestOptions: RequestOptions(path: '/notifications/preferences'),
        type: DioExceptionType.connectionError,
      );
    }
    lastUpdated = pref;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Toggles are queued through the account repository; give it an in-memory
/// database. With no sync-session hook it drains right away, like tests of
/// the other repositories.
(Override, AppDatabase) _accountRepo(NotificationService notifications) {
  final db = AppDatabase(
    drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  return (
    accountRepositoryProvider.overrideWith((ref) async => AccountRepository(
          db: db,
          updateMe: (_) async {},
          notifications: notifications,
        )),
    db,
  );
}

/// Who is signed in, for the tips card: none shows no card.
class _Auth implements AuthService {
  _Auth(this.me);
  final User? me;

  @override
  User? get cachedMe => me;

  @override
  Future<User> getMe() async => me ?? (throw StateError('signed out'));

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on _Auth');
}

Override _profile(User? me) =>
    authServiceProviderAsync.overrideWith((ref) async => _Auth(me));

User _person({bool guest = false}) => User(
      id: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      email: guest ? '' : 'mira@example.com',
      firstName: 'Mira',
      lastName: '',
      isActive: true,
      isVerified: true,
      isGuest: guest,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

void main() {
  testWidgets('default rows are updated by household rather than zero id',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime.utc(2026, 1, 1);
    const firstGroupId = '11111111-1111-1111-1111-111111111111';
    const secondGroupId = '22222222-2222-2222-2222-222222222222';
    final groups = [
      Group(
          id: firstGroupId,
          name: 'First house',
          createdAt: now,
          updatedAt: now),
      Group(
          id: secondGroupId,
          name: 'Second house',
          createdAt: now,
          updatedAt: now),
    ];
    final service = _PreferenceService(const [
      NotificationPreferenceModel(
        id: '00000000-0000-0000-0000-000000000000',
        userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        groupId: firstGroupId,
      ),
      NotificationPreferenceModel(
        id: '00000000-0000-0000-0000-000000000000',
        userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        groupId: secondGroupId,
      ),
    ]);

    final (accountOverride, db) = _accountRepo(service);
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => groups),
          notificationServiceProviderAsync.overrideWith((ref) async => service),
          accountOverride,
          _profile(null),
          serverProvidersAnswerProvider
              .overrideWith((ref) async => const {'email': true}),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NotificationPreferencesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('First house'), findsOneWidget);
    expect(find.text('Second house'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(16));
    // Chores are pushed once, the morning they are due (plans/067): there is
    // no day-before reminder to turn off.
    expect(find.text('Chore due reminders'), findsNothing);
    expect(
        find.text("My chores, on the morning they're due"), findsNWidgets(2));

    // Each card has eight toggles, push and email first; index ten is the
    // first event toggle (my chores) in house two.
    await tester.tap(find.byType(Switch).at(10));
    await tester.pumpAndSettle();
    // The queued write drains on real (Drift) futures.
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 50),
        ));

    expect(service.lastUpdated?.groupId, secondGroupId);
    expect(service.lastUpdated?.choreDueDayOf, isFalse);
  });

  // A Safari tab on an iPhone: "Turn on" pointed to the phone's settings,
  // where there is nothing to turn on.
  testWidgets('a browser without notifications says so and offers no button',
      (tester) async {
    final now = DateTime.utc(2026, 1, 1);
    const groupId = '11111111-1111-1111-1111-111111111111';
    final service = _PreferenceService(const [
      NotificationPreferenceModel(id: 'p', userId: 'u', groupId: groupId),
    ]);
    final (accountOverride, db) = _accountRepo(service);
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [
                Group(id: groupId, name: 'Home', createdAt: now, updatedAt: now)
              ]),
          notificationServiceProviderAsync.overrideWith((ref) async => service),
          accountOverride,
          _profile(null),
          serverProvidersAnswerProvider
              .overrideWith((ref) async => const {'email': true}),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NotificationPreferencesScreen(browserCannot: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining("This browser can't show"), findsOneWidget);
    expect(find.text('Turn on'), findsNothing);
  });

  testWidgets('offline toggles are queued and keep the new value',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime.utc(2026, 1, 1);
    const groupId = '11111111-1111-1111-1111-111111111111';
    final service = _PreferenceService(const [
      NotificationPreferenceModel(
        id: '00000000-0000-0000-0000-000000000000',
        userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        groupId: groupId,
      ),
    ], failUpdate: true);

    final (accountOverride, db) = _accountRepo(service);
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [
                Group(
                    id: groupId, name: 'Home', createdAt: now, updatedAt: now),
              ]),
          notificationServiceProviderAsync.overrideWith((ref) async => service),
          accountOverride,
          _profile(null),
          serverProvidersAnswerProvider
              .overrideWith((ref) async => const {'email': true}),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NotificationPreferencesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final firstSwitch = tester.widget<Switch>(find.byType(Switch).first);
    expect(firstSwitch.value, isTrue);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 50),
        ));

    expect(
      find.text(
          'Couldn’t save that preference. Check your connection and try again.'),
      findsNothing,
    );
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
    // Still queued for when the connection is back.
    final queued = await tester.runAsync(() => db
        .getOutboxOpsByType(AccountRepository.updateNotificationPreferenceOp));
    expect(queued, hasLength(1));
  });

  Future<_PreferenceService> pumpOne(
    WidgetTester tester,
    NotificationPreferenceModel pref, {
    Map<String, dynamic>? server = const {'email': true},
  }) async {
    await tester.binding.setSurfaceSize(const Size(400, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.utc(2026, 1, 1);
    final service = _PreferenceService([pref]);
    final (accountOverride, db) = _accountRepo(service);
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [
                Group(
                    id: pref.groupId,
                    name: 'Home',
                    createdAt: now,
                    updatedAt: now),
              ]),
          notificationServiceProviderAsync.overrideWith((ref) async => service),
          accountOverride,
          _profile(null),
          serverProvidersAnswerProvider.overrideWith((ref) async => server),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NotificationPreferencesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return service;
  }

  testWidgets('a switch explains itself only where its label does not',
      (tester) async {
    await pumpOne(
      tester,
      const NotificationPreferenceModel(
        id: '00000000-0000-0000-0000-000000000000',
        userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        groupId: '11111111-1111-1111-1111-111111111111',
      ),
    );

    expect(find.byType(Switch), findsNWidgets(8));
    expect(find.text("My chores, on the morning they're due"), findsOneWidget);
    expect(find.text('When a chore is coming due'), findsNothing);
    expect(find.text('Receive notifications on this device'), findsNothing);
    expect(find.text('Expenses, repeating charges, and settlements'),
        findsOneWidget);
  });

  testWidgets('with push and email off, what to hear about waits',
      (tester) async {
    await pumpOne(
      tester,
      const NotificationPreferenceModel(
        id: '00000000-0000-0000-0000-000000000000',
        userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        groupId: '11111111-1111-1111-1111-111111111111',
        pushEnabled: false,
      ),
    );

    expect(find.byType(Switch), findsNWidgets(2));
    expect(find.text("My chores, on the morning they're due"), findsNothing);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(find.byType(Switch), findsNWidgets(8));
  });

  const defaults = NotificationPreferenceModel(
    id: '00000000-0000-0000-0000-000000000000',
    userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    groupId: '11111111-1111-1111-1111-111111111111',
  );

  // The server no longer sends "Chore due soon" (D-59), so a switch for it
  // did nothing; the day-of reminder keeps its own.
  testWidgets('there is no Chore due reminders switch', (tester) async {
    await pumpOne(tester, defaults);

    expect(find.text('Chore due reminders'), findsNothing);
    expect(find.text("My chores, on the morning they're due"), findsOneWidget);
  });

  testWidgets('a server that cannot send email offers no email switch',
      (tester) async {
    await pumpOne(tester, defaults, server: const {'email': false});

    expect(find.text('Email notifications'), findsNothing);
    expect(find.text('Receive important reminders by email'), findsNothing);
    expect(find.text('Push notifications'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(7));
  });

  testWidgets(
      'without mail on the server, an email choice made earlier does not '
      'stand in for push: with push off, what to hear about waits',
      (tester) async {
    await pumpOne(
      tester,
      const NotificationPreferenceModel(
        id: '00000000-0000-0000-0000-000000000000',
        userId: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        groupId: '11111111-1111-1111-1111-111111111111',
        pushEnabled: false,
        emailEnabled: true,
      ),
      server: const {'email': false},
    );

    expect(find.byType(Switch), findsOneWidget);
    expect(find.text("My chores, on the morning they're due"), findsNothing);
  });

  testWidgets('an older server, which does not say, keeps the email switch',
      (tester) async {
    await pumpOne(tester, defaults, server: const {'password': true});

    expect(find.text('Email notifications'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(8));
  });

  testWidgets('a server that could not be asked keeps the email switch',
      (tester) async {
    await pumpOne(tester, defaults, server: null);

    expect(find.text('Email notifications'), findsOneWidget);
  });

  testWidgets(
      'tips by email sit under the households for an account, not a guest',
      (tester) async {
    // Moved here from You (shorter settings): it is an email you receive.
    await tester.binding.setSurfaceSize(const Size(400, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.utc(2026, 1, 1);
    for (final guest in [false, true]) {
      final service = _PreferenceService([defaults]);
      final updates = <UpdateUserRequest>[];
      final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(guest),
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [
                Group(
                    id: defaults.groupId,
                    name: 'Home',
                    createdAt: now,
                    updatedAt: now),
              ]),
          notificationServiceProviderAsync.overrideWith((ref) async => service),
          accountRepositoryProvider.overrideWith((ref) async =>
              AccountRepository(
                  db: db,
                  updateMe: (request) async => updates.add(request),
                  notifications: service)),
          _profile(_person(guest: guest)),
          serverProvidersAnswerProvider
              .overrideWith((ref) async => const {'email': true}),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NotificationPreferencesScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      if (guest) {
        expect(find.text('Tips by email'), findsNothing);
        continue;
      }
      expect(find.text('Tips by email'), findsOneWidget);
      final tips = find
          .ancestor(of: find.text('Tips by email'), matching: find.byType(Row))
          .first;
      final toggle = find.descendant(of: tips, matching: find.byType(Switch));
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isFalse);
    }
  });
}
