import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../models/notification_models.dart';
import 'api_client.dart';

class NotificationService {
  final Dio _dio;
  final Logger _logger = Logger();

  NotificationService._(this._dio);

  static Future<NotificationService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return NotificationService._(dio);
  }

  Future<List<NotificationModel>> listNotifications(
      {int limit = 50,
      int offset = 0,
      DateTime? beforeCreatedAt,
      String? beforeId}) async {
    try {
      final query = <String, dynamic>{'limit': limit};
      if (beforeCreatedAt != null && beforeId != null) {
        query['before_created_at'] = beforeCreatedAt.toUtc().toIso8601String();
        query['before_id'] = beforeId;
      } else {
        query['offset'] = offset;
      }
      final r = await _dio.get('/notifications', queryParameters: query);
      // A server up to 1.1.2 answers null for an empty inbox.
      final data = (r.data as List?) ?? const [];
      return data
          .map((e) =>
              NotificationModel.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List notifications failed: ${e.response?.data}');
      rethrow;
    }
  }

  Future<int> countUnreadNotifications() async {
    final r = await _dio.get('/notifications/unread-count');
    return (r.data as Map<String, dynamic>)['count'] as int? ?? 0;
  }

  Future<void> markAsRead(String id) async {
    await _dio.patch('/notifications/$id/read');
  }

  /// Marks the inbox read. [before] is when the person asked: the request
  /// may be sent much later, and what arrived since stays unread.
  Future<void> markAllAsRead({DateTime? before}) async {
    await _dio.patch(
      '/notifications/read-all',
      data:
          before == null ? null : {'before': before.toUtc().toIso8601String()},
    );
  }

  Future<void> deleteNotification(String id) async {
    await _dio.delete('/notifications/$id');
  }

  Future<List<NotificationPreferenceModel>> getPreferences() async {
    final r = await _dio.get('/notifications/preferences');
    final data = (r.data as List).cast<dynamic>();
    return data
        .map((e) => NotificationPreferenceModel.fromJson(
            (e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<void> updatePreference(NotificationPreferenceModel pref) async {
    await _dio.patch('/notifications/preferences', data: pref.toPatchJson());
  }

  /// Releases every server-side notification digest this user has pending
  /// (list items, meal plan edits, expenses) so housemates get their one
  /// summary as soon as the editing session ends. Sent when the app goes to
  /// the background, which ends whatever screen was open. Fire-and-forget:
  /// on failure the server's fallback window delivers a little later.
  Future<void> flushAllDigests() async {
    try {
      await _dio.post('/notifications/flush');
    } on DioException catch (e) {
      _logger.w('Flush all notification digests failed: ${e.response?.data}');
    }
  }

  // ---------------------------------------------------------------------------
  // Push subscriptions (web push)
  // ---------------------------------------------------------------------------
}
