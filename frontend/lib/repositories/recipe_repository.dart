import 'dart:async' show StreamController, unawaited;
import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:dio/dio.dart' show DioException;
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/recipe_models.dart' as api;
import '../services/api_error_mapper.dart';
import '../services/recipe_service.dart';
import '../services/response_cache_interceptor.dart';
import '../storage/app_database.dart';
import '../exceptions.dart';
import '../utils/app_memory.dart';
import '../utils/household_cooks.dart';
import '../utils/recipe_match.dart';
import 'meal_plan_repository.dart' show MealPlanRepository;
import 'outbox_drainer.dart';
import 'server_answers.dart';
import 'outbox_error_classifier.dart' show kOutboxMaxAttempts;

/// What [RecipeRepository.loadSavedDetail] found on the device.
typedef SavedRecipeDetail = ({
  api.Recipe? recipe,
  List<api.RecipeIngredient> ingredients,
  List<api.RecipeStep> steps,
});

/// One page of the kitchen as [RecipeRepository.loadRecipesPage] returns it.
class RecipePage {
  final List<api.Recipe> recipes;

  /// Whether another page may exist. Always false for a page served from the
  /// local cache: offline there is nothing further to fetch.
  final bool hasMore;

  /// True when the server could not be reached and [recipes] came from the
  /// Drift cache instead.
  final bool fromCache;

  /// How many rows the server sent, before this device's queued creates and
  /// deletes were laid over them: what the next page's offset counts. Zero
  /// for a page from the cache.
  final int serverCount;

  const RecipePage({
    required this.recipes,
    required this.hasMore,
    this.fromCache = false,
    this.serverCount = 0,
  });
}

/// Queued recipe ops, decoded once per read so the overlays below agree on
/// what is still pending.
class _PendingRecipes {
  /// Temp id → the queued create request, oldest first.
  final Map<String, Map<String, dynamic>> creates;

  /// Ids with a queued delete.
  final Set<String> deleted;

  /// Ids with any queued op. Their local row is newer than the server's.
  final Set<String> touched;

  const _PendingRecipes(this.creates, this.deleted, this.touched);
}

class RecipeRepository {
  final AppDatabase _db;
  final RecipeService _remote;
  late final _answers = ServerAnswers(_db);
  final Uuid _uuid;
  final bool _autoSync;

  /// Production hook for the sync session: told when a write queued an op,
  /// instead of draining right away. See [_afterLocalWrite].
  final void Function()? _onLocalWrite;

  bool _isDraining = false;

  static const recipeOpTypes = ['createRecipe', 'updateRecipe', 'deleteRecipe'];

  /// Cookbook (collection) ops. They share the recipe drain pass so a
  /// cookbook filing that names a recipe created offline sees its server id:
  /// the create's [AppDatabase.rewriteOutboxPayloadIds] lands first.
  static const collectionOpTypes = [
    'createCollection',
    'updateCollection',
    'deleteCollection',
    'addRecipeToCollection',
    'removeRecipeFromCollection',
  ];

  /// The cooked history's ops (plans/064). They share the recipe drain pass
  /// so a cook of a recipe made offline goes out after its create.
  static const cookOpTypes = ['recordRecipeCook', 'deleteRecipeCook'];

  /// False once the server answered that it has no cooked history (an older
  /// server: 405, or a 404 that is not ours): cooks then stay on this device
  /// and nothing more is asked of it while this repository lives.
  bool _serverHasCooks = true;

  /// Prefix of a cookbook that exists only on this device so far.
  static const localCollectionPrefix = 'local-';

