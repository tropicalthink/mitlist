import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/motion_size.dart';

void main() {
  Future<void> pumpBox(WidgetTester tester, double height,
      {required bool reduceMotion}) {
    return tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: MotionSize(
              child: SizedBox(
                key: const ValueKey('box'),
                width: 100,
                height: height,
              ),
            ),
          ),
        ),
      ),
    );
  }

  double shownHeight(WidgetTester tester) =>
      tester.getSize(find.byType(MotionSize)).height;

  testWidgets('a change of size eases to the new size', (tester) async {
    await pumpBox(tester, 200, reduceMotion: false);
    await pumpBox(tester, 100, reduceMotion: false);
    await tester.pump(const Duration(milliseconds: 50));
    expect(shownHeight(tester), greaterThan(100));
    expect(shownHeight(tester), lessThan(200));
    await tester.pumpAndSettle();
    expect(shownHeight(tester), 100);
  });

  testWidgets('with reduced motion the new size is taken at once',
      (tester) async {
    await pumpBox(tester, 200, reduceMotion: true);
    await pumpBox(tester, 100, reduceMotion: true);
    expect(tester.takeException(), isNull);
    expect(shownHeight(tester), 100);
  });
}
