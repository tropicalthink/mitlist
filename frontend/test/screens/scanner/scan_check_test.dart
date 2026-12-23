import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mitlist/config/scan_config.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/ocr_provider.dart';
import 'package:mitlist/providers/scan_pipeline_provider.dart';
import 'package:mitlist/screens/scanner/live_smart_capture_screen.dart';
import 'package:mitlist/screens/scanner/scan_photo.dart';
import 'package:mitlist/screens/scanner/scan_review_screen.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/ocr_service.dart';
import 'package:mitlist/services/scan/page_photo.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/services/scan/scan_pipeline_service.dart';
import 'package:mitlist/widgets/chip.dart';

import '../../support/offline_app.dart';

// The check from the photo to the list, over the app's own database and
// repositories: only the reader is a stand-in.

/// Three lines at 100, 200 and 400 of a photo 400 wide and 600 high: the one
/// at 300 was overlooked.
const _places = [
  OcrPlace(120, 100, 160, 40, 0),
  OcrPlace(120, 200, 160, 40, 0),
  OcrPlace(120, 400, 160, 40, 0),
];

OcrLine _line(String text, int at, {double sure = 0.95, String? other}) =>
    OcrLine(
      text: text,
      confidence: sure,
      place: _places[at],
      alternatives: [
        if (other != null) OcrAlternative(text: other, relativeScore: 0.6),
      ],
    );

final _clean = [_line('Milk', 0), _line('Eggs', 1), _line('Bread', 2)];

class _Reader extends OcrService {
  /// What each photo in turn says; the last stands for all after it.
  List<List<OcrLine>> photos = [_clean];
  int read = 0;
  Object? fails;
  PageSeen? seen;
  Completer<void>? until;

  @override
  Future<List<OcrLine>> recognise(
    Uint8List imageBytes, {
    Map<String, int> household = const {},
    OcrPageKind kind = OcrPageKind.list,
    void Function(PageSeen seen)? onSeen,
  }) async {
    if (seen != null) onSeen?.call(seen!);
    await until?.future;
    if (fails case final fails?) throw fails;
    final at = read < photos.length ? read : photos.length - 1;
    read++;
    return photos[at];
  }
}

class _App extends OfflineApp {
  final reader = _Reader();

  @override
  List<Override> overrides() => [
        ...super.overrides(),
        ocrServiceProvider.overrideWithValue(reader),
        scanPipelineProvider.overrideWith((ref) async => ScanPipelineService(
              db: db,
              ocr: reader,
              resolver: CanonicalResolverService(db),
              readsWithNames: true,
            )),
      ];
}

