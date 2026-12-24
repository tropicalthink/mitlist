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

  testWidgets('a receipt that could not be read keeps its photo',
      (tester) async {
    final ocr = _FakeOcr();
    final reads = <DocumentPhoto<int>?>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [ocrServiceProvider.overrideWithValue(ocr)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () async => reads.add(await readDocumentPhoto<int>(
                context,
                ref,
                capture: _capture,
                readingMessage: 'Reading the receipt',
                interpret: (lines) async => lines.length,
                keepPhoto: true,
              )),
              child: const Text('Scan'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Scan'));
    await tester.pump();
    ocr.answer.completeError(StateError('The scanner stopped.'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Reading the receipt'), findsNothing);
    expect(reads.single?.capture, _capture);
    expect(reads.single?.result, 0);
  });

  // The panel is closed by removing that panel, never by popping whatever
  // is on top: a page pushed mid-read (a tapped notification) must stay, and
  // a page swap (a deleted household, sign-out, a widget shortcut) that took
  // the panel away with the list must leave the new page alone.
  for (final (name, move, expected) in [
    (
      'a page pushed meanwhile',
      (GoRouter r) => unawaited(r.push('/pushed')),
      '/pushed'
    ),
    ('the list replaced meanwhile', (GoRouter r) => r.go('/home'), '/home'),
  ]) {
    testWidgets('closing the reading panel leaves $name in place',
        (tester) async {
      final ocr = _FakeOcr();
      final router = GoRouter(
        initialLocation: '/lists/1',
        routes: [
          GoRoute(path: '/home', builder: (_, __) => const Text('HOME')),
          GoRoute(path: '/pushed', builder: (_, __) => const Text('PUSHED')),
          GoRoute(
            path: '/lists/1',
            builder: (_, __) => Consumer(
              builder: (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => readDocumentPhoto<String>(
                    context,
                    ref,
                    capture: _capture,
                    readingMessage: 'Reading the page',
                    interpret: (lines) async => lines.first.text,
                  ),
                  child: const Text('Scan'),
                ),
              ),
            ),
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
      expect(find.text('Reading the page'), findsOneWidget);

      move(router);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      ocr.answer.complete(const [OcrLine(text: 'Milk')]);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Reading the page'), findsNothing);
      expect(find.text(expected.substring(1).toUpperCase()), findsOneWidget);
    });
  }
}

final _capture = SmartCaptureResult(
  originalPath: 'receipt.jpg',
  originalBytes: Uint8List(4),
  processedBytes: Uint8List(4),
  quality: const CaptureQualityResult(
    level: CaptureQualityLevel.good,
    score: 1,
    hint: CaptureHint.usable,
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
    Map<String, int> household = const {},
    OcrPageKind kind = OcrPageKind.list,
    void Function(PageSeen seen)? onSeen,
  }) =>
      answer.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
