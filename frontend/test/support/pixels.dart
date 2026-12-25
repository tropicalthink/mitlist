import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// [child] as it is drawn in the top left corner of a [size] sheet of paper:
/// its pixels, four bytes each. [wait] lets something read outside the test's
/// clock (a file, an SVG) arrive first.
Future<Uint8List> pixelsOf(WidgetTester tester, Widget child, Size size,
    {bool wait = false, Color paper = const Color(0xFFFFFCF7)}) async {
  final key = GlobalKey();
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: key,
        child: SizedBox.fromSize(
          size: size,
          child: ColoredBox(
            color: paper,
            child: Align(alignment: Alignment.topLeft, child: child),
          ),
        ),
      ),
    ),
  ));
  if (wait) {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
    }
  }
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  }))!;
}

/// The share of pixels that differ by more than an edge's smoothing does.
double pixelsApart(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var apart = 0;
  for (var i = 0; i < a.length; i += 4) {
    for (var c = 0; c < 4; c++) {
      if ((a[i + c] - b[i + c]).abs() > 48) {
        apart++;
        break;
      }
    }
  }
  return apart / (a.length / 4);
}
