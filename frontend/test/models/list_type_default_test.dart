import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';

// A rename on an older server stored the list's type as "" (the app sent only
// the name). Such a list reads as the default kind, as one with no type does,
// so it stays a shopping list instead of matching no filter or icon.
void main() {
  Map<String, dynamic> json(Object? type) => {
        'id': 'list-1',
        'group_id': 'group-1',
        'name': 'Groceries',
        if (type != null) 'type': type,
        'created_at': '2026-12-01T00:00:00Z',
        'updated_at': '2026-12-01T00:00:00Z',
      };

  test('an empty list type reads as a shopping list', () {
    expect(ItemList.fromJson(json('')).type, 'shopping');
  });

  test('a missing list type reads as a shopping list', () {
    expect(ItemList.fromJson(json(null)).type, 'shopping');
  });

  test('a real list type is kept', () {
    expect(ItemList.fromJson(json('todo')).type, 'todo');
    expect(ItemList.fromJson(json('custom')).type, 'custom');
  });
}
