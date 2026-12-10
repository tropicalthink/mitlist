import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../models/weekly_summary_models.dart';
import 'api_client.dart';
import 'device_time_zone.dart';

class WeeklySummaryService {
  final Dio _dio;
  final Logger _logger = Logger();

  WeeklySummaryService._(this._dio);

  static Future<WeeklySummaryService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return WeeklySummaryService._(dio);
  }

  /// Fetches the household's last seven days of activity with the preceding
  /// week for comparison.
  ///
  /// The device's IANA zone is sent so the server buckets the daily
  /// sparkline in the reader's own calendar, right across a daylight-saving
  /// change. `tz_offset` is for servers older than household time zones.
  Future<WeeklySummary> getWeeklySummary(String groupId) async {
    try {
      final timeZone = await deviceTimeZone();
      final r = await _dio.get(
        '/groups/$groupId/weekly-summary',
        queryParameters: {
          if (timeZone != null) 'tz': timeZone,
          'tz_offset': DateTime.now().timeZoneOffset.inMinutes,
        },
      );
      return WeeklySummary.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Weekly summary failed: ${e.response?.data}');
      rethrow;
    }
  }
}