  /// Temp id → server id for recipes and cookbooks whose create synced this
  /// session. A screen opened on the temp id (the detail page of a recipe
  /// made offline) keeps that id after the sync replaced the row; every read
  /// and write here resolves through these first. The app's, not this
  /// repository's, which is rebuilt with its provider while the screens
  /// outlive that.
  static Map<String, String> get _syncedRecipeIds =>
      AppMemory.of(#syncedRecipeIds, () => <String, String>{});
  static Map<String, String> get _syncedCollectionIds =>
      AppMemory.of(#syncedCollectionIds, () => <String, String>{});

  /// A new start of the app, in a test that has several.
  @visibleForTesting
  static void startAnew() {
    _syncedRecipeIds.clear();
    _syncedCollectionIds.clear();
  }

  /// The id [recipeId] now has on the server, if its create has synced.
  String resolveRecipeId(String recipeId) =>
      _syncedRecipeIds[recipeId] ?? _db.syncedIds[recipeId] ?? recipeId;

  /// The id [collectionId] now has on the server, if its create has synced.
  String resolveCollectionId(String collectionId) =>
      _syncedCollectionIds[collectionId] ??
      _db.syncedIds[collectionId] ??
      collectionId;

  RecipeRepository({
    required AppDatabase db,
    required RecipeService remote,
    Uuid? uuid,
    bool autoSync = true,
    void Function()? onLocalWrite,
  })  : _db = db,
        _remote = remote,
        _uuid = uuid ?? const Uuid(),
        _autoSync = autoSync,
        _onLocalWrite = onLocalWrite;

  Stream<List<api.Recipe>> watchRecipes() {
    return _db.watchRecipes().map((rows) => rows.map(_toRecipe).toList());
  }

  Future<List<api.Recipe>> getRecipesOnce() async {
    final rows = await _db.getRecipesOnce();
    return rows.map(_toRecipe).toList();
  }

  Future<api.Recipe?> getRecipeOnce(String recipeId) async {
    final row = await (_db.select(_db.recipesTable)
          ..where((table) => table.id.equals(recipeId)))
        .getSingleOrNull();
    return row == null ? null : _toRecipe(row);
  }

  /// Writes server recipes into the cache, except ones with a queued local
  /// change: their row holds the user's unsynced edit, which a server copy
  /// fetched before the drain must not overwrite.
  /// So is one asked for ([asked]) before this device's change of the recipe
  /// was answered, or before a newer copy of it.
  Future<void> cacheRecipes(Iterable<api.Recipe> recipes, {Asked? asked}) =>
      _cacheSkippingPending(recipes, asked ?? _answers.ask());

  Future<int> refreshRecipes({int limit = 50, int offset = 0}) async {
    // Live only: this persists what it gets, and a stale cached body would
    // write old copies over newer rows.
    final asked = _answers.ask();
    final remote = await ResponseCacheInterceptor.liveOnly(
        () => _remote.listRecipes(limit: limit, offset: offset));
    await cacheRecipes(remote, asked: asked);
    return remote.length;
  }

  // ---------------------------------------------------------------------------
  // Reads with offline fallback
  // ---------------------------------------------------------------------------

  /// One page of the kitchen: the server's answer with this device's queued
  /// changes laid over it, or the cache when the server cannot be reached.
  ///
  /// The server page alone misses a recipe created offline (it has not synced
  /// yet) and still lists one deleted offline, so both are reconciled here
  /// rather than in every screen. Offline, page one comes from the cache —
  /// filtered the way the server would have — and a later page rethrows, since
  /// the cache has no notion of the server's paging.
  Future<RecipePage> loadRecipesPage({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String search = '',
  }) async {
    try {
      // Live only, since the answer is persisted; offline the Drift copy
      // below is the fallback, kept current by every live answer.
      final (:asked, answer: listed) = await _fresh(
        recipeOpTypes,
        () => ResponseCacheInterceptor.liveOnly(
          () => _remote.listRecipes(
            limit: limit,
            offset: offset,
            groupId: groupId,
            tags: tags,
            search: search,
          ),
        ),
      );
      final remote = await _withoutTwins(listed);
      await _cacheSkippingPending(remote, asked);
      if (groupId != null &&
          offset == 0 &&
          tags.isEmpty &&
          search.isEmpty &&
          listed.length < limit) {
        await _forgetGone(groupId, listed, asked);
      }
      final pending = await _pending();

      final merged = <api.Recipe>[];
      if (offset == 0) {
        // Newest first, matching where the server will put them once synced.
        for (final tempId in pending.creates.keys.toList().reversed) {
          if (remote.any((r) => r.id == tempId)) continue;
          final local = await loadRecipeLocal(tempId);
          if (local != null &&
              _visible(local, groupId, tags) &&
              await _matchesSearch(local, search)) {
            merged.add(local);
          }
        }
      }
      for (final r in remote) {
        if (pending.deleted.contains(r.id)) continue;
        if (pending.touched.contains(r.id)) {
          final local = await getRecipeOnce(r.id);
          merged.add(local == null ? r : _withLocalFields(r, local));
        } else {
          merged.add(r);
        }
      }
      return RecipePage(
        recipes: merged,
        hasMore: listed.length == limit,
        serverCount: listed.length,
      );
    } catch (_) {
      if (offset > 0) rethrow;
      // Never fetched and nothing made here: an error, not an empty kitchen.
      final cached = await cachedRecipesPage(
        groupId: groupId,
        tags: tags,
        search: search,
      );
      if (cached == null) rethrow;
      return cached;
    }
  }

  /// Page one from the cache alone, filtered the way the server would, with
  /// this device's queued changes applied; null when nothing is cached (a
  /// tag filter matching none of the cache is an ordinary empty page). The
  /// kitchen paints this at once and replaces it with [loadRecipesPage].
  Future<RecipePage?> cachedRecipesPage({
    String? groupId,
    List<String> tags = const [],
    String search = '',
  }) async {
    // One look at the rows and the queued changes: a recipe deleted or edited
    // between the two would show as it was.
    final shown = await _db.transaction(() async {
      final all = await getRecipesOnce();
      if (all.isEmpty) return null;
      final pending = await _pending();
      return [
        for (final r in all)
          if (!pending.deleted.contains(r.id) && _visible(r, groupId, tags))
            pending.creates.containsKey(r.id)
                ? (await loadRecipeLocal(r.id) ?? r)
                : r,
      ];
    });
    if (shown == null) return null;
    return RecipePage(
      recipes: [
        for (final recipe in shown)
          if (await _matchesSearch(recipe, search)) recipe,
      ],
      hasMore: false,
      fromCache: true,
    );
  }

  /// A recipe for the detail and cook screens: the server's copy when it can
  /// be had, the local one when the recipe was created offline (the server
  /// has never heard of it) or the network is gone.
  Future<api.Recipe> loadRecipe(String recipeId) async {
    recipeId = resolveRecipeId(recipeId);
    final pending = await _pending();
    if (pending.deleted.contains(recipeId)) {
      throw const NotFoundException('Recipe not found');
    }
    if (pending.creates.containsKey(recipeId)) {
      final local = await loadRecipeLocal(recipeId);
      if (local != null) return local;
    }
    try {
      // Not persisted: this may be the response cache's copy, which is fine
      // to show (it has the detail fields the Drift row lacks) but must not
      // overwrite a newer row.
      final id = recipeId;
      final (asked: _, answer: remote) =
          await _fresh(recipeOpTypes, () => _remote.getRecipe(id));
      if ((await _pending()).touched.contains(recipeId)) {
        final local = await getRecipeOnce(recipeId);
        if (local != null) return _withLocalFields(remote, local);
      }
      return remote;
    } catch (e) {
      // Deleted by a housemate: the copy kept here is not the recipe.
      if (isGoneError(e)) rethrow;
      final local = await getRecipeOnce(recipeId);
      if (local != null) return local;
      rethrow;
    }
  }

  /// The cached recipe, enriched from its queued create request when it was
  /// made offline (the cache table has no column for the clipped metadata).
  Future<api.Recipe?> loadRecipeLocal(String recipeId) async {
    // One look: its create can be answered, and its id change, between them.
    final (id, row, request) = await _db.transaction(() async {
      final id = resolveRecipeId(recipeId);
      return (id, await getRecipeOnce(id), await _pendingCreateRequest(id));
    });
    if (request == null) return row;
    final now = DateTime.now();
    try {
      return api.Recipe.fromJson({
        ...request,
        'id': id,
        'created_at': (row?.createdAt ?? now).toIso8601String(),
        'updated_at': (row?.updatedAt ?? now).toIso8601String(),
      });
    } catch (_) {
      return row;
    }
  }

  /// The saved copies of [recipeIds] in one database read, keyed by the id
  /// asked for. A recipe made offline comes from its queued create; an id
  /// with no saved copy is left out.
  Future<Map<String, api.Recipe>> loadRecipesLocal(
    Iterable<String> recipeIds,
  ) async {
    final resolved = {for (final id in recipeIds) id: resolveRecipeId(id)};
    if (resolved.isEmpty) return const {};
    final rows = await (_db.select(_db.recipesTable)
          ..where((table) => table.id.isIn(resolved.values.toSet())))
        .get();
    final byId = {for (final row in rows) row.id: _toRecipe(row)};
    final pending = await _pending();
    final out = <String, api.Recipe>{};
    for (final MapEntry(key: asked, value: id) in resolved.entries) {
      final recipe = pending.creates.containsKey(id)
          ? await loadRecipeLocal(id)
          : byId[id];
      if (recipe != null) out[asked] = recipe;
    }
    return out;
  }

  /// Ingredients for [recipeId]. A recipe created offline answers from its
  /// queued request; anything else goes to the server, whose GET the response
  /// cache answers offline when it was seen before.
  Future<List<api.RecipeIngredient>> loadIngredients(String recipeId) async {
    recipeId = resolveRecipeId(recipeId);
    final request = await _pendingCreateRequest(recipeId) ??
        await _pendingEditWith(recipeId, 'ingredients');
    if (request != null) {
      final raw = request['ingredients'];
      if (raw is! List) return const [];
      final out = <api.RecipeIngredient>[];
      for (var i = 0; i < raw.length; i++) {
        final ing = raw[i];
        if (ing is! Map) continue;
        out.add(api.RecipeIngredient.fromJson({
          'id': '$recipeId-ingredient-$i',
          'recipe_id': recipeId,
          'name': ing['name'] ?? '',
          'quantity': ing['quantity'],
          'unit': ing['unit'] ?? '',
          'raw_text': ing['raw_text'] ?? '',
          'note': ing['note'] ?? '',
          'section': ing['section'] ?? '',
          'position': i,
        }));
      }
      return out;
    }
    return _remote.getRecipeIngredients(recipeId);
  }

  /// What this device kept of [recipeId] for a screen to paint while the
  /// network answers: the saved recipe and the ingredients and steps the
  /// response cache holds from the last visit. Never goes to the network;
  /// anything missing comes back empty.
  Future<SavedRecipeDetail> loadSavedDetail(String recipeId) async {
    Future<List<T>> saved<T>(Future<List<T>> Function() load) =>
        ResponseCacheInterceptor.savedOnly(load)
            .catchError((Object _) => <T>[]);
    final (recipe, ingredients, steps) = await (
      loadRecipeLocal(recipeId),
      saved(() => loadIngredients(recipeId)),
      saved(() => loadSteps(recipeId)),
    ).wait;
    return (recipe: recipe, ingredients: ingredients, steps: steps);
  }

  /// Steps for [recipeId]; same sourcing as [loadIngredients].
  Future<List<api.RecipeStep>> loadSteps(String recipeId) async {
    recipeId = resolveRecipeId(recipeId);
    final request = await _pendingCreateRequest(recipeId) ??
        await _pendingEditWith(recipeId, 'steps');
    if (request != null) {
      final raw = request['steps'];
      if (raw is! List) return const [];
      final out = <api.RecipeStep>[];
      for (var i = 0; i < raw.length; i++) {
        final step = raw[i];
        if (step is! Map) continue;
        out.add(api.RecipeStep(
          id: '$recipeId-step-$i',
          recipeId: recipeId,
          name: step['name'] as String? ?? '',
          description: step['description'] as String? ?? '',
          position: i,
        ));
      }
      return out;
    }
    return _remote.getRecipeSteps(recipeId);
  }

  /// Whether [recipeId] was created on this device and has not synced yet.
  /// Server-side actions on it (share links, server-side list adds) cannot
  /// work until it has.
  Future<bool> isPendingCreate(String recipeId) async =>
      (await _pendingCreateRequest(resolveRecipeId(recipeId))) != null;

  // ---------------------------------------------------------------------------
  // Recipe writes
  // ---------------------------------------------------------------------------

  Future<api.Recipe> createRecipeOfflineFirst(
      api.CreateRecipeRequest req) async {
    final tempId = _uuid.v4();
    final now = DateTime.now();
    final local = api.Recipe(
      id: tempId,
      title: req.title,
      description: req.description,
      descriptionShort: req.descriptionShort,
      author: req.author,
      ratingValue: req.ratingValue,
      ratingCount: req.ratingCount,
      videoUrl: req.videoUrl,
      sourceUrl: req.sourceUrl,
      prepTime: req.prepTime,
      cookTime: req.cookTime,
      totalTime: req.totalTime,
      servings: req.servings,
      imageUrl: req.imageUrl,
      imageOptions: req.imageOptions,
      tags: req.tags,
      visibility: req.visibility,
      groupId: req.groupId,
      createdAt: now,
      updatedAt: now,
    );

    await _db.transaction(() async {
      await _db.upsertRecipesRows([_toRow(local)]);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'createRecipe',
        // The full request — ingredients, steps, clipped metadata — is what
        // the drain replays; the cache row only holds the list-card subset.
        payload: {'tempId': tempId, 'request': req.toJson()},
        idempotencyKey: 'createRecipe:$tempId',
        entityType: 'recipe',
        entityId: tempId,
      );
    });

    _afterLocalWrite();
    return local;
  }

  /// Saves an edit of [current] on this device and queues it, like
  /// [createRecipeOfflineFirst]: it shows at once and syncs when it can.
  /// Only what [edit] carries changes; its ingredients and steps, when set,
  /// replace the recipe's own. A recipe made offline that has not synced
  /// takes the edit into its queued create, so it goes out once, edited.
  /// Returns the recipe as it now reads.
  Future<api.Recipe> updateRecipeOfflineFirst(
    api.Recipe current,
    api.UpdateRecipeRequest edit,
  ) async {
    final patch = edit.toJson();
    if (patch.isEmpty) return current;
    final fields = {
      ...patch,
      // Private clears the household, as the server does.
      if (patch['visibility'] == api.RecipeVisibility.private) 'group_id': null,
    };
    late final api.Recipe updated;
    await _db.transaction(() async {
      // The id it has as this is written, and the create as it is by then: a
      // drain may be sending it.
      final recipeId = resolveRecipeId(current.id);
      updated = api.Recipe.fromJson({
        ...current.toJson(),
        ...fields,
        'id': recipeId,
        'updated_at': DateTime.now().toIso8601String(),
      });
      final createOp = await _pendingCreateOp(recipeId);
      await _db.upsertRecipesRows([_toRow(updated)]);
      // A create that went out may have landed with its body: changing that
      // body would only earn a 409 for its key, so the edit follows it.
      if (createOp != null && outboxOpTakesFold(createOp)) {
        final payload = _decode(createOp.payloadJson)!;
        final request = (payload['request'] as Map).cast<String, dynamic>();
        await (_db.update(_db.outboxOps)
              ..where((t) => t.id.equals(createOp.id)))
            .write(OutboxOpsCompanion(
          payloadJson: Value(jsonEncode({
            ...payload,
            'request': {...request, ...fields},
          })),
        ));
        return;
      }
      final opId = _uuid.v4();
      await _db.enqueueOutbox(
        id: opId,
        type: 'updateRecipe',
        // Replayed verbatim by the drain: exactly the fields the person
        // changed, ingredients and steps included.
        payload: {'recipeId': recipeId, 'patch': patch},
        idempotencyKey: 'updateRecipe:$opId',
        entityType: 'recipe',
        entityId: recipeId,
      );
    });

    _afterLocalWrite();
    return updated;
  }

  Future<void> deleteRecipeOfflineFirst(String requestedId) async {
    var unplanned = const <String>[];
    // Households whose cooks of it, never sent, go with it.
    final uncooked = <String>{};
    await _db.transaction(() async {
      final recipeId = resolveRecipeId(requestedId);
      await (_db.delete(_db.recipesTable)..where((t) => t.id.equals(recipeId)))
          .go();
      unplanned =
          await MealPlanRepository.forgetPlansOf(_db, {requestedId, recipeId});
      final create = await _pendingCreateOp(recipeId);
      if (create != null && await dropCreateIfUnsent(_db, create)) {
        // The server cannot have it (its create never went out, or was
        // refused), so the delete is dropping its create and everything
        // queued under its temp id. A delete sent under that id 404s while
        // the failed create stays, brings the recipe back and would create
        // it on Retry all. A create that went out unanswered stays instead,
        // and the delete below follows it under the temp id.
        for (final op in await _opsOfTypes(const ['recordRecipeCook'])) {
          final payload = _decode(op.payloadJson);
          if (payload?['recipeId'] != recipeId) continue;
          if (payload?['cook'] case {'group_id': final String groupId}) {
            uncooked.add(groupId);
          }
        }
        await _db.deleteOutboxOpsForEntity(recipeId);
        for (final op in await _opsOfTypes(const [
          'addRecipeToCollection',
          'removeRecipeFromCollection',
        ])) {
          if (_decode(op.payloadJson)?['recipeId'] == recipeId) {
            await _db.deleteOutboxOp(op.id);
          }
        }
        return;
      }
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'deleteRecipe',
        payload: {'recipeId': recipeId},
        idempotencyKey: 'deleteRecipe:$recipeId',
        entityType: 'recipe',
        entityId: recipeId,
      );
    });
    // Cooked all the same: the cooks of those dinners go out without them.
    for (final mealId in unplanned) {
      await dropMealLinksTo(mealId);
    }
    if (unplanned.isNotEmpty) MealPlanRepository.planChangedHere();
    // No request and no live event will say so.
    uncooked.forEach(_staleCooks.add);

    _afterLocalWrite();
  }

