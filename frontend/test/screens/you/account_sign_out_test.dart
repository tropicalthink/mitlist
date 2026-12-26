import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/notification_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/repositories/account_repository.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/screens/you/account_screen.dart';
import 'package:mitlist/screens/you/your_data_screen.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../frontend_flows_test.dart'
    show FakeAuthService, FakeNotificationService;
import 'package:mitlist/widgets/mitlist_app_bar.dart';

/// Log out and Delete account wait for changes still on their way to the
/// server, but a change the server refused for good can never sync: it must
/// not hold the account hostage, and nothing may be thrown away by a sign-out
/// that then does not happen.
void main() {
  const needsSync = 'Some changes haven’t synced yet. Go online, let them '
      'sync, then log out.';

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tapText(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await settle(tester);
  }

  Future<({AppDatabase db, GoRouter router, FakeNotificationService inbox})>
      pumpAccount(WidgetTester tester,
          Future<void> Function(AppDatabase db) seed) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await seed(db);
    final inbox = FakeNotificationService();
    final router = GoRouter(initialLocation: '/you', routes: [
      GoRoute(
        path: '/you',
        builder: (_, __) => const AccountScreen(),
        routes: [
          GoRoute(
            path: 'data',
            name: 'yourData',
            builder: (_, __) => const YourDataScreen(),
          ),
        ],
      ),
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
        appDatabaseProvider.overrideWithValue(db),
        authServiceProviderAsync
            .overrideWith((ref) async => FakeAuthService(currentUser: _user)),
        notificationServiceProviderAsync.overrideWith((ref) async => inbox),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await settle(tester);
    return (db: db, router: router, inbox: inbox);
  }

  String location(GoRouter router) =>
      router.routerDelegate.currentConfiguration.uri.toString();

  testWidgets(
      'a change that failed for good does not hold Log out: it is named, '
      'and Log out anyway signs out', (tester) async {
    final (:db, :router, inbox: _) = await pumpAccount(tester, (db) async {
      await _queue(db, 'item-1', 'createItem', failed: true);
    });

    await tapText(tester, 'Log out');

    expect(find.text(needsSync), findsNothing,
        reason: 'going online never sends a refused change');
    expect(find.text('1 change couldn’t be saved'), findsOneWidget);

    await tapText(tester, 'Log out anyway');
    expect(location(router), '/welcome');
    expect(await db.outboxCount(), 0);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Review changes opens the failed changes instead of signing out',
      (tester) async {
    final (db: _, :router, inbox: _) = await pumpAccount(tester, (db) async {
      await _queue(db, 'item-1', 'createItem', failed: true);
    });

    await tapText(tester, 'Log out');
    await tapText(tester, 'Review changes');

    expect(find.text('Failed changes'), findsOneWidget);
    expect(location(router), '/you');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets(
      'Log out refused for an unsent change keeps the queued account changes',
      (tester) async {
    final (:db, :router, inbox: _) = await pumpAccount(tester, (db) async {
      await _queuePreference(db);
      await _queue(db, 'item-1', 'createItem');
    });

    await tapText(tester, 'Log out');

    expect(find.text(needsSync), findsOneWidget);
    expect(location(router), '/you');
    expect(
      await db
          .getOutboxOpsByType(AccountRepository.updateNotificationPreferenceOp),
      hasLength(1),
      reason: 'the person is still signed in; their change must still go',
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets(
      'a change that met a housemate\'s is asked about before Log out, which '
      'waits for the answer', (tester) async {
    final (:db, :router, inbox: _) = await pumpAccount(tester, (db) async {
      await db.insertConflict(ConflictsCompanion.insert(
        id: 'op-1',
        entityType: 'updateItem',
        entityId: 'item-1',
        localPayloadJson: '{"listId":"list-1","itemId":"item-1",'
            '"patch":{"name":"Oat milk"}}',
        serverPayloadJson: '{"id":"item-1","list_id":"list-1","name":"Milk"}',
        createdAt: DateTime.utc(2026, 1, 1),
      ));
    });

    await tapText(tester, 'Log out');

    expect(find.text('Which one stays?'), findsOneWidget);
    expect(location(router), '/you');
    expect(await db.conflictCount(), 1,
        reason: 'signing out would have wiped their side of it');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a queued notification preference is sent before signing out',
      (tester) async {
    final (db: _, :router, :inbox) = await pumpAccount(tester, (db) async {
      await _queuePreference(db);
    });

    await tapText(tester, 'Log out');

    expect(location(router), '/welcome');
    final sent = await inbox.getPreferences();
    expect(sent.map((p) => (p.groupId, p.pushEnabled)), [('group-1', false)]);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets(
      'a change that failed for good does not hold Delete account: it is '
      'named first', (tester) async {
    await pumpAccount(tester, (db) async {
      await _queue(db, 'item-1', 'createItem', failed: true);
    });

    // Deleting the account is at the end of Your data.
    await tapText(tester, 'Your data');
    await tapText(tester, 'Delete account');
    await tapText(tester, 'Delete');

    expect(
        find.textContaining('Some changes haven’t synced yet'), findsNothing);
    expect(find.text('1 change couldn’t be saved'), findsOneWidget);
    expect(find.text('Delete anyway'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('You has a way home when a page on top of it is closed',
      (tester) async {
    final app = await pumpAccount(tester, (_) async {});
    // A page of You opened by its address (a reload), then Back.
    app.router.go('/welcome');
    await settle(tester);
    app.router.go('/you/data');
    await settle(tester);
    app.router.pop();
    await settle(tester);
    await tester.tap(find.byType(MitlistBackButton));
    await settle(tester);
    expect(location(app.router), '/home');
  });
}

Future<void> _queue(AppDatabase db, String id, String type,
    {bool failed = false}) async {
  await db.enqueueOutbox(
    id: id,
    type: type,
    payload: const {'name': 'Milk'},
    entityType: 'listItem',
    entityId: id,
  );
  if (failed) {
    await db.markOutboxPermanentFailure(id,
        error: 'refused', threshold: kOutboxMaxAttempts);
  }
}

Future<void> _queuePreference(AppDatabase db) => db.enqueueOutbox(
      id: 'pref-op',
      type: AccountRepository.updateNotificationPreferenceOp,
      payload: {
        'pref': const NotificationPreferenceModel(
          id: 'pref-1',
          userId: _userId,
          groupId: 'group-1',
          pushEnabled: false,
        ).toPatchJson(),
      },
      entityType: 'notificationPreference',
      entityId: 'group-1',
    );

const _userId = '22222222-2222-2222-2222-222222222222';

final _user = User(
  id: _userId,
  email: 'user@example.com',
  firstName: 'Test',
  lastName: 'User',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);
