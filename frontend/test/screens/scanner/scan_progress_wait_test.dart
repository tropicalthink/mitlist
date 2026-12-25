import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/scanner/capture_source.dart';
import 'package:mitlist/widgets/brand/squirrel_act.dart';
import 'package:mitlist/widgets/brand/squirrel_motion.dart';
import 'package:mitlist/widgets/spinner.dart';

/// Reading a photo is the app's one long wait: the squirrel comes to wait
/// along once it has lasted a while, and takes nothing away.
void main() {
  Future<VoidCallback> open(WidgetTester tester, {bool reduced = false}) async {
    late VoidCallback close;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                close = showScanProgress(context, 'Reading the receipt...'),
            child: const Text('read'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('read'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return close;
  }

  testWidgets('a quick read never shows the squirrel', (tester) async {
    final close = await open(tester);
    await tester.pump(kLongWait - const Duration(milliseconds: 400));
    expect(find.byType(SquirrelMotion), findsNothing);
    expect(find.byType(AppSpinner), findsOneWidget);
    expect(find.text('Reading the receipt...'), findsOneWidget);
    close();
    // Its timer goes with the panel.
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(SquirrelMotion), findsNothing);
  });

  testWidgets(
      'after a second and a half it nibbles above the spinner and the '
      'words, which stay', (tester) async {
    final close = await open(tester);
    await tester.pump(kLongWait);
    await tester.pump(const Duration(milliseconds: 400));
    final squirrel = find.byType(SquirrelMotion);
    expect(squirrel, findsOneWidget);
    expect(tester.widget<SquirrelMotion>(squirrel).act, SquirrelAct.nibble);
    expect(find.byType(AppSpinner), findsOneWidget);
    expect(find.text('Reading the receipt...'), findsOneWidget);
    expect(tester.getBottomLeft(squirrel).dy,
        lessThan(tester.getTopLeft(find.byType(AppSpinner)).dy));
    close();
    await tester.pump(const Duration(seconds: 1));
    expect(squirrel, findsNothing);
  });

  testWidgets('with reduced motion it is there at once when its time comes',
      (tester) async {
    final close = await open(tester, reduced: true);
    await tester.pump(kLongWait);
    await tester.pump();
    final squirrel = find.byType(SquirrelMotion);
    expect(tester.getSize(squirrel), const Size(96, 96));
    final at = tester.getTopLeft(squirrel);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(squirrel), at);
    close();
    await tester.pump(const Duration(seconds: 1));
  });
}
