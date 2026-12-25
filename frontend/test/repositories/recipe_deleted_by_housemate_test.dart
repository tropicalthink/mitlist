import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A recipe a housemate deleted must leave the copy kept on the device when
// the kitchen is next read: it stayed there for good, shown whenever the
// kitchen opened without the server and offered for meals.

class _Kitchen extends RecipeServer {
  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String>? tags,
    String? search,
  }) async =>
      [
        for (final r in recipes.values)
          if (r.groupId == null || r.groupId == groupId) r
      ];
}

Recipe _recipe(String id, {String? groupId = 'g1'}) => Recipe(
      id: id,
      title: id,
      description: '',
      prepTime: 0,
      cookTime: 0,
      servings: 2,
      visibility: RecipeVisibility.household,
      groupId: groupId,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

void main() {
  late AppDatabase db;
  late _Kitchen server;
  late RecipeRepository recipes;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    server = _Kitchen();
    recipes = RecipeRepository(db: db, remote: server, autoSync: false);
  });

  tearDown(() => db.close());

  Future<Set<String>> kept() async => {
        for (final r
            in (await recipes.cachedRecipesPage(groupId: 'g1'))?.recipes ??
                const <Recipe>[])
          r.title
      };

  test('a recipe a housemate deleted leaves the saved kitchen', () async {
    server.recipes['soup'] = _recipe('soup');
    server.recipes['stew'] = _recipe('stew');
    await recipes.loadRecipesPage(groupId: 'g1');
    expect(await kept(), {'soup', 'stew'});

    server.recipes.remove('stew');
    final page = await recipes.loadRecipesPage(groupId: 'g1');

    expect([for (final r in page.recipes) r.title], ['soup']);
    expect(await kept(), {'soup'});
  });

  test(
      'what was written here and not sent yet stays, and so does another '
      'household\'s', () async {
    server.recipes['soup'] = _recipe('soup');
    server.recipes['theirs'] = _recipe('theirs', groupId: 'g2');
    await recipes.loadRecipesPage(groupId: 'g2');
    await recipes.createRecipeOfflineFirst(const CreateRecipeRequest(
        title: 'mine', groupId: 'g1', visibility: RecipeVisibility.household));

    await recipes.loadRecipesPage(groupId: 'g1');

    expect(await kept(), {'soup', 'mine'});
    expect([
      for (final r in (await recipes.cachedRecipesPage(groupId: 'g2'))!.recipes)
        r.title
    ], contains('theirs'));
  });

  test('a page that is not the whole kitchen forgets nothing', () async {
    server.recipes['soup'] = _recipe('soup');
    server.recipes['stew'] = _recipe('stew');
    await recipes.loadRecipesPage(groupId: 'g1');

    server.recipes.remove('stew');
    // As many as were asked for: there may be more further down.
    await recipes.loadRecipesPage(groupId: 'g1', limit: 1);

    expect(await kept(), {'soup', 'stew'});
  });
}