  // ---------------------------------------------------------------------------
  // Cookbooks (collections)
  //
  // There is no cookbook table, and the schema is frozen, so cookbooks keep
  // reading through the service (the response cache answers those GETs
  // offline) and queued changes are laid over whatever comes back. An op
  // drops out of the overlay exactly when it syncs, which is when the server
  // starts reporting the change itself.
  // ---------------------------------------------------------------------------

  static bool isLocalCollectionId(String id) =>
      id.startsWith(localCollectionPrefix);

  Future<List<api.RecipeCollection>> loadCollections({
    int limit = 100,
    String? groupId,
  }) async {
    List<api.RecipeCollection> base;
    try {
      (asked: _, answer: base) = await _fresh(collectionOpTypes,
          () => _remote.listCollections(limit: limit, groupId: groupId));
    } catch (_) {
      final overlaid = await _overlayCollections(const [], groupId: groupId);
      if (overlaid.isEmpty) rethrow;
      return overlaid;
    }
    return _overlayCollections(base, groupId: groupId);
  }

  /// The cookbooks as the last visit saw them (the response cache), with this
  /// device's queued changes on top; null when nothing was saved. Never goes
  /// to the network: a screen paints this while [loadCollections] answers,
  /// and again right after a queued change.
  Future<List<api.RecipeCollection>?> loadSavedCollections({
    int limit = 100,
    String? groupId,
  }) =>
      ResponseCacheInterceptor.savedOnly(
              () => loadCollections(limit: limit, groupId: groupId))
          .then<List<api.RecipeCollection>?>((c) => c)
          .catchError((Object _) => null);

  /// One cookbook and its recipes as the last visit saw them, with queued
  /// changes on top; either is null when nothing was saved.
  Future<({api.RecipeCollection? collection, List<api.Recipe>? recipes})>
      loadSavedCollection(String collectionId) async {
    Future<T?> saved<T>(Future<T> Function() load) =>
        ResponseCacheInterceptor.savedOnly(load)
            .then<T?>((value) => value)
            .catchError((Object _) => null);
    final (collection, recipes) = await (
      saved(() => loadCollection(collectionId)),
      saved(() => loadCollectionRecipes(collectionId)),
    ).wait;
    return (collection: collection, recipes: recipes);
  }

  /// One cookbook's header. A cookbook made offline answers from its op.
  Future<api.RecipeCollection> loadCollection(String collectionId) async {
    collectionId = resolveCollectionId(collectionId);
    if (isLocalCollectionId(collectionId)) {
      final overlaid = await _overlayCollections(const [], allGroups: true);
      return overlaid.firstWhere(
        (c) => c.id == collectionId,
        orElse: () => throw const NotFoundException('Cookbook not found'),
      );
    }
    final remote = await _remote.getCollection(collectionId);
    final overlaid = await _overlayCollections([remote], allGroups: true);
    return overlaid.firstWhere(
      (c) => c.id == collectionId,
      orElse: () => throw const NotFoundException('Cookbook not found'),
    );
  }

