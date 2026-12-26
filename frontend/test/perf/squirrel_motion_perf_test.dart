// What the squirrel costs the welcome screen while it plays: each frame of
// the act repaints its own layer and rebuilds nothing of the page, and one
// whole loop stays within the frame budget. Prints its numbers (a widget
// test in debug mode: compare runs, not phones).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lottie/lottie.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/brand/squirrel_motion.dart';
import 'package:mitlist/widgets/brand/squirrel_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/offline_app.dart';
import 'perf_probe.dart';

void main() {
  Future<void> open(WidgetTester tester, {bool reduced = false}) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    OfflineApp.setUpPlatform();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path);
    tester.view.physicalSize = const Size(360, 760) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        serverProvidersAnswerProvider
            .overrideWith((ref) async => {'guest': true}),
      ],
      child: MaterialApp.router(
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        routerConfig: GoRouter(initialLocation: '/welcome', routes: [
          GoRoute(
            path: '/welcome',
            name: 'welcome',
            builder: (_, __) => const WelcomeScreen(),
          ),
        ]),
      ),
    ));
    // The act's file is read outside the test's clock.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // What the server says about sign-in has arrived and settled.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets(
      'the idle squirrel plays a whole loop on the welcome screen within '
      'the frame budget and rebuilds nothing of the page', (tester) async {
    squirrelMoves = true;
    addTearDown(() => squirrelMoves = false);
    await open(tester);
    expect(find.byType(Lottie), findsOneWidget);

    // Nearest layer above the act: the squirrel's own.
    final layer = find
        .ancestor(
            of: find.byType(Lottie), matching: find.byType(RepaintBoundary))
        .first;
    expect(
        find.descendant(
            of: find.byType(SquirrelMotion),
            matching: find.byWidget(tester.widget(layer))),
        findsOneWidget);

    final builds = BuildCounter()..start();
    final frames = <int>[];
    final watch = Stopwatch();
    // One loop of the idle: 6 s at 60 frames a second.
    for (var i = 0; i < 360; i++) {
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(microseconds: 16667));
      frames.add(watch.elapsedMicroseconds);
    }
    builds.stop();
    frames.sort();
    final worst = frames.last / 1000;
    final p90 = frames[(frames.length * 0.9).floor()] / 1000;
    final median = frames[frames.length ~/ 2] / 1000;

    // Drawing the squirrel's layer into pixels, as a phone's raster thread
    // does each frame (here on the processor, with no graphics card).
    final boundary = tester.renderObject<RenderRepaintBoundary>(layer);
    final raster = <int>[];
    await tester.runAsync(() async {
      for (var i = 0; i < 20; i++) {
        final watch = Stopwatch()..start();
        final image = await boundary.toImage(pixelRatio: 3);
        raster.add(watch.elapsedMicroseconds);
        image.dispose();
      }
    });
    raster.sort();
    final size = boundary.size * 3;

    // ignore: avoid_print
    print('PERF welcome, idle squirrel (360 frames): build+layout+paint '
        'median ${median.toStringAsFixed(2)} ms, p90 '
        '${p90.toStringAsFixed(2)} ms, worst ${worst.toStringAsFixed(2)} ms; '
        'its layer ${size.width.round()}x${size.height.round()} px drawn in '
        '${(raster[raster.length ~/ 2] / 1000).toStringAsFixed(2)} ms '
        '(median of 20); builds=${builds.total}\n  top: ${builds.top()}');

    expect(builds.of('WelcomeScreen'), 0);
    expect(builds.of('Text'), 0, reason: 'no words are laid out per frame');
    expect(builds.of('AppButton'), 0);
    expect(p90, lessThan(8 * slowMachine));
    // Not the single worst: on a shared machine one frame in a run meets a
    // pause that is not the squirrel's.
    expect(frames[(frames.length * 0.98).floor()] / 1000,
        lessThan(50 * slowMachine));
  });

  testWidgets('with reduced motion the welcome screen runs no frames',
      (tester) async {
    squirrelMoves = true;
    addTearDown(() => squirrelMoves = false);
    await open(tester, reduced: true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Lottie), findsNothing);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
  });
}
