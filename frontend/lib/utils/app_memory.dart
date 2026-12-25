import 'dart:async';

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

  /// A zone whose code has a memory of its own, empty.
  static Zone fork() =>
      Zone.current.fork(zoneValues: {_key: <Object, Object>{}});
}
