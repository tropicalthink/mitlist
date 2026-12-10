import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';

ListItem _item({
  String id = 'i1',
  String listId = 'l1',
  String name = 'Milk',
  double quantity = 1,
  String unit = '',
  String note = '',
  int? priceCents,
  String? canonicalItemId,
  bool checked = false,
  int position = 0,
  String? claimedBy,
  String? addedBy,
  DateTime? createdAt,
  DateTime? updatedAt,
}) =>
    ListItem(
      id: id,
      listId: listId,
      name: name,
      quantity: quantity,
      unit: unit,
      note: note,
      priceCents: priceCents,
      canonicalItemId: canonicalItemId,
      checked: checked,
      position: position,
      claimedBy: claimedBy,
      addedBy: addedBy,
      createdAt: createdAt ?? DateTime.utc(2026),
      updatedAt: updatedAt ?? DateTime.utc(2026),
    );

void main() {
  // The list screen reuses a line whose item compares equal, so a change to
  // any field must make the items unequal or the line shows stale data.
  test('items are equal only when every field is', () {
    expect(_item(), _item());
    expect(_item().hashCode, _item().hashCode);
    final changed = [
      _item(id: 'i2'),
      _item(listId: 'l2'),
      _item(name: 'Oat milk'),
      _item(quantity: 2),
      _item(unit: 'l'),
      _item(note: 'cold'),
      _item(priceCents: 199),
      _item(canonicalItemId: 'c1'),
      _item(checked: true),
      _item(position: 1),
      _item(claimedBy: 'u1'),
      _item(addedBy: 'u2'),
      _item(createdAt: DateTime.utc(2026, 2)),
      _item(updatedAt: DateTime.utc(2026, 2)),
    ];
    for (final other in changed) {
      expect(other, isNot(_item()));
    }
  });
}
