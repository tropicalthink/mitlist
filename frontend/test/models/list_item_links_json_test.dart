import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';

const _meal = '11111111-1111-4111-8111-111111111111';
const _chore = '22222222-2222-4222-8222-222222222222';

void main() {
  final base = {
    'id': 'i1',
    'list_id': 'l1',
    'name': 'Basil',
    'quantity': 1,
    'unit': '',
    'checked': false,
    'position': 0,
    'created_at': '2026-12-01T10:00:00Z',
    'updated_at': '2026-12-01T10:00:00Z',
  };

  test('a line reads and writes what it is for', () {
    final item = ListItem.fromJson(
        {...base, 'for_meal_plan_id': _meal, 'for_chore_id': _chore});
    expect(item.forMealPlanId, _meal);
    expect(item.forChoreId, _chore);
    final json = item.toJson();
    expect(json['for_meal_plan_id'], _meal);
    expect(json['for_chore_id'], _chore);
    expect(ListItem.fromJson(json), item);
  });

  test('an older server sends no links: none, and none written', () {
    final item = ListItem.fromJson(base);
    expect(item.forMealPlanId, isNull);
    expect(item.toJson(), isNot(contains('for_meal_plan_id')));
    expect(item.withLinks(forChoreId: _chore).forChoreId, _chore);
    expect(item.withLinks(forChoreId: _chore) == item, isFalse);
  });

  test('requests send only ids the server knows', () {
    expect(
        const CreateListItemRequest(name: 'x', forMealPlanId: _meal)
            .toJson()['for_meal_plan_id'],
        _meal);
    expect(
        const CreateListItemRequest(name: 'x', forMealPlanId: 'local-1')
            .toJson(),
        isNot(contains('for_meal_plan_id')));
    expect(const UpdateListItemRequest(forChoreId: _chore).toJson(),
        {'for_chore_id': _chore});
    expect(
        const AddListItemAmountRequest(
                name: 'x', amount: 1, forMealPlanId: _meal)
            .toJson()['for_meal_plan_id'],
        _meal);
  });

  test('an edit keeps the line\'s links unless it sets them', () {
    final item = ListItem.fromJson({...base, 'for_meal_plan_id': _meal});
    final at = DateTime.utc(2026, 12, 2);
    expect(
        const UpdateListItemRequest(checked: true)
            .applyTo(item, at: at)
            .forMealPlanId,
        _meal);
    expect(
        const UpdateListItemRequest(forChoreId: _chore)
            .applyTo(item, at: at)
            .forChoreId,
        _chore);
  });
}
