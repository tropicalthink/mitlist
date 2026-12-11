import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/list_item_edit.dart';
import 'package:mitlist/widgets/list/list_item_edit_accessory.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

// A list's amounts and prices are written the way the reader's language
// writes numbers: "1,5 kg · 3,00 €" in German, not "1.5 kg · €3.00".

Widget _app(Widget child) => ProviderScope(
      overrides: [failedEntityIdsProvider.overrideWithValue(const {})],
      child: MaterialApp(
        theme: MitlistTheme.light,
        locale: const Locale('de'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

final _euros = RegExp(r'3,00\s€');

void main() {
  testWidgets('a line shows its amount and price in German', (tester) async {
    await tester.pumpWidget(_app(ListItemLine(
      item: ListItem(
        id: 'item-1',
        listId: 'list-1',
        name: 'Mehl',
        quantity: 1.5,
        unit: 'kg',
        checked: false,
        position: 0,
        priceCents: 300,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
      currencySymbol: '€',
      onToggle: (_) {},
      onEdit: () {},
    )));
    await tester.pump();

    expect(find.textContaining('1,5 kg'), findsOneWidget);
    expect(find.textContaining(_euros), findsOneWidget);
    expect(find.textContaining('1.5'), findsNothing);
    expect(find.textContaining('€3'), findsNothing);
  });

  testWidgets('the edit controls show the price in German', (tester) async {
    final controllers = [for (var i = 0; i < 4; i++) TextEditingController()];
    final focus = [for (var i = 0; i < 3; i++) FocusNode()];
    addTearDown(() {
      for (final c in controllers) {
        c.dispose();
      }
      for (final f in focus) {
        f.dispose();
      }
    });
    controllers[0].text = '1,5';
    controllers[2].text = '3,00';
    await tester.pumpWidget(_app(Align(
      alignment: Alignment.bottomCenter,
      child: ListItemEditAccessory(
        itemName: 'Mehl',
        quantityController: controllers[0],
        quantityFocusNode: focus[0],
        unitController: controllers[1],
        unitFocusNode: focus[1],
        priceController: controllers[2],
        priceFocusNode: focus[2],
        noteController: controllers[3],
        currencySymbol: '€',
        onNote: () {},
        onDelete: () {},
        onDone: () {},
        onReturnFocus: () {},
        hasPhoto: false,
        onAddPhoto: () {},
        onViewPhoto: () {},
        onRemovePhoto: () {},
      ),
    )));
    await tester.pump();

    expect(find.textContaining(_euros), findsOneWidget);
  });

  test('the edit fields are filled the way German writes numbers', () {
    Intl.withLocale('de', () {
      expect(formatItemAmount(1.5), '1,5');
      expect(formatItemAmount(2), '2');
      expect(formatPriceInput(350), '3,50');
      // What the field shows reads back as the same number.
      expect(parseItemAmount(formatItemAmount(1.25)), 1.25);
      expect(parsePriceCents(formatPriceInput(1999)), 1999);
    });
    Intl.withLocale('en', () {
      expect(formatItemAmount(1.5), '1.5');
      expect(formatPriceInput(350), '3.50');
    });
  });
}
