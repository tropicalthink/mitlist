// Choosing a suggestion without a pointer: the arrow keys, Return, Escape,
// and what a screen reader is told.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_composer_bar.dart';
import 'package:mitlist/widgets/list/list_suggestion_line.dart';

HouseholdSuggestion _s(String name, {bool onList = false}) =>
    HouseholdSuggestion(
      name: name,
      canonicalItemId: name.toLowerCase(),
      sources: {
        onList
            ? HouseholdSuggestionSource.listItem
            : HouseholdSuggestionSource.everyday
      },
    );

void main() {
  late TextEditingController text;
  late FocusNode focus;
  late SuggestionPicker picker;
  late ValueNotifier<List<HouseholdSuggestion>> suggestions;
  late List<String> added;

  Future<void> pump(WidgetTester tester) async {
    text = TextEditingController();
    focus = FocusNode();
    picker = SuggestionPicker();
    suggestions = ValueNotifier([_s('Milk'), _s('Mint'), _s('Mince')]);
    added = [];
    void add() {
      added.add(text.text);
      text.clear();
    }

    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Column(children: [
          ListAddLine(
              controller: text, focusNode: focus, picker: picker, onAdd: add),
          ValueListenableBuilder(
            valueListenable: suggestions,
            builder: (_, shown, __) => ListComposerSuggestions(
              controller: text,
              picker: picker,
              suggestions: shown,
              onAdd: add,
            ),
          ),
        ]),
      ),
    ));
    focus.requestFocus();
    await tester.enterText(find.byType(TextField), '2 mi');
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  String? lit(WidgetTester tester) => tester
      .widgetList<ListSuggestionLine>(find.byType(ListSuggestionLine))
      .where((line) => line.highlighted)
      .map((line) => line.name)
      .firstOrNull;

  testWidgets('Down and Up go through the lines and back to the words',
      (tester) async {
    await pump(tester);
    expect(lit(tester), isNull);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(lit(tester), 'Milk');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(lit(tester), 'Mint');
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(lit(tester), isNull);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(lit(tester), 'Mince');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(lit(tester), isNull);
    expect(text.text, '2 mi');
  });

  testWidgets('Return takes the line the arrows are on, with the amount',
      (tester) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(added, ['2 Mint']);
    expect(lit(tester), isNull);
    // The next Return adds the words as typed again.
    await tester.enterText(find.byType(TextField), 'mi');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(added.last, 'mi');
  });

  testWidgets('Escape and the next letter go back to the words',
      (tester) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.escape);
    expect(lit(tester), isNull);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await tester.enterText(find.byType(TextField), '2 min');
    await tester.pump();
    expect(lit(tester), isNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(added, ['2 min']);
  });

  testWidgets('the lines stay while one of them is chosen', (tester) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    suggestions.value = [_s('Mustard'), _s('Milk')];
    await tester.pump();
    expect(lit(tester), 'Milk');
    expect(find.text('Mustard'), findsNothing);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Mustard'), findsOneWidget);
  });

  testWidgets('an input method choosing a word keeps the arrows',
      (tester) async {
    await pump(tester);
    text.value = const TextEditingValue(
      text: 'mi',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    await tester.pump();
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(lit(tester), isNull);
  });

  testWidgets('a screen reader hears the line, where it is, and can tap it',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    suggestions.value = [_s('Milk', onList: true), _s('Mint')];
    await tester.pump();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Milk, On the list')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final said = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility, (message) async {
      final data = (message as Map)['data'] as Map;
      if (data['message'] case final String words) said.add(words);
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility, null));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(said, ['Milk, On the list']);
    semantics.dispose();
  });
}
