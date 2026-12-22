import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/utils/list_share.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));
  const link = 'https://app.mitlist.me/join/K7Q2XW9P';

  test('the message carries the first five items, then how many more', () {
    final message = listShareMessage(
      en,
      listName: 'Groceries',
      openItems: const [
        'Milk',
        'Bread',
        'Eggs',
        'Coffee',
        'Tomatoes',
        'Rice',
        'Soap',
      ],
      link: link,
      spokenCode: 'MOLE',
    );
    expect(
      message,
      'On our Groceries list:\n'
      '• Milk\n'
      '• Bread\n'
      '• Eggs\n'
      '• Coffee\n'
      '• Tomatoes\n'
      '…and 2 more\n'
      '\n'
      'Add to it with me on mitlist: $link\n'
      'Or open mitlist and type the code MOLE.',
    );
  });

  test('an item is named with its amount', () {
    ListItem item(double quantity, String unit) => ListItem(
          id: 'i',
          listId: 'l',
          name: 'Milk',
          quantity: quantity,
          unit: unit,
          checked: false,
          position: 0,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        );
    expect(sharedLine(item(1, '')), 'Milk');
    expect(sharedLine(item(2, '')), 'Milk 2×');
    expect(sharedLine(item(1.5, 'l'), locale: 'de'), 'Milk 1,5 l');
  });

  test('no "more" line for five or fewer, no code from an older server', () {
    final message = listShareMessage(
      en,
      listName: 'Groceries',
      openItems: const ['Milk', 'Bread'],
      link: link,
    );
    expect(message, contains('• Milk\n• Bread\n\n'));
    expect(message, isNot(contains('more')));
    expect(message, isNot(contains('type the code')));
    expect(
        message.trim().split('\n').last, 'Add to it with me on mitlist: $link');
  });

  test('the message is in the sharer\'s language', () {
    final message = listShareMessage(
      de,
      listName: 'Einkäufe',
      openItems: List.generate(8, (i) => 'Ding $i'),
      link: link,
      spokenCode: 'MOLE',
    );
    expect(message, startsWith('Auf unserer Liste „Einkäufe“:'));
    expect(message, contains('…und 3 weitere'));
    expect(message, contains('Oder öffne mitlist und gib den Code MOLE ein.'));
  });
}
