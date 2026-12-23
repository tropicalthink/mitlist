// API configuration for the mitlist Flutter app.
//
// This file defines the base URL for the API and other configuration values.
// In production, these values should be loaded from environment variables or a
// secure configuration service.

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

class ApiConfig {
  /// Set by tests to run the browser's session paths (a refresh token the
  /// server keeps in a cookie) on the VM; null means [kIsWeb].
  @visibleForTesting
  static bool? debugIsWeb;

  /// Whether the app runs in a browser.
  static bool get isWeb => debugIsWeb ?? kIsWeb;

  /// The base URL for the API.
  ///
  /// Set at build time via `--dart-define=API_BASE_URL=https://api.example.com`.
  /// A self-hoster can override it at runtime from the login screen; the
  /// override is persisted under [serverUrlKey] and applied in `main()` before
  /// the first network call, so store builds work against any server.
  /// Debug builds fall back to the local Go backend for convenience.
  static const String _baseUrlOverride =
      String.fromEnvironment('API_BASE_URL', defaultValue: '');

  /// Preference key holding the user-chosen server URL ('' / absent = default).
  static const String serverUrlKey = 'custom_server_url';

  static String? _runtimeBaseUrl;

  /// The user-chosen server URL, if any. Set from `main()` at startup and by
  /// the login screen's server sheet. Pass null/empty to return to [defaultBaseUrl].
  static String? get runtimeBaseUrl => _runtimeBaseUrl;

  static void setRuntimeBaseUrl(String? url) {
    final trimmed = url?.trim().replaceAll(RegExp(r'/+$'), '');
    _runtimeBaseUrl = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// The server the build ships with (dart-define, or the local Go backend in
  /// debug). A release web build made without API_BASE_URL talks to the
  /// origin that served it: the self-host image's nginx proxies `/api` to the
  /// backend, so one public URL serves both and the image needs no rebuild per
  /// domain. A release native build without API_BASE_URL returns '' and is only
  /// usable once the user picks a server.
  static String get defaultBaseUrl {
    if (_baseUrlOverride.isNotEmpty) return _baseUrlOverride;
    if (kReleaseMode) return kIsWeb ? Uri.base.origin : '';

    // Debug-only fallback to the local Go backend.
    // On Android emulators, "localhost" points to the emulator itself.
    if (!kIsWeb && Platform.isAndroid) {
      return 'http://10.0.2.2:8000';
    }

    return 'http://localhost:8000';
  }

  /// Whether a usable server URL exists (runtime override or build default).
  static bool get isConfigured =>
      _runtimeBaseUrl != null || defaultBaseUrl.isNotEmpty;

  static String get baseUrl => _runtimeBaseUrl ?? defaultBaseUrl;

  /// Whether this is the web app of a server someone runs themselves: built
  /// without API_BASE_URL, so it calls the origin that served it.
  static bool get servedByItsOwnServer =>
      isWeb && _baseUrlOverride.isEmpty && _runtimeBaseUrl == null;

  /// The API path prefix.
  static const String apiPrefix = '/api/v1';

  /// The timeout for API requests in seconds.
  static const int requestTimeoutSeconds = 30;

  /// The timeout for API requests as a Duration.
  ///
  /// This is the *response* budget — how long a reachable server is allowed to
  /// take. It is deliberately generous (slow uplinks, cold self-hosted
  /// instances) and must not be used as the connect budget.
  static const Duration requestTimeout =
      Duration(seconds: requestTimeoutSeconds);

  /// The response budget of a `GET` the response cache holds a saved copy
  /// for (see ResponseCacheInterceptor). Past it the saved copy is shown: on
  /// one bar in a supermarket a request can stall for the whole
  /// [requestTimeout], and a screen with something to show should not wait
  /// that long. Writes, uploads and reads with nothing saved keep their full
  /// budgets.
  static const Duration savedCopyReceiveTimeout = Duration(seconds: 8);

  /// How long to wait to establish a connection before declaring the server
  /// unreachable.
  ///
  /// Separate from [requestTimeout], and much shorter, because the two answer
  /// different questions. Failing to open a socket in 5s means there is nothing
  /// there; waiting the full 30s to conclude that froze every screen on cold
  /// start whenever the interface was up but the server was not reachable —
  /// the normal case for a self-hosted instance accessed away from home.
  ///
  /// Note this only bites when the connection *times out* (a filtered host that
  /// silently drops packets). DNS failure or a refused connection already
  /// failed fast.
  static const Duration connectTimeout = Duration(seconds: 5);

  /// The header name for the authorization token.
  static const String authorizationHeader = 'Authorization';

  /// The prefix for the authorization token type.
  static const String authorizationPrefix = 'Bearer ';

  /// The key for the access token in shared preferences.
  static const String accessTokenKey = 'access_token';

  /// The key for the refresh token in shared preferences.
  static const String refreshTokenKey = 'refresh_token';

  /// The key for the user data in shared preferences.
  static const String userDataKey = 'user_data';

  /// Whether the current session should survive app restarts.
  static const String persistSessionKey = 'persist_session';

  /// The provider round-trip this device started and has not finished, kept
  /// across the browser redirect.
  static const String pendingOAuthKey = 'pending_oauth';

  /// Where to land after a browser OAuth redirect (an invite accept page, a
  /// shared recipe). On web the round-trip is a full page load, so the
  /// in-memory pending navigation does not survive it.
  static const String pendingOAuthNavigationKey = 'pending_oauth_navigation';

  /// A scan left in the middle of its check, by user id. Goes with a sign-out.
  static const String unfinishedScanPrefix = 'scan_unfinished:';

  /// Native-app callback used for browser-based OAuth handoff on mobile.
  static const String nativeOAuthCallbackUri = 'mitlist:///auth/callback';

  /// Whether to verify SSL certificates.
  ///
  /// In production, this should be `true`.
  /// In development with self-signed certificates, this may need to be `false`.
  static const bool verifySsl = true;
}
