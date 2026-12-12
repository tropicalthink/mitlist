import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/recipe_service.dart';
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

/// A server holding recipes with their ingredients and steps, applying
/// PATCH the way the API does (content, when sent, replaces).
class _Server implements RecipeService {
  bool offline = false;
  final Map<String, Map<String, dynamic>> recipes = {};
  final Map<String, List<Map<String, dynamic>>> ingredients = {};
  final Map<String, List<Map<String, dynamic>>> steps = {};
  final List<({String id, Map<String, dynamic> body, String? key})> updates =
      [];
  final List<Map<String, dynamic>> creates = [];
  int _next = 0;

  void _check() {
    if (offline) throw _offline();
  }

  void seed(String id, String title,
      {List<String> ingredientNames = const [],
      List<String> stepTexts = const []}) {
    recipes[id] = {
      'id': id,
      'title': title,
      'description': '',
      'servings': 2,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };
    ingredients[id] = [
      for (final name in ingredientNames) {'name': name, 'raw_text': name},
    ];
    steps[id] = [
      for (final text in stepTexts) {'description': text},
    ];
  }

  List<RecipeIngredient> _ingredients(String id) => [
        for (final (i, ing) in ingredients[id]!.indexed)
          RecipeIngredient.fromJson({
            'id': '$id-i$i',
            'recipe_id': id,
            'name': ing['name'],
            'unit': ing['unit'] ?? '',
            'raw_text': ing['raw_text'] ?? '',
            'position': i,
          }),
      ];

  List<RecipeStep> _steps(String id) => [
        for (final (i, step) in steps[id]!.indexed)
          RecipeStep(
            id: '$id-s$i',
            recipeId: id,
            name: step['name'] as String? ?? '',
            description: step['description'] as String? ?? '',
            position: i,
          ),
      ];

