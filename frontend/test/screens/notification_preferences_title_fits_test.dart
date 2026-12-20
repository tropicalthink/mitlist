import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/screens/notifications/notification_preferences_screen.dart';
import 'package:mitlist/theme/theme.dart';

/// The bundled title font, so widths are the ones a phone draws (the test
/// font gives every glyph a square box).
Future<void> _loadTitleFont() async {
  final loader = FontLoader('Space Grotesk');
  loader.addFont(File('assets/fonts/SpaceGrotesk.ttf')
      .readAsBytes()
      .then((bytes) => ByteData.view(bytes.buffer)));
  await loader.load();
}

void main() {
  setUpAll(_loadTitleFont);

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets(
        'the notification settings title fits a 360-wide phone '
        '(${locale.languageCode})', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 780);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedGroupsProvider.overrideWith((ref) async => const []),
            // Signed out here: the tips card stays away.
            authServiceProviderAsync
                .overrideWith((ref) async => throw StateError('signed out')),
          ],
          child: MaterialApp(
            theme: MitlistTheme.light,
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const NotificationPreferencesScreen(),
          ),
        ),
      );
      await tester.pump();

      final l10n = lookupAppLocalizations(locale);
      final title = find.descendant(
        of: find.byType(AppBar),
        matching: find.text(l10n.notifPrefAppBarTitle),
      );
      expect(title, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.didExceedMaxLines, isFalse,
          reason: '"${l10n.notifPrefAppBarTitle}" is cut at 360 wide');

      // Not the inbox's title: the inbox's gear opens this screen, and two
      // screens with one name read as the same place.
      expect(l10n.notifPrefAppBarTitle, isNot(l10n.notificationsAppBarTitle));

      // Let the screen's load settle before the next locale.
      await tester.pumpWidget(const SizedBox());
    });
  }
}