void main() {
  final photo = Uint8List.fromList(img.encodePng(
      img.Image(width: 400, height: 600)..clear(img.ColorRgb8(240, 240, 235))));

  setUp(() {
    OfflineApp.setUpPlatform();
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => Directory.systemTemp.path);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      // The photo is decoded outside the test's clock.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<_App> open(WidgetTester tester, void Function(_Reader reader) before,
      {Size size = const Size(390, 1600)}) async {
    final app = _App();
    before(app.reader);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await app.open(
      tester,
      Scaffold(
        body: Builder(
            builder: (context) => TextButton(
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => ScanReviewScreen(
                      photo: photo,
                      groupId: Household.groupId,
                      userId: Household.me,
                      targetListId: Household.listId,
                      targetListName: 'Shop',
                    ),
                  )),
                  child: const Text('scan'),
                )),
      ),
      size: size,
    );
    await settle(tester);
    await tester.tap(find.text('scan'));
    await settle(tester);
    return app;
  }

  Future<List<String>> onList(_App app) async => [
        for (final row in await app.db.select(app.db.listItemsTable).get())
          if (row.listId == Household.listId) row.name,
      ];
  Future<List<String?>> taught(_App app) async => [
        for (final row in await app.db.select(app.db.correctionsTable).get())
          row.rawText,
      ];

  testWidgets('the photo is there while it is read, and says how far it is',
      (tester) async {
    late Completer<void> until;
    final app = await open(tester, (reader) {
      until = reader.until = Completer();
      reader.seen = const PageSeen(_places, 1);
    });
    expect(find.text('Reading your list…'), findsOneWidget);
    expect(find.text('Line 2 of 3'), findsOneWidget);
    final page = tester.widget<ScanPage>(find.byType(ScanPage));
    expect([for (final (_, mark) in page.marks) mark],
        [PageMark.read, PageMark.found, PageMark.found]);

    until.complete();
    await settle(tester);
    expect(find.text('Add 3 items to Shop'), findsOneWidget);
    expect(find.text('Not sure about these'), findsNothing);
    expect(find.byType(ScanPiece), findsNWidgets(3));
    await app.dispose(tester);
  });

  testWidgets('leaving while it reads leaves nothing behind', (tester) async {
    late Completer<void> until;
    final app = await open(tester, (r) => until = r.until = Completer());
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.byType(ScanReviewScreen), findsNothing);
    until.complete();
    await settle(tester);
    expect(tester.takeException(), isNull);
    await app.dispose(tester);
  });

  testWidgets('one tap adds the list, and one takes all of it off again',
      (tester) async {
    final app = await open(tester, (reader) {
      reader.photos = [
        [
          _line('Milk', 0),
          _line('Mlch', 1, sure: 0.3, other: 'Matches'),
          _line('Bread', 2),
        ]
      ];
    });
    final before = await onList(app);
    await tester.tap(find.text('Matches'));
    await settle(tester);
    await tester.tap(find.text('Add 3 items to Shop'));
    await settle(tester);
    expect(find.byType(ScanReviewScreen), findsNothing);
    expect(
        (await onList(app)).toSet(), {...before, 'Milk', 'Matches', 'Bread'});

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await onList(app), before);
    expect(await taught(app), isEmpty);
    await app.dispose(tester);
  });

  testWidgets('a line that was overlooked is tapped on the photo and read',
      (tester) async {
    final app = await open(tester, (reader) {
      reader.photos = [
        _clean,
        [
          const OcrLine(text: 'Dove Sap', confidence: 0.7, alternatives: [
            OcrAlternative(text: 'Dove Soap', relativeScore: 0.6),
          ]),
        ],
      ];
    });
    // Between the second line and the third, where nothing was found.
    final page = tester.getRect(find.byType(ScanPage));
    await tester.tapAt(page.topLeft + Offset(100, 300) * (page.width / 400));
    await settle(tester);
    expect(find.byType(EditableText), findsOneWidget);
    if (kOneScanner) {
      await tester.tap(find.text('Dove Soap'));
    } else {
      await tester.enterText(find.byType(EditableText), 'Dove Soap');
      await tester.testTextInput.receiveAction(TextInputAction.done);
    }
    await settle(tester);
    await tester.tap(find.text('Add 4 items to Shop'));
    await settle(tester);
    expect(await onList(app), contains('Dove Soap'));
    await app.dispose(tester);
  });

  testWidgets('tapping a line on the photo opens that line', (tester) async {
    final app = await open(tester, (_) {});
    final page = tester.getRect(find.byType(ScanPage));
    await tester.tapAt(page.topLeft + Offset(100, 200) * (page.width / 400));
    await settle(tester);
    expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Eggs');
    expect(app.reader.read, 1, reason: 'nothing is read again');
    await app.dispose(tester);
  });

  testWidgets('an empty line added by hand is no line', (tester) async {
    final app = await open(tester, (_) {});
    await tester.tap(find.text('Add a line'));
    await settle(tester);
    expect(find.byType(EditableText), findsOneWidget);
    await tester.tap(find.text('Add 3 items to Shop'));
    await settle(tester);
    expect(find.byType(ScanReviewScreen), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('two things typed with a comma are two lines on the list',
      (tester) async {
    final app = await open(tester, (_) {});
    await tester.tap(find.text('Eggs'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), '6 eggs, butter');
    // Not even confirmed: what stands typed counts.
    await tester.tap(find.textContaining('to Shop'));
    await settle(tester);
    expect(await onList(app), containsAll(['eggs', 'butter']));
    await app.dispose(tester);
  });

  testWidgets('one chip makes two lines of two things in one row',
      (tester) async {
    final app = await open(tester, (reader) {
      reader.photos = [
        [_line('Milk, Bread', 0, sure: 0.3)]
      ];
    });
    await tester.tap(find.text('Milk + Bread'));
    await settle(tester);
    await tester.tap(find.text('Add 2 items to Shop'));
    await settle(tester);
    expect(await onList(app), containsAll(['Milk', 'Bread']));
    await app.dispose(tester);
  });

  testWidgets('what is typed outlives a turned phone', (tester) async {
    final app = await open(tester, (reader) {
      reader.photos = [
        [for (var i = 0; i < 12; i++) _line('Milk $i', i % 3)]
      ];
    }, size: const Size(390, 800));
    await tester.ensureVisible(find.text('Add a line'));
    await tester.tap(find.text('Add a line'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Quail eg');
    tester.view.physicalSize = const Size(800, 390);
    await tester.binding.setSurfaceSize(const Size(800, 390));
    await settle(tester);
    expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Quail eg');
    final field = tester.getRect(find.byType(EditableText));
    expect(field.top, greaterThan(0));
    expect(field.bottom, lessThan(390));
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue);
    expect(tester.takeException(), isNull);
    await app.dispose(tester);
  });

  testWidgets('keys alone put a line right', (tester) async {
    final app = await open(tester, (reader) {
      reader.photos = [
        [_line('Mlch', 0, sure: 0.3, other: 'Matches'), _line('Bread', 2)]
      ];
    });
    Future<void> tabTo(bool Function(BuildContext focused) found) async {
      for (var i = 0; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final at = FocusManager.instance.primaryFocus?.context;
        if (at != null && found(at)) return;
      }
      fail('not reached with Tab');
    }

    bool onChip(BuildContext at, String label) =>
        at.findAncestorWidgetOfExactType<AppChip>()?.label == label;
    await tabTo((at) => onChip(at, 'Matches'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.text('Add 2 items to Shop'), findsOneWidget);

    // Typing, and Escape out of it with nothing changed and nothing left.
    await tabTo((at) => onChip(at, 'Type it'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.byType(EditableText), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(EditableText), findsNothing);
    expect(find.byType(ScanReviewScreen), findsOneWidget);
    expect(find.text('Add 2 items to Shop'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('no list on the photo says so and offers another',
      (tester) async {
    final app = await open(tester, (reader) => reader.photos = [const []]);
    expect(find.text('No list found on this photo.'), findsOneWidget);
    expect(find.text('Take a new photo'), findsOneWidget);
    expect(find.textContaining('to Shop'), findsNothing);
    await app.dispose(tester);
  });

  testWidgets('a second photo of the same list goes below the first',
      (tester) async {
    final second = File('${Directory.systemTemp.path}/second-page.png')
      ..writeAsBytesSync(photo);
    addTearDown(() => second.deleteSync());
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/image_picker'),
        (call) async => second.path);
    final app = await open(tester, (reader) {
      reader.photos = [
        _clean,
        [_line('Milk', 0), _line('Butter', 1)]
      ];
    });
    await tester.tap(find.byTooltip('Remove Eggs'));
    await settle(tester);
    await tester.tap(find.text('Add another photo'));
    await settle(tester);
    await tester.tap(find.text('Choose from gallery'));
    await settle(tester);
    expect(find.text('Photo 1'), findsOneWidget);
    expect(find.text('Photo 2'), findsOneWidget);
    expect(find.byTooltip('Put Eggs back'), findsOneWidget,
        reason: 'what was put right stands');
    expect(find.text('Stands there twice, added once'), findsOneWidget);
    await tester.tap(find.text('Add 3 items to Shop'));
    await settle(tester);
    expect(await onList(app), containsAll(['Milk', 'Bread', 'Butter']));
    expect(await onList(app), isNot(contains('Eggs')));
    await app.dispose(tester);
  });

  // The lines are found on the photo stood upright; the pieces are cut from
  // what the app draws. A phone's photo lies on its side and says so.
  testWidgets('a photo that lies on its side is drawn as it is read',
      (tester) async {
    final lying = img.Image(width: 60, height: 40);
    lying.exif.imageIfd.orientation = 6;
    final bytes = Uint8List.fromList(img.encodeJpg(lying));
    final read = PagePhoto.decode(bytes);
    final drawn = await tester.runAsync(() => decodeImageFromList(bytes));
    expect((read.width, read.height), (40, 60));
    expect((drawn!.width, drawn.height), (40, 60));
  });

  testWidgets('a camera that is not allowed says where to allow it',
      (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/camera'),
        (call) async => throw PlatformException(code: 'CameraAccessDenied'));
    await tester.pumpWidget(const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: LiveSmartCaptureScreen(title: 'List', look: false),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('The camera isn’t allowed'), findsWidgets);
    expect(find.byTooltip('Gallery'), findsOneWidget);
  });

  testWidgets('a reader that fails says so, and lines can still be typed',
      (tester) async {
    final app =
        await open(tester, (reader) => reader.fails = StateError('no model'));
    expect(find.text('Take a new photo'), findsOneWidget);
    await tester.tap(find.text('Add a line'));
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    await tester.tap(find.text('Add 1 item to Shop'));
    await settle(tester);
    expect(await onList(app), contains('Milk'));
    await app.dispose(tester);
  });

  testWidgets('a photo that mostly went wrong suggests a better one',
      (tester) async {
    final app = await open(tester, (reader) {
      reader.photos = [
        [
          for (var i = 0; i < 3; i++)
            _line(['Mlch', 'Ergs', 'Braed'][i], i, sure: 0.3)
        ]
      ];
    });
    expect(find.textContaining('hard to read'), findsOneWidget);
    expect(find.text('Take a new photo'), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('crossed out stays off the list and in sight', (tester) async {
    final app = await open(tester, (reader) {
      reader.photos = [
        [
          _line('Milk', 0),
          OcrLine(
            text: 'Eggs',
            confidence: 0.95,
            place: _places[1],
            markStatus: MarkStatus.crossedOut,
          ),
        ]
      ];
    });
    expect(find.text('Left out'), findsOneWidget);
    expect(tester.widget<ScanPage>(find.byType(ScanPage)).marks,
        [(_places[0], PageMark.done)],
        reason: 'what stays off stays bright on the photo');
    expect(find.text('Add 1 item to Shop'), findsOneWidget);
    await tester.tap(find.byTooltip('Put Eggs back'));
    await settle(tester);
    expect(find.text('Add 2 items to Shop'), findsOneWidget);
    await app.dispose(tester);
  });
}
