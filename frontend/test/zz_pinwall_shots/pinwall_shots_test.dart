import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/pinwall/pinwall_moments_test.dart'
    show Mode, board, note, meId, samId, recordHaptics;
import '../support/fake_network.dart';
import '../support/offline_app.dart';

/// Plan 072, the pinwall: Home with no notes showing the way in, the empty
/// board, a note pinned here mid-drop and settled, and a housemate's note
/// arriving. At 360 wide in en light, en dark and de light. Runs only with
/// `PINWALL_SHOTS=<dir>`.
final _out = Platform.environment['PINWALL_SHOTS'];

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('Noto Emoji Items', 'assets/fonts/NotoEmoji-ItemIcons.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

Future<void> _save(
    WidgetTester tester, RenderRepaintBoundary boundary, String name) async {
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(_out!).createSync(recursive: true);
    File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Runs a moment out: its name holds, then fades over frames of its own.
Future<void> _letGo(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The board's own page, as the route draws it.
Future<void> _shootBoard(WidgetTester tester, String name) => _save(
    tester,
    tester.renderObject<RenderRepaintBoundary>(find
        .ancestor(
            of: find.byType(PinwallBoardScreen),
            matching: find.byType(RepaintBoundary))
        .first),
    name);

void main() {
  const phone = Size(360, 800);
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => Directory.systemTemp.path);
  });
  final variants = [
    ('en-light', Mode.light, const Locale('en')),
    ('en-dark', Mode.dark, const Locale('en')),
    ('de-light', Mode.light, const Locale('de')),
  ];

  for (final (tag, mode, locale) in variants) {
    final de = locale.languageCode == 'de';

    testWidgets('home with no notes $tag', (tester) async {
      await _loadFonts();
      OfflineApp.setUpPlatform();
      final key = GlobalKey();
      final app = OfflineApp(server: HouseholdServer(notes: false));
      app.net.link = const Healthy();
      app.connectivity.setOnline(true);
      await app.open(tester, const HouseholdHubScreen(),
          locale: locale,
          size: phone,
          dark: mode == Mode.dark,
          wrap: (context, child) => RepaintBoundary(key: key, child: child));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await _save(
          tester,
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary,
          'home-no-notes-$tag');
      await app.dispose(tester);
    }, skip: _out == null);

    testWidgets('the board $tag', (tester) async {
      await _loadFonts();
      SharedPreferences.setMockInitialValues({});
      recordHaptics();
      final b = await board(tester);
      final mine = note('local-1', meId,
          de ? 'Müll raus am Donnerstag' : 'Bins out on Thursday');
      final theirs = note('55555555-5555-5555-5555-555555555555', samId,
          de ? 'Klempner kommt um zehn' : 'Plumber comes at ten');
      await b.open(tester,
          first: const [],
          all: [mine, theirs],
          mode: mode,
          size: phone,
          locale: locale);
      await _shootBoard(tester, 'board-empty-$tag');

      await b.live(tester, [mine]);
      await tester.pump(const Duration(milliseconds: 90));
      await _shootBoard(tester, 'pinned-mid-$tag');
      await tester.pump(const Duration(milliseconds: 500));
      await _shootBoard(tester, 'pinned-settled-$tag');
      await _letGo(tester);

      await b.live(tester, [theirs, mine]);
      await tester.pump(const Duration(milliseconds: 90));
      await _shootBoard(tester, 'housemate-mid-$tag');
      await tester.pump(const Duration(milliseconds: 600));
      await _shootBoard(tester, 'housemate-landed-$tag');
      await _letGo(tester);
    }, skip: _out == null);
  }
}
