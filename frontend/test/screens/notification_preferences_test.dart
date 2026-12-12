import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/notification_models.dart';
import 'package:mitlist/providers/account_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/notifications/notification_preferences_screen.dart';
import 'package:mitlist/repositories/account_repository.dart';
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
    expect(find.text('Expenses, recurring charges, and settlements'),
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
}
