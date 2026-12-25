import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_share_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The picture sent with a shared list is taken of one frame, at once: the
/// lines and the name are on it.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => Directory.systemTemp.path);
  });

  for (final dark in [false, true]) {
    testWidgets(
        'the picture has the list and the name on it, '
        '${dark ? 'dark' : 'light'}', (tester) async {
      final theme = dark ? MitlistTheme.dark : MitlistTheme.light;
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SizedBox.expand()),
        ),
      ));
      final context = tester.element(find.byType(Scaffold));
      final now = DateTime(2026, 12, 25);
      final png = await tester.runAsync(() => renderListShareCard(
            context,
            householdName: 'Flat 3B',
            listName: 'Groceries',
            items: [
              for (final (i, name) in ['Oat milk', 'Coffee'].indexed)
                ListItem(
                  id: '$i',
                  listId: 'l',
                  name: name,
                  quantity: 1,
                  unit: '',
                  checked: false,
                  position: i,
                  createdAt: now,
                  updatedAt: now,
                ),
            ],
            pixelRatio: 2,
          ));
      expect(png, isNotNull);
      final picture = img.decodePng(png!)!;
      expect(picture.width, 720);
      // As tall as its two lines need, not the whole sheet it may fill.
      expect(picture.height, inInclusiveRange(250, 500));

      int count(Color c) {
        var n = 0;
        for (final p in picture) {
          if (p.r == (c.r * 255).round() &&
              p.g == (c.g * 255).round() &&
              p.b == (c.b * 255).round()) {
            n++;
          }
        }
        return n;
      }

      // The name in the bottom corner: its first dot in the squirrel's
      // orange, its letters in the quiet ink.
      expect(count(const Color(0xFFF97316)), greaterThan(4));
      expect(count(theme.colorScheme.onSurfaceVariant), greaterThan(100));
      expect(count(theme.colorScheme.surface), greaterThan(100000));
    });
  }
}
