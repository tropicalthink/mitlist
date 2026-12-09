import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/calendar_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/repositories/calendar_repository.dart';
import 'package:mitlist/services/calendar_service.dart';
import 'package:mitlist/storage/app_database.dart';

/// A calendar endpoint that answers only when [answer] is completed.
class _SlowCalendarService implements CalendarService {
  final answer = Completer<List<dynamic>>();

  @override
  Future<List<dynamic>> getCalendarRaw(
          String groupId, DateTime from, DateTime to) =>
      answer.future;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Map<String, Object?> _event(String id, String title) => {
      'id': id,
      'type': 'chore',
      'title': title,
      'date': '2026-12-09T00:00:00Z',
      'group_id': 'g1',
    };

void main() {
  test('a window cached on the device paints before the network answers',
      () async {
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final from = DateTime(2026, 12, 7);
    final to = DateTime(2026, 12, 13);
    await db.upsertCalendarRange(
      groupId: 'g1',
      rangeKey: CalendarRepository.rangeKey(from, to),
      eventsJson: jsonEncode([_event('e1', 'Bins out')]),
    );
    final remote = _SlowCalendarService();
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      calendarRepositoryProvider.overrideWith(
          (ref) async => CalendarRepository(db: db, remote: remote)),
    ]);
    addTearDown(container.dispose);
    final range = (groupId: 'g1', from: from, to: to);
    final seen = <List<String>>[];
    container.listen(calendarEventsProvider(range), (_, next) {
      final events = next.valueOrNull;
      if (events != null) seen.add([for (final e in events) e.title]);
    }, fireImmediately: true);

    final first = await container
        .read(calendarEventsProvider(range).future)
        .timeout(const Duration(seconds: 2));
    expect([for (final e in first) e.title], ['Bins out']);

    // The server's copy replaces the cached one when it lands.
    remote.answer.complete([_event('e1', 'Bins out'), _event('e2', 'Vacuum')]);
    for (var i = 0; i < 50 && seen.last.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(seen.last, ['Bins out', 'Vacuum']);
  });
}
