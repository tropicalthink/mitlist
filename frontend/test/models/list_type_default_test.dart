import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/list_models.dart';

// A rename on an older server stored the list's type as "" (the app sent only
// the name). Reading it as a shopping list turned renamed to-do lists into
// shopping lists: the widgets' default, offered by "Add to list" and chore
// supplies, opened in the shopping trip, and the next rename stored the guess.
// The server types such lists from their items when it starts; until then
// the list has no kind.
void main() {
  Map<String, dynamic> json(Object? type) => {
        'id': 'list-1',
        'group_id': 'group-1',
        'name': 'Weekend',
        if (type != null) 'type': type,
        'created_at': '2026-12-01T00:00:00Z',
        'updated_at': '2026-12-01T00:00:00Z',
      };

  test('an empty list type is no kind, not a shopping list', () {
    expect(ItemList.fromJson(json('')).type, '');
  });

  test('a missing list type reads as a shopping list', () {
    expect(ItemList.fromJson(json(null)).type, 'shopping');
  });

  test('a real list type is kept', () {
    expect(ItemList.fromJson(json('todo')).type, 'todo');
    expect(ItemList.fromJson(json('custom')).type, 'custom');
  });
}
