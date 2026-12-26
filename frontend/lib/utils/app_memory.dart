import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// What one running app keeps in memory beside its database: the ids the
/// server gave to things made on this device, its name on list requests. A
/// real app has one such memory, the process's, empty when the app starts.
///
/// A test that runs several apps in one process and reopens them (test/storm)
/// gives each run its own with [fork]: one phone then does not know what
/// another learned, and an app opened again remembers nothing, as on a phone.
abstract final class AppMemory {
  static final Map<Object, Object> _process = {};
  static const _key = #mitlistAppMemory;

  /// The thing kept under [key], made on first use.
  static T of<T extends Object>(Object key, T Function() make) {
    final memory = (Zone.current[_key] as Map<Object, Object>?) ?? _process;
    return (memory[key] ??= make()) as T;
  }

  /// The device's settings, for code without a provider to ask: the
  /// process's, or those [fork] was given.
  static Future<SharedPreferences> preferences() async =>
      (Zone.current[_settings] as SharedPreferences?) ??
      await SharedPreferences.getInstance();
  static const _settings = #mitlistAppSettings;

  /// A zone whose code has a memory of its own, empty, and [preferences] of
  /// its own: another phone's.
  static Zone fork({SharedPreferences? preferences}) =>
      Zone.current.fork(zoneValues: {
        _key: <Object, Object>{},
        if (preferences != null) _settings: preferences,
      });
}
