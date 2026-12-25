import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/brand/brand_mark.dart';

import '../../../tool/gen_brand_drawings.dart';
import '../../support/pixels.dart';

/// The squirrel and the name are painted by the app from brand/mark, the
/// one drawing: never from a copy that could drift, and never redrawn.
void main() {
  String master(String file) => File('../brand/mark/$file').readAsStringSync();

  test('brand_drawings.dart is what the tool writes from brand/mark', () {
    expect(
      File('lib/widgets/brand/brand_drawings.dart').readAsStringSync(),
      brandDrawingsSource(master),
      reason: 'run: dart run tool/gen_brand_drawings.dart',
    );
  });

  const ink = Color(0xFF221B17);
  for (final (name, file, size, widget) in <(String, String, Size, Widget)>[
    (
      'the squirrel',
      'squirrel.svg',
      Size.square(256),
      BrandSquirrel(size: 256),
    ),
    (
      'the small squirrel',
      'squirrel-small.svg',
      Size.square(39),
      BrandSquirrel(size: 39),
    ),
    (
      'the name',
      'wordmark.svg',
      Size(380, 102),
      BrandName(height: 102, ink: ink),
    ),
    (
      'the two together',
      'lockup.svg',
      Size(902, 256),
      BrandLockup(height: 256, ink: ink),
    ),
  ]) {
    testWidgets('$name is painted as $file draws it', (tester) async {
      // Sharp enough that a shape out of place shows, at any size.
      tester.view.devicePixelRatio = size.height < 100 ? 8 : 2;
      tester.view.physicalSize = const Size(2000, 1200);
      addTearDown(tester.view.reset);
      final drawn = await pixelsOf(
          tester,
          SvgPicture.string(master(file),
              width: size.width, height: size.height),
          size,
          wait: true);
      final painted = await pixelsOf(tester, widget, size);
      expect(pixelsApart(painted, drawn), lessThan(0.002));
    });
  }

  testWidgets('under 40 px it is the squirrel with the bigger acorn',
      (tester) async {
    expect(BrandSquirrel.drawingFor(39), same(BrandDrawing.squirrelSmall));
    expect(BrandSquirrel.drawingFor(40), same(BrandDrawing.squirrel));
  });

  Widget app(Widget child, {bool dark = false}) => MaterialApp(
        theme: dark ? MitlistTheme.dark : MitlistTheme.light,
        home: Scaffold(body: Center(child: child)),
      );

  testWidgets('the name is said once, as "mitlist"', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final mark in const [
      BrandName(height: 40, header: true),
      BrandLockup(height: 64, header: true),
      BrandLockup(height: 64, header: true, squirrel: BrandSquirrel(size: 64)),
    ]) {
      await tester.pumpWidget(app(mark));
      expect(find.bySemanticsLabel('mitlist'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('mitlist')),
          matchesSemantics(label: 'mitlist', isHeader: true));
    }
    semantics.dispose();
  });

  testWidgets(
      'the name is in the theme\'s ink and its first dot stays the '
      'squirrel\'s orange', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const size = Size(380, 102);
    for (final dark in [false, true]) {
      final theme = dark ? MitlistTheme.dark : MitlistTheme.light;
      final px = await pixelsOf(
          tester, Theme(data: theme, child: const BrandName(height: 102)), size,
          paper: theme.colorScheme.surface);
      Color at(int x, int y) {
        final i = (y * size.width.toInt() + x) * 4;
        return Color.fromARGB(px[i + 3], px[i], px[i + 1], px[i + 2]);
      }

      // The stem of the m, the dot of the first i, the dot of the second.
      expect(at(10, 80), theme.colorScheme.onSurface);
      expect(at(125, 13), const Color(0xFFF97316));
      expect(at(244, 13), theme.colorScheme.onSurface);
    }
  });
}
