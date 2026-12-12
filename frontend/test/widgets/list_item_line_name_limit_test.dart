import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

void main() {
  // The server takes an item name of at most 200 runes. A thumbs-up with a
  // skin tone is one letter on screen and two runes, so a field that counts
  // letters let 300 runes through and the rename dead-lettered.
  testWidgets('editing a line in place stops at 200 runes', (tester) async {
    final item = ListItem(
      id: 'item-1',
      listId: 'list-1',
      name: 'Milk',
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final controller = TextEditingController(text: item.name);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [failedEntityIdsProvider.overrideWithValue(const {})],
        child: MaterialApp(
          theme: MitlistTheme.light,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListItemLine(
              item: item,
              currency: 'EUR',
              editing: true,
              editController: controller,
              onToggle: (_) {},
              onEdit: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const ValueKey('item-line-edit-item-1')),
      '\u{1F44D}\u{1F3FD}' * 150,
    );

    expect(controller.text, '\u{1F44D}\u{1F3FD}' * 100);
  });
}
