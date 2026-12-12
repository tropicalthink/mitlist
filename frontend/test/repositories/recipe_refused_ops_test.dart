import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// A housemate's recipe or cookbook: the server refuses a delete or rename
// (403, owner only). The refused change stays in "Failed to save", and the
// kitchen shows the recipe and cookbook as the server has them.

DioException _forbidden(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      response: Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 403,
        data: {'error': 'permission_denied', 'message': 'permission denied'},
      ),
      type: DioExceptionType.badResponse,
    );

Recipe _recipe(String id, String title) => Recipe(
      id: id,
      title: title,
      description: '',
      prepTime: 0,
      cookTime: 0,
      servings: 2,
      visibility: RecipeVisibility.household,
      groupId: 'g1',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

class _Server implements RecipeService {
  List<Recipe> recipes = [];
  List<RecipeCollection> collections = [];

  @override
  Future<void> deleteRecipe(String id, {String? idempotencyKey}) async =>
      throw _forbidden('/recipes/$id');

  @override
  Future<void> updateCollectionRaw(String id, Map<String, dynamic> body,
          {String? idempotencyKey}) async =>
      throw _forbidden('/collections/$id');

  @override
  Future<void> deleteCollectionRaw(String id, {String? idempotencyKey}) async =>
      throw _forbidden('/collections/$id');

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

  test("a refused delete of a housemate's recipe leaves it listed", () async {
    remote.recipes = [_recipe('a', 'Soup')];
    await repo.loadRecipesPage(groupId: 'g1');

    await repo.deleteRecipeOfflineFirst('a');
    await repo.drainOutboxOnce();
    // Refused for good: it waits in "Failed to save" with a retry.
    expect((await db.getOutboxOpsByType('deleteRecipe')).single.attemptCount,
        greaterThanOrEqualTo(10));

    final page = await repo.loadRecipesPage(groupId: 'g1');
    expect(page.recipes.map((r) => r.id), ['a']);
    expect((await repo.loadRecipe('a')).title, 'Soup');
  });

  test("a refused rename or delete of a housemate's cookbook changes nothing",
      () async {
    remote.collections = [
      RecipeCollection(
          id: 'winter',
          name: 'Winter',
          recipeCount: 0,
          groupId: 'g1',
          createdAt: DateTime.utc(2026, 1, 1)),
      RecipeCollection(
          id: 'soups',
          name: 'Soups',
          recipeCount: 0,
          groupId: 'g1',
          createdAt: DateTime.utc(2026, 1, 1)),
    ];
    await repo.updateCollectionOfflineFirst(
        'winter', const UpdateCollectionRequest(name: 'Cold days'));
    await repo.deleteCollectionOfflineFirst('soups');
    await repo.drainOutboxOnce();

    final listed = await repo.loadCollections(groupId: 'g1');
    expect(listed.map((c) => c.name), ['Winter', 'Soups']);
  });
}
