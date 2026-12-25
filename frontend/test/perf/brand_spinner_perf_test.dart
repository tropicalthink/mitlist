// What the spinner costs while it turns: each frame repaints its own small
// layer and rebuilds nothing, also with a screen full of them. Prints its
// numbers (a widget test in debug mode: compare runs, not phones).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';
import 'package:mitlist/widgets/spinner.dart';

import 'perf_probe.dart';

void main() {
  Future<List<int>> turn(WidgetTester tester, {int frames = 150}) async {
    final times = <int>[];
    final watch = Stopwatch();
    // Two turns at 60 frames a second.
    for (var i = 0; i < frames; i++) {
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(microseconds: 16667));
      times.add(watch.elapsedMicroseconds);
    }
    return times..sort();
  }

  String ms(int micros) => (micros / 1000).toStringAsFixed(2);

  testWidgets('one spinner on a page: a frame rebuilds nothing',
      (tester) async {
    tester.view.physicalSize = const Size(360, 760) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      home: Scaffold(
        body: Column(
          children: [
            for (var i = 0; i < 12; i++) ListTile(title: Text('Line $i')),
            const AppSpinner.page(),
          ],
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    final builds = BuildCounter()..start();
    final frames = await turn(tester);
    builds.stop();

    final layer = find
        .descendant(
            of: find.byType(BrandSpinner),
            matching: find.byType(RepaintBoundary))
        .first;
    final boundary = tester.renderObject<RenderRepaintBoundary>(layer);
    final raster = <int>[];
    await tester.runAsync(() async {
      for (var i = 0; i < 20; i++) {
        final watch = Stopwatch()..start();
        final image = await boundary.toImage(pixelRatio: 3);
        raster.add(watch.elapsedMicroseconds);
        image.dispose();
      }
    });
    raster.sort();
    final size = boundary.size * 3;

    // ignore: avoid_print
    print('PERF one spinner (150 frames): build+layout+paint median '
        '${ms(frames[frames.length ~/ 2])} ms, p90 '
        '${ms(frames[(frames.length * 0.9).floor()])} ms; its layer '
        '${size.width.round()}x${size.height.round()} px drawn in '
        '${ms(raster[raster.length ~/ 2])} ms (median of 20); '
        'builds=${builds.total}');

    expect(builds.total, 0, reason: builds.top());
    expect(frames[(frames.length * 0.9).floor()] / 1000,
        lessThan(4 * slowMachine));
  });

  testWidgets('a screen of busy buttons and rows still rebuilds nothing',
      (tester) async {
    tester.view.physicalSize = const Size(360, 760) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      home: Scaffold(
        body: ListView(
          children: [
            for (var i = 0; i < 6; i++)
              Padding(
                padding: const EdgeInsets.all(8),
                child: AppButton(
                    text: 'Save $i', isLoading: true, onPressed: () {}),
              ),
            for (var i = 0; i < 6; i++)
              ListTile(
                title: Text('Line $i'),
                trailing: const AppSpinner(size: AppSpinnerSize.sm),
              ),
          ],
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BrandSpinner).evaluate().length, greaterThan(8));
    final builds = BuildCounter()..start();
    final frames = await turn(tester);
    builds.stop();
    // ignore: avoid_print
    print('PERF ${find.byType(BrandSpinner).evaluate().length} spinners '
        '(150 frames): build+layout+paint median '
        '${ms(frames[frames.length ~/ 2])} ms, p90 '
        '${ms(frames[(frames.length * 0.9).floor()])} ms; '
        'builds=${builds.total}');
    expect(builds.total, 0, reason: builds.top());
    expect(frames[(frames.length * 0.9).floor()] / 1000,
        lessThan(8 * slowMachine));
  });
}
