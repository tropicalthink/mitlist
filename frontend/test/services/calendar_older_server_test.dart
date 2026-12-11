import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/providers/calendar_provider.dart';
import 'package:mitlist/services/api_client.dart' show dioProvider;

const _groupId = '11111111-1111-1111-1111-111111111111';

/// A self-hosted v1.0.5 server's GET /calendar: it reads `from` and `to` as
/// bare dates only and refuses anything else with a 400. Meal plans and
/// chores are read up to `to` inclusive, expenses and reminders before it.
class _V105Calendar implements HttpClientAdapter {
  final seen = <Map<String, dynamic>>[];

  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static ResponseBody _json(Object body, int status) => ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  static Map<String, dynamic> _event(String id, String type, String date) => {
        'id': id,
        'type': type,
        'title': id,
        'date': date,
        'group_id': _groupId,
      };

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final q = options.queryParameters;
    seen.add(Map.of(q));
    for (final field in ['from', 'to']) {
      if (!_date.hasMatch('${q[field]}')) {
        return _json({
          'error': 'validation_error',
          'message':
              'validation error on $field: invalid date format, expected YYYY-MM-DD',
          'field': field,
        }, 400);
      }
    }
    final to = q['to'] as String;
    return _json({
      'events': [
        _event('dinner-mon', 'meal_plan', '2026-12-07T00:00:00Z'),
        _event('rent-sun', 'expense', '2026-12-13T12:00:00Z'),
        // Inclusive on the server, a day past the week asked for.
        if (to == '2026-12-14')
          _event('dinner-next-mon', 'meal_plan', '2026-12-14T00:00:00Z'),
      ],
    }, 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // v1.0.5 is the latest self-hosted release; its calendar answered every
  // request of this app with "invalid date format".
  test('the calendar opens on a v1.0.5 server with the whole week', () async {
    final server = _V105Calendar();
    final container = ProviderContainer(overrides: [
      dioProvider.overrideWithValue(Dio(
          BaseOptions(baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}'))
        ..httpClientAdapter = server),
    ]);
    addTearDown(container.dispose);
    final calendar = await container.read(calendarServiceProviderAsync.future);

    final events = await calendar.getCalendar(
        _groupId, DateTime(2026, 12, 7), DateTime(2026, 12, 13));

    expect(events.map((e) => e.id), ['dinner-mon', 'rent-sun']);
    expect(server.seen.last['from'], '2026-12-07');
    expect(server.seen.last['to'], '2026-12-14');
  });
}
