import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/animations.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';
import 'package:mitlist/widgets/spinner.dart';

import '../../perf/perf_probe.dart';
import '../../support/pixels.dart';

/// The spinner is the kit's (brand/tools/spinner.mjs): the same shapes, the
/// same motion number for number, painted by the app in a layer of its own.
void main() {
  final kit =
      jsonDecode(File('../brand/motion/spinner.json').readAsStringSync())
          as Map<String, dynamic>;

  test('the motion is the kit\'s, number for number', () {
    expect(MitlistAnimations.spinnerTurn.inMilliseconds, kit['turnMs']);
    expect(SpinnerMotion.box, kit['box']);
    expect(SpinnerMotion.swish, kit['swish']);
    expect(SpinnerMotion.nod, kit['nod']);
    expect(SpinnerMotion.late, kit['late']);
    final tail = (kit['tail'] as List).cast<num>();
    final acorn = (kit['acorn'] as List).cast<num>();
    expect(tail, hasLength(51));
    expect(acorn, hasLength(51));
    for (var i = 0; i <= 50; i++) {
      expect(SpinnerMotion.tailAt(i / 50), closeTo(tail[i], 0.005),
          reason: 'tail at $i/50');
      expect(SpinnerMotion.acornAt(i / 50), closeTo(acorn[i], 0.005),
          reason: 'acorn at $i/50');
    }
  });

  test('the parts turn round the points the kit turns them round', () {
    final svg = File('../brand/mark/spinner.svg').readAsStringSync();
    Offset origin(String of) {
      final m = RegExp('$of\\{[^}]*transform-origin:([\\d.]+)px ([\\d.]+)px')
          .allMatches(svg)
          .last;
      return Offset(double.parse(m[1]!), double.parse(m[2]!));
    }

    expect(SpinnerMotion.tailMiddle, origin(r'\.sq-t,\.sq-a'));
    expect(SpinnerMotion.acornMiddle, origin(r'\.sq-a'));
  });

  test('a spinner let go of goes on from where it stood', () {
    for (final degrees in [0.0, 1, 45, 90, 180, 269.5, 359, 432, 725]) {
      final t = SpinnerMotion.timeAt(degrees.toDouble());
      expect(t, inInclusiveRange(0, 1));
      expect(SpinnerMotion.tailAt(t), closeTo(degrees % 360, 0.01));
    }
  });

  Widget page(Widget child, {bool reduced = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: child),
        ),
      );

  for (final (name, file, ink) in [
    ('in colour', 'spinner-still.svg', null),
    ('in one ink', 'spinner-one-colour.svg', Color(0xFF221B17)),
  ]) {
    testWidgets('it is painted $name as the kit draws it', (tester) async {
      tester.view.devicePixelRatio = 4;
      tester.view.physicalSize = const Size(1200, 1200);
      addTearDown(tester.view.reset);
      const size = Size.square(64);
      // The kit's still drawing has the first moment's lean; its moving one
      // stands as the mark has it where nothing animates (flutter_svg).
      final held = ValueNotifier<double?>(0);
      final master = File('../brand/mark/$file').readAsStringSync();
      final drawn = await pixelsOf(
          tester,
          SvgPicture.string(
              master.replaceAll(RegExp(r'<style>.*?</style>'), ''),
              width: 64,
              height: 64),
          size,
          wait: true);
      final painted = await pixelsOf(
          tester,
          page(
              BrandSpinner(size: 64, ink: ink, held: ink == null ? held : null),
              reduced: ink != null),
          size);
      expect(pixelsApart(painted, drawn), lessThan(0.004));
    });
  }

  testWidgets('it turns in a layer of its own and rebuilds nothing',
      (tester) async {
    await tester.pumpWidget(page(const AppSpinner()));
    expect(tester.getSize(find.byType(BrandSpinner)), const Size(24, 24));
    expect(
        find.descendant(
            of: find.byType(BrandSpinner),
            matching: find.byType(RepaintBoundary)),
        findsOneWidget);
    final builds = BuildCounter()..start();
    for (var i = 0; i < 75; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    builds.stop();
    expect(builds.total, 0, reason: builds.top());
    expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
  });

  testWidgets('with reduced motion it stands as the mark has it and breathes',
      (tester) async {
    await tester.pumpWidget(page(const AppSpinner(), reduced: true));
    final fade = find.descendant(
        of: find.byType(BrandSpinner), matching: find.byType(FadeTransition));
    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
    expect(opacity(), 1);
    await tester.pump(MitlistAnimations.spinnerBreath ~/ 2);
    expect(opacity(), closeTo(0.45, 0.01));
    await tester.pump(MitlistAnimations.spinnerBreath ~/ 2);
    expect(opacity(), closeTo(1, 0.01));

    // Motion back on: it turns, and no longer fades.
    await tester.pumpWidget(page(const AppSpinner()));
    expect(fade, findsNothing);
  });

  testWidgets('each size is its own, in the middle of the room it is given',
      (tester) async {
    for (final (size, side) in [
      (AppSpinnerSize.sm, 16.0),
      (AppSpinnerSize.md, 24.0),
      (AppSpinnerSize.lg, 32.0),
    ]) {
      await tester.pumpWidget(page(AppSpinner(size: size)));
      expect(tester.getSize(find.byType(AppSpinner)), Size.square(side));
      // A box that held another spinner keeps its size.
      await tester.pumpWidget(page(SizedBox.square(
        dimension: 40,
        child: AppSpinner(size: size),
      )));
      expect(tester.getSize(find.byType(AppSpinner)), const Size.square(40));
      expect(tester.getSize(find.byType(BrandSpinner)), Size.square(side));
      expect(tester.getCenter(find.byType(BrandSpinner)),
          tester.getCenter(find.byType(AppSpinner)));
    }
    await tester.pumpWidget(page(const AppSpinner.page()));
    expect(tester.getSize(find.byType(AppSpinner)), const Size.square(36));
    expect(tester.getSize(find.byType(BrandSpinner)), const Size.square(32));
  });

  testWidgets(
      'to a screen reader it is the loading spinner the platform\'s was',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
        page(const CircularProgressIndicator(semanticsLabel: 'Reading')));
    final theirs = tester
        .getSemantics(find.byType(CircularProgressIndicator))
        .getSemanticsData();
    await tester.pumpWidget(page(const AppSpinner(semanticsLabel: 'Reading')));
    final ours =
        tester.getSemantics(find.byType(BrandSpinner)).getSemanticsData();
    expect(ours.label, theirs.label);
    expect(ours.role, theirs.role);
    expect(ours.role, SemanticsRole.loadingSpinner);
    expect(ours.value, theirs.value);
    expect(ours.flagsCollection, theirs.flagsCollection);
    semantics.dispose();
  });

  testWidgets('a busy solid button spins in its label\'s one ink',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: AppButton(text: 'Save', isLoading: true, onPressed: () {}),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    final spinner = tester.widget<BrandSpinner>(find.byType(BrandSpinner));
    expect(spinner.size, 16);
    expect(spinner.ink, isNotNull);
  });
}
