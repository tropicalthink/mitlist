import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, DatabaseConnection, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/initial_sync_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/intl_locale_scope.dart';
import 'package:mitlist/widgets/offline_banner.dart';
import 'package:mitlist/widgets/load_error_state.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_network.dart';
import 'fakes.dart';

/// Ids and words of the household every offline audit runs against.
abstract final class Household {
  static const groupId = '11111111-1111-1111-1111-111111111111';
  static const listId = '22222222-2222-2222-2222-222222222222';
  static const itemId = '33333333-3333-3333-3333-333333333333';
  static const expenseId = '44444444-4444-4444-4444-444444444444';
  static const choreId = '55555555-5555-5555-5555-555555555555';
  static const recipeId = '66666666-6666-6666-6666-666666666666';
  static const postId = '77777777-7777-7777-7777-777777777777';
  static const me = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  static const sam = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

  static const name = 'Lindenstrasse 12';
  static const listName = 'Weekly shop';
  static const itemName = 'Oat milk';
  static const expense = 'Market run';
  static const chore = 'Take out the bins';
  static const recipe = 'Lentil soup';
  static const note = 'Bins go out Tuesday';
}

String _iso(DateTime t) => t.toUtc().toIso8601String();

/// A server holding one household's state, answering the routes the screens
/// read. List items are state: PATCH and POST /lists/ops change them, so a
/// test can make a housemate edit and watch the phone merge it.
class HouseholdServer {
  /// [notes]: false for a household with nothing on its pinwall yet.
  HouseholdServer({this.notes = true}) {
    final created = DateTime.utc(2026, 1, 1);
    items[Household.itemId] = {
      'id': Household.itemId,
      'list_id': Household.listId,
      'name': Household.itemName,
      'quantity': 1,
      'unit': '',
      'checked': false,
      'position': 0,
      'created_at': _iso(created),
      'updated_at': _iso(created),
    };
  }

  final bool notes;
  final Map<String, Map<String, dynamic>> items = {};
  int _itemSeq = 0;

  /// Bumps an item's version the way the server does on every write.
  DateTime _stamp = DateTime.utc(2026, 1, 2);
  String nextStamp() {
    _stamp = _stamp.add(const Duration(minutes: 1));
    return _iso(_stamp);
  }

  /// A housemate's edit, applied on the server only.
  void housemateEdits(String itemId, Map<String, dynamic> fields) {
    items[itemId] = {...items[itemId]!, ...fields, 'updated_at': nextStamp()};
  }

  static final DateTime _created = DateTime.utc(2026, 1, 1);

  /// The household's name as the server sends it; a test may rename it.
  String groupName = Household.name;

  Map<String, dynamic> get group => {
        'id': Household.groupId,
        'name': groupName,
        'member_count': 2,
        'currency': 'EUR',
        'created_at': _iso(_created),
        'updated_at': _iso(_created),
      };

  Map<String, dynamic> get list => {
        'id': Household.listId,
        'group_id': Household.groupId,
        'name': Household.listName,
        'type': 'shopping',
        'item_count': items.length,
        'item_preview': [for (final i in items.values) i['name']],
        'created_at': _iso(_created),
        'updated_at': _iso(_created),
      };

  Map<String, dynamic> get expense => {
        'id': Household.expenseId,
        'group_id': Household.groupId,
        'payer_id': Household.me,
        'amount': 4200,
        'description': Household.expense,
        'category': 'groceries',
        'currency': 'EUR',
        'date': _iso(DateTime.now().toUtc()),
        'created_at': _iso(_created),
        'updated_at': _iso(_created),
      };

  Map<String, dynamic> get chore => {
        'id': Household.choreId,
        'group_id': Household.groupId,
        'name': Household.chore,
        'frequency': 'weekly',
        'created_at': _iso(_created),
        'updated_at': _iso(_created),
      };

  Map<String, dynamic> get currentChore => {
        'chore': chore,
        'pending_assignment': {
          'id': 'cccccccc-cccc-cccc-cccc-cccccccccccc',
          'chore_id': Household.choreId,
          'user_id': Household.me,
          'status': 'pending',
          'due_date': _iso(DateTime.now().toUtc()),
          'assigned_at': _iso(_created),
        },
        'due_status': 'due_today',
        'assigned_to_me': true,
      };

