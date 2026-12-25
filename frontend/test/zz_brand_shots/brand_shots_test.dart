import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/screens/auth/login_screen.dart';
import 'package:mitlist/screens/auth/session_bootstrap_screen.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/screens/scanner/capture_source.dart';
import 'package:mitlist/screens/you/about_screen.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/widgets/brand/squirrel_motion.dart';
import 'package:mitlist/widgets/brand/squirrel_player.dart';
import 'package:mitlist/widgets/list/list_share_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/full_household.dart';
import '../support/offline_app.dart';

/// The rebrand's surfaces at 360 wide, light and dark.
/// Runs only with `BRAND_SHOTS=<dir>`; BRAND_SHOTS_TAG names the round
/// ("before", "after").
final _out = Platform.environment['BRAND_SHOTS'];
final _round = Platform.environment['BRAND_SHOTS_TAG'] ?? 'after';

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

const _delegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void main() {
  squirrelMoves = true;
  final key = GlobalKey();

  Widget wrap(BuildContext context, Widget? child) =>
      RepaintBoundary(key: key, child: child);

  void save(String name, Uint8List png) {
    Directory(_out!).createSync(recursive: true);
    File('$_out/$_round-$name.png').writeAsBytesSync(png);
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      save(name, png!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester, [double height = 760]) {
    tester.view.physicalSize = Size(360 * 2, height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    OfflineApp.setUpPlatform();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path);
  }

  Future<void> frames(WidgetTester tester, int n, [int ms = 100]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Widget app(Widget home, Locale locale, bool dark,
          {List<Override> overrides = const [], String at = '/welcome'}) =>
      ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: dark ? MitlistTheme.dark : MitlistTheme.light,
          locale: locale,
          localizationsDelegates: _delegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: wrap,
          routerConfig: GoRouter(initialLocation: at, routes: [
            GoRoute(
                path: '/welcome', name: 'welcome', builder: (_, __) => home),
          ]),
        ),
      );

  // The line under the name differs in every language: those screens in all
  // five, the rest in two.
  for (final lang in const ['en', 'de', 'fr', 'es', 'nl']) {
    final both = lang == 'en' || lang == 'de';
    for (final dark in const [false, true]) {
      final tag = '$lang-${dark ? 'dark' : 'light'}';
      final locale = Locale(lang);

      testWidgets('welcome $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        SharedPreferences.setMockInitialValues({});
        await tester
            .pumpWidget(app(const WelcomeScreen(), locale, dark, overrides: [
          serverProvidersAnswerProvider
              .overrideWith((ref) async => {'guest': true}),
        ]));
        await frames(tester, 8);
        await _afterWelcome(tester);
        await shoot(tester, 'welcome-$tag');
        await done(tester);
      }, skip: _out == null);

      testWidgets('welcome with an invite $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(app(const WelcomeScreen(), locale, dark,
            at: '/welcome?invite=SUNNY-TACO',
            overrides: [
              serverProvidersAnswerProvider
                  .overrideWith((ref) async => {'guest': true, 'google': true}),
              groupServiceProviderAsync.overrideWith((ref) async => _Invites()),
            ]));
        await frames(tester, 8);
        await _afterWelcome(tester);
        await shoot(tester, 'welcome-invite-$tag');
        await done(tester);
      }, skip: _out == null);

      testWidgets('sign in $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        final home = FullHousehold();
        final offline = OfflineApp(server: home);
        await offline.open(tester, const LoginScreen(),
            locale: locale, dark: dark, wrap: wrap, size: const Size(360, 760));
        await frames(tester, 12, 250);
        await shoot(tester, 'sign-in-$tag');
        await offline.dispose(tester);
      }, skip: _out == null || !both);

      testWidgets('session bootstrap $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        await tester
            .pumpWidget(app(const SessionBootstrapScreen(), locale, dark));
        await frames(tester, 10);
        await shoot(tester, 'session-bootstrap-$tag');
        await done(tester);
      }, skip: _out == null || !both);

      testWidgets('share card $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        await tester.pumpWidget(
            app(const Scaffold(body: SizedBox.expand()), locale, dark));
        await frames(tester, 3);
        final context = tester.element(find.byType(Scaffold));
        final now = DateTime(2026, 12, 25);
        final names = lang == 'de'
            ? ['Hafermilch', 'Vollkornbrot', 'Tomaten', 'Kaffee', 'Spülmittel']
            : [
                'Oat milk',
                'Sourdough',
                'Tomatoes',
                'Coffee',
                'Washing-up liquid'
              ];
        await tester.runAsync(() async {
          // The picture as it is sent: one frame, captured at once.
          final png = await renderListShareCard(
            context,
            householdName: lang == 'de' ? 'Altbau 3. Stock' : 'Flat 3B',
            listName: lang == 'de' ? 'Einkauf' : 'Groceries',
            items: [
              for (final (i, name) in names.indexed)
                ListItem(
                  id: 'i$i',
                  listId: 'l',
                  name: name,
                  quantity: i == 2 ? 6 : 1,
                  unit: '',
                  checked: false,
                  position: i,
                  createdAt: now,
                  updatedAt: now,
                ),
            ],
            pixelRatio: 2,
          );
          save('share-card-$tag', png!);
        });
        await done(tester);
      }, skip: _out == null || !both);

      testWidgets('about $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        final home = FullHousehold();
        final offline = OfflineApp(server: home);
        await offline.open(tester, const AboutScreen(),
            locale: locale, dark: dark, wrap: wrap, size: const Size(360, 760));
        await frames(tester, 12, 250);
        await shoot(tester, 'about-$tag');
        await _aboutTrick(tester, (name) => shoot(tester, '$name-$tag'));
        await offline.dispose(tester);
      }, skip: _out == null);

      testWidgets('long wait $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        late VoidCallback close;
        await tester.pumpWidget(app(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => close = showScanProgress(context,
                        AppLocalizations.of(context)!.receiptScanReading),
                    child: const Text('read'),
                  ),
                ),
              ),
            ),
            locale,
            dark));
        await frames(tester, 3);
        await tester.tap(find.text('read'));
        await frames(tester, 10);
        await shoot(tester, 'long-wait-at-1s-$tag');
        await _duringWait(tester);
        await shoot(tester, 'long-wait-at-4s-$tag');
        close();
        await done(tester);
      }, skip: _out == null || !both);
    }
  }
}

class _Invites implements GroupService {
  @override
  Future<PublicInvitePreview> previewInvitePublic(String code) async =>
      const PublicInvitePreview(
        householdName: 'Flat 3B',
        inviterName: 'Sam',
        memberCount: 3,
        status: InviteStatus.valid,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Lets the squirrel's act arrive (its file is read outside the test's
/// clock) and plays [ms] of it.
Future<void> _play(WidgetTester tester, int ms) async {
  for (var i = 0; i < 5; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 16));
  }
  for (var at = 0; at < ms; at += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// The idle squirrel, 4.1 s in: looking up from its acorn.
Future<void> _afterWelcome(WidgetTester tester) => _play(tester, 4100);

Future<void> _aboutTrick(
    WidgetTester tester, Future<void> Function(String name) shoot) async {
  await _play(tester, 0);
  await tester.tap(find.byType(SquirrelMotion));
  await _play(tester, 2700);
  await shoot('about-mid-trick');
  await _play(tester, 5000);
}

Future<void> _duringWait(WidgetTester tester) => _play(tester, 3100);
