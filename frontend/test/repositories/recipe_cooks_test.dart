import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// plans/064: the household's cooked history on the device. A cook shows at
// once, reaches the server once, can be taken back, and an older server
// without the history keeps nothing from working.

AppDatabase _memoryDb() =>
    AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));

DioException _status(int status, {Object? data}) => DioException(
    requestOptions: RequestOptions(path: '/recipes/cooks'),
    response: Response(
        requestOptions: RequestOptions(path: '/recipes/cooks'),
        statusCode: status,
        data: data),
    type: DioExceptionType.badResponse);

DioException _offline() => DioException(
    requestOptions: RequestOptions(path: '/recipes/cooks'),
    type: DioExceptionType.connectionError);

/// A server's cooked history: rows by id, as the API keeps them.
class _Server implements RecipeService {
  bool offline = false;

  /// A server from before migration 000112: chi answers 405 or a bare 404.
  bool old = false;
  final Map<String, RecipeCook> cooks = {};
  int posts = 0, deletes = 0, lists = 0;

  /// What was sent arrives; what it answers does not.
  bool losesAnswers = false;
  final Set<String> _answered = {};

  /// What happens while a cook is on its way here.
  Future<void> Function()? onRecord;

  void _check() {
    if (offline) throw _offline();
    if (old) throw _status(405);
  }

