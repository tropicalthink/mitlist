import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:mitlist/widgets/brand/brand_mark.dart';
import 'package:mitlist/widgets/brand/squirrel_act.dart';
import 'package:mitlist/widgets/brand/squirrel_motion.dart';
import 'package:mitlist/widgets/brand/squirrel_player.dart';

import '../../support/pixels.dart';

/// Where the squirrel moves: the still drawing first, the act over it in the
/// same place when it has arrived, nothing for someone who turned motion
/// off, and never a word to a screen reader.
void main() {
  Widget page(Widget child, {bool reduced = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: child),
        ),
      );

  /// Lets the act's file be read (outside the test's clock) and fade in.
  Future<void> arrive(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
  }

  void moving() {
    squirrelMoves = true;
    addTearDown(() => squirrelMoves = false);
  }

  for (final act in SquirrelAct.values) {
    test('${act.file}.json is brand/motion\'s own, byte for byte', () {
      expect(
        File(act.asset).readAsBytesSync(),
        File('../brand/motion/${act.file}.json').readAsBytesSync(),
        reason: 'copy it again from brand/motion',
      );
    });
  }

  testWidgets('a widget test has a still squirrel unless it asks',
      (tester) async {
    expect(squirrelMoves, isFalse);
    await tester.pumpWidget(
        page(const SquirrelMotion(act: SquirrelAct.idle, size: 120)));
    await arrive(tester);
    await tester.pumpAndSettle();
    expect(find.byType(BrandSquirrel), findsOneWidget);
    expect(find.byType(Lottie), findsNothing);
  });

  testWidgets('the still drawing stands at once, then the act takes over',
      (tester) async {
    moving();
    await tester.pumpWidget(
        page(const SquirrelMotion(act: SquirrelAct.idle, size: 120)));
    expect(find.byType(BrandSquirrel), findsOneWidget);
    expect(find.byType(Lottie), findsNothing);
    expect(tester.getSize(find.byType(SquirrelMotion)), const Size(120, 120));

    await arrive(tester);
    expect(find.byType(Lottie), findsOneWidget);
    expect(find.byType(BrandSquirrel), findsNothing);
    // Its room in the page is still the drawing's.
    expect(tester.getSize(find.byType(SquirrelMotion)), const Size(120, 120));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'it loops');
  });

  for (final act in [SquirrelAct.idle, SquirrelAct.trick]) {
    testWidgets(
        'the first frame of ${act.file} is the mark itself, where the mark '
        'stands', (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      const size = 256.0, room = Size(360, 360);
      Widget placed(Widget child) => Padding(
            padding: const EdgeInsets.all(40),
            child: SizedBox.square(
              dimension: size,
              child: Stack(clipBehavior: Clip.none, children: [child]),
            ),
          );
      final still =
          await pixelsOf(tester, placed(const BrandSquirrel(size: size)), room);
      final composition =
          (await tester.runAsync(() => AssetLottie(act.asset).load()))!;
      final first = await pixelsOf(
          tester,
          placed(Positioned.fromRect(
            rect: SquirrelMotion.filmBox(size),
            child: Lottie(
              composition: composition,
              controller: const AlwaysStoppedAnimation(0),
              fit: BoxFit.fill,
            ),
          )),
          room);
      // Edges are smoothed a little differently; no shape is elsewhere.
      expect(pixelsApart(first, still), lessThan(0.01));
    });
  }

  testWidgets('the trick plays once for a tap and comes to rest',
      (tester) async {
    moving();
    await tester.pumpWidget(
        page(const SquirrelMotion(act: SquirrelAct.trick, size: 120)));
    await arrive(tester);
    expect(find.byType(Lottie), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'it waits');

    await tester.tap(find.byType(SquirrelMotion));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a tap before the trick has arrived is played when it has',
      (tester) async {
    moving();
    await tester.pumpWidget(
        page(const SquirrelMotion(act: SquirrelAct.trick, size: 120)));
    await tester.tap(find.byType(SquirrelMotion));
    await arrive(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('with reduced motion the drawing stands still', (tester) async {
    moving();
    for (final act in SquirrelAct.values) {
      await tester
          .pumpWidget(page(SquirrelMotion(act: act, size: 120), reduced: true));
      await arrive(tester);
      await tester.tap(find.byType(SquirrelMotion));
      await tester.pumpAndSettle();
      expect(find.byType(BrandSquirrel), findsOneWidget);
      expect(find.byType(Lottie), findsNothing);
    }
  });

  testWidgets('motion turned off while it plays stops it', (tester) async {
    moving();
    const squirrel = SquirrelMotion(act: SquirrelAct.idle, size: 120);
    await tester.pumpWidget(page(squirrel));
    await arrive(tester);
    expect(find.byType(Lottie), findsOneWidget);
    await tester.pumpWidget(page(squirrel, reduced: true));
    await tester.pumpAndSettle();
    expect(find.byType(BrandSquirrel), findsOneWidget);
    expect(find.byType(Lottie), findsNothing);
  });

  testWidgets('it says nothing to a screen reader and is no button',
      (tester) async {
    moving();
    final semantics = tester.ensureSemantics();
    for (final act in SquirrelAct.values) {
      await tester.pumpWidget(page(Semantics(
        container: true,
        label: 'around',
        child: SquirrelMotion(act: act, size: 120),
      )));
      await arrive(tester);
      final around = tester.getSemantics(find.bySemanticsLabel('around'));
      expect(around, matchesSemantics(label: 'around'), reason: act.name);
      expect(around.childrenCount, 0, reason: act.name);
      await tester.pumpWidget(const SizedBox());
    }
    semantics.dispose();
  });
}
