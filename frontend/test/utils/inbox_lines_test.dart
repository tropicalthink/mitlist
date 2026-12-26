import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/notification_models.dart';
import 'package:mitlist/utils/inbox_lines.dart';

NotificationModel _news(
  String id,
  DateTime at, {
  String type = 'list_items_added_digest',
  String list = 'groceries',
  String items = 'Milk',
  String by = 'Priya',
}) =>
    NotificationModel(
      id: id,
      userId: 'me',
      groupId: 'home',
      type: type,
      title: '',
      body: '',
      data: {
        'id': list,
        'copy': {
          'template': 'list_items_added',
          'params': {'actor_name': by, 'item_names': items},
        },
      },
      isRead: false,
      readAt: null,
      createdAt: at,
    );

Map<dynamic, dynamic> _said(InboxLine line) =>
    ((line.data as Map)['copy'] as Map)['params'] as Map;

void main() {
  final evening = DateTime(2026, 12, 26, 18);

  test('a day of adding to one list is one line with everything on it', () {
    final lines = inboxLines([
      _news('3', evening, items: 'Eggs, Milk'),
      _news('2', evening.subtract(const Duration(hours: 2)), items: 'Bread'),
      _news('1', evening.subtract(const Duration(hours: 5)), items: 'Milk'),
    ]);
    expect(lines, hasLength(1));
    expect(lines.single.newest.id, '3');
    expect(_said(lines.single)['item_names'], 'Eggs, Milk, Bread');
    expect(_said(lines.single).containsKey('other_actors'), isFalse);
  });

  test('several people adding are the newest one and how many others', () {
    final lines = inboxLines([
      _news('3', evening),
      _news('2', evening.subtract(const Duration(hours: 1)), by: 'Jo'),
      _news('1', evening.subtract(const Duration(hours: 2)), by: 'Tobias'),
    ]);
    expect(_said(lines.single)['actor_name'], 'Priya');
    expect(_said(lines.single)['other_actors'], '2');
  });

  test('another list, another day and news of its own keep their lines', () {
    final lines = inboxLines([
      _news('5', evening),
      _news('4', evening, list: 'party'),
      _news('3', evening, type: 'expense_added'),
      _news('2', evening, type: 'expense_added'),
      _news('1', evening.subtract(const Duration(days: 1))),
    ]);
    expect([for (final l in lines) l.newest.id], ['5', '4', '3', '2', '1']);
  });

  test('words of an older server are left as they came', () {
    final old = NotificationModel(
      id: '1',
      userId: 'me',
      groupId: 'home',
      type: 'list_item_added',
      title: '',
      body: '',
      data: {'id': 'groceries'},
      isRead: false,
      readAt: null,
      createdAt: evening,
    );
    final lines = inboxLines([_news('2', evening), old]);
    expect(lines, hasLength(1));
    expect(_said(lines.single)['item_names'], 'Milk');
  });
}
