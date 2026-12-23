/// What this app needs of a server: the number `apiLevel` in
/// backend/internal/api/handlers/oauth.go had when this app was released.
/// Raise both together.
const kApiLevel = 1;

/// How the app and the server it talks to compare in age. On the hosted
/// service the server is always first; someone's own server may be months
/// behind the store app, or ahead of an app that is not updated.
enum ServerFit {
  /// The same age, or not known.
  match,
  serverOlder,
  appOlder;

  /// From the server's answer to `/oauth/providers`; null when it could not
  /// be asked. A server from before `api_level` counts as level 0.
  static ServerFit of(Map<String, dynamic>? answer) {
    if (answer == null) return match;
    final level = answer['api_level'];
    final server = level is num ? level.toInt() : 0;
    if (server < kApiLevel) return serverOlder;
    if (server > kApiLevel) return appOlder;
    return match;
  }

  /// The last answer's, for the words of an error (utils/friendly_error.dart).
  static ServerFit current = match;
}
