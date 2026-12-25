import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;
import 'package:mitlist/sheets/recipe_add_to_list_sheet.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';
import '../../support/frame_clock.dart';

const _id = 'recipe-1';
const _base = 'https://api.test/api/v1';
const _latency = Duration(seconds: 1);

final _recipe = Recipe(
  id: _id,
  title: 'Lentil soup',
  description: '',
  prepTime: 10,
  cookTime: 30,
  servings: 4,
  visibility: RecipeVisibility.private,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

Map<String, dynamic> _ingredient(String id, String name, int position) => {
      'id': id,
      'recipe_id': _id,
      'name': name,
      'quantity': 200,
      'unit': 'g',
      'raw_text': '200 g $name',
      'position': position,
    };

Map<String, dynamic> _step(String id, String text, int position) => {
      'id': id,
      'recipe_id': _id,
      'name': '',
      'description': text,
      'position': position,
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

/// The server, one second away, where a housemate has since added cumin.
class _SlowServer implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    await Future<void>.delayed(_latency);
    final path = options.uri.path;
    final Object body;
    if (path.endsWith('/ingredients')) {
      body = [
        _ingredient('i1', 'Red lentils', 0),
        _ingredient('i2', 'Cumin', 1),
      ];
    } else if (path.endsWith('/steps')) {
      body = [_step('s1', 'Simmer until soft', 0)];
    } else {
      body = _recipe.toJson();
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// A device that opened the recipe before: the recipe row in Drift and the
/// last visit's ingredients and steps in the response cache.
Future<({RecipeRepository repo, _SlowServer server, AppDatabase db})>
    _visitedBefore(
  WidgetTester tester,
) async {
  final server = _SlowServer();
  final store = _MemoryStore();
  final dio = Dio(BaseOptions(baseUrl: _base))
    ..httpClientAdapter = server
    ..interceptors.add(ResponseCacheInterceptor(store: () => store));
  await store.write('GET $_base/recipes/$_id/ingredients', 200,
      jsonEncode([_ingredient('i1', 'Red lentils', 0)]));
  await store.write('GET $_base/recipes/$_id/steps', 200,
      jsonEncode([_step('s1', 'Simmer until soft', 0)]));
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final container =
      ProviderContainer(overrides: [dioProvider.overrideWithValue(dio)]);
  addTearDown(container.dispose);
  final service = await container.read(recipeServiceProviderAsync.future);
  final repo = RecipeRepository(db: db, remote: service, autoSync: false);
  await repo.cacheRecipes([_recipe]);
  await tester.binding.setSurfaceSize(const Size(800, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  return (repo: repo, server: server, db: db);
}

Widget _app(RecipeRepository repo, Widget home) => ProviderScope(
      overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

bool _shows(String text) => find.textContaining(text).evaluate().isNotEmpty;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'a recipe opened from the kitchen shows last visit\'s ingredients and '
      'steps at once, then the fresh ones', (tester) async {
    final (:repo, :server, db: _) = await _visitedBefore(tester);

    await tester.pumpWidget(
        _app(repo, RecipeDetailScreen(recipeId: _id, initial: _recipe)));

    final savedMs = await pumpUntil(
        tester, () => _shows('Red lentils') && _shows('Simmer until soft'));
    final freshMs = await pumpUntil(tester, () => _shows('Cumin')) + savedMs;
    // ignore: avoid_print
    print('B3 recipe detail: ingredients and steps $savedMs ms, '
        'fresh $freshMs ms, ${server.requests} requests');

    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });

  testWidgets(
      'cook mode opened without the recipe (Tonight\'s Cook) shows the saved '
      'recipe at once and the fresh one after one round trip', (tester) async {
    final (:repo, :server, db: _) = await _visitedBefore(tester);

    await tester.pumpWidget(_app(repo, const CookModeScreen(recipeId: _id)));

    final savedMs = await pumpUntil(tester, () => _shows('Red lentils'));
    final freshMs = await pumpUntil(tester, () => _shows('Cumin')) + savedMs;
    // ignore: avoid_print
    print('B4 cook mode: ingredients $savedMs ms, fresh $freshMs ms, '
        '${server.requests} requests');

    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });

  testWidgets(
      'Add to list from the kitchen shows last visit\'s ingredients at once, '
      'then the fresh ones', (tester) async {
    final (:repo, :server, :db) = await _visitedBefore(tester);
    final now = DateTime.utc(2026, 1, 1);
    await db.into(db.listsTable).insert(ListsTableCompanion.insert(
          id: 'groceries',
          groupId: 'g1',
          name: 'Groceries',
          type: 'shopping',
          createdAt: now,
          updatedAt: now,
        ));
    final lists =
        ListRepository(db: db, remote: FakeListService(), autoSync: false);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        recipeRepositoryProvider.overrideWith((ref) async => repo),
        listRepositoryProvider.overrideWith((ref) async => lists),
        appDatabaseProvider.overrideWithValue(db),
        cachedGroupsProvider.overrideWith((ref) async => [
              Group(id: 'g1', name: 'Home', createdAt: now, updatedAt: now),
            ]),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: RecipeAddToListSheet(
              recipeId: _id,
              recipeTitle: 'Lentil soup',
              recipeServings: 4,
            ),
          ),
        ),
      ),
    ));

    final savedMs = await pumpUntil(tester, () => _shows('Red lentils'));
    final freshMs = await pumpUntil(tester, () => _shows('Cumin')) + savedMs;
    // ignore: avoid_print
    print('B5 add to list: ingredients $savedMs ms, fresh $freshMs ms, '
        '${server.requests} requests');

    expect(savedMs, lessThanOrEqualTo(16));
    expect(freshMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
  });
}
