import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

SharedPreferences? _loaded;

/// The saved settings, once `main` has read them (before the first frame);
/// null before that and in tests that do not set it. A setting that shapes
/// what is drawn (theme, language, text size, a screen's filter) starts from
/// here: read in a future, the first frame shows the default and then jumps.
SharedPreferences? get loadedPrefs => _loaded;
set loadedPrefs(SharedPreferences? prefs) => _loaded = prefs;

/// Runs [read] now where the settings are already in memory, else once they
/// are. The caller checks `mounted`.
void withPrefs(void Function(SharedPreferences prefs) read) {
  final loaded = _loaded;
  if (loaded != null) return read(loaded);
  unawaited(SharedPreferences.getInstance().then(read));
}
