import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/scan_code.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// The codes people scan, as pictures for a decoder (brand-tmp/app/qr):
/// each place's size, the links the app makes, as they were and as they are.
/// Runs only with SCAN_CODES set to a folder.
final _out = Platform.environment['SCAN_CODES'];

/// The hosted app's link with the longest code the server makes, a long
/// address of someone's own server, and that server's code for the phone.
const links = {
  'hosted': 'https://app.mitlist.me/join/WONDERFUL-NOTEBOOK-ABCDEFGHJKMNP',
  'own': 'https://mitlist.the-household-on-the-hill.example-family.co.uk:8443'
      '/join/WONDERFUL-NOTEBOOK-ABCDEFGHJKMNP',
  'connect': 'https://lists.the-household-on-the-hill.example.org/connect',
};

void main() {
  final key = GlobalKey();

  Future<void> shoot(WidgetTester tester, String name, Widget code,
      {required bool dark, double ratio = 3}) async {
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? MitlistTheme.dark : MitlistTheme.light,
      home: RepaintBoundary(
        key: key,
        child: Scaffold(body: Center(child: code)),
      ),
    ));
    // A change of theme is eased in: wait until it is there.
    await tester.pump(const Duration(seconds: 1));
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: ratio);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out!).createSync(recursive: true);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  // Each place as it was: (size, what it drew).
  Widget before(String place, String data, bool dark) => switch (place) {
        'sheet' => QrImageView(
            data: data,
            size: 192,
            backgroundColor: Colors.transparent,
            eyeStyle: QrEyeStyle(color: dark ? Colors.white : Colors.black),
            dataModuleStyle:
                QrDataModuleStyle(color: dark ? Colors.white : Colors.black),
            errorCorrectionLevel: QrErrorCorrectLevel.M,
          ),
        'onboarding' => Container(
            color: ScanCode.paper,
            padding: const EdgeInsets.all(8),
            child: QrImageView(
              data: data,
              size: 132,
              backgroundColor: Colors.transparent,
              eyeStyle: const QrEyeStyle(color: ScanCode.ink),
              dataModuleStyle: const QrDataModuleStyle(color: ScanCode.ink),
              errorCorrectionLevel: QrErrorCorrectLevel.M,
            ),
          ),
        'connect' => ColoredBox(
            color: Colors.white,
            child: QrImageView(
                data: data, size: 220, padding: const EdgeInsets.all(16)),
          ),
        _ => Container(
            color: Colors.white,
            padding: const EdgeInsets.all(16),
            child: QrImageView(
              data: data,
              size: 264,
              backgroundColor: Colors.white,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
            ),
          ),
      };

  Widget after(String place, String data) => switch (place) {
        'sheet' => ScanCode(data: data, size: 192),
        'onboarding' => Container(
            color: ScanCode.paper,
            padding: const EdgeInsets.all(8),
            child: ScanCode(data: data, size: 132),
          ),
        'connect' => ScanCode(data: data, size: 220, padding: 16),
        _ => Container(
            color: ScanCode.paper,
            padding: const EdgeInsets.all(16),
            child: ScanCode(data: data, size: 264),
          ),
      };

  testWidgets('codes for the decoder', (tester) async {
    addTearDown(tester.view.reset);
    for (final ratio in [1.0, 2.0, 2.625, 3.0]) {
      tester.view.physicalSize = Size(360 * ratio, 360 * ratio);
      tester.view.devicePixelRatio = ratio;
      for (final dark in [false, true]) {
        final theme = dark ? 'dark' : 'light';
        for (final (place, link) in [
          ('sheet', 'hosted'),
          ('sheet', 'own'),
          ('onboarding', 'hosted'),
          ('onboarding', 'own'),
          ('code-page', 'hosted'),
          ('code-page', 'own'),
          ('connect', 'connect'),
        ]) {
          final data = links[link]!;
          await shoot(tester, 'before-$place-$link-$theme-x$ratio',
              before(place, data, dark),
              dark: dark, ratio: ratio);
          await shoot(
              tester, 'after-$place-$link-$theme-x$ratio', after(place, data),
              dark: dark, ratio: ratio);
        }
      }
    }
  }, skip: _out == null);
}
