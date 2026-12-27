import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../models/activity_models.dart';
import 'api_client.dart';

/// What this app asks of the household feed (GET /activity and GET /home):
/// who left (D-55), deleted expenses, payments, ticks, chore turns changed,
/// pinned notes and the cleaning plan (plans/076), with runs merged into one
/// line (plans/069). An older server ignores what it does not know.
const activityFeedInclude = 'member_left,expense_deleted,settlements,'
    'list_item_checked,chore_turns,pinwall_post_created,household,grouped,'
    'member_merge,cleaning_plan';

class ActivityService {
  final Dio _dio;
  final Logger _logger = Logger();

  ActivityService._(this._dio);

  static Future<ActivityService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return ActivityService._(dio);
  }

  Future<List<ActivityLogModel>> listActivityLogs(String groupId,
      {int limit = 50, int offset = 0}) async {
    return (await listActivityPage(groupId, limit: limit)).events;
  }

  /// The household's own news (plans/072 ripples): joins, leaves, time
  /// away, merges and edits of the household, newest first, the newest
  /// [limit] of them. A server without `household_only` sends its whole
  /// feed; the caller keeps what it knows.
  Future<List<ActivityLogModel>> listHouseholdNews(String groupId,
      {required String include, int limit = 50}) async {
    final r = await _dio.get('/activity', queryParameters: {
      'group_id': groupId,
      'limit': limit,
      'include': include,
    });
    final data = r.data as Map<String, dynamic>;
    return [
      for (final e in data['events'] as List<dynamic>? ?? const [])
        ActivityLogModel.fromJson((e as Map).cast<String, dynamic>()),
    ];
  }

  /// A page of the feed: the newest [limit] lines, or those after [before]
  /// (a previous page's [ActivityPage.nextBefore]). An older server sends
  /// no cursor, so its one page is the whole feed the app shows.
  Future<ActivityPage> listActivityPage(String groupId,
      {int limit = 30, String? before}) async {
    try {
      final r = await _dio.get('/activity', queryParameters: {
        'group_id': groupId,
        'limit': limit,
        'include': activityFeedInclude,
        if (before != null) 'before': before,
      });
      final data = r.data as Map<String, dynamic>;
      final rawEvents = data['events'] as List<dynamic>? ?? [];
      final next = data['next_before'];
      return ActivityPage(
        events: rawEvents
            .map((e) =>
                ActivityLogModel.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        nextBefore: next is String && next.isNotEmpty ? next : null,
      );
    } on DioException catch (e) {
      _logger.e('List activity failed: ${e.response?.data}');
      rethrow;
    }
  }
}
