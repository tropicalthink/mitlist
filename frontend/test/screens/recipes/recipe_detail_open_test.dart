import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../support/frame_clock.dart';

const _id = 'recipe-1';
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

/// A server one second away on every request, as on a slow mobile link.
class _SlowRecipeService implements RecipeService {
  _SlowRecipeService({this.refuses});

  /// Every request is refused with this status: 404 for a recipe a housemate
  /// deleted, 403 for one of a household the reader does not live in.
  final int? refuses;
  int requests = 0;

  Future<T> _answer<T>(T value) async {
    // Like the response cache with nothing saved: a saved-only read misses
    // without reaching the server.
    if (ResponseCacheInterceptor.inSavedOnly) {
      throw StateError('nothing saved');
    }
    requests++;
    await Future<void>.delayed(_latency);
    if (refuses != null) {
      final request = RequestOptions(path: '/recipes/$_id');
      throw apiException(DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response(requestOptions: request, statusCode: refuses),
      ));
    }
    return value;
  }

  @override
  Future<Recipe> getRecipe(String id) => _answer(_recipe);

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) =>
      _answer([
        RecipeIngredient.fromJson({
          'id': 'i1',
          'recipe_id': _id,
          'name': 'Red lentils',
          'quantity': 200,
          'unit': 'g',
          'raw_text': '200 g red lentils',
          'position': 0,
        }),
      ]);

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) => _answer([
        const RecipeStep(
          id: 's1',
          recipeId: _id,
          name: '',
          description: 'Simmer until soft',
          position: 0,
        ),
      ]);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets(
      'a saved recipe opens with its title at once and the rest after one round trip',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final service = _SlowRecipeService();
    final repo = RecipeRepository(db: db, remote: service, autoSync: false);
    await repo.cacheRecipes([_recipe]);

    await tester.pumpWidget(ProviderScope(
      overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const RecipeDetailScreen(recipeId: _id),
      ),
    ));

    bool shows(String text) => find.text(text).evaluate().isNotEmpty;
    final titleMs = await pumpUntil(tester, () => shows('Lentil soup'));
    final fullMs = await pumpUntil(
          tester,
          () => shows('Red lentils') && shows('Simmer until soft'),
        ) +
        titleMs;
    // ignore: avoid_print
    print(
        'B1 recipe open: title $titleMs ms, ingredients and steps $fullMs ms, '
        '${service.requests} requests');

    expect(titleMs, lessThanOrEqualTo(16));
    expect(fullMs, lessThanOrEqualTo(_latency.inMilliseconds + 16));
    expect(service.requests, 3);
  });

  for (final refuses in [404, 403])
    testWidgets('a recipe answered $refuses says it is gone, not "offline"',
        (tester) async {
      final db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
      addTearDown(db.close);
      final repo = RecipeRepository(
          db: db,
          remote: _SlowRecipeService(refuses: refuses),
          autoSync: false);
      await repo.cacheRecipes([_recipe]);
      await tester.pumpWidget(ProviderScope(
        overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const RecipeDetailScreen(recipeId: _id),
        ),
      ));
      await pumpUntil(
          tester, () => find.text('This recipe is gone').evaluate().isNotEmpty);
      expect(find.text('This recipe is gone'), findsOneWidget);
      expect(find.text('Lentil soup'), findsNothing);
    });
}