  Future<List<api.Recipe>> loadCollectionRecipes(String collectionId,
      {int limit = 200}) async {
    collectionId = resolveCollectionId(collectionId);
    final base = isLocalCollectionId(collectionId)
        ? const <api.Recipe>[]
        : await _remote.getCollectionRecipes(collectionId, limit: limit);
    final out = [...base];
    for (final op in await _opsOfTypes(const [
      'addRecipeToCollection',
      'removeRecipeFromCollection',
      'deleteRecipe',
    ])) {
      if (_refused(op)) continue;
      final payload = _decode(op.payloadJson);
      if (payload == null) continue;
      final recipeId = payload['recipeId'] as String?;
      if (recipeId == null) continue;
      if (op.type == 'deleteRecipe') {
        out.removeWhere((r) => r.id == recipeId);
        continue;
      }
      if (payload['collectionId'] != collectionId) continue;
      out.removeWhere((r) => r.id == recipeId);
      if (op.type == 'addRecipeToCollection') {
        final recipe = await loadRecipeLocal(recipeId) ??
            _recipeFromJson(payload['recipe']);
        if (recipe != null) out.insert(0, recipe);
      }
    }
    return out;
  }

  Future<api.RecipeCollection> createCollectionOfflineFirst(
      api.CreateCollectionRequest req) async {
    final localId = '$localCollectionPrefix${_uuid.v4()}';
    final now = DateTime.now();
    await _db.enqueueOutbox(
      id: _uuid.v4(),
      type: 'createCollection',
      payload: {
        'localId': localId,
        'name': req.name,
        'request': req.toJson(),
        'createdAt': now.toIso8601String(),
        'seq': now.microsecondsSinceEpoch,
      },
      idempotencyKey: 'createCollection:$localId',
      entityType: 'cookbook',
      entityId: localId,
    );
    _afterLocalWrite();
    return api.RecipeCollection(
      id: localId,
      name: req.name,
      recipeCount: 0,
      groupId: req.groupId,
      createdAt: now,
    );
  }

  Future<void> updateCollectionOfflineFirst(
          String collectionId, api.UpdateCollectionRequest req) =>
      _queueCollectionOp('updateCollection', collectionId, payload: {
        if (req.name != null) 'name': req.name,
        'patch': req.toJson(),
      });

  /// Queues a change of a cookbook under the ids the cookbook and the recipe
  /// have as it is written: a create that syncs meanwhile retargets only the
  /// ops already queued.
  Future<void> _queueCollectionOp(
    String type,
    String collectionId, {
    String? recipeId,
    Map<String, dynamic> payload = const {},
    bool once = false,
  }) async {
    final opId = _uuid.v4();
    await _db.transaction(() async {
      final id = resolveCollectionId(collectionId);
      await _db.enqueueOutbox(
        id: opId,
        type: type,
        payload: {
          'collectionId': id,
          if (recipeId != null) 'recipeId': resolveRecipeId(recipeId),
          ...payload,
          'seq': DateTime.now().microsecondsSinceEpoch,
        },
        idempotencyKey: once ? '$type:$id' : '$type:$id:$opId',
        entityType: 'cookbook',
        entityId: id,
      );
    });
    _afterLocalWrite();
  }

  Future<void> deleteCollectionOfflineFirst(String collectionId) =>
      _queueCollectionOp('deleteCollection', collectionId, once: true);

  /// Files [recipeId] in a cookbook. [recipe] (or the cached row) is kept in
  /// the op so the cookbook can show it before the filing syncs.
  Future<void> addRecipeToCollectionOfflineFirst(
    String collectionId,
    String recipeId, {
    api.Recipe? recipe,
  }) async {
    final snapshot = recipe ?? await loadRecipeLocal(recipeId);
    await _queueCollectionOp(
      'addRecipeToCollection',
      collectionId,
      recipeId: recipeId,
      payload: {
        if (snapshot != null) 'title': snapshot.title,
        if (snapshot != null) 'recipe': snapshot.toJson(),
      },
    );
  }

  Future<void> removeRecipeFromCollectionOfflineFirst(
          String collectionId, String recipeId) =>
      _queueCollectionOp('removeRecipeFromCollection', collectionId,
          recipeId: recipeId);

