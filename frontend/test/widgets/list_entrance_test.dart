import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/list_entrance.dart';

/// How visible [finder] is: the product of every fade above it.
double _opacity(WidgetTester tester, Finder finder) {
  var value = 1.0;
  for (final fade in tester.widgetList<FadeTransition>(
    find.ancestor(of: finder, matching: find.byType(FadeTransition)),
  )) {
    value *= fade.opacity.value;
  }
  return value;
}

Widget _list({int count = 12, bool reduceMotion = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 800),
          disableAnimations: reduceMotion,
        ),
        child: Scaffold(
          body: ListView.builder(
            itemCount: count,
            itemExtent: 60,
            itemBuilder: (context, i) =>
                ListEntrance(index: i, child: Text('Row $i')),
          ),
        ),
      ),
    );

void main() {
  testWidgets('every row can be read from its first frame, and settles soon',
      (tester) async {
    await tester.pumpWidget(_list());
    for (var i = 0; i < 12; i++) {
      expect(_opacity(tester, find.text('Row $i')), 1.0, reason: 'Row $i');
    }
    final early = tester.getTopLeft(find.text('Row 7')).dy;
    await tester.pump(const Duration(milliseconds: 300));
    final late = tester.getTopLeft(find.text('Row 7')).dy;
    expect(late, lessThan(early));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Row 7')).dy, late);
  });

  testWidgets('rows brought back by scrolling up appear at once',
      (tester) async {
    await tester.pumpWidget(_list(count: 60));
    await tester.pumpAndSettle();
    // Far enough down that the top rows are dropped by the lazy list.
    await tester.drag(find.byType(ListView), const Offset(0, -2400));
    await tester.pumpAndSettle();
    expect(find.text('Row 5'), findsNothing);
    // Back up, but not all the way: the list is still scrolled.
    await tester.drag(find.byType(ListView), const Offset(0, 2100));
    await tester.pump();
    expect(find.text('Row 8'), findsOneWidget);
    expect(_opacity(tester, find.text('Row 8')), 1.0);
  });

  testWidgets('with reduced motion every row is shown on the first frame',
      (tester) async {
    await tester.pumpWidget(_list(reduceMotion: true));
    for (var i = 0; i < 12; i++) {
      expect(_opacity(tester, find.text('Row $i')), 1.0, reason: 'Row $i');
    }
  });
}
