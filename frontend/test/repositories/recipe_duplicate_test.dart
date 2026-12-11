import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// Before a recipe is saved, the library is asked whether it already holds
// it: the same link, or the same name with mostly the same ingredients.

Recipe _recipe(String id, String title, {String sourceUrl = ''}) => Recipe(
      id: id,
      title: title,
      description: '',
      sourceUrl: sourceUrl,
      prepTime: 0,
      cookTime: 0,
      servings: 4,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

class _Server implements RecipeService {
  _Server(this.recipes, this.ingredients);
  final List<Recipe> recipes;
  final Map<String, List<String>> ingredients;
  bool offline = false;

  /// A server from before search matched links: title only.
  bool titleOnly = false;

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async {
    if (offline) {
      throw DioException(
        requestOptions: RequestOptions(path: '/recipes'),
        type: DioExceptionType.connectionError,
      );
    }
    final q = (search ?? '').toLowerCase();
    return recipes
        .where((r) =>
            r.title.toLowerCase().contains(q) ||
            (!titleOnly && r.sourceUrl.toLowerCase().contains(q)))
        .take(limit)
        .toList();
  }

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      [
        for (final (i, name) in (ingredients[recipeId] ?? const []).indexed)
          RecipeIngredient.fromJson({
            'id': '$recipeId-$i',
            'recipe_id': recipeId,
            'name': name,
            'position': i,
          }),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late AppDatabase db;
  late _Server server;
  late RecipeRepository repo;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    server = _Server([
      _recipe('soup', 'Linsensuppe',
          sourceUrl: 'https://www.chefkoch.de/rezepte/123/linsensuppe.html'),
      _recipe('curry', 'Easy chicken curry'),
    ], {
      'soup': ['rote Linsen', 'Zwiebel', 'Gemüsebrühe', 'Tomatenmark'],
      'curry': ['chicken thighs', 'onion', 'curry paste', 'coconut milk'],
    });
    repo = RecipeRepository(db: db, remote: server, autoSync: false);
  });
  tearDown(() => db.close());

  test('the same link is the same recipe, whatever its name now', () async {
    final found = await repo.findLikelyDuplicate(
      title: 'Lentil soup',
      sourceUrl:
          'http://chefkoch.de/rezepte/123/linsensuppe.html/?utm_source=share',
    );
    expect(found?.id, 'soup');
  });

  test('the same name with mostly the same ingredients is the same recipe',
      () async {
    final found = await repo.findLikelyDuplicate(
      title: 'easy  CHICKEN curry',
      ingredients: ['500 g chicken thighs', 'onion', 'coconut milk', 'rice'],
    );
    expect(found?.id, 'curry');
  });

  test('the same name with other ingredients is another recipe', () async {
    final found = await repo.findLikelyDuplicate(
      title: 'Easy chicken curry',
      ingredients: ['chickpeas', 'spinach', 'garam masala', 'tomatoes'],
    );
    expect(found, isNull);
  });

  test('nothing alike, nothing found', () async {
    expect(await repo.findLikelyDuplicate(title: 'Lemon tart'), isNull);
  });

  test('a server that searches titles only still finds the same name',
      () async {
    server.titleOnly = true;
    final found = await repo.findLikelyDuplicate(
      title: 'Linsensuppe',
      sourceUrl: 'https://example.com/other-page',
      ingredients: ['rote Linsen', 'Zwiebel', 'Tomatenmark'],
    );
    expect(found?.id, 'soup');
  });

  test('offline, the saved recipes answer', () async {
    await repo.loadRecipesPage();
    server.offline = true;
    final found = await repo.findLikelyDuplicate(title: 'Linsensuppe');
    expect(found?.id, 'soup');
  });
}