  /// Lays queued cookbook ops over [base]. [groupId] scopes which offline
  /// creates belong in a household's listing; [allGroups] skips that check
  /// for single-cookbook lookups.
  Future<List<api.RecipeCollection>> _overlayCollections(
    List<api.RecipeCollection> base, {
    String? groupId,
    bool allGroups = false,
  }) async {
    final out = [...base];
    for (final op in await _opsOfTypes(collectionOpTypes)) {
      // A refused create is still this device's cookbook until discarded.
      if (_refused(op) && op.type != 'createCollection') continue;
      final payload = _decode(op.payloadJson);
      if (payload == null) continue;
      switch (op.type) {
        case 'createCollection':
          final localId = payload['localId'] as String?;
          final request = payload['request'];
          if (localId == null || request is! Map) continue;
          if (out.any((c) => c.id == localId)) continue;
          final gid = request['group_id'] as String?;
          if (!allGroups && gid != null && gid != groupId) continue;
          out.add(api.RecipeCollection(
            id: localId,
            name: request['name'] as String? ?? '',
            recipeCount: 0,
            groupId: gid,
            createdAt:
                DateTime.tryParse(payload['createdAt'] as String? ?? '') ??
                    op.createdAt,
          ));
        case 'updateCollection':
          final id = payload['collectionId'] as String?;
          final patch = payload['patch'];
          final i = out.indexWhere((c) => c.id == id);
          if (i < 0 || patch is! Map) continue;
          final c = out[i];
          out[i] = api.RecipeCollection(
            id: c.id,
            userId: c.userId,
            name: patch['name'] as String? ?? c.name,
            recipeCount: c.recipeCount,
            groupId: patch['make_private'] == true
                ? null
                : (patch['group_id'] as String? ?? c.groupId),
            createdAt: c.createdAt,
          );
        case 'deleteCollection':
          out.removeWhere((c) => c.id == payload['collectionId']);
        case 'addRecipeToCollection':
        case 'removeRecipeFromCollection':
          final i = out.indexWhere((c) => c.id == payload['collectionId']);
          if (i < 0) continue;
          final c = out[i];
          final count = c.recipeCount;
          if (count == null) continue;
          final next =
              op.type == 'addRecipeToCollection' ? count + 1 : count - 1;
          out[i] = api.RecipeCollection(
            id: c.id,
            userId: c.userId,
            name: c.name,
            recipeCount: next < 0 ? 0 : next,
            groupId: c.groupId,
            createdAt: c.createdAt,
          );
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------------

  /// Called after a write has queued an op (always after its transaction).
  /// Production passes [_onLocalWrite], which only opens the sync session;
  /// without it (tests, direct constructions) the op drains right away.
  void _afterLocalWrite() {
    if (!_autoSync) return;
    final onLocalWrite = _onLocalWrite;
    if (onLocalWrite != null) {
      onLocalWrite();
    } else {
      unawaited(drainOutboxOnce());
    }
  }

  Future<void> drainOutboxOnce() async {
    if (_isDraining) return;
    _isDraining = true;
    try {
      // A full batch may have more behind it: a meal planned with a recipe
      // made offline waits until that recipe's create has gone out.
      while (await OutboxDrainer(_db).drain(
        types: const [...recipeOpTypes, ...collectionOpTypes, ...cookOpTypes],
        handlers: {
          'recordRecipeCook': _syncRecordCook,
          'deleteRecipeCook': _syncDeleteCook,
          'createRecipe': (op, payload) =>
              _syncCreate(op.id, payload, op.idempotencyKey),
          'updateRecipe': (op, payload) =>
              _syncUpdate(op.id, payload, op.idempotencyKey),
          'deleteRecipe': (op, payload) =>
              _syncDelete(op.id, payload, op.idempotencyKey),
          'createCollection': (op, payload) async {
            final localId = payload['localId'] as String?;
            final request = payload['request'];
            if (localId == null || request is! Map) {
              await _db.deleteOutboxOp(op.id);
              return;
            }
            final created = await _remote.createCollectionRaw(
              request.cast<String, dynamic>(),
              idempotencyKey: op.idempotencyKey,
            );
            await _db.transaction(() async {
              _db.noteSyncedId(localId, created.id, also: _syncedCollectionIds);
              if (await _db.getOutboxOpById(op.id) == null) return;
              await _db.rewriteOutboxPayloadIds(
                  oldId: localId, newId: created.id);
              await _db.rewriteOutboxEntityIds(
                  oldId: localId, newId: created.id);
              await _db.deleteOutboxOp(op.id);
            });
          },
          'updateCollection': (op, payload) async {
            final id = payload['collectionId'] as String?;
            final patch = payload['patch'];
            if (id == null || patch is! Map) {
              await _db.deleteOutboxOp(op.id);
              return;
            }
            // Gone (its owner deleted it): nothing is left to rename.
            await _ignoringNotFound(() => _remote.updateCollectionRaw(
                id, patch.cast<String, dynamic>(),
                idempotencyKey: op.idempotencyKey));
            await _db.deleteOutboxOp(op.id);
          },
          'deleteCollection': (op, payload) async {
            final id = payload['collectionId'] as String?;
            if (id != null) {
              await _ignoringNotFound(() => _remote.deleteCollectionRaw(id,
                  idempotencyKey: op.idempotencyKey));
            }
            await _db.deleteOutboxOp(op.id);
          },
          'addRecipeToCollection': (op, payload) async {
            final id = payload['collectionId'] as String?;
            final recipeId = payload['recipeId'] as String?;
            if (id != null && recipeId != null) {
              // The cookbook or the recipe is gone: nothing to file.
              await _ignoringNotFound(() => _remote.addRecipeToCollectionRaw(
                  id, recipeId,
                  idempotencyKey: op.idempotencyKey));
            }
            await _db.deleteOutboxOp(op.id);
          },
          'removeRecipeFromCollection': (op, payload) async {
            final id = payload['collectionId'] as String?;
            final recipeId = payload['recipeId'] as String?;
            if (id != null && recipeId != null) {
              await _ignoringNotFound(() =>
                  _remote.removeRecipeFromCollectionRaw(id, recipeId,
                      idempotencyKey: op.idempotencyKey));
            }
            await _db.deleteOutboxOp(op.id);
          },
        },
        onSecondAnswer: (op) async {
          // A housemate may have taken the cook back since the first answer.
          if (cookOpTypes.contains(op.type)) {
            final cook = _decode(op.payloadJson)?['cook'];
            if (cook case {'group_id': final String groupId}) {
              _staleCooks.add(groupId);
            }
            return;
          }
          final id = op.entityId;
          if (id == null || !recipeOpTypes.contains(op.type)) return;
          unawaited(_answers.readAgain(() => _rereadRecipe(id)));
        },
      )) {}
    } finally {
      _isDraining = false;
    }
  }

  /// Takes the server's copy of [recipeId] as it is now, or takes the recipe
  /// off this device when it was deleted there.
  Future<void> _rereadRecipe(String recipeId) async {
    final id = resolveRecipeId(recipeId);
    if (await getRecipeOnce(id) == null) return;
    final asked = _answers.ask();
    try {
      final recipe =
          await ResponseCacheInterceptor.liveOnly(() => _remote.getRecipe(id));
      await _cacheSkippingPending([recipe], asked);
    } catch (e) {
      if (!isGoneError(e)) rethrow;
      if (!_db.isCurrent(asked.since)) return;
      _answers.overtake(_answerKey(id));
      await (_db.delete(_db.recipesTable)..where((t) => t.id.equals(id))).go();
    }
  }

  Future<void> _syncCreate(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final tempId = payload['tempId'] as String?;
    final requestRaw = payload['request'];
    if (tempId == null || requestRaw is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }

    // Replay the stored body verbatim. Rebuilding a request from a subset of
    // its fields silently dropped the ingredients and steps of every recipe
    // that went through the outbox.
    final created = await _remote.createRecipeRaw(
      requestRaw.cast<String, dynamic>(),
      idempotencyKey: idempotencyKey,
    );
    await _db.transaction(() async {
      _db.noteSyncedId(tempId, created.id, also: _syncedRecipeIds);
      // Gone while the request was out: another tab synced it, or the person
      // signed out. Nothing here is left to change.
      if (await _db.getOutboxOpById(opId) == null) return;
      // Deleted here since its create went out: the queued delete is rewritten
      // to the server id below and removes it there; do not resurrect the row.
      final pending = await _pending();
      final deleted = pending.deleted.contains(tempId);
      final row = await getRecipeOnce(tempId);
      final edited = (await _db.getOutboxOpsByType('updateRecipe'))
          .any((op) => _decode(op.payloadJson)?['recipeId'] == tempId);
      await (_db.delete(_db.recipesTable)..where((t) => t.id.equals(tempId)))
          .go();
      _answers.overtake(_answerKey(created.id));
      if (!deleted) {
        // An edit still queued goes on showing.
        await _db.upsertRecipesRows([
          _toRow(
              edited && row != null ? _withLocalFields(created, row) : created),
        ]);
      }
      await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: created.id);
      // Changes made next wait for these in their turn.
      await _db.rewriteOutboxEntityIds(oldId: tempId, newId: created.id);
      await _db.deleteOutboxOp(opId);
    });
  }

  Future<void> _syncUpdate(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final recipeId = payload['recipeId'] as String?;
    final patch = payload['patch'];
    if (recipeId == null || patch is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }

    // Replay the stored body verbatim, like a create: rebuilding it from a
    // subset of its fields dropped the ingredients, steps and notes.
    final updated = await _remote.updateRecipeRaw(
      recipeId,
      patch.cast<String, dynamic>(),
      idempotencyKey: idempotencyKey,
    );
    await _db.transaction(() async {
      if (await _db.getOutboxOpById(opId) == null) return;
      await _db.deleteOutboxOp(opId);
      // A later edit still queued holds the newer row; keep it.
      if (!(await _pending()).touched.contains(recipeId)) {
        _answers.overtake(_answerKey(recipeId));
        await _db.upsertRecipesRows([_toRow(updated)]);
      }
    });
  }

  Future<void> _syncDelete(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final recipeId = payload['recipeId'] as String?;
    if (recipeId == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    // Already gone (deleted from another device, or this op's first attempt
    // landed but its response did not) is the outcome we wanted.
    await _ignoringNotFound(
        () => _remote.deleteRecipe(recipeId, idempotencyKey: idempotencyKey));
    await _db.transaction(() async {
      _answers.overtake(_answerKey(recipeId));
      await (_db.delete(_db.recipesTable)..where((t) => t.id.equals(recipeId)))
          .go();
      await _db.deleteOutboxOp(opId);
    });
  }

  // ---------------------------------------------------------------------------
  // Cooked history (plans/064)
  //
  // A cook is queued like any write and shown at once. Until it is sent it
  // lives in its outbox op; a server with no cooked history (older than
  // migration 000112) never gets it, and the cook stays in this device's
  // preferences instead ([keptCooksKey]) until a server that has one answers.
  // ---------------------------------------------------------------------------

  /// Where cooks the server could not take wait, per household.
  static String keptCooksKey(String groupId) => 'recipe_cooks_kept:$groupId';

  /// Records that [groupId] cooked [recipeId], shown at once and sent when it
  /// can be. The same [id] recorded again is still one cook. It is queued for
  /// a server without a cooked history too: the queue is what gives it the
  /// server's ids of a recipe or meal made on this device.
  Future<api.RecipeCook> recordCookOfflineFirst({
    required String groupId,
    required String recipeId,
    String? id,
    DateTime? cookedAt,
    int? servings,
    String? mealPlanId,
  }) async {
    final cookId = id ?? _uuid.v4();
    final at = cookedAt ?? DateTime.now();
    api.RecipeCook build() => api.RecipeCook(
          id: cookId,
          groupId: groupId,
          recipeId: resolveRecipeId(recipeId),
          cookedAt: at,
          servings: servings,
          // The planner may still show a meal under the local id its create
          // synced from.
          mealPlanId: mealPlanId == null
              ? null
              : MealPlanRepository.resolveId(
                  _db.syncedIds[mealPlanId] ?? mealPlanId),
        );
    // Named by the ids the recipe and the meal have as it is written.
    final cook = await _db.transaction(() async {
      final cook = build();
      if (await _queuedCookOp('recordRecipeCook', cook.id) != null) return cook;
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'recordRecipeCook',
        payload: {'recipeId': cook.recipeId, 'cook': cook.toJson()},
        idempotencyKey: 'recordRecipeCook:${cook.id}',
        entityType: 'recipe',
        entityId: cook.recipeId,
      );
      return cook;
    });
    _afterLocalWrite();
    return cook;
  }

  /// A planned meal [mealId] that will never reach the server (its create
  /// was discarded): the cooks of it still queued go out without it. The
  /// person did cook the recipe, so the cook stays.
  Future<void> dropMealLinksTo(String mealId) async {
    await _db.transaction(() async {
      for (final op in await _db.getOutboxOpsByType('recordRecipeCook')) {
        final payload = _decode(op.payloadJson);
        final cook = payload?['cook'];
        if (payload == null || cook is! Map || cook['meal_plan_id'] != mealId) {
          continue;
        }
        await (_db.update(_db.outboxOps)..where((t) => t.id.equals(op.id)))
            .write(OutboxOpsCompanion(
          payloadJson: Value(jsonEncode({
            ...payload,
            'cook': {...cook}..remove('meal_plan_id'),
          })),
        ));
        if (outboxOpFailedForGood(op)) {
          await _db.resetFailedOutboxOps(id: op.id);
        }
      }
    });
  }

  /// Takes [cook] back: a cook not sent yet never goes out; one the server
  /// has is deleted there when the outbox next drains.
  Future<void> undoCookOfflineFirst(api.RecipeCook cook) async {
    // One kept for an older server is in the queue as well while it goes from
    // the one to the other, so both are looked at.
    final wasKept = await _unkeepCook(cook);
    var queued = false;
    await _db.transaction(() async {
      final record = await _queuedCookOp('recordRecipeCook', cook.id);
      if (record == null && wasKept) return;
      if (record != null) {
        await _db.deleteOutboxOp(record.id);
        // One that went out may be on the server, whether it is being sent
        // right now or its answer was lost: delete it there too.
        if (!outboxOpMayHaveLanded(record)) return;
      }
      if (await _queuedCookOp('deleteRecipeCook', cook.id) != null) return;
      queued = true;
      final recipeId = resolveRecipeId(cook.recipeId);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'deleteRecipeCook',
        payload: {'recipeId': recipeId, 'cook': cook.toJson()},
        idempotencyKey: 'deleteRecipeCook:${cook.id}',
        entityType: 'recipe',
        entityId: recipeId,
      );
    });
    if (!queued) return;
    // Kept since the first look: an older server's answer to it came.
    await _unkeepCook(cook);
    _afterLocalWrite();
  }

  /// [groupId]'s cooks since [since]: the server's (the response cache
  /// answers offline) with this device's queued and kept cooks added and
  /// the ones taken back left out. Never throws; with nothing known it is
  /// empty.
  Future<HouseholdCooks> loadCooks(String groupId, {DateTime? since}) async {
    var remote = const <api.RecipeCook>[];
    var fromServer = false;
    if (_serverHasCooks) {
      try {
        (asked: _, answer: remote) = await _fresh(
            cookOpTypes, () => _remote.listCooks(groupId, since: since));
        fromServer = true;
      } catch (e) {
        if (_noCookRoute(e)) _serverHasCooks = false;
      }
    }
    var kept = await _keptCooks(groupId);
    if (fromServer && kept.isNotEmpty) {
      // The server has a cooked history now: what waited here goes out. Each
      // is queued before it stops being kept, so the app being closed in
      // between loses none; queued twice, it is still one cook.
      for (final c in kept) {
        await recordCookOfflineFirst(
          groupId: c.groupId,
          recipeId: c.recipeId,
          id: c.id,
          cookedAt: c.cookedAt,
          servings: c.servings,
          mealPlanId: c.mealPlanId,
        );
        await _unkeepCook(c);
      }
      kept = await _keptCooks(groupId);
    }
    final queued = await _queuedCooks('recordRecipeCook', groupId);
    final takenBack = await _queuedCooks('deleteRecipeCook', groupId);
    final gone = {for (final c in takenBack) c.id};
    bool inWindow(api.RecipeCook c) =>
        since == null || !c.cookedAt.isBefore(since);
    // One the app was closed on between keeping it and taking it out of the
    // queue is in both.
    final local = {
      for (final c in [...kept, ...queued].where(inWindow)) c.id: c
    }.values.toList();
    final localIds = {for (final c in local) c.id};
    return HouseholdCooks(
      groupId: groupId,
      cooks: [
        for (final c in remote)
          if (!gone.contains(c.id) && !localIds.contains(c.id)) c,
        ...local,
      ],
      unsent: localIds,
      takenBack: takenBack,
    );
  }

  Future<void> _syncRecordCook(
    OutboxOp op,
    Map<String, dynamic> payload,
  ) async {
    final recipeId = payload['recipeId'] as String?;
    final cook = payload['cook'];
    if (recipeId == null || cook is! Map) {
      await _db.deleteOutboxOp(op.id);
      return;
    }
    // A recipe written on this device: the server knows it only once its
    // create has landed, which puts its id in here. Sent before that (the
    // create still waiting, or refused), the cook names an id only this
    // device knows, the 404 reads as "the recipe was deleted", and the cook
    // is dropped: gone for good when the recipe is sent again and taken.
    if (await waitsForQueuedCreate(_db, op,
        createType: 'createRecipe', entityId: recipeId)) {
      return;
    }
    var body = cook.cast<String, dynamic>();
    final mealPlanId = body['meal_plan_id'];
    if (mealPlanId is String) {
      // The server reads the meal as a UUID: a meal planned on this device
      // is named once its create has synced. With no create left to wait
      // for (discarded, or synced in an earlier run), the cook still counts,
      // unlinked.
      final resolved =
          MealPlanRepository.resolveId(_db.syncedIds[mealPlanId] ?? mealPlanId);
      if (resolved.startsWith(MealPlanRepository.localIdPrefix)) {
        if (await waitsForQueuedCreate(_db, op,
            createType: MealPlanRepository.createType, entityId: resolved)) {
          return;
        }
        body = {...body}..remove('meal_plan_id');
      } else if (resolved != mealPlanId) {
        body = {...body, 'meal_plan_id': resolved};
      }
    }
    // Kept as it would be sent, by the server's ids: the update that brings a
    // cooked history may be weeks away, and by then nothing here knows what
    // the ids this device made became.
    Future<void> keep() async {
      final kept = api.RecipeCook.fromJson({...body, 'recipe_id': recipeId});
      await _keepCooks(kept.groupId, [kept]);
      // Taken back while the server was being asked: it would go out when the
      // server is updated.
      if (await _queuedCookOp('recordRecipeCook', kept.id) == null) {
        await _unkeepCook(kept);
      }
    }

    try {
      if (_serverHasCooks) {
        await _remote.recordCookRaw(
          recipeId,
          body,
          idempotencyKey: op.idempotencyKey,
        );
      } else {
        await keep();
      }
    } catch (e) {
      if (_noCookRoute(e)) {
        _serverHasCooks = false;
        await keep();
      } else if (_statusOf(e) != 404) {
        rethrow;
      }
      // A 404 of ours: the recipe is gone, and its cooks with it.
      await _db.deleteOutboxOp(op.id);
      final groupId = cook['group_id'];
      if (groupId is String) _staleCooks.add(groupId);
      return;
    }
    await _db.deleteOutboxOp(op.id);
  }

  /// Households whose cooks are to be read again: one that showed here was
  /// dropped (its recipe was deleted before it was sent), or was answered as
  /// it was the first time (a housemate may have taken it back since). No live
  /// event says so: the news came while the cook was still queued and showing.
  Stream<String> get staleCooks => _staleCooks.stream;

  /// Says when the cooks waiting to be sent, or to be taken back, are others
  /// than they were. In a browser another tab may add one to the queue they
  /// share, or take one out again unsent, and nothing else tells of that.
  Stream<void> get cookQueueChanges => (_db.select(_db.outboxOps)
        ..where((op) => op.type.isIn(cookOpTypes))
        ..orderBy([(op) => OrderingTerm(expression: op.id)]))
      .watch()
      .map((ops) => [for (final op in ops) op.id].join(' '))
      .distinct()
      .skip(1);
  final _staleCooks = StreamController<String>.broadcast();

  Future<void> _syncDeleteCook(
    OutboxOp op,
    Map<String, dynamic> payload,
  ) async {
    final recipeId = payload['recipeId'] as String?;
    final cook = payload['cook'];
    final cookId = cook is Map ? cook['id'] as String? : null;
    if (recipeId != null && cookId != null) {
      try {
        await _remote.deleteCookRaw(
          recipeId,
          cookId,
          idempotencyKey: op.idempotencyKey,
        );
      } catch (e) {
        // Already gone, or a server that never had it: the outcome wanted.
        final status = _statusOf(e);
        if (status != 404 && status != 405) rethrow;
      }
    }
    await _db.deleteOutboxOp(op.id);
  }

  static int? _statusOf(Object error) {
    final cause = error is ApiException
        ? error.cause
        : (error is DioException ? error : null);
    return cause?.response?.statusCode;
  }

  /// A server without the cooked history: 405, or a 404 that is not one of
  /// ours (ours carry an `{"error"}` body).
  static bool _noCookRoute(Object error) {
    final cause = error is ApiException
        ? error.cause
        : (error is DioException ? error : null);
    final status = cause?.response?.statusCode;
    if (status == 405) return true;
    if (status != 404) return false;
    final data = cause?.response?.data;
    return !(data is Map && data.containsKey('error'));
  }

  Future<OutboxOp?> _queuedCookOp(String type, String cookId) async {
    for (final op in await _db.getOutboxOpsByType(type)) {
      final cook = _decode(op.payloadJson)?['cook'];
      if (cook is Map && cook['id'] == cookId) return op;
    }
    return null;
  }

  Future<List<api.RecipeCook>> _queuedCooks(String type, String groupId) async {
    final out = <api.RecipeCook>[];
    for (final op in await _db.getOutboxOpsByType(type)) {
      final payload = _decode(op.payloadJson);
      final cook = payload?['cook'];
      if (cook is! Map || cook['group_id'] != groupId) continue;
      try {
        out.add(
          api.RecipeCook.fromJson({
            ...cook.cast<String, dynamic>(),
            // The create of a recipe made offline rewrites this one first.
            'recipe_id': payload!['recipeId'] ?? cook['recipe_id'],
          }),
        );
      } catch (_) {
        // A payload that no longer reads is the drain's to drop.
      }
    }
    return out;
  }

  Future<List<api.RecipeCook>> _keptCooks(String groupId) async {
    return _readKept(await AppMemory.preferences(), groupId);
  }

  static List<api.RecipeCook> _readKept(
      SharedPreferences prefs, String groupId) {
    final out = <api.RecipeCook>[];
    for (final raw in prefs.getStringList(keptCooksKey(groupId)) ?? const []) {
      try {
        out.add(
          api.RecipeCook.fromJson(
            (jsonDecode(raw) as Map).cast<String, dynamic>(),
          ),
        );
      } catch (_) {
        // A damaged entry is dropped with the next write.
      }
    }
    return out;
  }

  Future<void> _keepCooks(String groupId, List<api.RecipeCook> cooks) async {
    final prefs = await AppMemory.preferences();
    // Read and written without a wait in between, so of two cooks kept at
    // once neither is written over.
    final kept = {for (final c in _readKept(prefs, groupId)) c.id: c};
    for (final c in cooks) {
      kept[c.id] = c;
    }
    // The newest 500: years of dinners, in a few kilobytes.
    final newest = kept.values.toList()
      ..sort((a, b) => b.cookedAt.compareTo(a.cookedAt));
    await prefs.setStringList(keptCooksKey(groupId), [
      for (final c in newest.take(500)) jsonEncode(c.toJson()),
    ]);
  }

  /// Removes [cook] from the kept ones; whether it was there.
  Future<bool> _unkeepCook(api.RecipeCook cook) async {
    final prefs = await AppMemory.preferences();
    final kept = _readKept(prefs, cook.groupId);
    final rest = [
      for (final c in kept)
        if (c.id != cook.id) c,
    ];
    if (rest.length == kept.length) return false;
    await prefs.setStringList(keptCooksKey(cook.groupId), [
      for (final c in rest) jsonEncode(c.toJson()),
    ]);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<void> _ignoringNotFound(Future<void> Function() call) async {
    try {
      await call();
    } catch (e) {
      final cause =
          e is ApiException ? e.cause : (e is DioException ? e : null);
      if (cause?.response?.statusCode != 404) rethrow;
    }
  }

  Future<void> _cacheSkippingPending(
          Iterable<api.Recipe> recipes, Asked asked) =>
      _db.transaction(() async {
        final pending = await _pending();
        // Changed here and answered since the question: the row is newer.
        final answered = {
          for (final op in _answers.answeredWhile(asked, recipeOpTypes))
            if (op.entityId case final id?) resolveRecipeId(id),
        };
        final rows = [
          for (final r in recipes)
            if (!pending.touched.contains(r.id) &&
                !answered.contains(r.id) &&
                _answers.takes(_answerKey(r.id), asked))
              _toRow(r),
        ];
        if (rows.isEmpty) return;
        await _db.upsertRecipesRows(rows);
      });

  /// [listed] is all of [groupId]'s kitchen: a recipe kept here that is not
  /// in it was deleted by a housemate, or is no longer shared. Left in the
  /// saved copy, it would be offered again whenever the kitchen opens
  /// without the server (and for a moment each time it opens with it).
  Future<void> _forgetGone(
          String groupId, List<api.Recipe> listed, Asked asked) =>
      _db.transaction(() async {
        final there = {for (final r in listed) r.id};
        final pending = await _pending();
        final answered = {
          for (final op in _answers.answeredWhile(asked, recipeOpTypes))
            if (op.entityId case final id?) resolveRecipeId(id),
        };
        final gone = [
          for (final r in await getRecipesOnce())
            if (!there.contains(r.id) &&
                _visible(r, groupId, const []) &&
                !pending.creates.containsKey(r.id) &&
                !pending.touched.contains(r.id) &&
                !answered.contains(r.id) &&
                _answers.takes(_answerKey(r.id), asked))
              r.id,
        ];
        if (gone.isEmpty) return;
        await (_db.delete(_db.recipesTable)..where((t) => t.id.isIn(gone)))
            .go();
      });

  static String _answerKey(String recipeId) => 'recipe:$recipeId';

  /// [ServerAnswers.fresh], or the last answer as it is when changes made here
  /// keep overtaking it: it is only shown, and the next visit asks again.
  Future<({Asked asked, T answer})> _fresh<T>(
      List<String> types, Future<T> Function() question) async {
    final fresh = await _answers.fresh(types, question);
    if (fresh != null) return fresh;
    final asked = _answers.ask();
    return (asked: asked, answer: await question());
  }

  /// [listed] without the recipes a create sent from here made although its
  /// answer was lost: each is on screen already, under its temp id, until
  /// the create is answered.
  Future<List<api.Recipe>> _withoutTwins(List<api.Recipe> listed) async {
    final unanswered = [
      for (final op in await _db.getOutboxOpsByType('createRecipe'))
        if (outboxOpMayHaveLanded(op))
          if (_decode(op.payloadJson)?['request'] case final Map request)
            request['title'],
    ];
    if (unanswered.isEmpty) return listed;
    final known = {for (final row in await _db.getRecipesOnce()) row.id};
    final out = [...listed];
    for (final title in unanswered) {
      final twin =
          out.indexWhere((r) => r.title == title && !known.contains(r.id));
      if (twin >= 0) out.removeAt(twin);
    }
    return out;
  }

  /// Queued ops of [types], oldest first. Ops queued within the same second
  /// share a `createdAt` (Drift stores whole seconds), so the payload's `seq`
  /// breaks the tie where present.
  Future<List<OutboxOp>> _opsOfTypes(List<String> types) async {
    final ops = <OutboxOp>[
      for (final type in types) ...await _db.getOutboxOpsByType(type),
    ];
    int seq(OutboxOp op) => (_decode(op.payloadJson)?['seq'] as int?) ?? 0;
    ops.sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      return byTime != 0 ? byTime : seq(a).compareTo(seq(b));
    });
    return ops;
  }

