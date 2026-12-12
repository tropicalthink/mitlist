import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../models/calendar_models.dart';
import '../utils/calendar_days.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';

class CalendarService {
  final Dio _dio;
  final Logger _logger;

  CalendarService._(this._dio) : _logger = Logger();

  static Future<CalendarService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return CalendarService._(dio);
  }

  Future<List<CalendarEvent>> getCalendar(
    String groupId,
    DateTime from,
    DateTime to,
  ) async {
    return parseCalendarEvents(await getCalendarRaw(groupId, from, to));
  }

  /// The server's raw `events` array, undecoded.
  ///
  /// The offline cache stores this rather than re-serialised models:
  /// [CalendarEvent] has five optional nested payloads and no `toJson`, so a
  /// hand-written one would be a second, drifting definition of the wire
  /// format. Keeping the server's own JSON means the cache cannot disagree
  /// with it, and [parseCalendarEvents] is the single decode path for both.
  Future<List<dynamic>> getCalendarRaw(
    String groupId,
    DateTime from,
    DateTime to,
  ) async {
    final end = addDays(to, 1);
    Future<List<dynamic>> read(String fromBound, String toBound) async {
      final r = await _dio.get('/calendar', queryParameters: {
        'group_id': groupId,
        'from': fromBound,
        'to': toBound,
        // Housemates' shared calendars, and meals that are not a recipe
        // (leftovers, eating out). Opt-in on the server because older
        // builds read unknown event types as meal plans and every meal as a
        // recipe.
        'include': 'external,entries',
      });
      final data = r.data as Map<String, dynamic>;
      return data['events'] as List<dynamic>? ?? [];
    }

    try {
      try {
        // The reader's own midnights, with their UTC offset: the server then
        // returns the events of the days shown here, not of UTC's days.
        return await read(
            localMidnightRfc3339(from), localMidnightRfc3339(end));
      } on DioException catch (e) {
        if (!_refusedRfc3339Bounds(e)) rethrow;
      }
      // A server before v1.1 reads bare dates only, meal plans and chores up
      // to `to` inclusive and the rest before it: ask through the day after
      // and drop what falls on it.
      final raw = await read(_formatDate(from), _formatDate(end));
      final start = DateTime(from.year, from.month, from.day);
      final stop = DateTime(end.year, end.month, end.day);
      return [
        for (final e in raw)
          if (e is! Map || _onDays(e, start, stop)) e,
      ];
    } on DioException catch (e) {
      _logger.e('Get calendar failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  static List<CalendarEvent> parseCalendarEvents(List<dynamic> raw) {
    return raw
        .whereType<Map>()
        .map((e) => CalendarEvent.fromJson(e.cast<String, dynamic>()))
        // A shared-calendar event without its block (who, when) cannot be
        // placed; drop it rather than guess.
        .where((e) =>
            e.type != CalendarEventType.externalEvent || e.external != null)
        .toList();
  }

  /// Fetches the household calendar as an iCalendar (.ics) document over
  /// [from]..[to], suitable for saving or subscribing to in any calendar app.
  Future<String> exportIcal(
    String groupId,
    DateTime from,
    DateTime to,
  ) async {
    try {
      final r = await _dio.get(
        '/calendar/ical',
        queryParameters: {
          'group_id': groupId,
          'from': _formatDate(from),
          'to': _formatDate(to),
        },
        options: Options(responseType: ResponseType.plain),
      );
      return r.data as String;
    } on DioException catch (e) {
      _logger.e('Export calendar iCal failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// v1.0.5 and older answer RFC 3339 bounds with this 400.
  static bool _refusedRfc3339Bounds(DioException e) {
    final data = e.response?.data;
    return e.response?.statusCode == 400 &&
        data is Map &&
        '${data['message']}'.contains('invalid date format');
  }

  /// Whether [raw] falls in [start, end), on the day the calendar shows it.
  static bool _onDays(Map raw, DateTime start, DateTime end) {
    final date = CalendarEvent.fromJson(raw.cast<String, dynamic>()).date;
    return !date.isBefore(start) && date.isBefore(end);
  }

  static String _formatDate(DateTime d) {
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }
}

/// Midnight of [day]'s local date as an RFC 3339 time with the device's UTC
/// offset that night ("2026-12-08T00:00:00+01:00").
String localMidnightRfc3339(DateTime day) {
  final midnight = DateTime(day.year, day.month, day.day);
  final offset = midnight.timeZoneOffset;
  final minutes = offset.inMinutes.abs();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${CalendarService._formatDate(midnight)}T00:00:00'
      '${offset.isNegative ? '-' : '+'}${two(minutes ~/ 60)}:${two(minutes % 60)}';
}
