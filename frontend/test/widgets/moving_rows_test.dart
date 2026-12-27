import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/moving_rows.dart';
import 'package:mitlist/widgets/steady_sliver.dart';

/// A page whose rows come and go while it is looked at: nothing in it jumps.
void main() {
  late StateSetter set;
  var ids = <String>[];
  Object view = 'all';
  var note = 100.0;
  final page = ScrollController();

  Future<void> open(WidgetTester tester, {bool still = false}) async {
    ids = ['a', 'b', 'c'];
    view = 'all';
    note = 100;
    tester.view
      ..physicalSize = const Size(390, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
            size: const Size(390, 600), disableAnimations: still),
        child: StatefulBuilder(builder: (context, setState) {
          set = setState;
          return CustomScrollView(
            controller: page,
            slivers: [
              SteadySliver(child: SizedBox(height: note)),
              MovingRows(
                view: view,
                rows: [
                  for (final id in ids)
                    (
                      id: id,
                      build: () => SizedBox(height: 50, child: Text(id)),
                    ),
                ],
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 900)),
            ],
          );
        }),
      ),
    ));
  }

  double top(WidgetTester tester, String id) =>
      tester.getTopLeft(find.text(id)).dy;

  testWidgets('a row that goes closes its room and the rest follows',
      (tester) async {
    await open(tester);
    expect(top(tester, 'c'), 200);
    set(() => ids = ['a', 'c']);
    await tester.pump();
    // In the first frame everything stands where it stood.
    expect(top(tester, 'b'), 150);
    expect(top(tester, 'c'), 200);
    var last = 200.0;
    while (find.text('b').evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(top(tester, 'c'), lessThanOrEqualTo(last));
      last = top(tester, 'c');
    }
    expect(last, 150);
  });

  testWidgets('a row that comes makes its room among the others',
      (tester) async {
    await open(tester);
    set(() => ids = ['a', 'new', 'b', 'c']);
    await tester.pump();
    expect(top(tester, 'b'), 150);
    await tester.pump(const Duration(milliseconds: 60));
    expect(top(tester, 'b'), inExclusiveRange(150, 200));
    await tester.pumpAndSettle();
    expect(top(tester, 'new'), 150);
    expect(top(tester, 'b'), 200);
  });

  testWidgets('one taken back on its way out stays', (tester) async {
    await open(tester);
    set(() => ids = ['a', 'c']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    set(() => ids = ['a', 'b', 'c']);
    await tester.pumpAndSettle();
    expect([for (final id in ids) top(tester, id)], [100, 150, 200]);
    expect(find.text('b'), findsOneWidget);
  });

  testWidgets('another view, and reduced motion, are there at once',
      (tester) async {
    await open(tester);
    set(() {
      view = 'kitchen';
      ids = ['c'];
    });
    await tester.pump();
    expect(top(tester, 'c'), 100);
    expect(find.text('a'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await open(tester, still: true);
    set(() => ids = ['c']);
    await tester.pump();
    expect(top(tester, 'c'), 100);
    expect(find.text('a'), findsNothing);
  });

  testWidgets('what is read stays when the box above it grows out of sight',
      (tester) async {
    await open(tester);
    page.jumpTo(120);
    await tester.pump();
    final before = top(tester, 'b');
    set(() => note = 180);
    await tester.pump();
    expect(top(tester, 'b'), before);
    set(() => note = 60);
    await tester.pump();
    expect(top(tester, 'b'), before);
  });
}
