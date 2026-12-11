import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// Deleting a recipe the server never accepted: its create failed for good
// ("Failed to save"), or is still on its way. The recipe stays gone, and
// nothing is left for "Retry all" to create.

DioException _refused(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      response: Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 422,
        data: {'error': 'validation_error', 'message': 'title too long'},
      ),
      type: DioExceptionType.badResponse,
    );

class _Server implements RecipeService {
  List<Recipe> recipes = [];
  List<RecipeCollection> collections = [];

  bool refuseCreates = false;

  /// While set, a create waits for it before the server answers.
  Completer<void>? holdCreate;

  /// Completes when a create has reached the server.
  final createArrived = Completer<void>();
  final List<String> deletes = [];
  int _next = 0;

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    if (refuseCreates) throw _refused('/recipes');
    if (!createArrived.isCompleted) createArrived.complete();
    await holdCreate?.future;
    final created = Recipe(
      id: 'server-${_next++}',
      title: body['title'] as String,
      description: '',
      prepTime: 0,
      cookTime: 0,
      servings: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    recipes.add(created);
    return created;
  }

  @override
  Future<void> deleteRecipe(String id, {String? idempotencyKey}) async {
    deletes.add(id);
    recipes.removeWhere((r) => r.id == id);
  }

  @override
  Future<void> addRecipeToCollectionRaw(String collectionId, String recipeId,
      {String? idempotencyKey}) async {}

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async =>
      recipes.skip(offset).take(limit).toList();

  @override
  Future<List<RecipeCollection>> listCollections(
          {int limit = 50, int offset = 0, String? groupId}) async =>
      collections;

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  late AppDatabase db;
  late _Server remote;
  late RecipeRepository repo;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    remote = _Server();
    repo = RecipeRepository(db: db, remote: remote, autoSync: false);
  });

  tearDown(() => db.close());

  test('deleting a recipe whose create failed for good keeps it gone',
      () async {
    remote.refuseCreates = true;
    final local = await repo
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    await repo.addRecipeToCollectionOfflineFirst('winter', local.id);
    await repo.drainOutboxOnce();
    expect((await db.getOutboxOpsByType('createRecipe')).single.attemptCount,
        greaterThanOrEqualTo(10));

    await repo.deleteRecipeOfflineFirst(local.id);
    await repo.drainOutboxOnce();

    expect(await db.outboxCount(), 0,
        reason: 'nothing left to fail or for Retry all to create');
    final page = await repo.loadRecipesPage();
    expect(page.recipes, isEmpty);
    expect(await repo.cachedRecipesPage(), isNull);
  });

  test('deleting a recipe while its create is on its way deletes it there',
      () async {
    final local = await repo
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    remote.holdCreate = Completer<void>();
    final drain = repo.drainOutboxOnce();
    await remote.createArrived.future;

    await repo.deleteRecipeOfflineFirst(local.id);
    remote.holdCreate!.complete();
    await drain;
    await db.customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');
    await repo.drainOutboxOnce();

    expect(remote.deletes, ['server-0']);
    expect(remote.recipes, isEmpty);
    expect(await db.outboxCount(), 0);
    expect(await repo.getRecipesOnce(), isEmpty);
  });
}
