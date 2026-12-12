import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

ListItem _item({double quantity = 1, String unit = '', int? priceCents}) =>
    ListItem(
      id: 'item-1',
      listId: 'list-1',
      name: 'Hafermilch',
      quantity: quantity,
      unit: unit,
      note: '',
      checked: false,
      position: 0,
      priceCents: priceCents,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

String _facts(String locale, ListItem item, String currency) => Intl.withLocale(
      locale,
      () => ListItemLine(
        item: item,
        currency: currency,
        onToggle: (_) {},
        onEdit: () {},
      ).facts()!,
    ).replaceAll('\u{a0}', ' ').replaceAll('\u{202f}', ' ');

void main() {
  test('a line writes its amount and price the way the reader does', () {
    final item = _item(quantity: 1.5, unit: 'l', priceCents: 249);
    expect(_facts('en', item, 'EUR'), '1.5 l · €2.49');
    expect(_facts('de', item, 'EUR'), '1,5 l · 2,49 €');
    expect(_facts('fr', item, 'EUR'), '1,5 l · 2,49 €');
    expect(_facts('es', item, 'EUR'), '1,5 l · 2,49 €');
    expect(_facts('nl', item, 'EUR'), '1,5 l · € 2,49');
  });

  test('a currency written after the number stays after it', () {
    expect(_facts('de', _item(priceCents: 1990), 'SEK'), '19,90 kr');
  });
}