  @override
  Future<Recipe> getRecipe(String id) async {
    _check();
    return Recipe.fromJson(recipes[id]!);
  }

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String id) async {
    _check();
    return _ingredients(id);
  }

  @override
  Future<List<RecipeStep>> getRecipeSteps(String id) async {
    _check();
    return _steps(id);
  }

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    _check();
    creates.add(body);
    // A retry of the same key gets the first answer, as from the API.
    final replay = _createdByKey[idempotencyKey];
    if (replay != null) return Recipe.fromJson(recipes[replay]!);
    final id = 'server-${_next++}';
    seed(id, body['title'] as String);
    if (idempotencyKey != null) _createdByKey[idempotencyKey] = id;
    if (replyLost) {
      replyLost = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/recipes'),
        type: DioExceptionType.receiveTimeout,
      );
    }
    return Recipe.fromJson(recipes[id]!);
  }

  /// When set, the next create reaches the server and its answer is lost.
  bool replyLost = false;
  final Map<String, String> _createdByKey = {};

  @override
  Future<Recipe> updateRecipeRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    _check();
    updates.add((id: id, body: body, key: idempotencyKey));
    final content = {...body};
    final newIngredients = content.remove('ingredients');
    final newSteps = content.remove('steps');
    recipes[id] = {...recipes[id]!, ...content};
    if (newIngredients is List) {
      ingredients[id] = newIngredients.cast<Map<String, dynamic>>();
    }
    if (newSteps is List) steps[id] = newSteps.cast<Map<String, dynamic>>();
    return Recipe.fromJson(recipes[id]!);
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  late AppDatabase db;
  late _Server server;
  late RecipeRepository repo;

  setUp(() {
    db = _memoryDb();
    server = _Server();
    repo = RecipeRepository(db: db, remote: server, autoSync: false);
  });

  tearDown(() => db.close());

  Future<void> drainOnline() async {
    server.offline = false;
    await db.customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');
    await repo.drainOutboxOnce();
  }

  const soupEdit = UpdateRecipeRequest(
    title: 'Red lentil soup',
    ingredients: [
      CreateIngredientRequest(
          name: 'red lentils', rawText: '250 g red lentils'),
      CreateIngredientRequest(name: 'carrot', rawText: '2 carrots'),
    ],
    steps: [
      CreateStepRequest(description: 'Chop.'),
      CreateStepRequest(description: 'Simmer.'),
      CreateStepRequest(description: 'Blend.'),
    ],
  );

  test('an edit made offline shows at once, ingredients and steps included',
      () async {
    server.seed('r1', 'Lentil soup',
        ingredientNames: ['lentils', 'onion'], stepTexts: ['Cook.']);
    final current = await repo.loadRecipe('r1');

    server.offline = true;
    await repo.updateRecipeOfflineFirst(current, soupEdit);

    expect((await repo.loadRecipe('r1')).title, 'Red lentil soup');
    expect((await repo.loadIngredients('r1')).map((i) => i.name),
        ['red lentils', 'carrot']);
    expect((await repo.loadSteps('r1')).map((s) => s.description),
        ['Chop.', 'Simmer.', 'Blend.']);

    // Online again but before the drain, the server still has the old
    // recipe; the screen shows the edit.
    server.offline = false;
    expect((await repo.loadRecipe('r1')).title, 'Red lentil soup');
    expect((await repo.loadIngredients('r1')).map((i) => i.name),
        ['red lentils', 'carrot']);
  });

  test('a pending edit keeps the recipe\'s total time', () async {
    server.seed('r1', 'Lentil soup');
    server.recipes['r1']!['total_time'] = 45;
    final current = await repo.loadRecipe('r1');
    expect(current.totalTime, 45);

    server.offline = true;
    await repo.updateRecipeOfflineFirst(
        current, const UpdateRecipeRequest(title: 'Red lentil soup'));
    server.offline = false;

    final shown = await repo.loadRecipe('r1');
    expect(shown.title, 'Red lentil soup');
    expect(shown.totalTime, 45);
  });

  test('the sync sends the edit as it was made, once', () async {
    server.seed('r1', 'Lentil soup',
        ingredientNames: ['lentils'], stepTexts: ['Cook.']);
    final current = await repo.loadRecipe('r1');

    server.offline = true;
    await repo.updateRecipeOfflineFirst(current, soupEdit);
    await repo.drainOutboxOnce();
    expect(server.updates, isEmpty);

    await drainOnline();
    await drainOnline();

    final sent = server.updates.single;
    expect(sent.id, 'r1');
    expect(sent.key, isNotNull);
    expect(sent.body['title'], 'Red lentil soup');
    expect((sent.body['ingredients'] as List).map((i) => (i as Map)['name']),
        ['red lentils', 'carrot']);
    expect((sent.body['steps'] as List), hasLength(3));
    // Nothing the edit did not touch is sent.
    expect(sent.body.keys.toSet(), {'title', 'ingredients', 'steps'});

    expect((await repo.loadIngredients('r1')).map((i) => i.name),
        ['red lentils', 'carrot']);
    expect((await repo.loadRecipe('r1')).title, 'Red lentil soup');
  });

  test('two edits reach the server in order and the last one shows', () async {
    server.seed('r1', 'Soup');
    final current = await repo.loadRecipe('r1');

    server.offline = true;
    final first = await repo.updateRecipeOfflineFirst(
        current, const UpdateRecipeRequest(title: 'Better soup'));
    await repo.updateRecipeOfflineFirst(
        first, const UpdateRecipeRequest(title: 'Best soup', servings: 6));

    final shown = await repo.loadRecipe('r1');
    expect(shown.title, 'Best soup');
    expect(shown.servings, 6);

    await drainOnline();
    expect(server.updates.map((u) => u.body['title']),
        ['Better soup', 'Best soup']);
    expect((await repo.loadRecipe('r1')).title, 'Best soup');
  });

  test('an edit of a recipe made offline goes out with its create', () async {
    server.offline = true;
    final created = await repo.createRecipeOfflineFirst(
      const CreateRecipeRequest(
        title: 'Lentil soup',
        ingredients: [CreateIngredientRequest(name: 'lentils')],
      ),
    );
    await repo.updateRecipeOfflineFirst(created, soupEdit);

    expect((await repo.loadRecipe(created.id)).title, 'Red lentil soup');
    expect((await repo.loadIngredients(created.id)).map((i) => i.name),
        ['red lentils', 'carrot']);

    await drainOnline();

    expect(server.updates, isEmpty);
    final sent = server.creates.single;
    expect(sent['title'], 'Red lentil soup');
    expect((sent['ingredients'] as List), hasLength(2));
    expect((sent['steps'] as List), hasLength(3));
  });

  test('an edit after the create went out unanswered follows it as an update',
      () async {
    final created = await repo.createRecipeOfflineFirst(
      const CreateRecipeRequest(
        title: 'Lentil soup',
        ingredients: [CreateIngredientRequest(name: 'lentils')],
      ),
    );
    server.replyLost = true;
    await repo.drainOutboxOnce();

    await repo.updateRecipeOfflineFirst(
        created, const UpdateRecipeRequest(title: 'Red lentil soup'));
    expect((await repo.loadRecipe(created.id)).title, 'Red lentil soup');

    await withClock(
        Clock.fixed(DateTime.now().add(const Duration(minutes: 10))),
        () => repo.drainOutboxOnce());

    // The retry sends what the first try sent, so the server answers it
    // instead of refusing the key; the edit goes after it.
    expect(
        server.creates.map((c) => c['title']), ['Lentil soup', 'Lentil soup']);
    expect(server.updates.single.id, 'server-0');
    expect(server.updates.single.body['title'], 'Red lentil soup');
    expect(server.recipes['server-0']!['title'], 'Red lentil soup');
  });
}
