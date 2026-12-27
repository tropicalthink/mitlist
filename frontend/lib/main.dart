import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'config/api_config.dart';
import 'config/error_reporting_config.dart';
import 'first/rest.dart';
import 'l10n/app_language.dart';
import 'l10n/app_locale.dart';
import 'moments/ink_shaders.dart';
import 'providers/locale_provider.dart';
import 'services/first_list_page.dart';
import 'utils/app_update.dart';
import 'utils/loaded_prefs.dart';
import 'utils/saved_answers.dart';
import 'utils/silent_failure.dart';
import 'utils/url_strategy.dart';
import 'widgets/item_icon.dart';

Future<void> main() async {
  if (kIsWeb && ErrorReportingConfig.dsn.isNotEmpty) {
    // A browser says what nothing caught only here, and what reports it comes
    // after the first screen.
    await runZonedGuarded(_open, (error, stackTrace) {
      Zone.root.print('$error\n$stackTrace');
      reportSilentFailure(error, stackTrace);
    });
  } else {
    await _open();
  }
}

Future<void> _open() async {
  WidgetsFlutterBinding.ensureInitialized();
  ItemIcon.prepare();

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

  // A browser holds only the reader's language, and on a first visit only
  // what the first list needs: the rest of the app comes behind it
  // (first/rest.dart). Everyone else's first screen needs that rest.
  if (kIsWeb) {
    final locale = Locale(effectiveLanguageCode(
      LocaleNotifier.saved(prefs),
      WidgetsBinding.instance.platformDispatcher.locales,
    ));
    try {
      await (openFirstListPage() == null
          ? loadRest(locale)
          : loadFirstWords(locale));
    } catch (_) {
      // Offline by now, or a deploy replaced the file. Loading the page again
      // mends both.
      if (!await reloadIfAppUpdated()) sayAppCannotStart();
      return;
    }
  }

  void draw() => runApp(const ProviderScope(child: MitlistApp()));
  if (restOfApp case final rest?) {
    await rest.start(draw: draw);
  } else {
    draw();
  }
  // The ink's shaders and paper are made once the first screen is idle
  // (plan 072), so they never hold the first frame.
  InkShaders.warmWhenIdle();
}
