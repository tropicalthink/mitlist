// Screens that used to wait on the network before showing anything they
// already had (plans/050, "055 last pass" leftovers; plans/056): each paints
// last visit's copy at once, then the server's. The server is one second away
// and answers through the app's real Dio stack and response cache; times are
// fake time, so they do not depend on machine load. Rerun with
// `flutter test test/perf/saved_copy_first_test.dart`.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/account_provider.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/notifications/notification_preferences_screen.dart';
import 'package:mitlist/screens/recipes/cookbook_add_recipes_screen.dart';
import 'package:mitlist/screens/recipes/cookbook_detail_screen.dart';
import 'package:mitlist/screens/recipes/cookbooks_screen.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/services/attachment_service.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/sheets/group_settings_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/frame_clock.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _base = 'https://api.test/api/v1';
const _latency = Duration(seconds: 1);
final _created = DateTime.utc(2026, 1, 1);

final _home = Group(
  id: _groupId,
  name: 'Flat 3B',
  createdAt: _created,
  updatedAt: _created,
);

Map<String, dynamic> _collection(String id, String name) => {
      'id': id,
      'name': name,
      'recipe_count': 1,
      'group_id': _groupId,
      'created_at': _created.toIso8601String(),
    };

Recipe _recipe(String id, String title) => Recipe(
      id: id,
      title: title,
      description: '',
      prepTime: 10,
      cookTime: 30,
      servings: 4,
      groupId: _groupId,
      visibility: RecipeVisibility.household,
      createdAt: _created,
      updatedAt: _created,
    );

Map<String, dynamic> _preference({required bool weeklyDigest}) => {
      'id': 'pref-1',
      'user_id': 'me',
      'group_id': _groupId,
      'weekly_digest': weeklyDigest,
    };

class _MemoryStore implements ResponseCacheStore {
  final rows = <String, CachedResponseBody>{};

  @override
  Future<CachedResponseBody?> read(String key) async => rows[key];

  @override
  Future<void> write(String key, int statusCode, String bodyJson,
      {String? etag}) async {
    rows[key] = CachedResponseBody(
      statusCode: statusCode,
      bodyJson: bodyJson,
      updatedAt: DateTime.now(),
    );
  }
}

/// The API. Until [fresh] is set it answers as it did on the last visit;
/// then a housemate has added something.
class _Server implements HttpClientAdapter {
  Duration latency = Duration.zero;
  bool fresh = false;
  int requests = 0;

