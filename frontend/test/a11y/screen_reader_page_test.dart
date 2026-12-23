import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/screen_reader_page.dart';

/// What the browser does with the typing shows only there; these hold when the
/// page loads again.
void main() {
  late int reloads;
  late ScreenReaderPage page;

  Future<void> open(WidgetTester tester, {bool starts = false}) async {
    reloads = 0;
    page = ScreenReaderPage(
        startsForScreenReader: starts, reload: () => ++reloads > 0)
      ..start();
    addTearDown(page.stop);
    await tester
        .pumpWidget(const MaterialApp(home: Material(child: TextField())));
  }

  testWidgets('a screen reader started after a field was used reloads once',
      (tester) async {
    await open(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    var reader = tester.ensureSemantics();
    await tester.pump();
    expect(reloads, 1);
    reader.dispose();
    await tester.pump();
    reader = tester.ensureSemantics();
    await tester.pump();
    expect(reloads, 1);
    reader.dispose();
  }, semanticsEnabled: false);

  testWidgets('one started before any field was used does not', (tester) async {
    await open(tester);
    final reader = tester.ensureSemantics();
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(reloads, 0);
    reader.dispose();
  }, semanticsEnabled: false);

  testWidgets('the page it reloaded starts with the semantics on',
      (tester) async {
    await open(tester, starts: true);
    expect(SemanticsBinding.instance.semanticsEnabled, isTrue);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(reloads, 0);
    page.stop();
    expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
  }, semanticsEnabled: false);
}
