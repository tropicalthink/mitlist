import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/brand/brand_mark.dart';
import 'package:mitlist/widgets/scan_code.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// A code must scan before it may be pretty. What is held here is what was
/// tried with two decoders on the rendered pictures (the plain code beside
/// it, small, blurred, tilted): the squirrel only where the code has room,
/// the most correction under it, a tile under a sixteenth of the code.
void main() {
  // The hosted app's link with the longest code the server makes
  // (ADJECTIVE-NOUN-13 letters), and a long address of someone's own server.
  const hosted = 'https://app.mitlist.me/join/WONDERFUL-NOTEBOOK-ABCDEFGHJKMNP';
  const own =
      'https://mitlist.the-household-on-the-hill.example-family.co.uk:8443'
      '/join/WONDERFUL-NOTEBOOK-ABCDEFGHJKMNP';

  test('with room it has the squirrel, over the most correction there is', () {
    for (final ratio in [2.0, 2.625, 3.0]) {
      // The invite sheet's code and the code page's on a phone.
      for (final (data, size) in [
        (hosted, 192.0),
        (hosted, 264.0),
        (own, 264.0)
      ]) {
        final plan = ScanCode.plan(data, size: size, ratio: ratio)!;
        expect(plan.code.errorCorrectLevel, QrErrorCorrectLevel.H);
        expect(plan.tile, greaterThan(0), reason: '$size at $ratio');
        expect(plan.square, greaterThanOrEqualTo(ScanCode.roomySquare));
      }
    }
  });

  test('without room it is the plain code it always was', () {
    for (final (data, size, ratio) in [
      // Onboarding's small code.
      (hosted, 132.0, 3.0),
      (own, 132.0, 3.0),
      // A long address in the invite sheet.
      (own, 192.0, 3.0),
      // The sheet on a desktop screen, where a square is three pixels.
      (hosted, 192.0, 1.0),
    ]) {
      final plan = ScanCode.plan(data, size: size, ratio: ratio)!;
      expect(plan.tile, 0, reason: '$size at $ratio');
      expect(plan.code.errorCorrectLevel, QrErrorCorrectLevel.M);
    }
  });

  test('the tile is whole squares on the grid, under a sixteenth of the code',
      () {
    for (var version = 1; version <= 40; version++) {
      final squares = 17 + version * 4;
      final tile = ScanCode.tileSquares(squares);
      expect(tile.isOdd, isTrue, reason: 'on the grid of $squares');
      expect(tile * tile / (squares * squares), lessThanOrEqualTo(1 / 16));
      if (version > 2) expect(tile / squares, greaterThan(0.18));
    }
  });

  test('squares are whole pixels and stay out of the paper round them', () {
    bool whole(double pixels) => (pixels - pixels.roundToDouble()).abs() < 1e-6;
    for (final data in [hosted, own, 'https://lists.example.org/connect']) {
      for (final ratio in [1.0, 1.5, 2.0, 2.625, 3.0, 3.5]) {
        for (var size = 120.0; size <= 320; size += 7) {
          for (final padding in [10.0, 16.0]) {
            final plan = ScanCode.plan(data,
                size: size, padding: padding, ratio: ratio)!;
            final why = '$size, $padding, $ratio';
            expect(whole(plan.square * ratio), isTrue, reason: why);
            expect(whole(plan.at * ratio), isTrue, reason: why);
            expect(plan.at, greaterThanOrEqualTo(padding - 1 / ratio),
                reason: why);
            expect(plan.at + plan.square * plan.code.moduleCount,
                lessThanOrEqualTo(size - padding + 1e-9),
                reason: why);
          }
        }
      }
    }
  });

  Widget page(Widget child, {bool dark = false, double ratio = 3}) =>
      MaterialApp(
        theme: dark ? MitlistTheme.dark : MitlistTheme.light,
        home: MediaQuery(
          data: MediaQueryData(devicePixelRatio: ratio),
          child: Scaffold(body: Center(child: child)),
        ),
      );

  testWidgets(
      'the squirrel sits in the very middle, a square of paper round it',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(page(const ScanCode(
        data: hosted, size: 192, semanticsLabel: 'Invite QR code')));
    final plan = ScanCode.plan(hosted, size: 192, ratio: 3)!;
    final code = tester.getRect(find.byType(QrImageView));
    final squirrel = tester.getRect(find.byType(BrandSquirrel));
    expect(tester.getSize(find.byType(ScanCode)), const Size.square(192));
    expect(code.width, closeTo(plan.square * plan.code.moduleCount, 1e-6));
    expect(code.height, closeTo(code.width, 1e-6));
    expect(squirrel.center.dx, closeTo(code.center.dx, 1e-6));
    expect(squirrel.center.dy, closeTo(code.center.dy, 1e-6));
    expect(squirrel.width, closeTo((plan.tile - 2) * plan.square, 1e-6));
    // Said once, as the code; the squirrel says nothing.
    expect(find.bySemanticsLabel('Invite QR code'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('ink on paper in the dark too: a camera reads dark on light',
      (tester) async {
    await tester
        .pumpWidget(page(const ScanCode(data: hosted, size: 192), dark: true));
    final ground = tester.widget<ColoredBox>(find
        .descendant(
            of: find.byType(ScanCode), matching: find.byType(ColoredBox))
        .first);
    expect(ground.color, ScanCode.paper);
    final view = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(view.eyeStyle.color, ScanCode.ink);
    expect(view.dataModuleStyle.color, ScanCode.ink);
    expect(view.backgroundColor, ScanCode.paper);
  });

  testWidgets('a code without room has no squirrel and keeps its size',
      (tester) async {
    await tester.pumpWidget(page(const ScanCode(data: hosted, size: 132)));
    expect(find.byType(BrandSquirrel), findsNothing);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(tester.getSize(find.byType(ScanCode)), const Size.square(132));
  });

  testWidgets('more than a code holds: what the place says instead',
      (tester) async {
    await tester.pumpWidget(page(ScanCode(
      data: 'https://example.org/${'x' * 3000}',
      size: 192,
      unreadable: (_) => const Text('No code'),
    )));
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('No code'), findsOneWidget);
    expect(tester.getSize(find.byType(ScanCode)), const Size.square(192));
  });
}