  Map<String, dynamic> get recipe => {
        'id': Household.recipeId,
        'title': Household.recipe,
        'group_id': Household.groupId,
        'visibility': 'household',
        'created_at': _iso(_created),
        'updated_at': _iso(_created),
      };

  Map<String, dynamic> get post => {
        'id': Household.postId,
        'group_id': Household.groupId,
        'user_id': Household.me,
        'content': Household.note,
        'created_at': _iso(_created),
      };

  Map<String, dynamic> get calendarChore => {
        'id': 'chore-${Household.choreId}',
        'type': 'chore',
        'title': Household.chore,
        'date': _iso(DateTime.now()),
        'group_id': Household.groupId,
      };

  Map<String, FakeRoute> routes() => {
        'GET /groups': (_) => FakeReply.ok([group]),
        'GET /groups/${Household.groupId}': (_) => FakeReply.ok(group),
        'GET /groups/${Household.groupId}/home': (_) => FakeReply.ok({
              'group': group,
              'activities': const [],
              'pinwall_posts': [if (notes) post],
              'today_meals': const [],
            }),
        'GET /activity': (_) => const FakeReply.ok({'events': []}),
        'GET /lists': (_) => FakeReply.ok([list]),
        'GET /lists/${Household.listId}': (_) => FakeReply.ok(list),
        'GET /lists/${Household.listId}/items': (_) =>
            FakeReply.ok(items.values.toList()),
        'GET /lists/${Household.listId}/item-photos': (_) =>
            const FakeReply.ok([]),
        'POST /lists/ops': _ops,
        'GET /expenses': (_) => FakeReply.ok([expense]),
        'GET /finance/summary': (_) =>
            const FakeReply.ok({'balances': [], 'reimbursements': []}),
        'GET /finance/settlements': (_) => const FakeReply.ok([]),
        'GET /chores/current': (_) => FakeReply.ok([currentChore]),
        'GET /chores': (_) => FakeReply.ok([chore]),
        'GET /recipes': (_) => FakeReply.ok([recipe]),
        'GET /recipes/tags': (_) => const FakeReply.ok([]),
        'GET /collections': (_) => const FakeReply.ok([]),
        'GET /pinwall/posts': (_) => FakeReply.ok([if (notes) post]),
        'GET /calendar': (_) => FakeReply.ok({
              'events': [calendarChore]
            }),
        'GET /meal-plans': (_) => const FakeReply.ok([]),
        'GET /shopping/trip': (_) => FakeReply.ok({
              'lists': [
                {'list_id': Household.listId, 'items': items.values.toList()}
              ]
            }),
        'GET /groups/${Household.groupId}/members': (_) =>
            const FakeReply.ok([]),
        'GET /notifications/unread-count': (_) =>
            const FakeReply.ok({'count': 0}),
        'GET /calendar/external/connections': (_) => const FakeReply.ok([]),
        'GET /pinwall/posts/${Household.postId}/attachments': (_) =>
            const FakeReply.ok([]),
        'GET /billing/status': (_) => const FakeReply(404),
      };

  /// `POST /lists/ops`: applies each op in order, as the server does.
  FakeReply _ops(RequestOptions request) {
    final body = request.data as Map;
    final results = <Map<String, dynamic>>[];
    for (final raw in (body['ops'] as List).cast<Map>()) {
      results.add(applyOp(raw.cast<String, dynamic>()));
    }
    return FakeReply.ok({'results': results});
  }

