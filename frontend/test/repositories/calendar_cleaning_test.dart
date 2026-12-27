import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/cleaning_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/calendar_repository.dart';
import 'package:mitlist/services/calendar_service.dart';

import '../support/cleaning_home.dart';

class _Calendar implements CalendarService {
  List<dynamic> events = [];

  @override
  Future<List<dynamic>> getCalendarRaw(
          String groupId, DateTime from, DateTime to) async =>
      events;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One's own areas of the cleaning plan in the calendar (plans/076): a line
/// where each week begins, also of a plan the server has not heard of yet.
void main() {
  late CleaningHome home;
  late _Calendar server;
  late CalendarRepository calendar;

  Future<void> open({List<Map<String, dynamic>> chores = const []}) async {
    home = CleaningHome(living: ['me', 'ana'], chores: chores);
    await home.open(areas: const {'Kitchen': [], 'Bathroom': []});
    server = _Calendar();
    calendar = CalendarRepository(
        db: home.db, remote: server, currentUserId: () => 'me');
    addTearDown(home.db.close);
  }

  /// What the calendar shows of chores: how many days ahead, what, crossed.
  Future<List<String>> lines() async => [
        for (final e in await calendar.load(
            home.groupId, CleaningHome.day(-7), CleaningHome.day(14)))
          if (e.chore != null)
            '${e.date.toLocal().difference(CleaningHome.day(0)).inHours / 24} '
                '${e.title}${e.chore!.status == 'completed' ? ', done' : ''}',
      ];

  Map<String, dynamic> served(int day, String title) => {
        'id': 'server-$day',
        'type': 'chore',
        'title': title,
        'date': CleaningHome.day(day).toUtc().toIso8601String(),
        'group_id': home.groupId,
        'chore': {
          'chore_id': CleaningHome.area(0),
          'assignment_id': 'server-$day',
          'user_id': 'me',
          'status': 'pending',
          'cleaning_plan_id': CleaningHome.plan,
        },
      };

  test('one line a week, before the server knows the plan', () async {
    await open();
    expect(await lines(), ['-2.0 Kitchen', '5.0 Bathroom', '12.0 Kitchen']);
  });

  test('done, swapped and stopped on this phone are laid over its copy',
      () async {
    await open();
    server.events = [
      served(-2, 'Kitchen'),
      served(5, 'Bathroom'),
      served(12, 'Kitchen'),
    ];
    final kitchen = (await home.read()).firstWhere((c) => c.isArea);
    await home.repo
        .completeOfflineFirst(kitchen.chore.id, groupId: home.groupId);
    expect(
        await lines(), ['-2.0 Kitchen, done', '5.0 Bathroom', '12.0 Kitchen']);

    final plan = (await home.readPlan())!;
    await home.repo.swapCleaningWeek(
        home.groupId,
        plan.id,
        CleaningSwap(
                id: 'bbbbbbbb-0000-4000-8000-000000000001',
                weekOn: plan.swapsOn,
                a: 'me',
                b: 'ana')
            .toJson());
    expect(
        await lines(), ['-2.0 Kitchen, done', '5.0 Kitchen', '12.0 Kitchen']);

    await home.repo.stopCleaningPlan(home.groupId, plan.id);
    expect(await lines(), isEmpty);
  });

  test('a chore of its own is as before', () async {
    await open(chores: [choreJson('Bins')]);
    server.events = [
      {
        ...served(0, 'Bins'),
        'chore': {
          'chore_id': 'bins',
          'assignment_id': 'turn-bins',
          'user_id': 'me',
          'status': 'pending',
        },
      },
    ];
    expect(await lines(),
        ['0.0 Bins', '-2.0 Kitchen', '5.0 Bathroom', '12.0 Kitchen']);
  });
}
