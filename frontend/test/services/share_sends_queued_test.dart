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
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/billing_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/services/sync_scheduler.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/invite_link.dart';
import 'package:mitlist/utils/list_share.dart';
import 'package:mitlist/widgets/list/list_household_lines.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';

// The first run (D-79): someone adds two things, "Who do you live with?"
// comes up, they share the list and a housemate joins. The list screen holds
// the outbox for the whole visit, so the two lines were still on the phone
// and the housemate opened an empty list. Handing out an invite, and someone
// arriving, now send what is queued, while the list keeps its hold.

class _Unused implements RecipeService, ChoreService, PinwallService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

class _QuietFinance extends FinanceRepository {
  _QuietFinance(AppDatabase db) : super(db: db, remote: FakeFinanceService());
  @override
  Future<void> drainOutboxOnce() async {}
}

class _QuietRecipes extends RecipeRepository {
  _QuietRecipes(AppDatabase db) : super(db: db, remote: _Unused());
  @override
  Future<void> drainOutboxOnce() async {}
}

class _QuietChores extends ChoreRepository {
  _QuietChores(AppDatabase db) : super(db: db, remote: _Unused());
  @override
  Future<void> drainOutboxOnce() async {}
}

class _QuietPinwall extends PinwallRepository {
  _QuietPinwall(AppDatabase db) : super(db: db, remote: _Unused());
  @override
  Future<void> drainOutboxOnce() async {}
}

class _Sse implements SseService {
  final controller = StreamController<SseEvent>.broadcast();
  @override
  Stream<SseEvent> get events => controller.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// No account service: a share goes ahead without asking for a name.
class _NoAuth implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _gid = 'g1';
const _lid = 'l1';

/// The owner's phone: a real list repository and outbox over [server], the
/// list open (its hold taken), two lines added.
class _Phone {
  _Phone._(this.db, this.server, this.repo, this.coordinator, this.connectivity,
      this.hold);

  final AppDatabase db;
  final FakeListService server;
  final ListRepository repo;
  final OutboxCoordinator coordinator;
  final FakeConnectivityService connectivity;
  final SyncHold hold;

  static Future<_Phone> open(WidgetTester tester, {bool online = true}) async {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    final server = FakeListService();
    final scheduler = SyncScheduler();
    final repo = ListRepository(
        db: db, remote: server, onLocalWrite: scheduler.noteLocalWrite);
    final connectivity = FakeConnectivityService(initiallyOnline: online);
    final coordinator = OutboxCoordinator(
      db: db,
      connectivity: connectivity,
      listRepo: repo,
      financeRepo: _QuietFinance(db),
      recipeRepo: _QuietRecipes(db),
      choreRepo: _QuietChores(db),
      pinwallRepo: _QuietPinwall(db),
      scheduler: scheduler,
    );
    scheduler.attach(coordinator.noteLocalWrite);
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value(_lid),
        groupId: const drift.Value(_gid),
        name: const drift.Value('Groceries'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026, 1, 1)),
        updatedAt: drift.Value(DateTime.utc(2026, 1, 1)),
      ),
    ]);
    // The list screen is open.
    final hold = scheduler.hold('list $_lid');
    for (final name in ['Milk', 'Bread']) {
      await repo.createItemOfflineFirst(
          _lid, CreateListItemRequest(name: name));
    }
    addTearDown(() async {
      coordinator.dispose();
      hold.release();
      connectivity.dispose();
      await db.close();
    });
    return _Phone._(db, server, repo, coordinator, connectivity, hold);
  }

  /// What a housemate who opens the list gets from the server.
  List<String> get onServer =>
      [for (final call in server.createItemCalls) call.req.name];
}

