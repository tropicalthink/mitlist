import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/app_refresh.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';

/// Pull to refresh is the platform's in everything but what it draws: the
/// same pull arms it, the same refresh runs, and the page under it stays.
void main() {
  Future<({int Function() asked, Completer<void> done})> open(
      WidgetTester tester,
      {bool ours = true}) async {
    var asked = 0;
    final done = Completer<void>();
    Future<void> refresh() {
      asked++;
      return done.future;
    }

    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [for (var i = 0; i < 30; i++) Text('line $i')],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ours
            ? AppRefresh(onRefresh: refresh, child: list)
            : RefreshIndicator(onRefresh: refresh, child: list),
      ),
    ));
    return (asked: () => asked, done: done);
  }

  Future<TestGesture> pull(WidgetTester tester, double by) async {
    final gesture = await tester.startGesture(const Offset(200, 100));
    for (var moved = 0.0; moved < by; moved += 10) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    return gesture;
  }

  testWidgets('nothing is drawn until a pull, and the page stays under it',
      (tester) async {
    await open(tester);
    expect(find.byType(BrandSpinner), findsNothing);
    final gesture = await pull(tester, 60);
    expect(find.byType(BrandSpinner), findsOneWidget);
    expect(find.text('line 0'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(BrandSpinner), findsNothing);
  });

  testWidgets('a page nobody pulled goes away without a word', (tester) async {
    await open(tester);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tail turns with the pull: once round when it is all the way',
      (tester) async {
    final page = await open(tester);
    final gesture = await pull(tester, 50);
    double turned() =>
        tester.widget<BrandSpinner>(find.byType(BrandSpinner)).held!.value!;
    final early = turned();
    expect(early, inExclusiveRange(0, 1));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(turned(), greaterThan(early));
    // A quarter of the 600 high page is all the way.
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(turned(), greaterThanOrEqualTo(1));
    expect(page.asked(), 0, reason: 'not before it is let go');
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(page.asked(), 1);
    // Let go: it spins by itself now.
    expect(tester.widget<BrandSpinner>(find.byType(BrandSpinner)).held!.value,
        isNull);
    expect(find.text('line 0'), findsOneWidget);
    page.done.complete();
    await tester.pumpAndSettle();
    expect(find.byType(BrandSpinner), findsNothing);
    expect(page.asked(), 1);
  });

  for (final distance in [60.0, 90.0, 100.0, 110.0, 160.0]) {
    testWidgets(
        'a pull of $distance refreshes exactly when the platform\'s does',
        (tester) async {
      final asked = <bool, int>{};
      for (final ours in [false, true]) {
        final page = await open(tester, ours: ours);
        final gesture = await pull(tester, distance);
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        asked[ours] = page.asked();
        page.done.complete();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
      expect(asked[true], asked[false]);
    });
  }

  testWidgets('it comes down where the platform\'s does', (tester) async {
    Future<double> restsAt({required bool ours}) async {
      final page = await open(tester, ours: ours);
      final gesture = await pull(tester, 160);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final at = tester
          .getCenter(ours
              ? find.byType(BrandSpinner)
              : find.byType(RefreshProgressIndicator))
          .dy;
      page.done.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      return at;
    }

    expect(await restsAt(ours: true), closeTo(await restsAt(ours: false), 1));
  });

  testWidgets('a screen reader hears what the platform\'s says',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final page = await open(tester);
    final gesture = await pull(tester, 160);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel('Refresh'), findsOneWidget);
    page.done.complete();
    await tester.pumpAndSettle();
    semantics.dispose();
  });
}
