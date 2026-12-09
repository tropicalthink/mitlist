import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import '../models/meal_plan_models.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';
import 'group_id_validator.dart';
import 'outbox_request.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class MealPlanService {
  final Dio _dio;
  final Logger _logger = Logger();
  MealPlanService._(this._dio);
  static Future<MealPlanService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return MealPlanService._(dio);
  }

  Future<MealPlan> createMealPlan(CreateMealPlanRequest req) async {
    try {
      final r = await _dio.post('/meal-plans', data: req.toJson());
      return MealPlan.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Create meal plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<MealPlan>> listMealPlans(
    String groupId, {
    required String from,
    required String to,
  }) async {
    return parseMealPlans(await listMealPlansRaw(groupId, from: from, to: to));
  }

  /// The server's raw meal-plan array, undecoded — see
  /// `CalendarService.getCalendarRaw` for why the cache stores this shape.
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get('/meal-plans', queryParameters: {
        'group_id': groupId,
        'from': from,
        'to': to,
      });
      final data = r.data;
      if (data is! List) return const [];
      return data;
    } on DioException catch (e) {
      _logger.e('List meal plans failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  static List<MealPlan> parseMealPlans(List<dynamic> raw) {
    return raw
        .whereType<Map>()
        .map((j) => MealPlan.fromJson(j.cast<String, dynamic>()))
        .toList();
  }

  Future<MealPlan> getMealPlan(String id) async {
    try {
      final r = await _dio.get('/meal-plans/$id');
      return MealPlan.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Get meal plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<MealPlan> updateMealPlan(String id, UpdateMealPlanRequest req) async {
    try {
      final r = await _dio.patch('/meal-plans/$id', data: req.toJson());
      return MealPlan.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Update meal plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Releases the server-side digest of this user's meal plan edits so
  /// housemates get their one summary notification right after the planning
  /// session ends. Fire-and-forget: failure only means the server's idle-window
  /// fallback delivers the digest a little later, so errors are logged and
  /// swallowed.
  Future<void> flushMealPlanNotifications(String groupId) async {
    try {
      await _dio.post('/notifications/flush', data: {
        'group_id': groupId,
        'type': 'meal_plan_changed',
      });
    } on DioException catch (e) {
      _logger.w('Flush meal plan notifications failed: ${e.response?.data}');
    }
  }

  Future<void> deleteMealPlan(String id) async {
    try {
      await _dio.delete('/meal-plans/$id');
    } on DioException catch (e) {
      _logger.e('Delete meal plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  // ---------------------------------------------------------------------------
  // Outbox replays: the queued request body, sent with the op's stable
  // Idempotency-Key so a retry after a lost response is not applied twice.
  // ---------------------------------------------------------------------------

  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/meal-plans',
          data: body, options: outboxOptions(idempotencyKey));
      return MealPlan.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create meal plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<MealPlan> updateMealPlanRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.patch('/meal-plans/$id',
          data: body, options: outboxOptions(idempotencyKey));
      return MealPlan.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Update meal plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteMealPlanRaw(String id, {String? idempotencyKey}) async {
    try {
      await _dio.delete('/meal-plans/$id',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete meal plan failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Fills a shopping list on the server from the meals planned in
  /// [from]..[to]. The server answers with the list and the items it added
  /// or brought back (`{"list": {...}, "items": [...]}`).
  Future<({String listId, int itemCount})> generateShoppingList(
    String groupId, {
    required String from,
    required String to,
    String? listId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final data = <String, dynamic>{
        'group_id': groupId,
        'from': from,
        'to': to,
      };
      if (listId != null) data['list_id'] = listId;
      final r =
          await _dio.post('/meal-plans/generate-shopping-list', data: data);
      final body = r.data as Map;
      return (
        listId: (body['list'] as Map)['id'] as String,
        itemCount: (body['items'] as List?)?.length ?? 0,
      );
    } on DioException catch (e) {
      _logger.e('Generate shopping list failed: ${e.response?.data}');
      throw apiException(e);
    }
  }
}