  Future<_PendingRecipes> _pending() async {
    final creates = <String, Map<String, dynamic>>{};
    final deleted = <String>{};
    final touched = <String>{};
    for (final op in await _opsOfTypes(recipeOpTypes)) {
      // A refused create is still this device's recipe until discarded.
      if (_refused(op) && op.type != 'createRecipe') continue;
      final payload = _decode(op.payloadJson);
      if (payload == null) continue;
      switch (op.type) {
        case 'createRecipe':
          final tempId = payload['tempId'] as String?;
          final request = payload['request'];
          if (tempId == null || request is! Map) continue;
          creates[tempId] = request.cast<String, dynamic>();
          touched.add(tempId);
        case 'updateRecipe':
          final id = payload['recipeId'] as String?;
          if (id != null) touched.add(id);
        case 'deleteRecipe':
          final id = payload['recipeId'] as String?;
          if (id == null) continue;
          deleted.add(id);
          touched.add(id);
      }
    }
    return _PendingRecipes(creates, deleted, touched);
  }

  /// The queued create request of [recipeId] as the recipe now reads: with
  /// the edits queued behind it applied, in order. A create that already
  /// went out keeps its body (see [updateRecipeOfflineFirst]).
  Future<Map<String, dynamic>?> _pendingCreateRequest(String recipeId) async {
    final op = await _pendingCreateOp(recipeId);
    final request = op == null ? null : _decode(op.payloadJson)?['request'];
    if (request is! Map) return null;
    final shown = {...request.cast<String, dynamic>()};
    for (final edit in await _db.getOutboxOpsByType('updateRecipe')) {
      final payload = _decode(edit.payloadJson);
      final patch = payload?['patch'];
      if (payload?['recipeId'] == recipeId && patch is Map) {
        shown.addAll(patch.cast<String, dynamic>());
      }
    }
    return shown;
  }