  Object? _answer(String method, String path) {
    final route = path.substring(path.indexOf('/api/v1') + 7);
    switch ((method, route)) {
      case ('GET', '/collections'):
        return [
          _collection('c1', 'Weeknights'),
          if (fresh) _collection('c2', 'Soups'),
        ];
      case ('GET', '/collections/c1'):
        return _collection('c1', 'Weeknights');
      case ('GET', '/collections/c1/recipes'):
      case ('GET', '/recipes'):
        return [
          _recipe('r1', 'Lentil soup').toJson(),
          if (fresh) _recipe('r2', 'Bean chilli').toJson(),
        ];
      case ('GET', '/notifications/preferences'):
        return [_preference(weeklyDigest: !fresh)];
      case ('GET', '/groups'):
        return [_home.toJson()];
      case ('GET', '/groups/$_groupId'):
      case ('PATCH', '/groups/$_groupId'):
        return _home.toJson();
      case ('GET', '/groups/$_groupId/members'):
        return [
          {'user_id': 'me', 'display_name': 'Ada', 'role': 'admin'},
          if (fresh) {'user_id': 'u2', 'display_name': 'Sam', 'role': 'member'},
        ];
    }
    return const <Object>[];
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    return ResponseBody.fromString(
      jsonEncode(_answer(options.method, options.uri.path)),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoStorage implements AttachmentService {
  @override
  Future<StorageUsage> getStorageUsage({required String groupId}) async =>
      throw StateError('no storage numbers');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Device = ({
  _Server server,
  Dio dio,
  AppDatabase db,
  RecipeRepository recipes,
  ProviderContainer container,
});

/// A device that visited before: last visit's answers are in the response
/// cache and the kitchen in Drift. The server is then one second away and
/// has news.
Future<_Device> _visitedBefore(
  WidgetTester tester,
  Future<void> Function(_Device device) visit,
) async {
  SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  final server = _Server();
  final store = _MemoryStore();
  final dio = Dio(BaseOptions(baseUrl: _base))
    ..httpClientAdapter = server
    ..interceptors.add(ResponseCacheInterceptor(store: () => store));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final container =
      ProviderContainer(overrides: [dioProvider.overrideWithValue(dio)]);
  addTearDown(container.dispose);
  final recipes = RecipeRepository(
    db: db,
    remote: await container.read(recipeServiceProviderAsync.future),
    autoSync: false,
  );
  final device = (
    server: server,
    dio: dio,
    db: db,
    recipes: recipes,
    container: container,
  );
  await tester.runAsync(() => visit(device));
  server
    ..latency = _latency
    ..fresh = true
    ..requests = 0;
  await tester.binding.setSurfaceSize(const Size(800, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  return device;
}

Widget _app(_Device device, Widget home, {List<Override> more = const []}) =>
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(device.dio),
        recipeRepositoryProvider.overrideWith((ref) async => device.recipes),
        cachedGroupsProvider.overrideWith((ref) async => [_home]),
        accountRepositoryProvider
            .overrideWith((ref) async => throw StateError('no account')),
        ...more,
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

bool _shows(String text) => find.textContaining(text).evaluate().isNotEmpty;

Future<({int savedMs, int freshMs})> _measure(
  WidgetTester tester,
  bool Function() saved,
  bool Function() fresh,
) async {
  final savedMs = await pumpUntil(tester, saved);
  final freshMs = await pumpUntil(tester, fresh) + savedMs;
  return (savedMs: savedMs, freshMs: freshMs);
}

void main() {
  testWidgets('C1 cookbooks: last visit\'s cookbooks at once', (tester) async {
    final device = await _visitedBefore(tester, (d) async {
      await d.recipes.loadCollections(limit: 100, groupId: _groupId);
    });
    await tester.pumpWidget(_app(device, const CookbooksScreen()));

    final (:savedMs, :freshMs) = await _measure(
        tester, () => _shows('Weeknights'), () => _shows('Soups'));
    // ignore: avoid_print
    print('C1 cookbooks: saved $savedMs ms, fresh $freshMs ms, '
        '${device.server.requests} requests');
    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });

  testWidgets('C2 cookbook: last visit\'s recipes at once', (tester) async {
    final device = await _visitedBefore(tester, (d) async {
      await d.recipes.loadCollection('c1');
      await d.recipes.loadCollectionRecipes('c1');
    });
    await tester.pumpWidget(_app(
      device,
      CookbookDetailScreen(
        collectionId: 'c1',
        initial: RecipeCollection.fromJson(_collection('c1', 'Weeknights')),
      ),
    ));

    final (:savedMs, :freshMs) = await _measure(
        tester, () => _shows('Lentil soup'), () => _shows('Bean chilli'));
    // ignore: avoid_print
    print('C2 cookbook detail: saved $savedMs ms, fresh $freshMs ms, '
        '${device.server.requests} requests');
    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });

  testWidgets(
      'C3 add recipes to a cookbook: the kitchen on this device at '
      'once', (tester) async {
    final device = await _visitedBefore(tester, (d) async {
      await d.recipes.cacheRecipes([_recipe('r1', 'Lentil soup')]);
    });
    await tester.pumpWidget(
        _app(device, const CookbookAddRecipesScreen(collectionId: 'c1')));

    final (:savedMs, :freshMs) = await _measure(
        tester, () => _shows('Lentil soup'), () => _shows('Bean chilli'));
    // ignore: avoid_print
    print('C3 add recipes: saved $savedMs ms, fresh $freshMs ms, '
        '${device.server.requests} requests');
    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });

  testWidgets('N1 notification preferences: last visit\'s switches at once',
      (tester) async {
    final device = await _visitedBefore(tester, (d) async {
      final dio = d.dio;
      await dio.get('/notifications/preferences');
    });
    await tester.pumpWidget(_app(
      device,
      const NotificationPreferencesScreen(),
      more: [
        serverProvidersAnswerProvider
            .overrideWith((ref) async => const {'email': true}),
      ],
    ));

    // The fresh answer has the weekly digest turned off elsewhere.
    int switchesOn() => tester
        .widgetList<Switch>(find.byType(Switch))
        .where((s) => s.value)
        .length;

    final savedMs = await pumpUntil(tester, () => _shows('Weekly digest'));
    final savedOn = switchesOn();
    final freshMs =
        await pumpUntil(tester, () => switchesOn() == savedOn - 1) + savedMs;
    // ignore: avoid_print
    print('N1 notification preferences: saved $savedMs ms, '
        'fresh $freshMs ms, ${device.server.requests} requests');
    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });

  group('household settings', () {
    Future<_Device> open(WidgetTester tester) async {
      final device = await _visitedBefore(tester, (d) async {
        final groups = await d.container.read(groupServiceProviderAsync.future);
        await GroupRepository(db: d.db, groups: groups).cacheGroup(_home);
        await groups.listMembers(_groupId);
      });
      await tester.pumpWidget(_app(
        device,
        const Scaffold(
          body: SingleChildScrollView(
            child: GroupSettingsSheet(groupId: _groupId),
          ),
        ),
        more: [
          groupRepositoryProvider.overrideWith((ref) async => GroupRepository(
              db: device.db,
              groups: await ref.read(groupServiceProviderAsync.future))),
          attachmentServiceProviderAsync
              .overrideWith((ref) async => _NoStorage()),
          currentUserIdProvider.overrideWith((ref) async => 'me'),
          // What the server can do is known from sign-in, not asked here.
          serverProvidersAnswerProvider
              .overrideWith((ref) async => {'member_stay': true}),
        ],
      ));
      return device;
    }

    testWidgets('G1 opens on the household this device saved', (tester) async {
      final device = await open(tester);

      final savedMs =
          await pumpUntil(tester, () => _shows('Flat 3B') && _shows('Ada'));
      final freshMs = await pumpUntil(tester, () => _shows('Sam')) + savedMs;
      // ignore: avoid_print
      print('G1 household settings: saved $savedMs ms, fresh $freshMs ms, '
          '${device.server.requests} requests');
      expect(savedMs, lessThanOrEqualTo(16));
      expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
    });

    testWidgets('G2 a rename is confirmed once the server has it',
        (tester) async {
      await open(tester);
      await pumpUntil(tester, () => _shows('Sam'));

      // The name is a row; its sheet edits it.
      await tester.ensureVisible(find.text('Name'));
      await tester.pump();
      await tester.tap(find.text('Name'));
      // Let the sheet finish rising, so Save is on screen.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(TextField), findsWidgets);
      await tester.enterText(find.byType(TextField).first, 'Flat 3C');
      await tester.pump();
      await tester.tap(find.text('Save'));
      final savedMs = await pumpUntil(tester, () => _shows('Settings saved'));
      // ignore: avoid_print
      print('G2 household rename: confirmed $savedMs ms');
      expect(savedMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
