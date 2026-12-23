import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/keeps_typing.dart';
import 'package:mitlist/widgets/app_input.dart';

// In a browser with a screen reader on, a text connection that is closed and
// opened again hears nothing: whatever is typed after the first Enter is
// lost. A field that takes one thing after another must keep its connection.

void main() {
  tearDown(() => debugReconnectLosesTyping = null);

  /// Types two supplies; how often the field's connection was opened again
  /// after the first Enter.
  Future<int> reopened(WidgetTester tester, List<String> added) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: AppInput(
          label: 'Supplies',
          controller: controller,
          keepsFocus: true,
          onSubmitted: (v) {
            added.add(v);
            controller.clear();
          },
        ),
      ),
    ));
    await tester.showKeyboard(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Sponge');
    tester.testTextInput.log.clear();
    // The web engine answers Enter with the action the field asked for.
    final name = (tester.testTextInput.setClientArgs!['inputAction'] as String)
        .split('.')
        .last;
    await tester.testTextInput
        .receiveAction(TextInputAction.values.byName(name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return tester.testTextInput.log
        .where((c) => c.method == 'TextInput.setClient')
        .length;
  }

  testWidgets('the next thing is typed on the same connection', (tester) async {
    debugReconnectLosesTyping = true;
    final added = <String>[];
    expect(await reopened(tester, added), 0);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    tester.testTextInput.enterText('Bleach');
    await tester.testTextInput.receiveAction(TextInputAction.none);
    expect(added, ['Sponge', 'Bleach']);
  });

  testWidgets('elsewhere the keyboard keeps its Done key', (tester) async {
    debugReconnectLosesTyping = false;
    final added = <String>[];
    // This is what a browser with a screen reader does not survive.
    expect(await reopened(tester, added), 1);
    expect(added, ['Sponge']);
  });
}