  /// One list op as the server runs it: `{method, path, body}` in, the
  /// answer `{status, body}` out.
  Map<String, dynamic> applyOp(Map<String, dynamic> op) {
    final method = op['method'] as String;
    final path = op['path'] as String;
    final args = (op['body'] as Map?)?.cast<String, dynamic>() ?? const {};
    final itemPath = RegExp(r'^/lists/([^/]+)/items/([^/]+)$').firstMatch(path);
    if (method == 'POST' && RegExp(r'^/lists/[^/]+/items$').hasMatch(path)) {
      final id = '99999999-9999-9999-9999-'
          '${(++_itemSeq).toString().padLeft(12, '0')}';
      final stamp = nextStamp();
      final row = <String, dynamic>{
        'id': id,
        'list_id': path.split('/')[2],
        'name': args['name'],
        'quantity': args['quantity'] ?? 1,
        'unit': args['unit'] ?? '',
        'checked': false,
        'position': items.length,
        'created_at': stamp,
        'updated_at': stamp,
      };
      items[id] = row;
      return {'status': 201, 'body': row};
    }
    if (method == 'PATCH' && itemPath != null) {
      final current = items[itemPath.group(2)!];
      if (current == null) {
        return {
          'status': 404,
          'body': {'error': 'not found'}
        };
      }
      final expected = args['expected_updated_at'] as String?;
      int seconds(String t) =>
          DateTime.parse(t).toUtc().millisecondsSinceEpoch ~/ 1000;
      if (expected != null &&
          seconds(expected) != seconds(current['updated_at'] as String)) {
        return {
          'status': 409,
          'body': {'error': 'conflict', 'current': current}
        };
      }
      final next = {...current};
      for (final key in args.keys) {
        if (key != 'expected_updated_at') next[key] = args[key];
      }
      next['updated_at'] = nextStamp();
      items[current['id'] as String] = next;
      patches.add({...args}..remove('expected_updated_at'));
      return {'status': 200, 'body': next};
    }
    return {
      'status': 404,
      'body': {'error': 'no route $method $path'}
    };
  }

  /// The bodies of every item update the server applied, in order.
  final List<Map<String, dynamic>> patches = [];
}

class _Auth implements AuthService {
  @override
  User? get cachedMe => User(
        id: Household.me,
        email: 'mira@example.com',
        firstName: 'Mira',
        lastName: 'Kaya',
        isActive: true,
        isVerified: true,
        isGuest: false,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

  @override
  String? get localDataOwner => null;

  @override
  Future<User> getMe() async => cachedMe!;

  @override
  Future<({String code, DateTime until})> openHandover() async => (
        code: 'K7PM-3XQD',
        until: DateTime.now().add(const Duration(minutes: 10)),
      );

  @override
  Future<bool> handoverTaken(String code) async => false;

  @override
  Future<HandoverView> lookAtHandover(String code) async => const HandoverView(
        userId: 'someone-else',
        name: 'Alexandra',
        isGuest: false,
        households: ['Sonnenblumenweg 12', 'Ferienhaus'],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(
      StateError('not in this test: ${invocation.memberName}'));
}

/// The real one has an API client of its own, which reaches for the network.
class _Attachments implements AttachmentService {
  @override
  Future<StorageUsage> getStorageUsage({required String groupId}) async =>
      const StorageUsage(
          usedBytes: 0,
          reservedBytes: 0,
          limitBytes: 1 << 30,
          availableBytes: 1 << 30,
          unlimited: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(
      StateError('not in this test: ${invocation.memberName}'));
}

class _NoSse extends SseService {
  final _c = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _c.stream;
  @override
  void dispose() => _c.close();
}

/// The app wired to [net] through its real API client (interceptors and
/// all), on a database that outlives a single pump, so a test can use the
/// app once on a good network and then open it again on a bad one.
class OfflineApp {
  /// [database]: one that already exists (an older version's file), instead
  /// of a new one in memory.
  OfflineApp(
      {HouseholdServer? server,
      QueryInterceptor? queries,
      AppDatabase? database})
      : server = server ?? HouseholdServer(),
        db = database ??
            AppDatabase(DatabaseConnection(
                queries == null
                    ? NativeDatabase.memory()
                    : NativeDatabase.memory().interceptWith(queries),
                closeStreamsSynchronously: true)) {
    net = FakeNetwork(routes: this.server.routes());
  }

  final HouseholdServer server;
  final AppDatabase db;
  late final FakeNetwork net;
  final tokens = FakeTokenStore()
    ..save(accessToken: 'access', refreshToken: 'refresh');
  FakeConnectivityService connectivity = FakeConnectivityService();

  ProviderContainer? container;
  bool _closed = false;

  static void setUpPlatform() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    SharedPreferences.setMockInitialValues(
        {'current_group_id': Household.groupId});
  }

  List<Override> overrides() => [
        appDatabaseProvider.overrideWithValue(db),
        connectivityServiceProvider.overrideWithValue(connectivity),
        dioProvider.overrideWith((ref) {
          final dio = createApiClient(ref, tokens)..httpClientAdapter = net;
          // Work the app left scheduled may still fire once a launch is
          // taken down; on a device the process is gone by then.
          dio.interceptors.insert(
              0,
              InterceptorsWrapper(
                  onRequest: (options, handler) => _closed
                      ? handler.reject(DioException.requestCancelled(
                          requestOptions: options, reason: 'closed'))
                      : handler.next(options)));
          return dio;
        }),
        authStateProvider.overrideWith((ref) => true),
        authServiceProviderAsync.overrideWith((ref) async => _Auth()),
        attachmentServiceProviderAsync
            .overrideWith((ref) async => _Attachments()),
        sseServiceProvider.overrideWithValue(_NoSse()),
        grocerySeedProvider.overrideWith((ref) async {}),
      ];

  /// Opens [screen] as a fresh launch: new providers, the same database, the
  /// banner on top as in the app, and the cold-start refresh started.
  /// [locale] picks the app language (the device's when null); [wrap] goes
  /// around the app below its localizations, as a test's text size or
  /// screen does. [size] is the screen, 390 x 844 unless given. [routes]
  /// are pages the screen may open by name; [dark] uses the dark theme.
  Future<void> open(WidgetTester tester, Widget screen,
      {bool initialSync = true,
      Locale? locale,
      TransitionBuilder? wrap,
      Size size = const Size(390, 844),
      List<RouteBase> routes = const [],
      bool dark = false}) async {
    _closed = false;
    await tester.binding.setSurfaceSize(size);
    final router = GoRouter(
      initialLocation: '/',
      routes: [GoRoute(path: '/', builder: (_, __) => screen), ...routes],
    );
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: overrides(),
      child: MaterialApp.router(
        theme: dark ? MitlistTheme.dark : MitlistTheme.light,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        routerConfig: router,
        builder: (context, child) {
          final app = Column(children: [
            const OfflineBanner(),
            Expanded(child: child!),
          ]);
          return IntlLocaleScope(child: wrap?.call(context, app) ?? app);
        },
      ),
    ));
    container =
        ProviderScope.containerOf(tester.element(find.byType(OfflineBanner)));
    if (initialSync) {
      unawaited(container!.read(initialSyncProvider.notifier).start());
    }
  }

