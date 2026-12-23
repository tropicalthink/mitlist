import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/widgets/list/list_composer_bar.dart';

// The server refuses an item name over 200 characters, counted as runes, and
// the add line let any length through: the item then failed to sync for good.

Future<TextEditingController> _pumpAddLine(WidgetTester tester) async {
  final controller = TextEditingController();
  final focusNode = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focusNode.dispose);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: ListAddLine(
        controller: controller,
        focusNode: focusNode,
        onAdd: () {},
      ),
    ),
  ));
  return controller;
}

void main() {
  testWidgets('the add line stops at 200 characters', (tester) async {
    final controller = await _pumpAddLine(tester);

    await tester.enterText(
        find.byKey(const ValueKey('list-add-line')), 'a' * 250);

    expect(controller.text, 'a' * 200);
  });

  testWidgets('it counts characters as the server does', (tester) async {
    final controller = await _pumpAddLine(tester);
    // "é" written as e and a combining accent: one letter on screen, two
    // characters to the server.
    const e = 'e\u{301}';

    await tester.enterText(
        find.byKey(const ValueKey('list-add-line')), e * 150);

    expect(controller.text.runes.length, 200);
  });

  testWidgets('an emoji is not cut in half', (tester) async {
    final controller = await _pumpAddLine(tester);
    const apple = '\u{1F34E}';

    await tester.enterText(
        find.byKey(const ValueKey('list-add-line')), apple * 201);

    expect(controller.text, apple * 200);
  });

  // Typing in the middle of a full name cut its last letter off.
  testWidgets('typing into a full name changes nothing', (tester) async {
    final controller = await _pumpAddLine(tester);
    final full = '${'a' * 199}z';
    await tester.enterText(find.byKey(const ValueKey('list-add-line')), full);

    await tester.enterText(find.byKey(const ValueKey('list-add-line')),
        'aaaaab${full.substring(5)}');

    expect(controller.text, full);
  });

  // A browser's one-line field turned a pasted list into one long item.
  testWidgets('a list can be pasted in a browser and on a phone',
      (tester) async {
    await _pumpAddLine(tester);
    final field =
        tester.widget<TextField>(find.byKey(const ValueKey('list-add-line')));

    expect(field.maxLines, greaterThan(1));
    expect(ListAddLine.keyboard(web: true), TextInputType.multiline);
    // Return adds on a phone only with the plain keyboard.
    expect(field.keyboardType, TextInputType.text);
  });
}
