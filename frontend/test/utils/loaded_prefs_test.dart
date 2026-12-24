// Saved settings shape the first frame: read in a future, the app draws its
// defaults (system theme, device language, every tab) and then jumps.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/providers/app_areas_provider.dart';
import 'package:mitlist/providers/locale_provider.dart';
import 'package:mitlist/providers/text_settings_provider.dart';
import 'package:mitlist/providers/theme_provider.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/utils/loaded_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => loadedPrefs = null);

  test('every setting has its saved value on the first read', () async {
    SharedPreferences.setMockInitialValues({
      'theme_mode': 'dark',
      'app_locale': 'de',
      'text_size': 'large',
      'bold_text': true,
      'current_group_id': 'g1',
      ApiConfig.userDataKey: jsonEncode({'id': 'u1'}),
      'app_areas:u1': ['lists'],
    });
    loadedPrefs = await SharedPreferences.getInstance();
    final c = ProviderContainer();
    addTearDown(c.dispose);
    // No await between these and the container: what the first frame draws.
    expect(c.read(themeModeProvider), ThemeMode.dark);
    expect(c.read(localeProvider), const Locale('de'));
    expect(c.read(textSizeProvider), TextSizeOption.large);
    expect(c.read(boldTextProvider), isTrue);
    expect(c.read(currentGroupIdProvider), 'g1');
    expect(c.read(appAreasProvider).chosen, {AppArea.lists});
    await Future<void>.delayed(Duration.zero);
    expect(c.read(themeModeProvider), ThemeMode.dark);
  });

  test('withPrefs runs at once when they are in memory', () async {
    SharedPreferences.setMockInitialValues({'k': 1});
    var ran = false;
    withPrefs((_) => ran = true);
    expect(ran, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(ran, isTrue);

    loadedPrefs = await SharedPreferences.getInstance();
    int? read;
    withPrefs((p) => read = p.getInt('k'));
    expect(read, 1);
  });
}
