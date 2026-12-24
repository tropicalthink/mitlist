import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';

import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/services/recipe_service.dart';

import 'fakes.dart';

/// A write the server applied whose answer never reached the device.
DioException answerLost(String path) => DioException(
      requestOptions: RequestOptions(path: path),
      type: DioExceptionType.receiveTimeout,
    );

/// Runs [f] once the outbox's retry backoff has passed.
Future<T> afterBackoff<T>(Future<T> Function() f) =>
    withClock(Clock.fixed(DateTime.now().add(const Duration(minutes: 5))), f);

DioException _status(String path, int status, [Object? data]) => DioException(
      requestOptions: RequestOptions(path: path),
      response: Response(
        requestOptions: RequestOptions(path: path),
        statusCode: status,
        data: data,
      ),
      type: DioExceptionType.badResponse,
    );

DioException notFound(String path) => _status(path, 404);

/// The server's idempotency middleware (backend/internal/middleware/
/// idempotency.go): a key seen before with the same body is answered with
/// the stored answer, with another body with a 409.
class IdempotentServer {
  final _answers = <String, ({String body, Object? answer})>{};

  /// While set, the next write is applied and its answer is lost.
  bool loseNextAnswer = false;

  Future<T> write<T>(
    String path,
    String? key,
    Object? body,
    Future<T> Function() apply,
  ) async {
    final hash = jsonEncode(body, toEncodable: (o) => o.toString());
    final stored = key == null ? null : _answers[key];
    if (stored != null) {
      if (stored.body != hash) {
        throw _status(path, 409,
            'idempotency key was already used for a different request');
      }
      return stored.answer as T;
    }
    final answer = await apply();
    if (key != null) _answers[key] = (body: hash, answer: answer);
    if (loseNextAnswer) {
      loseNextAnswer = false;
      throw answerLost(path);
    }
    return answer;
  }
}

/// The list endpoints, holding the household's lists.
class ListServer extends FakeListService {
  final server = IdempotentServer();
  final lists = <String, ItemList>{};
  var _next = 0;

  @override
  Future<ItemList> createList(CreateListRequest req,
          {String? idempotencyKey}) =>
      server.write('/lists', idempotencyKey, {
        'group_id': req.groupId,
        'name': req.name,
        'type': req.type
      }, () async {
        final list = ItemList(
          id: 'server-list-${++_next}',
          groupId: req.groupId,
          name: req.name,
          type: req.type,
          itemCount: 0,
          createdAt: DateTime.utc(2026, 2, 1),
          updatedAt: DateTime.utc(2026, 2, 1),
        );
        lists[list.id] = list;
        return list;
      });

  @override
  Future<ItemList> updateList(String id, UpdateListRequest req,
      {String? idempotencyKey}) async {
    final list = lists[id];
    if (list == null) throw notFound('/lists/$id');
    return lists[id] = ItemList(
      id: id,
      groupId: list.groupId,
      name: req.name ?? list.name,
      type: req.type ?? list.type,
      itemCount: list.itemCount,
      createdAt: list.createdAt,
      updatedAt: list.updatedAt,
    );
  }

  @override
  Future<void> deleteList(String id, {String? idempotencyKey}) async {
    lists.remove(id);
  }

  @override
  Future<ItemList> getList(String id) async =>
      lists[id] ?? (throw notFound('/lists/$id'));

  @override
  Future<List<ItemList>> listLists(String groupId,
          {int limit = 50, int offset = 0}) async =>
      lists.values.where((l) => l.groupId == groupId).toList();
}

/// The pinwall endpoints, holding the board's notes.
class PinwallServer implements PinwallService {
  final server = IdempotentServer();
  final posts = <String, PinwallPost>{};
  final updates = <String>[];
  final moves = <String>[];
  var _next = 0;

  @override
  Future<PinwallPost> createPost(
    String groupId, {
    required String content,
    DateTime? remindAt,
    String? linkedEntityType,
    String? linkedEntityId,
    String? color,
    String? idempotencyKey,
  }) =>
      server.write('/groups/$groupId/pinwall', idempotencyKey, {
        'content': content,
        'linked_entity_type': linkedEntityType,
        'linked_entity_id': linkedEntityId,
      }, () async {
        final post = PinwallPost(
          id: 'server-post-${++_next}',
          groupId: groupId,
          userId: 'u1',
          content: content,
          createdAt: DateTime.utc(2026, 1, 2),
          linkedEntityType: linkedEntityType,
          linkedEntityId: linkedEntityId,
        );
        posts[post.id] = post;
        return post;
      });

  @override
  Future<List<PinwallPost>> listPosts(String groupId,
          {int limit = 50, int offset = 0}) async =>
      offset > 0 ? [] : posts.values.toList();

  @override
  Future<PinwallPost> updatePost(
    String groupId,
    String postId, {
    String? content,
    String? color,
    String? size,
    PinwallReminderEdit? reminder,
    String? idempotencyKey,
  }) async {
    final post = posts[postId];
    if (post == null) throw notFound('/pinwall/$postId');
    updates.add(postId);
    return post;
  }

  @override
  Future<PinwallPost> updatePostPosition(
    String groupId,
    String postId, {
    required double x,
    required double y,
    String? idempotencyKey,
  }) async {
    final post = posts[postId];
    if (post == null) throw notFound('/pinwall/$postId');
    moves.add(postId);
    return post;
  }

  @override
  Future<void> deletePost(String groupId, String postId,
      {String? idempotencyKey}) async {
    if (posts.remove(postId) == null) throw notFound('/pinwall/$postId');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// The recipe endpoints, holding the household's recipes.
class RecipeServer implements RecipeService {
  final server = IdempotentServer();
  final recipes = <String, Recipe>{};

  /// While set, a create is answered with this status and not applied.
  int? refuseCreatesWith;
  var _next = 0;

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    final status = refuseCreatesWith;
    if (status != null) throw _status('/recipes', status);
    return server.write('/recipes', idempotencyKey, body, () async {
      final recipe = Recipe(
        id: 'server-recipe-${++_next}',
        title: body['title'] as String,
        description: '',
        prepTime: 0,
        cookTime: 0,
        servings: 2,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      recipes[recipe.id] = recipe;
      return recipe;
    });
  }

  @override
  Future<Recipe> updateRecipeRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    final recipe = recipes[id];
    if (recipe == null) throw notFound('/recipes/$id');
    return recipes[id] = Recipe.fromJson({...recipe.toJson(), ...body});
  }

  @override
  Future<void> deleteRecipe(String id, {String? idempotencyKey}) async {
    if (recipes.remove(id) == null) throw notFound('/recipes/$id');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