  Future<OutboxOp?> _pendingCreateOp(String recipeId) async {
    for (final op in await _db.getOutboxOpsByType('createRecipe')) {
      final payload = _decode(op.payloadJson);
      if (payload?['tempId'] == recipeId && payload!['request'] is Map) {
        return op;
      }
    }
    return null;
  }

  /// The newest queued edit of [recipeId] that sets [key] (`ingredients` or
  /// `steps`): until it syncs, it is what the recipe holds. One the server
  /// refused holds nothing ([_refused]).
  Future<Map<String, dynamic>?> _pendingEditWith(
      String recipeId, String key) async {
    Map<String, dynamic>? newest;
    for (final op in await _db.getOutboxOpsByType('updateRecipe')) {
      if (_refused(op)) continue;
      final payload = _decode(op.payloadJson);
      final patch = payload?['patch'];
      if (payload?['recipeId'] == recipeId &&
          patch is Map &&
          patch[key] is List) {
        newest = patch.cast<String, dynamic>();
      }
    }
    return newest;
  }

  /// Whether the server refused [op] for good ("Failed to save"). Until it is
  /// retried it changes nothing, so the overlays leave it out: a refused
  /// delete or rename (owner only) must not hide or rename what is there.
  static bool _refused(OutboxOp op) => op.attemptCount >= kOutboxMaxAttempts;

