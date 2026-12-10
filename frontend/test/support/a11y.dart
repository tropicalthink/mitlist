import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The hardest everyday layout the app must hold: German (long words) on a
/// 360 dp wide phone with the system text at 200 %. A screen pumped this way
/// fails its test on any layout overflow.
const a11yLocale = Locale('de');

/// A 360 x 800 dp phone, reset when the test ends.
void useSmallPhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 800 * 3);
  addTearDown(tester.view.reset);
}

/// A `MaterialApp.builder` that sets the text to 200 %.
Widget largeText(BuildContext context, Widget? child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: const TextScaler.linear(2)),
      child: child!,
    );

/// Every tap target on screen is at least 44 dp and has a label a screen
/// reader can say (Flutter's iOS and labelled tap target guidelines).
Future<void> expectAccessibleTapTargets(WidgetTester tester) async {
  final semantics = tester.ensureSemantics();
  await tester.pump();
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  semantics.dispose();
}
