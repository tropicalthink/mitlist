import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/unanswered_server.dart';

// A recipe made offline whose create went out but whose answer never came
// back may already exist on the server under that create's key. Editing it
// before the retry must not rewrite the queued create: the retry would send a
// different body under the same key, the server would refuse it (409), and
// the recipe would stay on the server with its old title while the edit
// never arrives.

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  tearDown(() => db.close());

  test('a recipe renamed after its create went unanswered keeps the new name',
      () async {
    final remote = RecipeServer();
    final repo = RecipeRepository(db: db, remote: remote, autoSync: false);
    final local = await repo
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Stew'));
    remote.server.loseNextAnswer = true;
    await repo.drainOutboxOnce();
    expect(remote.recipes, hasLength(1));

    await repo.updateRecipeOfflineFirst(
        local, const UpdateRecipeRequest(title: 'Beef stew'));
    await afterBackoff(repo.drainOutboxOnce);

    expect(remote.recipes.values.map((r) => r.title), ['Beef stew']);
    expect(await db.outboxCount(), 0);
  });
}
