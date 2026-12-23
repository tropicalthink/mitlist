import '../utils/app_update.dart';

/// A part of the web app that is its own file ([loadLibrary] of a deferred
/// import). Loading it twice asks once; a load that failed can be tried again.
class AppPart {
  AppPart(this.name, this._fetch, {this.retryAfter = _defaultRetries});

  static const _defaultRetries = [
    Duration(milliseconds: 500),
    Duration(seconds: 2),
  ];

  final String name;
  final Future<void> Function() _fetch;

  /// The waits before trying again by itself: a phone changing networks drops
  /// a request or two.
  final List<Duration> retryAfter;

  bool _loaded = false;
  Future<void>? _loading;

  bool get loaded => _loaded;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      for (var attempt = 0;; attempt++) {
        try {
          await _fetch();
          _loaded = true;
          return;
        } catch (_) {
          if (attempt >= retryAfter.length) rethrow;
          await Future<void>.delayed(retryAfter[attempt]);
        }
      }
    } finally {
      if (!_loaded) _loading = null;
    }
  }
}

/// Loads [parts] one after another in the browser's idle moments. One that
/// fails is left for when it is opened, and the rest wait with it: the
/// network is probably gone.
Future<void> preloadParts(
  List<AppPart> parts, {
  Future<void> Function() idle = whenBrowserIsIdle,
}) async {
  if (savesData()) return;
  for (final part in parts) {
    if (part.loaded) continue;
    await idle();
    try {
      await part.load();
    } catch (_) {
      return;
    }
  }
}
