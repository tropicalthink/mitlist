import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/calendar_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/providers/calendar_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/services/calendar_service.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

const _groupId = 'g1';

/// The household's calendar on the server, which housemates change.
class _Server implements CalendarService {
  final events = <Map<String, dynamic>>[];

  void add(String id, String type) => events.add({
        'id': id,
        'type': type,
        'title': id,
        'date': '2026-12-09T12:00:00Z',
        'group_id': _groupId,
      });

  @override
  Future<List<dynamic>> getCalendarRaw(
          String groupId, DateTime from, DateTime to) async =>
      List.of(events);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoMealServer implements MealPlanService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeSse extends SseService {
  final _events = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => _events.stream;

  void emit(String type, {String groupId = _groupId}) =>
      _events.add(SseEvent(type: type, groupId: groupId, payload: const {}));

  @override
  void dispose() => _events.close();
}

/// Waits (up to two seconds) for [read] to satisfy [done].
Future<T> _eventually<T>(T Function() read, bool Function(T value) done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  var value = read();
  while (!done(value) && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    value = read();
  }
  return value;
}

final CalendarRange _week = (
  groupId: _groupId,
  from: DateTime(2026, 12, 7),
  to: DateTime(2026, 12, 13)
);

void main() {
  late AppDatabase db;
  late _Server server;
  late _FakeSse sse;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    server = _Server();
    sse = _FakeSse();
    container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      calendarServiceProviderAsync.overrideWith((ref) async => server),
      sseServiceProvider.overrideWithValue(sse),
    ]);
    addTearDown(container.dispose);
  });

  List<String> shown() => [
        for (final e
            in container.read(calendarEventsProvider(_week)).valueOrNull ??
                const <CalendarEvent>[])
          e.id
      ];

  Future<void> openWeek() async {
    container.listen(calendarEventsProvider(_week), (_, __) {});
    await container.read(calendarEventsProvider(_week).future);
  }

  // The week stays in memory for five minutes; a housemate's change must show
  // in it without leaving the calendar.
  for (final (type, event) in [
    ('meal_plan', 'meal_plan:created'),
    ('meal_plan', 'recipe:updated'),
    ('chore', 'chore:completed'),
    ('expense', 'expense:created'),
    ('recurring_expense', 'recurring_expense:updated'),
    ('pinwall_reminder', 'pinwall:post_created'),
    ('list_reminder', 'list:updated'),
    ('list_reminder', 'list:deleted'),
  ]) {
    test('the week shows a housemate\'s change after $event', () async {
      await openWeek();
      expect(shown(), isEmpty);

      server.add('new', type);
      sse.emit(event);

      expect(await _eventually(shown, (ids) => ids.isNotEmpty), ['new']);
    });
  }

  test('another household\'s change leaves the week alone', () async {
    await openWeek();
    server.add('new', 'meal_plan');
    sse.emit('meal_plan:created', groupId: 'g2');
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(shown(), isEmpty);
  });

  // Planned in the meal planner on this phone, offline: the calendar lays
  // pending meals over its window, but only when it reads again.
  test('the week shows a meal planned on this phone', () async {
    await openWeek();
    expect(shown(), isEmpty);

    final meals =
        MealPlanRepository(db: db, remote: _NoMealServer(), autoSync: false);
    final plan = await meals.createOfflineFirst(
      const CreateMealPlanRequest(
        groupId: _groupId,
        date: '2026-12-10',
        entry: RecipeMeal('11111111-1111-1111-1111-111111111111'),
      ),
      recipeTitle: 'Soup',
    );

    expect(await _eventually(shown, (ids) => ids.isNotEmpty), [plan.id]);
  });
}
