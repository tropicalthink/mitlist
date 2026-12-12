import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/storage/app_database.dart';

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

DioException _offline() => DioException(
      requestOptions: RequestOptions(path: '/recipes'),
      type: DioExceptionType.connectionError,
    );

Recipe _recipe(String id, String title, {String? groupId}) => Recipe(
      id: id,
      title: title,
      description: '',
      prepTime: 0,
      cookTime: 0,
      servings: 2,
      visibility: groupId == null
          ? RecipeVisibility.private
          : RecipeVisibility.household,
      groupId: groupId,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

DioException _notFound(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      response:
          Response(requestOptions: RequestOptions(path: path), statusCode: 404),
      type: DioExceptionType.badResponse,
    );

class _FakeRecipeService implements RecipeService {
  bool offline = false;

  /// Cookbooks a housemate deleted: the server answers 404.
  final Set<String> goneCollections = {};
  List<Recipe> recipes = [];
  List<RecipeCollection> collections = [];
  final List<({Map<String, dynamic> body, String? key})> creates = [];
  final List<String> deletes = [];
  final List<Map<String, dynamic>> collectionCreates = [];
  final List<({String collectionId, String recipeId})> filings = [];
  int _next = 0;

  void _check() {
    if (offline) throw _offline();
  }

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async {
    _check();
    return recipes.skip(offset).take(limit).toList();
  }

  @override
  Future<Recipe> getRecipe(String id) async {
    _check();
    return recipes.firstWhere((r) => r.id == id);
  }

  /// Ingredient names by recipe id, as the response cache saved them when
  /// the recipe was opened online.
  Map<String, List<String>> savedIngredients = {};

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async {
    if (!ResponseCacheInterceptor.inSavedOnly) _check();
    final names = savedIngredients[recipeId];
    if (names == null) throw _offline();
    return [
      for (final (i, name) in names.indexed)
        RecipeIngredient.fromJson({
          'id': '$recipeId-$i',
          'recipe_id': recipeId,
          'name': name,
          'position': i,
        }),
    ];
  }

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    _check();
    creates.add((body: body, key: idempotencyKey));
    final created = _recipe('server-${_next++}', body['title'] as String);
    recipes.add(created);
    return created;
  }

  @override
  Future<void> deleteRecipe(String id, {String? idempotencyKey}) async {
    _check();
    deletes.add(id);
  }

  @override
  Future<List<RecipeCollection>> listCollections(
      {int limit = 50, int offset = 0, String? groupId}) async {
    _check();
    return collections;
  }

  @override
  Future<RecipeCollection> createCollectionRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    _check();
    collectionCreates.add(body);
    return RecipeCollection(
      id: 'cookbook-${_next++}',
      name: body['name'] as String,
      recipeCount: 0,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<void> addRecipeToCollectionRaw(String collectionId, String recipeId,
      {String? idempotencyKey}) async {
    _check();
    if (goneCollections.contains(collectionId)) {
      throw _notFound('/collections/$collectionId/recipes');
    }
    filings.add((collectionId: collectionId, recipeId: recipeId));
  }

  @override
  Future<void> updateCollectionRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    _check();
    if (goneCollections.contains(id)) throw _notFound('/collections/$id');
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  late AppDatabase db;
  late _FakeRecipeService remote;
  late RecipeRepository repo;

  setUp(() {
    db = _memoryDb();
    remote = _FakeRecipeService();
    repo = RecipeRepository(db: db, remote: remote, autoSync: false);
  });

  tearDown(() => db.close());

  Future<void> drainOnline() async {
    remote.offline = false;
    // Clear the 5s backoff an offline attempt stamped.
    await db.customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');
    await repo.drainOutboxOnce();
  }

  const fullRequest = CreateRecipeRequest(
    title: 'Pancakes',
    author: 'Grandma',
    sourceUrl: 'https://example.com/pancakes',
    servings: 4,
    tags: ['breakfast'],
    ingredients: [
      CreateIngredientRequest(name: 'Flour', quantity: '200', unit: 'g'),
      CreateIngredientRequest(name: 'Milk', quantity: '1/2', unit: 'l'),
    ],
    steps: [
      CreateStepRequest(description: 'Mix'),
      CreateStepRequest(description: 'Fry'),
    ],
  );

  group('RecipeRepository offline —', () {
    test('a recipe created offline opens with its ingredients and steps',
        () async {
      remote.offline = true;
      final local = await repo.createRecipeOfflineFirst(fullRequest);

      final recipe = await repo.loadRecipe(local.id);
      expect(recipe.title, 'Pancakes');
      expect(recipe.author, 'Grandma');
      expect(recipe.sourceUrl, 'https://example.com/pancakes');

      final ingredients = await repo.loadIngredients(local.id);
      expect(ingredients.map((i) => i.name), ['Flour', 'Milk']);
      expect(ingredients.last.quantity, 0.5);
      final steps = await repo.loadSteps(local.id);
      expect(steps.map((s) => s.description), ['Mix', 'Fry']);
    });

    test('the sync replays the full request, ingredients included', () async {
      remote.offline = true;
      final local = await repo.createRecipeOfflineFirst(fullRequest);
      await repo.drainOutboxOnce();
      expect(remote.creates, isEmpty);

      await drainOnline();

      final sent = remote.creates.single;
      expect(sent.key, 'createRecipe:${local.id}');
      expect((sent.body['ingredients'] as List), hasLength(2));
      expect((sent.body['steps'] as List), hasLength(2));
      expect(sent.body['author'], 'Grandma');
      // A screen still holding the temp id follows the recipe to its new id.
      expect(repo.resolveRecipeId(local.id), 'server-0');
      expect((await repo.loadRecipe(local.id)).id, 'server-0');
    });

    test('kitchen page: server list plus queued create, minus queued delete',
        () async {
      remote.recipes = [_recipe('a', 'Soup'), _recipe('b', 'Salad')];
      await repo.loadRecipesPage(groupId: 'g1');

      remote.offline = true;
      final local = await repo.createRecipeOfflineFirst(
          const CreateRecipeRequest(title: 'Offline stew'));
      await repo.deleteRecipeOfflineFirst('b');

      // Offline: the cache answers, filtered the same way.
      final offline = await repo.loadRecipesPage(groupId: 'g1');
      expect(offline.fromCache, isTrue);
      expect(offline.hasMore, isFalse);
      expect(offline.recipes.map((r) => r.id).toSet(), {'a', local.id});

      // Online but before the drain: the server still lists 'b' and not the
      // new recipe; the overlay fixes both.
      remote.offline = false;
      final online = await repo.loadRecipesPage(groupId: 'g1');
      expect(online.fromCache, isFalse);
      expect(online.recipes.map((r) => r.id), [local.id, 'a']);
    });

    test('a household recipe of another household is not shown offline',
        () async {
      remote.recipes = [
        _recipe('mine', 'Mine'),
        _recipe('other', 'Other', groupId: 'g2'),
      ];
      await repo.loadRecipesPage(groupId: 'g1');
      remote.offline = true;
      final page = await repo.loadRecipesPage(groupId: 'g1');
      expect(page.recipes.map((r) => r.id), ['mine']);
    });

    test('offline, a search finds a recipe by its title or a saved ingredient',
        () async {
      remote.recipes = [
        _recipe('a', "Grandma's stew"),
        _recipe('b', 'Lemon tart'),
      ];
      remote.savedIngredients = {
        'a': ['smoked paprika', 'beef'],
      };
      await repo.loadRecipesPage();
      remote.offline = true;
      await repo.createRecipeOfflineFirst(const CreateRecipeRequest(
        title: 'Saturday rice',
        ingredients: [CreateIngredientRequest(name: 'Saffron')],
      ));

      Future<List<String>> titles(String search) async =>
          (await repo.loadRecipesPage(search: search))
              .recipes
              .map((r) => r.title)
              .toList();

      expect(await titles('PAPRIKA'), ["Grandma's stew"]);
      expect(await titles('tart'), ['Lemon tart']);
      expect(await titles('saffron'), ['Saturday rice'],
          reason: 'a recipe made offline answers from its queued ingredients');
      expect(await titles('crème'), isEmpty);
    });

    test('an empty cache offline is an error, not an empty kitchen', () async {
      remote.offline = true;
      expect(() => repo.loadRecipesPage(), throwsA(isA<DioException>()));
    });

    test('deleting a recipe that never synced sends nothing', () async {
      remote.offline = true;
      final local = await repo
          .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Oops'));
      await repo.deleteRecipeOfflineFirst(local.id);

      await drainOnline();

      expect(remote.creates, isEmpty);
      expect(remote.deletes, isEmpty);
      expect(await repo.getRecipesOnce(), isEmpty);
      expect(await db.outboxCount(), 0);
    });
  });

  group('RecipeRepository cookbooks offline —', () {
    test('filing into or renaming a cookbook a housemate deleted is dropped',
        () async {
      remote.recipes = [_recipe('a', 'Soup')];
      remote.collections = [
        RecipeCollection(
            id: 'winter',
            name: 'Winter',
            recipeCount: 0,
            createdAt: DateTime.utc(2026, 1, 1)),
      ];
      await repo.loadRecipesPage();
      await repo.loadCollections();
      remote.offline = true;
      await repo.addRecipeToCollectionOfflineFirst('winter', 'a');
      await repo.updateCollectionOfflineFirst(
          'winter', const UpdateCollectionRequest(name: 'Cold days'));

      // Its owner deletes the cookbook before this device syncs.
      remote.collections = [];
      remote.goneCollections.add('winter');
      await drainOnline();

      expect(await db.outboxCount(), 0);
    });

    test('a cookbook made offline lists, counts and holds its recipe',
        () async {
      remote.recipes = [_recipe('a', 'Soup')];
      await repo.loadRecipesPage();
      remote.offline = true;

      final cookbook = await repo.createCollectionOfflineFirst(
          const CreateCollectionRequest(name: 'Winter'));
      await repo.addRecipeToCollectionOfflineFirst(cookbook.id, 'a');

      final listed = await repo.loadCollections();
      expect(listed.single.name, 'Winter');
      expect(listed.single.recipeCount, 1);
      final recipes = await repo.loadCollectionRecipes(cookbook.id);
      expect(recipes.map((r) => r.title), ['Soup']);

      await drainOnline();
      expect(remote.collectionCreates.single['name'], 'Winter');
      // The filing was pointed at the server id before it replayed.
      expect(
          remote.filings.single, (collectionId: 'cookbook-0', recipeId: 'a'));
      expect(repo.resolveCollectionId(cookbook.id), 'cookbook-0');
    });
  });
}
