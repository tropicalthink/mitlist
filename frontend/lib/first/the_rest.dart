import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_running.dart';
import '../pages/app_pages.dart';
import '../providers/auth_provider.dart' show authBootstrapProvider;
import '../providers/billing_provider.dart' show supporterPerksProvider;
import '../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../router.dart';
import '../screens/auth/cold_start_draft.dart';
import '../screens/auth/cold_start_household.dart';
import '../services/app_check_service.dart';
import '../services/error_reporter.dart';
import '../services/fcm_service.dart';
import '../services/scan/scan_credits.dart';
import '../utils/app_update.dart';
import '../utils/other_tabs.dart';
import '../widgets/household_tab_title.dart';
import '../widgets/shell_trailing_actions.dart';
import 'rest_of_app.dart';
import 'web_plugins.dart';

RestOfApp theRest() {
  registerWebPlugins();
  return const TheRest();
}

class TheRest implements RestOfApp {
  const TheRest();

  @override
  Future<void> start({void Function()? draw}) {
    addScanCredits();
    followSessionInOtherTabs();
    // Crash and error reports only when the build sets GLITCHTIP_DSN.
    return ErrorReporter.start(() {
      draw?.call();
      _startFirebaseAfterFirstFrame();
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

  @override
  Future<void> ready(ProviderContainer app) =>
      app.read(authBootstrapProvider.future).catchError((Object _) => false);

  @override
  RouterConfig<Object> pages(WidgetRef ref) => ref.watch(routerProvider);

  @override
  Widget around(Widget pages) => AppRunning(child: pages);

  @override
  ColdStartWork coldStart(ColdStartDraft draft, ProviderContainer app) {
    // The page the first list goes on as.
    unawaited(loadArea(PageArea.lists).catchError((_) {}));
    return ColdStartHousehold(draft, app);
  }

  @override
  Widget withHousehold(Widget title) => HouseholdTabTitle(title: title);

  @override
  List<Widget> shellActions(BuildContext context) =>
      shellTrailingActions(context);

  @override
  String? userId(Ref ref) => ref.read(currentUserIdProvider).valueOrNull;

  @override
  bool supporterPerks(Ref ref) => ref.watch(supporterPerksProvider);
}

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
