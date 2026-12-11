import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/scanner/smart_capture_screen.dart';
import 'package:mitlist/services/scan/capture_quality_service.dart';
import 'package:mitlist/theme/theme.dart';

// The camera's advice ("Hold steady", "Find more light") is read in the
// reader's language, like every other word on the capture screens.

Uint8List _flatGreyPhoto() => Uint8List.fromList(img.encodePng(
    img.Image(width: 200, height: 200)..clear(img.ColorRgb8(128, 128, 128))));

void main() {
  testWidgets('a blurred photo is told to hold steady in German',
      (tester) async {
    final bytes = _flatGreyPhoto();
    final quality = const CaptureQualityService().assess(bytes);

    await tester.pumpWidget(MaterialApp(
      theme: MitlistTheme.light,
      locale: const Locale('de'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: SmartCaptureScreen(
        title: 'Liste',
        originalPath: 'photo.png',
        originalBytes: bytes,
        processedBytes: bytes,
        quality: quality,
      ),
    ));
    await tester.pump();

    expect(find.text('Ruhig halten'), findsOneWidget);
    expect(find.text('Hold steady'), findsNothing);
  });
}