  @override
  Future<RecipeCook> recordCookRaw(
    String recipeId,
    Map<String, dynamic> cook, {
    String? idempotencyKey,
  }) async {
    await onRecord?.call();
    _check();
    posts++;
    final stored = RecipeCook.fromJson({...cook, 'recipe_id': recipeId});
    // The same request again gets the answer it got the first time.
    if (_answered.add(idempotencyKey ?? stored.id)) {
      cooks.putIfAbsent(stored.id, () => stored);
    }
    if (losesAnswers) throw _offline();
    return stored;
  }

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> recipe,
      {String? idempotencyKey}) async {
    if (offline) throw _offline();
    return _recipe('server-${recipe['title']}');
  }

  @override
  Future<void> deleteCookRaw(
    String recipeId,
    String cookId, {
    String? idempotencyKey,
  }) async {
    _check();
    deletes++;
    if (cooks.remove(cookId) == null) {
      throw _status(404, data: {'error': 'not_found'});
    }
  }

  @override
  Future<List<RecipeCook>> listCooks(String groupId, {DateTime? since}) async {
    if (offline) throw _offline();
    if (old) throw _status(404, data: '404 page not found');
    lists++;
    return [
      for (final c in cooks.values)
        if (c.groupId == groupId) c
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Recipe _recipe(String id, {int? cookCount, DateTime? last, String? groupId}) =>
    Recipe(
        id: id,
        title: id,
        description: '',
        prepTime: 0,
        cookTime: 0,
        servings: 4,
        groupId: groupId,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
        cookCount: cookCount,
        lastCookedAt: last);

void main() {
  late AppDatabase db;
  late _Server server;
  late RecipeRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = _memoryDb();
    server = _Server();
    repo = RecipeRepository(db: db, remote: server, autoSync: false);
  });

  tearDown(() => db.close());

  test('a cook recorded offline shows at once and reaches the server once',
      () async {
    server.offline = true;
    final cook = await repo.recordCookOfflineFirst(
        groupId: 'g1', recipeId: 'curry', servings: 3);
    // The same cook again (cook mode finished twice) is still one cook.
    await repo.recordCookOfflineFirst(
        groupId: 'g1', recipeId: 'curry', id: cook.id, servings: 3);

    final here = await repo.loadCooks('g1');
    expect([for (final c in here.cooks) c.recipeId], ['curry']);
    expect(here.tally(_recipe('curry')).count, 1);

    server.offline = false;
    await repo.drainOutboxOnce();
    await repo.drainOutboxOnce();
    expect(server.posts, 1);
    expect(server.cooks.keys, [cook.id]);
    expect(server.cooks[cook.id]!.servings, 3);

    final after = await repo.loadCooks('g1');
    expect([for (final c in after.cooks) c.id], [cook.id]);
    expect(after.unsent, isEmpty);
  });

  test('undo before the cook was sent sends nothing', () async {
    server.offline = true;
    final cook =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'soup');
    await repo.undoCookOfflineFirst(cook);
    expect((await repo.loadCooks('g1')).cooks, isEmpty);

    server.offline = false;
    await repo.drainOutboxOnce();
    expect(server.posts, 0);
    expect(server.deletes, 0);
  });

  test('a cook another tab takes back before it was sent goes here, too',
      () async {
    AppDatabase.tabsShareDatabase = true;
    addTearDown(() => AppDatabase.tabsShareDatabase = false);
    final otherTab = RecipeRepository(db: db, remote: server, autoSync: false);
    final app = ProviderContainer(overrides: [
      recipeRepositoryProvider.overrideWith((ref) => repo),
    ]);
    addTearDown(app.dispose);
    final shown = app.listen(householdCooksProvider('g1'), (_, __) {});
    Future<void> shows(int cooks) async {
      for (var i = 0; i < 100; i++) {
        if (shown.read().valueOrNull?.cooks.length == cooks) return;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      fail('shows ${shown.read().valueOrNull?.cooks.length}, not $cooks');
    }

    await app.read(householdCooksProvider('g1').future);
    final cook = await repo.recordCookOfflineFirst(
        groupId: 'g1', recipeId: 'r1', servings: 2);
    app.invalidate(householdCooksProvider('g1')); // as cook mode does
    await shows(1);

    await otherTab.undoCookOfflineFirst(cook);
    await shows(0);
    expect(server.posts, 0, reason: 'the server never heard of it');

    // And one it cooks shows here before it is sent.
    await otherTab.recordCookOfflineFirst(
        groupId: 'g1', recipeId: 'r2', servings: 2);
    await shows(1);
  });

  test('undo after the cook was sent deletes it there, and counts at once',
      () async {
    final cook =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'soup');
    await repo.drainOutboxOnce();
    expect(server.cooks, contains(cook.id));

    server.offline = true;
    await repo.undoCookOfflineFirst(cook);
    // The server still says 1; this device knows better already.
    final cooks = await repo.loadCooks('g1');
    expect(cooks.tally(_recipe('soup', cookCount: 1, groupId: 'g1')).count, 0);

    server.offline = false;
    await repo.drainOutboxOnce();
    expect(server.cooks, isEmpty);
    expect((await repo.loadCooks('g1')).cooks, isEmpty);
  });

  // The news of the take-back came while the cook was still queued here, and
  // the second try is answered as the first was: nothing said it was gone.
  test('a cook a housemate took back before its answer came goes here, too',
      () async {
    final app = ProviderContainer(overrides: [
      recipeRepositoryProvider.overrideWith((ref) => repo),
    ]);
    addTearDown(app.dispose);
    final shown = app.listen(householdCooksProvider('g1'), (_, __) {});
    server.losesAnswers = true;
    final cook =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'soup');
    await repo.drainOutboxOnce();
    await app.read(householdCooksProvider('g1').future);
    expect(shown.read().valueOrNull?.cooks.single.id, cook.id);

    server.cooks.remove(cook.id);
    server.losesAnswers = false;
    await db.customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');
    await repo.drainOutboxOnce();
    expect(await db.outboxCount(), 0);
    expect(server.cooks, isEmpty);
    for (var i = 0;
        i < 50 && shown.read().valueOrNull?.cooks.isEmpty != true;
        i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(shown.read().valueOrNull?.cooks, isEmpty);
  });

  test('a recipe\'s server count adds the cooks not sent yet', () async {
    server.offline = true;
    final last = DateTime(2026, 12, 1, 19);
    await repo.recordCookOfflineFirst(
        groupId: 'g1', recipeId: 'chili', cookedAt: last);
    final cooks = await repo.loadCooks('g1');
    final tally = cooks.tally(_recipe('chili',
        cookCount: 3, last: DateTime(2026, 11, 2), groupId: 'g1'));
    expect(tally.count, 4);
    expect(tally.last!.isAtSameMomentAs(last), isTrue);
  });

  test('an older server keeps cooks on the device and is asked no more',
      () async {
    server.old = true;
    final first =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'pie');
    await repo.drainOutboxOnce();
    // No op left behind to retry, and the cook is still the household's.
    expect(await db.getOutboxOpsByType('recordRecipeCook'), isEmpty);
    expect(
        [for (final c in (await repo.loadCooks('g1')).cooks) c.id], [first.id]);

    final second =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'pie');
    await repo.drainOutboxOnce();
    expect(server.posts, 0);
    final kept = await repo.loadCooks('g1');
    expect(kept.tally(_recipe('pie')).count, 2);

    // Taken back on the device, it is gone without asking the server.
    await repo.undoCookOfflineFirst(second);
    expect((await repo.loadCooks('g1')).tally(_recipe('pie')).count, 1);
    expect(server.deletes, 0);
  });

  test('cooks kept for an older server go out once the server has a history',
      () async {
    server.old = true;
    final kept =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'pie');
    await repo.drainOutboxOnce();

    // The server is upgraded; a new session asks again.
    server.old = false;
    final later = RecipeRepository(db: db, remote: server, autoSync: false);
    await later.loadCooks('g1');
    await later.drainOutboxOnce();
    expect(server.cooks.keys, [kept.id]);
    expect((await later.loadCooks('g1')).cooks.single.id, kept.id);
  });

  // On a server without cooks, a cook of a recipe written offline waits with
  // the server's id of it: by the time the server is updated, nothing here
  // knows what the device's own id became, and the cook would be dropped as
  // one of a deleted recipe.
  // The older server's "no such thing" came just as the cook was taken back:
  // nothing was kept yet to take back, then it was kept, and went out to the
  // updated server weeks later.
  test('a cook taken back while an older server answers is not kept', () async {
    server.old = true;
    final cook =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'soup');
    server.onRecord = () => repo.undoCookOfflineFirst(cook);
    await repo.drainOutboxOnce();
    server.onRecord = null;
    await repo.drainOutboxOnce();
    expect((await repo.loadCooks('g1')).cooks, isEmpty);

    server.old = false;
    final next = RecipeRepository(db: db, remote: server, autoSync: false);
    expect((await next.loadCooks('g1')).cooks, isEmpty);
    await next.drainOutboxOnce();
    expect(server.cooks, isEmpty);
  });

  // It was on its way out of what was kept and into the queue, and in both:
  // taking it back took it from the one and left it in the other.
  test('a kept cook taken back as it is being queued does not go out',
      () async {
    server.old = true;
    final cook =
        await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: 'soup');
    await repo.drainOutboxOnce();
    await repo.recordCookOfflineFirst(
        groupId: 'g1', recipeId: 'soup', id: cook.id, cookedAt: cook.cookedAt);

    await repo.undoCookOfflineFirst(cook);

    server.old = false;
    final next = RecipeRepository(db: db, remote: server, autoSync: false);
    await next.drainOutboxOnce();
    expect((await next.loadCooks('g1')).cooks, isEmpty);
    expect(server.cooks, isEmpty);
  });

  test('a cook of a recipe written offline outlives the update of the server',
      () async {
    server.old = true;
    await repo.loadCooks('g1');
    server.offline = true;
    final recipe = await repo
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Soup'));
    db.noteSyncedId('local-dinner', 'dinner');
    await repo.recordCookOfflineFirst(
        groupId: 'g1', recipeId: recipe.id, mealPlanId: 'local-dinner');
    server.offline = false;
    await repo.drainOutboxOnce();

    // Weeks later, on an app started many times since.
    server.old = false;
    RecipeRepository.startAnew();
    db.syncedIds.clear();
    final later = RecipeRepository(db: db, remote: server, autoSync: false);
    await later.loadCooks('g1');
    await later.drainOutboxOnce();
    final cook = server.cooks.values.single;
    expect(cook.recipeId, 'server-Soup');
    expect(cook.mealPlanId, 'dinner');
  });

  // Written, cooked and deleted before anything was sent: nothing goes to
  // the server and no live event comes, so only this says the cook is gone.
  test('a cook of a recipe deleted before either was sent says it is gone',
      () async {
    server.offline = true;
    final recipe = await repo
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Soup'));
    await repo.recordCookOfflineFirst(groupId: 'g1', recipeId: recipe.id);
    expect((await repo.loadCooks('g1')).cooks, hasLength(1));
    final told = <String>[];
    repo.staleCooks.listen(told.add);

    await repo.deleteRecipeOfflineFirst(recipe.id);
    await Future<void>.delayed(Duration.zero);

    expect((await repo.loadCooks('g1')).cooks, isEmpty);
    expect(told, ['g1']);
    expect(await db.outboxCount(), 0);
  });

  test('a cook of a recipe deleted meanwhile is dropped, not retried',
      () async {
    final r = RecipeRepository(db: db, remote: _GoneRecipe(), autoSync: false);
    await r.recordCookOfflineFirst(groupId: 'g1', recipeId: 'deleted');
    // Whatever shows the cooked history hears that this one is gone.
    final told = <String>[];
    r.staleCooks.listen(told.add);
    await r.drainOutboxOnce();
    expect(await db.getOutboxOpsByType('recordRecipeCook'), isEmpty);
    expect((await r.loadCooks('g1')).cooks, isEmpty);
    expect(told, ['g1']);
  });
}

/// A server where the recipe no longer exists: our JSON 404.
class _GoneRecipe extends _Server {
  @override
  Future<RecipeCook> recordCookRaw(
    String recipeId,
    Map<String, dynamic> cook, {
    String? idempotencyKey,
  }) async {
    throw _status(404, data: {'error': 'not_found', 'message': 'not found'});
  }
}
