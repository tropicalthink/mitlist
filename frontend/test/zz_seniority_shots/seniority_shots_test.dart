import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/group_models.dart';

import '../screens/money/former_household_money_screen_test.dart'
    show openFormerMoney;
import '../sheets/household_seniority_settings_test.dart'
    show FakeGroups, openSettings, roster;

/// Screens of plans/070 (a household without an admin) at 360 wide, en and
/// de, light and dark, as PNGs in the worktree's .shots/. Runs only with
/// SENIORITY_SHOTS=1.
final _on = Platform.environment['SENIORITY_SHOTS'] == '1';
const _out = '../.shots';
const _mira = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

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
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out).createSync(recursive: true);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  for (final lang in const ['en', 'de']) {
    for (final dark in const [false, true]) {
      final mode = dark ? ThemeMode.dark : ThemeMode.light;
      final tag = '$lang-${dark ? 'dark' : 'light'}';

      testWidgets('settings as the longest-standing member $tag',
          (tester) async {
        await _loadFonts();
        phone(tester);
        await openSettings(tester, FakeGroups(roster(_mira)),
            me: _mira, locale: Locale(lang), themeMode: mode, boundary: key);
        await tester.ensureVisible(find.text('Happy Otter'));
        await tester.pumpAndSettle();
        await shoot(tester, 'settings-longest-standing-$tag');
      }, skip: !_on);

      testWidgets('settings as the newest member $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        await openSettings(tester, FakeGroups(roster(_sam)),
            me: _sam, locale: Locale(lang), themeMode: mode, boundary: key);
        await tester.ensureVisible(find.text('Happy Otter'));
        await tester.pumpAndSettle();
        await shoot(tester, 'settings-newest-$tag');
        await tester.tap(find.byKey(const ValueKey('member-menu-$_mira')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('member-moved-out-$_mira')));
        await tester.pumpAndSettle();
        await shoot(tester, 'moved-out-sheet-$tag');
      }, skip: !_on);

      testWidgets('the person asked about $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        final members = roster(_mira);
        final i = members.indexWhere((m) => m.userId == _mira);
        members[i] = GroupMemberProfile(
          userId: _mira,
          displayName: 'Mira Okafor',
          role: 'admin',
          firstJoinedAt: DateTime(2025, 3, 4),
          leavesOn: DateTime(2026, 12, 25),
          leaveRequestedBy: _sam,
        );
        await openSettings(tester, FakeGroups(members),
            me: _mira, locale: Locale(lang), themeMode: mode, boundary: key);
        await shoot(tester, 'asked-line-$tag');
      }, skip: !_on);

      testWidgets('a former member\'s money $tag', (tester) async {
        await _loadFonts();
        phone(tester);
        await openFormerMoney(tester,
            boundary: key, locale: Locale(lang), themeMode: mode);
        await shoot(tester, 'former-money-$tag');
      }, skip: !_on);
    }
  }
}
