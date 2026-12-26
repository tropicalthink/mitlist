import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/utils/activity_lines.dart';

ActivityLogModel _event(String who, String action, String about, DateTime at,
        {int count = 1}) =>
    ActivityLogModel(
      id: '$who/$action/$about/$at',
      groupId: 'g',
      userId: who,
      userName: who,
      action: action,
      entityType: 'list',
      entityId: about,
      title: 'Milk',
      context: about,
      createdAt: at,
      count: count,
    );

void main() {
  final evening = DateTime(2026, 5, 4, 20);

  test('a person is named once for all they did in a row on one day', () {
    final lines = activityLines([
      _event('ana', 'expense_created', 'e1', evening),
      _event('ana', 'chore_completed', 'c1',
          evening.subtract(const Duration(hours: 1))),
      _event('ben', 'recipe_created', 'r1',
          evening.subtract(const Duration(hours: 2))),
      _event('ana', 'chore_completed', 'c2',
          evening.subtract(const Duration(hours: 3))),
      _event('ana', 'chore_completed', 'c3',
          evening.subtract(const Duration(days: 1))),
    ]);

    expect([
      for (final l in lines)
        '${l.first ? l.event.userId : '-'} ${l.event.entityId}${l.last ? '.' : ''}'
    ], [
      'ana e1',
      '- c1.',
      'ben r1.',
      'ana c2.',
      'ana c3.',
    ]);
    expect(lines.last.day, DateTime(2026, 5, 3));
  });

  test('coming back to a list the same day counts on in the same line', () {
    final lines = activityLines([
      _event('ana', 'list_item_added', 'groceries', evening, count: 4),
      _event('ana', 'list_item_checked', 'groceries',
          evening.subtract(const Duration(minutes: 40))),
      _event('ana', 'list_item_added', 'groceries',
          evening.subtract(const Duration(hours: 1)),
          count: 5),
      _event('ana', 'list_item_added', 'diy',
          evening.subtract(const Duration(hours: 2))),
    ]);

    expect([
      for (final l in lines)
        '${l.event.action} ${l.event.entityId} ${l.event.count}'
    ], [
      'list_item_added groceries 9',
      'list_item_checked groceries 1',
      'list_item_added diy 1',
    ]);
  });
}
