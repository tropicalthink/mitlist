import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

/// Whether this device can hold a saved answer of the server at all.
///
/// In its very first run it cannot, until the first one is written. Asking
/// the database then only holds the first request back: a browser has to
/// fetch the database's engine and create every table before it can say
/// "nothing", and the first screen waited for that.
///
/// A run that starts with any setting at all is not a first run, and reads
/// as before. What reads after a request failed (the saved copy that stands
/// in for it) never asks here, so a copy that is there after all is found.
abstract final class SavedAnswers {
  static const _key = 'saved_answers';
  static bool _none = false;
  static SharedPreferences? _prefs;

  /// `main` calls this with the settings it read, before anything writes one.
  static void startFrom(SharedPreferences prefs) {
    _prefs = prefs;
    _none = prefs.getKeys().isEmpty;
  }

  /// Nothing was ever saved on this device.
  static bool get none => _none;

  /// One is being saved.
  static void noteSaved() {
    if (!_none) return;
    _none = false;
    // So the next run starts with a setting even if nothing else wrote one.
    unawaited(_prefs?.setBool(_key, true).catchError((_) => false));
  }

  @visibleForTesting
  static void forget() {
    _prefs = null;
    _none = false;
  }
}