  static Map<String, dynamic>? _decode(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {
      // Malformed ops are the drainer's problem, not the overlay's.
    }
    return null;
  }

  static api.Recipe? _recipeFromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      return api.Recipe.fromJson(raw.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  /// A recipe already in the library that a new one most likely repeats:
  /// one saved from the same link, or with the same name and mostly the same
  /// ingredients. Asks the server by link and by name, and answers from the
  /// saved recipes when it cannot be reached; null when nothing matches.
  Future<api.Recipe?> findLikelyDuplicate({
    required String title,
    String sourceUrl = '',
    Iterable<String> ingredients = const [],
    String? groupId,
  }) async {
    final candidates = <String, api.Recipe>{};
    // The link without its scheme, "www." and parameters, which a saved copy
    // may write differently; the name with its spaces collapsed.
    final queries = {
      recipeLinkSearch(sourceUrl),
      title.trim().split(RegExp(r'\s+')).join(' '),
    };
    for (final query in queries) {
      if (query.isEmpty) continue;
      try {
        final page =
            await loadRecipesPage(limit: 20, groupId: groupId, search: query);
        for (final recipe in page.recipes) {
          candidates[recipe.id] = recipe;
        }
      } catch (_) {
        // Nothing saved and no server: nothing to compare with.
      }
    }
    for (final recipe in candidates.values) {
      if (sameRecipeLink(recipe.sourceUrl, sourceUrl)) return recipe;
    }
    final name = foldRecipeText(title);
    if (name.isEmpty) return null;
    for (final recipe in candidates.values) {
      if (foldRecipeText(recipe.title) != name) continue;
      final theirs = await loadIngredients(recipe.id)
          .catchError((Object _) => <api.RecipeIngredient>[]);
      if (mostlySameIngredients(
        ingredients,
        theirs.map((ingredient) => ingredient.name),
      )) {
        return recipe;
      }
    }
    return null;
  }

  /// Whether [recipe] answers [search] the way the server's `q` does: by its
  /// title, description, tags or link, or an ingredient this device has
  /// saved (a recipe made here, or one whose page was opened before).
  /// Accents and case do not matter.
  Future<bool> _matchesSearch(api.Recipe recipe, String search) async {
    final wanted = foldRecipeText(search);
    if (wanted.isEmpty) return true;
    bool has(String text) => foldRecipeText(text).contains(wanted);
    if (has(recipe.title) ||
        has(recipe.description) ||
        has(recipe.sourceUrl) ||
        recipe.tags.any(has)) {
      return true;
    }
    final ingredients = await ResponseCacheInterceptor.savedOnly(
            () => loadIngredients(recipe.id))
        .catchError((Object _) => <api.RecipeIngredient>[]);
    return ingredients.any((ingredient) => has(ingredient.name));
  }

  /// Whether the server would list [r] for this household and tag filter.
  /// Private recipes are the caller's own; a household recipe shows only in
  /// its own household.
  static bool _visible(api.Recipe r, String? groupId, List<String> tags) {
    if (groupId != null && r.groupId != null && r.groupId != groupId) {
      return false;
    }
    return tags.every(r.tags.contains);
  }

  /// [remote] with the fields the cache row can hold taken from [local],
  /// which carries a queued edit the server has not applied yet.
  static api.Recipe _withLocalFields(api.Recipe remote, api.Recipe local) {
    return api.Recipe(
      id: remote.id,
      userId: remote.userId,
      title: local.title,
      description: local.description,
      descriptionShort: remote.descriptionShort,
      author: remote.author,
      ratingValue: remote.ratingValue,
      ratingCount: remote.ratingCount,
      nutritionJson: remote.nutritionJson,
      videoUrl: remote.videoUrl,
      equipmentJson: remote.equipmentJson,
      sourceUrl: remote.sourceUrl,
      prepTime: local.prepTime,
      cookTime: local.cookTime,
      totalTime: local.totalTime,
      servings: local.servings,
      imageUrl: local.imageUrl,
      imageOptions: remote.imageOptions,
      tags: local.tags,
      visibility: local.visibility,
      groupId: local.groupId,
      createdAt: remote.createdAt,
      updatedAt: local.updatedAt,
      cookCount: remote.cookCount,
      lastCookedAt: remote.lastCookedAt,
    );
  }

  RecipesTableCompanion _toRow(api.Recipe r) {
    return RecipesTableCompanion(
      id: Value(r.id),
      title: Value(r.title),
      description: Value(r.description),
      prepTime: Value(r.prepTime),
      cookTime: Value(r.cookTime),
      totalTime: Value(r.totalTime),
      servings: Value(r.servings),
      imageUrl: Value(r.imageUrl),
      visibility: Value(r.visibility),
      groupId: Value(r.groupId),
      tagsJson: Value(jsonEncode(r.tags)),
      createdAt: Value(r.createdAt),
      updatedAt: Value(r.updatedAt),
    );
  }

  /// Tags round-trip through the cache as a JSON array. A row written before
  /// schema 15 decodes to empty rather than throwing.
  static List<String> _decodeTags(String raw) {
    if (raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.whereType<String>().toList();
    } catch (_) {
      // Corrupt cache entry: treat as untagged, the next sync repairs it.
    }
    return const [];
  }

  api.Recipe _toRecipe(RecipesTableData row) {
    return api.Recipe(
      id: row.id,
      title: row.title,
      description: row.description,
      prepTime: row.prepTime,
      cookTime: row.cookTime,
      totalTime: row.totalTime,
      servings: row.servings,
      imageUrl: row.imageUrl?.isEmpty ?? true ? null : row.imageUrl,
      visibility: row.visibility,
      groupId: row.groupId,
      tags: _decodeTags(row.tagsJson),
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}
