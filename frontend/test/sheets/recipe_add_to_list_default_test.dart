import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/sheets/recipe_add_to_list_sheet.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1);
  ItemList list(String id, String name, String type, int count) => ItemList(
        id: id,
        groupId: 'g1',
        name: name,
        type: type,
        itemCount: count,
        createdAt: now,
        updatedAt: now,
      );

  final lists = [
    list('gen', 'Bits and bobs', 'general', 30),
    list('groc', 'Groceries', 'shopping', 14),
    list('party', 'Summer party', 'shopping', 113),
  ];

  test('the list used last time wins while it still exists', () {
    expect(recipeTargetListId(lists, lastUsed: 'party'), 'party');
  });

  test('otherwise the shopping list in use, however long another is', () {
    expect(recipeTargetListId(lists), 'groc');
    expect(recipeTargetListId(lists, lastUsed: 'deleted'), 'groc');
  });

  test('a general list only when there is no shopping list', () {
    expect(recipeTargetListId([lists[0]]), 'gen');
    expect(recipeTargetListId(const []), isNull);
  });
}
