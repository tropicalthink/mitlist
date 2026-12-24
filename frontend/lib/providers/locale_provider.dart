import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/loaded_prefs.dart';

final localeProvider = StateNotifierProvider<LocaleNotifier, Locale?>(
  (ref) => LocaleNotifier(),
);

class LocaleNotifier extends StateNotifier<Locale?> {
  LocaleNotifier() : super(saved(loadedPrefs)) {
    _load();
  }

  static const _key = 'app_locale';

  final _loaded = Completer<void>();

  /// Completes once the saved choice has been read, so a caller that needs
  /// the real setting does not mistake the initial null for "System".
  Future<void> get ready => _loaded.future;

  static const _availableLanguages = {
    'en': 'English',
    'de': 'Deutsch',
    'es': 'Español',
    'fr': 'Français',
    'nl': 'Nederlands',
  };

  static Map<String, String> get availableLanguages => _availableLanguages;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state = saved(prefs);
    } finally {
      if (!_loaded.isCompleted) _loaded.complete();
    }
  }

  /// The language chosen under You; null follows the device.
  static Locale? saved(SharedPreferences? prefs) =>
      switch (prefs?.getString(_key)) {
        'en' => const Locale('en'),
        'de' => const Locale('de'),
        'es' => const Locale('es'),
        'fr' => const Locale('fr'),
        'nl' => const Locale('nl'),
        _ => null,
      };

  Future<void> set(Locale? locale) async {
    final prefs = await SharedPreferences.getInstance();
    if (locale == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, locale.languageCode);
    }
    state = locale;
  }
}
