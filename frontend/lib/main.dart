import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app.dart';
import 'config/api_config.dart';
import 'l10n/app_language.dart';
import 'moments/ink_shaders.dart';
import 'pages/app_pages.dart';
import 'providers/locale_provider.dart';
import 'services/app_check_service.dart';
import 'services/error_reporter.dart';
import 'services/fcm_service.dart';
import 'services/scan/scan_credits.dart';
import 'services/server_language_sync.dart' show effectiveLanguageCode;
import 'utils/app_update.dart';
import 'utils/loaded_prefs.dart';
import 'utils/other_tabs.dart';
import 'utils/saved_answers.dart';
import 'utils/url_strategy.dart';
import 'widgets/item_icon.dart';

/// Must be a top-level function so the OS can invoke it in a separate isolate.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Home screen widget refreshes are handled natively, without Dart
  // (plans/047, contract C6).
  if (message.data['type'] == 'widget_refresh') return;
  // Firebase must be initialised before any Firebase services are used.
  await Firebase.initializeApp();
  // The OS displays the notification in the system tray automatically when a
  // notification payload is present.  Nothing more needed for the basic case.
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ItemIcon.prepare();
  addScanCredits();

  // Web routes on the URL path, not the default `#/` fragment. Every link
  // that reaches the web app from outside — recipe share links (/r/<token>),
  // household invites (/join/<code>), the OAuth callback (/auth/callback) and
  // push notification clicks — is a plain path. Under the hash strategy the
  // browser loads index.html for that path but Flutter only reads the
  // fragment, so the route was silently dropped and every deep link landed
  // on /home or /welcome. nginx/default.conf serves index.html for unknown
  // paths so a direct request still reaches the router. The fragment has to
  // survive too: the OAuth callback arrives as /auth/callback#handoff=…, and
  // the stock path strategy discards it before the router runs. No-op off
  // the web.
  usePathUrlStrategyKeepingFragment();

  // Apply a self-hoster's server choice before anything touches the network.
  final prefs = loadedPrefs = await SharedPreferences.getInstance();
  SavedAnswers.startFrom(prefs);
  ApiConfig.setRuntimeBaseUrl(prefs.getString(ApiConfig.serverUrlKey));
  followSessionInOtherTabs();

  // A browser holds only the reader's language; the first frame needs it.
  if (kIsWeb) {
    try {
      await loadAppLanguage(Locale(effectiveLanguageCode(
        LocaleNotifier.saved(prefs),
        WidgetsBinding.instance.platformDispatcher.locales,
      )));
    } catch (_) {
      // Offline by now, or a deploy replaced the file. Loading the page again
      // mends both.
      if (!await reloadIfAppUpdated()) sayAppCannotStart();
      return;
    }
  }

  // Crash and error reports only when the build sets GLITCHTIP_DSN.
  await ErrorReporter.start(() {
    runApp(const ProviderScope(child: MitlistApp()));
    _startFirebaseAfterFirstFrame();
    // The ink's shaders and paper are made once the first screen is idle
    // (plan 072), so they never hold the first frame.
    InkShaders.warmWhenIdle();
    // A browser gets the other tabs once this screen has had its turn.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Then the whole app is kept there, to open without a connection.
      if (kIsWeb) {
        Timer(const Duration(seconds: 3), () async {
          await preloadAreasWhenIdle();
          await saveAppForOffline();
        });
      }
    });
  });
}

/// Firebase is not needed to draw the app, so it starts once the first frame
/// is up instead of holding it. Whatever needs it first (push registration
/// at sign-in, an App Check token for guest sign-up) awaits the same
/// in-flight initialisation.
void _startFirebaseAfterFirstFrame() {
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    // FCM is optional: only wired up when google-services.json /
    // GoogleService-Info.plist are present (Firebase project created).
    // Without them, push is disabled but the app runs.
    if (!kIsWeb && await FcmService.ensureFirebaseCore()) {
      FirebaseMessaging.onBackgroundMessage(
          _firebaseMessagingBackgroundHandler);
    }
    // App Check is build-time opt-in and mobile-only: its web provider would
    // be reCAPTCHA Enterprise, and web uses Cloudflare Turnstile instead (see
    // TurnstileConfig). Official workflows enable it; self-hosted builds
    // remain Firebase-free unless their operator opts in. Guest creation's
    // token request awaits this same attempt.
    unawaited(FirebaseAppCheckService.initialize());
  });
}
