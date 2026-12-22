import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/skeleton.dart';

double _alpha(WidgetTester tester) {
  final box = tester.widget<Container>(find.descendant(
      of: find.byType(AppSkeleton), matching: find.byType(Container)));
  return (box.decoration! as BoxDecoration).color!.a;
}

void main() {
  for (final reduce in const [false, true]) {
    testWidgets(
        'a skeleton keeps its room and shows only once a load takes a while'
        '${reduce ? ' (reduced motion)' : ''}', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: const Center(child: AppSkeleton(width: 40, height: 20)),
        ),
      ));
      expect(tester.getSize(find.byType(AppSkeleton)), const Size(40, 20));
      expect(_alpha(tester), 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_alpha(tester), 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(_alpha(tester), 1);
      // Past one whole pulse it stays.
      await tester.pump(const Duration(milliseconds: 900));
      expect(_alpha(tester), 1);
    });
  }
}