  /// Uses the app on a good network until [screen] has saved what it shows.
  Future<void> seed(WidgetTester tester, Widget screen) async {
    net.link = const Healthy();
    connectivity.setOnline(true);
    await open(tester, screen);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    // Past the sync session's idle window, so its flush ends while the app
    // is still up.
    await tester.pump(const Duration(seconds: 25));
    await tester.pump(const Duration(seconds: 1));
    await close(tester);
  }

  /// Takes the app down and lets its timers run out.
  Future<void> close(WidgetTester tester) async {
    _closed = true;
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    container = null;
  }

  Future<void> dispose(WidgetTester tester) async {
    await close(tester);
    await tester.binding.setSurfaceSize(null);
    await db.close();
  }

  /// What the person sees now, for the audit table.
  static String bannerText(WidgetTester tester) {
    final texts = find.descendant(
        of: find.byType(OfflineBanner), matching: find.byType(Text));
    return texts
        .evaluate()
        .map((e) => (e.widget as Text).data ?? '')
        .where((t) => t.isNotEmpty)
        .join(' ');
  }

  static bool spinning(WidgetTester tester) =>
      find.byType(BrandSpinner).evaluate().isNotEmpty ||
      find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
      find.byType(LinearProgressIndicator).evaluate().isNotEmpty ||
      find
          .byWidgetPredicate(
              (w) => w.runtimeType.toString().contains('Skeleton'))
          .evaluate()
          .isNotEmpty;

  static bool showsError(WidgetTester tester) =>
      find.byType(ScreenErrorShown).evaluate().isNotEmpty ||
      find.byType(SnackBar).evaluate().isNotEmpty;
}