List<Override> _overrides(_Phone phone, _Sse sse) => [
      appDatabaseProvider.overrideWithValue(phone.db),
      connectivityServiceProvider.overrideWithValue(phone.connectivity),
      serverProvidersAnswerProvider.overrideWith((ref) async => null),
      outboxCoordinatorProvider.overrideWith((ref) async => phone.coordinator),
      sseServiceProvider.overrideWithValue(sse),
      authServiceProviderAsync.overrideWith((ref) async => _NoAuth()),
      householdEntitlementProvider.overrideWith((ref, id) async => null),
      householdInviteProvider.overrideWith((ref, id) async => GroupInvite(
            id: 'i1',
            groupId: _gid,
            code: 'abc123',
            expiresAt: DateTime.now().add(const Duration(days: 7)),
            usedBy: null,
            usedAt: null,
          )),
      inviteLinkBaseProvider
          .overrideWith((ref) async => 'https://app.mitlist.me'),
      boardMembersProvider.overrideWith((ref, id) async => const [
            GroupMemberProfile(
                userId: 'me', displayName: 'Sam Guest', role: 'admin'),
          ]),
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: _gid,
              name: 'Home',
              memberCount: 1,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            ),
          ]),
      refreshCachedGroupsProvider
          .overrideWithValue(({Group? ensure, String? forget}) async {}),
    ];

Future<void> _pumpApp(WidgetTester tester, _Phone phone, _Sse sse,
    Widget Function(BuildContext, WidgetRef) body) async {
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (context, state) =>
          Scaffold(body: Consumer(builder: (c, ref, _) => body(c, ref))),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: _overrides(phone, sse),
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.pump();
}

/// Lets the background flush and the share run out.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the list holds: two lines added stay on the phone',
      (tester) async {
    final phone = await _Phone.open(tester);
    await tester.pump(const Duration(minutes: 1));
    expect(phone.onServer, isEmpty);
  });

  testWidgets(
      'sharing the list sends what was added, without leaving it or waiting '
      'for the share sheet', (tester) async {
    final shared = <MethodCall>[];
    final shareGate = Completer<void>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'), (call) async {
      shared.add(call);
      // The share sheet stays open while the housemate joins.
      await shareGate.future;
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'), null));
    final phone = await _Phone.open(tester);
    final sse = _Sse();
    addTearDown(sse.controller.close);
    await _pumpApp(
      tester,
      phone,
      sse,
      (context, ref) => TextButton(
        onPressed: () => shareList(
          context,
          ref,
          groupId: _gid,
          householdName: 'Home',
          listName: 'Groceries',
          openItems: const [],
          currency: 'EUR',
        ),
        child: const Text('Share'),
      ),
    );

    await tester.tap(find.text('Share'));
    await _settle(tester);

    expect(phone.onServer, ['Milk', 'Bread'],
        reason: 'a housemate who opens the link finds both');
    expect(phone.hold.isActive, isTrue, reason: 'still on the list');
    if (!shareGate.isCompleted) shareGate.complete();
    await _settle(tester);
  });

  testWidgets('a housemate arriving while the list is open gets what is on it',
      (tester) async {
    final phone = await _Phone.open(tester);
    final sse = _Sse();
    addTearDown(sse.controller.close);
    await _pumpApp(
      tester,
      phone,
      sse,
      (context, ref) => const SingleChildScrollView(
        child: ListHouseholdLines(
          groupId: _gid,
          listName: 'Groceries',
          items: [],
          meId: 'me',
          currency: 'EUR',
        ),
      ),
    );
    expect(phone.onServer, isEmpty);

    sse.controller.add(SseEvent(
        type: 'member:joined', groupId: _gid, payload: {'user_id': 'alex'}));
    await _settle(tester);

    expect(phone.onServer, ['Milk', 'Bread']);
    expect(phone.hold.isActive, isTrue);
  });

  testWidgets('offline, sharing leaves the lines queued for later',
      (tester) async {
    final phone = await _Phone.open(tester, online: false);
    final sse = _Sse();
    addTearDown(sse.controller.close);
    await _pumpApp(
      tester,
      phone,
      sse,
      (context, ref) => TextButton(
        onPressed: () => sendQueuedChangesNow(ref, reason: 'sharing the list'),
        child: const Text('Share'),
      ),
    );
    await tester.tap(find.text('Share'));
    await _settle(tester);
    expect(phone.onServer, isEmpty);
    expect(await phone.db.outboxPendingIds(), hasLength(2));
  });
}
