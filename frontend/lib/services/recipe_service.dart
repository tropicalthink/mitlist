import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import '../models/recipe_models.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';
import 'outbox_request.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A create [body] as a server from before plans/062 accepts it: no total
/// time, no ingredient note or group. Null when [body] carries none of them.
Map<String, dynamic>? withoutImportStructure(Map<String, dynamic> body) {
  const recipeFields = {'total_time'};
  const ingredientFields = {'note', 'section'};
  final ingredients = body['ingredients'];
  final structured = body.keys.any(recipeFields.contains) ||
      (ingredients is List &&
          ingredients
              .any((i) => i is Map && i.keys.any(ingredientFields.contains)));
  if (!structured) return null;
  return {
    for (final MapEntry(:key, :value) in body.entries)
      if (!recipeFields.contains(key))
        key: key == 'ingredients' && value is List
            ? [
                for (final i in value)
                  i is Map
                      ? {
                          for (final MapEntry(:key, :value) in i.entries)
                            if (!ingredientFields.contains(key)) key: value,
                        }
                      : i,
              ]
            : value,
  };
}

/// A server refused a request over a field it does not know: an older
/// self-hosted server decodes bodies strictly and applies nothing then.
bool _refusedUnknownField(DioException e) {
  final data = e.response?.data;
  return e.response?.statusCode == 400 &&
      data is Map &&
      const {'invalid request body', 'invalid JSON body'}
          .contains(data['message']);
}

/// Why the server read a link or a text and gave no recipe, for the few
/// answers the app acts on rather than shows as an error.
sealed class RecipeClipRefusal implements Exception {
  const RecipeClipRefusal();
}

/// A video (TikTok, YouTube) whose post has no written recipe; [clip] holds
/// its title, picture and link.
class VideoWithoutRecipe extends RecipeClipRefusal {
  const VideoWithoutRecipe(this.clip);
  final RecipeClipResponse clip;
}

/// The server read the pasted text and found no recipe in it.
class NoRecipeInText extends RecipeClipRefusal {
  const NoRecipeInText();
}

/// The server predates reading pasted text (it refuses the field).
class TextImportUnsupported extends RecipeClipRefusal {
  const TextImportUnsupported();
}

