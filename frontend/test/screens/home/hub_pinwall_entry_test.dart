import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_canvas.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_screen.dart';

import '../../support/fake_network.dart';
import '../../support/offline_app.dart';

/// The pinwall is found from Home whatever is on it: a quiet button beside
/// the calendar's, since Home's notes only show once there is one.
/// The bundled fonts, so the bar measures names as a phone does.
Future<void> _loadFonts() async {
  for (final (family, file) in const [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
  ]) {
    await (FontLoader(family)
          ..addFont(File(file)
              .readAsBytes()
              .then((bytes) => ByteData.view(bytes.buffer))))
        .load();
  }
}

void main() {
  setUpAll(_loadFonts);
  setUp(OfflineApp.setUpPlatform);

  final board = GoRoute(
    path: '/pinwall',
    name: 'pinwallBoard',
    pageBuilder: (_, state) => pinwallBoardPage(
      key: state.pageKey,
      child: const PinwallBoardRoute(),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  for (final dark in [false, true]) {
    testWidgets(
        'a household with no notes finds its pinwall on Home '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      final app = OfflineApp(server: HouseholdServer(notes: false));
      app.net.link = const Healthy();
      app.connectivity.setOnline(true);
      await app.open(tester, const HouseholdHubScreen(),
          routes: [board], dark: dark);
      await settle(tester);

      final button = find.byKey(const ValueKey('hub-pinwall-button'));
      expect(button, findsOneWidget);
      expect(find.byTooltip('Pinwall'), findsOneWidget);
      final size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      // Beside the calendar's, in the same row.
      final calendar = tester.getCenter(find.byTooltip('Calendar'));
      expect(tester.getCenter(button).dy, calendar.dy);
      expect(tester.takeException(), isNull);

      await tester.tap(button);
      await settle(tester);
      expect(find.byType(PinwallBoardScreen), findsOneWidget);
      // An empty board: one way to pin the first note.
      expect(find.byType(BoardEmptyHint), findsOneWidget);
      expect(find.byKey(const ValueKey('pinwall-empty-add')), findsOneWidget);
      await app.dispose(tester);
    });
  }

  testWidgets(
      'a name that needs the bar keeps it; the way in is a row on Home instead',
      (tester) async {
    final app = OfflineApp(server: HouseholdServer(notes: false));
    app.net.link = const Healthy();
    app.connectivity.setOnline(true);
    app.server.groupName = 'Haushalt der Familie Müller-Lüdenscheidt';
    await app.open(tester, const HouseholdHubScreen(),
        routes: [board],
        locale: const Locale('de'),
        size: const Size(360, 800),
        wrap: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ));
    await settle(tester);
    expect(find.byKey(const ValueKey('hub-pinwall-button')), findsNothing);
    final row = find.byKey(const ValueKey('hub-pinwall-row'));
    expect(row, findsOneWidget);
    expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
    expect(find.bySemanticsLabel('Pinnwand öffnen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(row);
    await settle(tester);
    expect(find.byType(PinwallBoardScreen), findsOneWidget);
    await app.dispose(tester);
  });

  testWidgets('German at 360 wide keeps the title and both buttons',
      (tester) async {
    final app = OfflineApp(server: HouseholdServer(notes: false));
    app.net.link = const Healthy();
    app.connectivity.setOnline(true);
    await app.open(tester, const HouseholdHubScreen(),
        routes: [board],
        locale: const Locale('de'),
        size: const Size(360, 800));
    await settle(tester);
    expect(find.byKey(const ValueKey('hub-pinwall-button')), findsOneWidget);
    expect(find.byTooltip('Pinnwand'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.dispose(tester);
  });
}
