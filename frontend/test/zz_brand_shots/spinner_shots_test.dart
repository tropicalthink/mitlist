import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/auth/session_bootstrap_screen.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/mitlist_app_bar.dart';
import 'package:mitlist/widgets/supporter_badge.dart';
import 'package:mitlist/widgets/app_refresh.dart';
import 'package:mitlist/widgets/spinner.dart';

/// The spinner where people meet it, as moments a quarter of a second apart,
/// and the supporter's mark. Runs only with BRAND_SHOTS set to a folder;
/// BRAND_SHOTS_TAG names the round ("before", "after"). Each moment is a
/// picture of its own (name-0.png ...), put side by side afterwards.
final _out = Platform.environment['BRAND_SHOTS'];
final _round = Platform.environment['BRAND_SHOTS_TAG'] ?? 'after';

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

void main() {
  final key = GlobalKey();

  Future<void> shoot(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out!).createSync(recursive: true);
      File('$_out/$_round-$name.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester, double height) {
    tester.view.physicalSize = Size(360 * 2, height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home, bool dark) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? MitlistTheme.dark : MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => RepaintBoundary(key: key, child: child),
        home: home,
      );

  /// Five moments, a quarter of a second apart.
  Future<void> moments(WidgetTester tester, String name) async {
    for (var i = 0; i < 5; i++) {
      await shoot(tester, '$name-$i');
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  for (final dark in const [false, true]) {
    final tag = dark ? 'dark' : 'light';

    testWidgets('a busy button $tag', (tester) async {
      await _loadFonts();
      phone(tester, 176);
      await tester.pumpWidget(app(
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppButton(text: 'Save', isLoading: true, onPressed: () {}),
                  const SizedBox(height: 16),
                  AppButton(
                    text: 'Share this list',
                    variant: AppButtonVariant.outline,
                    isLoading: true,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
          dark));
      await tester.pump(const Duration(milliseconds: 500));
      await moments(tester, 'spinner-busy-button-$tag');
    }, skip: _out == null);

    testWidgets('the session bootstrap screen $tag', (tester) async {
      await _loadFonts();
      phone(tester, 240);
      await tester.pumpWidget(app(const SessionBootstrapScreen(), dark));
      await tester.pump(const Duration(seconds: 2));
      await moments(tester, 'spinner-session-bootstrap-$tag');
    }, skip: _out == null);

    // The lists page's own loading body (lists_screen.dart), under its bar.
    testWidgets('a list loading $tag', (tester) async {
      await _loadFonts();
      phone(tester, 240);
      await tester.pumpWidget(app(
          Scaffold(
            appBar: const MitlistAppBar(
              title: Text('Lists'),
              showStandardActions: false,
            ),
            body: Builder(
              builder: (context) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: const AppSpinner.page(),
                ),
              ),
            ),
          ),
          dark));
      await tester.pump(const Duration(milliseconds: 500));
      await moments(tester, 'spinner-list-loading-$tag');
    }, skip: _out == null);

    testWidgets('pull to refresh $tag', (tester) async {
      await _loadFonts();
      phone(tester, 240);
      // As a phone draws it: the test's flat shadows off.
      debugDisableShadows = false;
      final done = Completer<void>();
      await tester.pumpWidget(app(
          Scaffold(
            appBar: const MitlistAppBar(
              title: Text('Lists'),
              showStandardActions: false,
            ),
            body: Builder(
              builder: (context) => AppRefresh(
                onRefresh: () => done.future,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    for (final line in const [
                      'Groceries',
                      'Hardware store',
                      'Pharmacy',
                      'Weekend trip',
                    ])
                      ListTile(title: Text(line)),
                  ],
                ),
              ),
            ),
          ),
          dark));
      await tester.pump(const Duration(milliseconds: 300));
      final name = 'spinner-pull-to-refresh-$tag';
      final gesture = await tester.startGesture(const Offset(180, 110));
      Future<void> pull(double by) async {
        for (var moved = 0.0; moved < by; moved += 4) {
          await gesture.moveBy(const Offset(0, 4));
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      // Pulled a little, pulled enough, let go, refreshing, refreshing.
      await pull(28);
      await shoot(tester, '$name-0');
      await pull(24);
      await shoot(tester, '$name-1');
      await pull(60);
      await shoot(tester, '$name-2');
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(tester, '$name-3');
      await tester.pump(const Duration(milliseconds: 350));
      await shoot(tester, '$name-4');
      done.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      debugDisableShadows = true;
    }, skip: _out == null);

    testWidgets('a supporter\'s mark $tag', (tester) async {
      await _loadFonts();
      phone(tester, 96);
      await tester.pumpWidget(app(
          Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Sam', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(width: 4),
                    const SupporterBadge(size: 18),
                    const SizedBox(width: 48),
                    Text('Aylin', style: Theme.of(context).textTheme.bodyLarge),
                    const SizedBox(width: 4),
                    const SupporterBadge(),
                  ],
                ),
              ),
            ),
          ),
          dark));
      await tester.pump(const Duration(milliseconds: 300));
      await shoot(tester, 'supporter-mark-$tag');
    }, skip: _out == null);
  }
}