class RecipeService {
  final Dio _dio;
  final Logger _logger = Logger();
  RecipeService._(this._dio);
  static Future<RecipeService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return RecipeService._(dio);
  }

  Future<Recipe> createRecipe(CreateRecipeRequest req,
      {String? idempotencyKey}) async {
    return createRecipeRaw(req.toJson(), idempotencyKey: idempotencyKey);
  }

  /// Posts an already-encoded create body. The outbox replays the exact JSON
  /// it queued, so a recipe created offline keeps its ingredients, steps and
  /// clipped metadata instead of being rebuilt from a lossy subset.
  ///
  /// A server from before plans/062 refuses the total time and the
  /// ingredients' note and group; the recipe then goes again without them,
  /// under its own idempotency key (the server keeps the refusal under the
  /// first one).
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    try {
      Response<dynamic> r;
      try {
        r = await _dio.post('/recipes',
            data: body, options: outboxOptions(idempotencyKey));
      } on DioException catch (e) {
        final older = withoutImportStructure(body);
        if (older == null || !_refusedUnknownField(e)) rethrow;
        r = await _dio.post('/recipes',
            data: older,
            options: outboxOptions(
                idempotencyKey == null ? null : '$idempotencyKey:older'));
      }
      return Recipe.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Create recipe failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Lists the caller's recipes, plus everything shared with [groupId] when
  /// one is given.
  ///
  /// [tags] and [search] filter server-side, so they narrow the whole library
  /// rather than whichever page happens to be loaded.
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async {
    try {
      final r = await _dio.get('/recipes', queryParameters: {
        'limit': limit,
        'offset': offset,
        if (groupId != null) 'group_id': groupId,
        if (tags.isNotEmpty) 'tag': tags,
        if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
      });
      final data = r.data;
      if (data is! List) return [];
      return data.map((j) => Recipe.fromJson(j)).toList();
    } on DioException catch (e) {
      _logger.e('List recipes failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The tags in use across everything the caller can see, most-used first.
  Future<List<RecipeTagCount>> listRecipeTags({
    String? groupId,
    int limit = 30,
  }) async {
    try {
      final r = await _dio.get('/recipes/tags', queryParameters: {
        'limit': limit,
        if (groupId != null) 'group_id': groupId,
      });
      final data = r.data;
      if (data is! List) return [];
      return data
          .whereType<Map>()
          .map((j) => RecipeTagCount.fromJson(j.cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List recipe tags failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Records one cook of [recipeId] (`POST /recipes/{id}/cooks`): the
  /// outbox replays [cook] as queued, under [idempotencyKey].
  Future<RecipeCook> recordCookRaw(
    String recipeId,
    Map<String, dynamic> cook, {
    String? idempotencyKey,
  }) async {
    try {
      final r = await _dio.post(
        '/recipes/$recipeId/cooks',
        data: {
          for (final MapEntry(:key, :value) in cook.entries)
            if (key != 'recipe_id' && key != 'user_id') key: value,
        },
        options: outboxOptions(idempotencyKey),
      );
      return RecipeCook.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      throw apiException(e);
    }
  }

  /// Takes one cook back, as its Undo does.
  Future<void> deleteCookRaw(
    String recipeId,
    String cookId, {
    String? idempotencyKey,
  }) async {
    try {
      await _dio.delete(
        '/recipes/$recipeId/cooks/$cookId',
        options: outboxOptions(idempotencyKey),
      );
    } on DioException catch (e) {
      throw apiException(e);
    }
  }

  /// The household's cooks since [since], newest first.
  Future<List<RecipeCook>> listCooks(String groupId, {DateTime? since}) async {
    try {
      final r = await _dio.get(
        '/recipes/cooks',
        queryParameters: {
          'group_id': groupId,
          if (since != null) 'since': since.toUtc().toIso8601String(),
        },
      );
      final data = r.data;
      if (data is! List) return const [];
      return [
        for (final j in data.whereType<Map>())
          RecipeCook.fromJson(j.cast<String, dynamic>()),
      ];
    } on DioException catch (e) {
      throw apiException(e);
    }
  }

  Future<Recipe> getRecipe(String id) async {
    try {
      final r = await _dio.get('/recipes/$id');
      return Recipe.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Get recipe failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Recipe> updateRecipe(String id, UpdateRecipeRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.patch('/recipes/$id',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return Recipe.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Update recipe failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Sends a queued edit's body as it was stored (see [createRecipeRaw]).
  Future<Recipe> updateRecipeRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.patch('/recipes/$id',
          data: body, options: outboxOptions(idempotencyKey));
      return Recipe.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Update recipe failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteRecipe(String id, {String? idempotencyKey}) async {
    try {
      await _dio.delete('/recipes/$id', options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete recipe failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<RecipeCollection>> listCollections(
      {int limit = 50, int offset = 0, String? groupId}) async {
    try {
      final r = await _dio.get('/collections', queryParameters: {
        'limit': limit,
        'offset': offset,
        if (groupId != null) 'group_id': groupId,
      });
      final data = r.data;
      if (data is! List) return [];
      return data.map((j) => RecipeCollection.fromJson(j)).toList();
    } on DioException catch (e) {
      _logger.e('List collections failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<RecipeCollection> createCollection(CreateCollectionRequest req) async {
    try {
      final r = await _dio.post('/collections', data: req.toJson());
      return RecipeCollection.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<Recipe>> getCollectionRecipes(String collectionId,
      {int limit = 100, int offset = 0}) async {
    try {
      final r = await _dio.get('/collections/$collectionId/recipes',
          queryParameters: {'limit': limit, 'offset': offset});
      final data = r.data;
      if (data is! List) return [];
      return data.map((j) => Recipe.fromJson(j)).toList();
    } on DioException catch (e) {
      _logger.e('List collection recipes failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<RecipeCollection> getCollection(String id) async {
    try {
      final r = await _dio.get('/collections/$id');
      return RecipeCollection.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Get collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<RecipeCollection> updateCollection(
      String id, UpdateCollectionRequest req) async {
    try {
      final r = await _dio.patch('/collections/$id', data: req.toJson());
      return RecipeCollection.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Update collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteCollection(String id) async {
    try {
      await _dio.delete('/collections/$id');
    } on DioException catch (e) {
      _logger.e('Delete collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> addRecipeToCollection(
      String collectionId, AddRecipeToCollectionRequest req) async {
    try {
      await _dio.post('/collections/$collectionId/recipes', data: req.toJson());
    } on DioException catch (e) {
      _logger.e('Add recipe to collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> removeRecipeFromCollection(
      String collectionId, String recipeId) async {
    try {
      await _dio.delete('/collections/$collectionId/recipes/$recipeId');
    } on DioException catch (e) {
      _logger.e('Remove recipe from collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  // ---------------------------------------------------------------------------
  // Outbox replays. Same endpoints as above, but with the queued op's stable
  // Idempotency-Key and its stored request body, so a retry after a lost
  // response cannot create a second cookbook or re-apply a change.
  // ---------------------------------------------------------------------------

  Future<RecipeCollection> createCollectionRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/collections',
          data: body, options: outboxOptions(idempotencyKey));
      return RecipeCollection.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> updateCollectionRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    try {
      await _dio.patch('/collections/$id',
          data: body, options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Update collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteCollectionRaw(String id, {String? idempotencyKey}) async {
    try {
      await _dio.delete('/collections/$id',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> addRecipeToCollectionRaw(String collectionId, String recipeId,
      {String? idempotencyKey}) async {
    try {
      await _dio.post('/collections/$collectionId/recipes',
          data: AddRecipeToCollectionRequest(recipeId: recipeId).toJson(),
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Add recipe to collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> removeRecipeFromCollectionRaw(
      String collectionId, String recipeId,
      {String? idempotencyKey}) async {
    try {
      await _dio.delete('/collections/$collectionId/recipes/$recipeId',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Remove recipe from collection failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Returns the recipe's share link, minting one on first call.
  ///
  /// Idempotent server-side, so tapping Share repeatedly hands out the same
  /// URL rather than leaving extra live links behind.
  Future<RecipeShareLink> createShareLink(String recipeId) async {
    try {
      final r = await _dio.post('/recipes/$recipeId/share-link');
      return RecipeShareLink.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create share link failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Resolves a share link. Unauthenticated on the server — the token is the
  /// credential — so this works before the recipient has signed in.
  Future<SharedRecipe> getSharedRecipe(String token) async {
    try {
      final r = await _dio.get('/shared-recipes/$token');
      return SharedRecipe.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Get shared recipe failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Copies a shared recipe into the caller's library. Pass a [groupId] with
  /// [RecipeVisibility.household] to save it for the whole household.
  Future<Recipe> saveSharedRecipe(
    String token, {
    String visibility = RecipeVisibility.private,
    String? groupId,
  }) async {
    try {
      final r = await _dio.post('/shared-recipes/$token/save', data: {
        'visibility': visibility,
        if (groupId != null) 'group_id': groupId,
      });
      return Recipe.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Save shared recipe failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Reads the recipe at [url] on the server. Throws [VideoWithoutRecipe]
  /// for a video whose post has no written recipe.
  Future<RecipeClipResponse> clipRecipeFromUrl(String url) =>
      _clip({'url': url});

  /// Reads a recipe written out as text (a video's caption, a pasted
  /// message) on the server; [sourceUrl] is where it came from. Throws
  /// [NoRecipeInText] when the server finds none and [TextImportUnsupported]
  /// on a server from before reading text.
  Future<RecipeClipResponse> clipRecipeFromText(
    String text, {
    String? sourceUrl,
  }) =>
      _clip({
        'text': text,
        if (sourceUrl != null && sourceUrl.isNotEmpty) 'url': sourceUrl,
      });

  Future<RecipeClipResponse> _clip(Map<String, String> body) async {
    try {
      final r = await _dio.post('/recipes/clip', data: body);
      return RecipeClipResponse.fromJson(
          (r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Clip recipe failed: ${e.response?.data}');
      throw _clipRefusal(e, readingText: body.containsKey('text')) ??
          apiException(e);
    }
  }

  static RecipeClipRefusal? _clipRefusal(
    DioException e, {
    required bool readingText,
  }) {
    final data = e.response?.data;
    if (data is! Map) return null;
    final status = e.response?.statusCode;
    final clip = data['clip'];
    if (status == 422 &&
        data['error'] == 'video_without_recipe' &&
        clip is Map) {
      return VideoWithoutRecipe(
          RecipeClipResponse.fromJson(clip.cast<String, dynamic>()));
    }
    if (!readingText || status != 400 || data['error'] != 'validation_error') {
      return null;
    }
    // A server that reads text names the field it refuses; an older one
    // refuses the unknown "text" field as a body it cannot decode.
    return data['field'] == 'text'
        ? const NoRecipeInText()
        : const TextImportUnsupported();
  }

  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async {
    try {
      final r = await _dio.get('/recipes/$recipeId/ingredients');
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((j) =>
              RecipeIngredient.fromJson((j as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('Get recipe ingredients failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async {
    try {
      final r = await _dio.get('/recipes/$recipeId/steps');
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((j) => RecipeStep.fromJson((j as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('Get recipe steps failed: ${e.response?.data}');
      throw apiException(e);
    }
  }
}
