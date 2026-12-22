import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_input.dart';

// A field without a label was named by its hint, which goes once something is
// typed: an edit form's filled fields had no name for a screen reader.
void main() {
  testWidgets('a filled field keeps its name', (tester) async {
    final semantics = tester.ensureSemantics();
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      home: Scaffold(
        body: Column(children: [
          AppInput(hint: "What's this for?", controller: text),
          AppInput(
              hint: '0.00',
              semanticLabel: 'Amount',
              controller: TextEditingController(text: '42.50')),
        ]),
      ),
    ));
    String name() => tester.getSemantics(find.byType(EditableText).first).label;
    expect(name(), "What's this for?");
    text.text = 'Groceries';
    // The hint fades out first.
    await tester.pumpAndSettle();
    expect(name(), "What's this for?");
    expect(tester.getSemantics(find.byType(EditableText).last).label,
        contains('Amount'));
    semantics.dispose();
  });
}
