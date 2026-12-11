import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/ocr_provider.dart';
import 'package:mitlist/screens/scanner/document_photo_reader.dart';
import 'package:mitlist/screens/scanner/smart_capture_screen.dart';
import 'package:mitlist/services/scan/capture_quality_service.dart';
import 'package:mitlist/services/scan/ocr_service.dart';
import 'package:mitlist/services/scan/ppocr_processor.dart'
    show OcrLexiconEntry;
import 'package:mitlist/services/scan/scan_models.dart';

/// Money is a tab: its page lives in a shell branch's navigator, while the
/// "reading" panel opens over the whole app. Closing the panel must not take
/// the Money page with it, or the expense sheet never opens and the panel
/// stays up for good.
void main() {
  testWidgets(
      'a receipt read from a tab closes the reading panel and stays '
      'on the tab', (tester) async {
    final ocr = _FakeOcr();
    final reads = <DocumentPhoto<String>?>[];
    var stillOnMoney = false;

    final router = GoRouter(
      initialLocation: '/money',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, __, shell) => shell,
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/money',
                builder: (_, __) => Consumer(
                  builder: (context, ref, _) => Scaffold(
                    body: Column(children: [
                      const Text('MONEY'),
                      TextButton(
                        onPressed: () async {
                          reads.add(await readDocumentPhoto<String>(
                            context,
                            ref,
                            capture: _capture,
                            readingMessage: 'Reading the receipt',
                            interpret: (lines) async => lines.first.text,
                          ));
                          stillOnMoney = context.mounted;
                        },
                        child: const Text('Scan'),
                      ),
                    ]),
                  ),
                ),
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/lists', builder: (_, __) => const Text('LISTS')),
            ]),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [ocrServiceProvider.overrideWithValue(ocr)],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.tap(find.text('Scan'));
    await tester.pump();
    expect(find.text('Reading the receipt'), findsOneWidget);

    ocr.answer.complete(const [OcrLine(text: 'TOTAL 4.20')]);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Reading the receipt'), findsNothing);
    expect(find.text('MONEY'), findsOneWidget);
    expect(reads.single?.result, 'TOTAL 4.20');
    expect(stillOnMoney, isTrue, reason: 'the expense sheet opens from here');
  });
}

final _capture = SmartCaptureResult(
  originalPath: 'receipt.jpg',
  originalBytes: Uint8List(4),
  processedBytes: Uint8List(4),
  quality: const CaptureQualityResult(
    level: CaptureQualityLevel.good,
    score: 1,
    hint: '',
    sharpness: 1,
    brightness: 1,
    contrast: 1,
    glareRatio: 0,
  ),
);

class _FakeOcr implements OcrService {
  final answer = Completer<List<OcrLine>>();

  @override
  Future<List<OcrLine>> recognise(
    Uint8List imageBytes, {
    List<OcrLexiconEntry> lexicon = const [],
    OcrPageKind kind = OcrPageKind.list,
  }) =>
      answer.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
