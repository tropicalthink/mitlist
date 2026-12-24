import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../config/api_config.dart';
import '../services/auth_service.dart';
import 'other_tabs.dart';

/// Loads this page again when another tab signs out or signs someone in, so
/// it opens as whoever is signed in now. The browser tells only the other
/// tabs of a change, never the one that made it.
void followSessionInOtherTabs() {
  web.window.addEventListener(
    'storage',
    (web.StorageEvent event) {
      if (sessionChangedElsewhere(
        key: event.key,
        before: event.oldValue,
        after: event.newValue,
        // As shared_preferences names its keys in a browser.
        userKey: 'flutter.${ApiConfig.userDataKey}',
        ownerKey: 'flutter.${AuthService.localDataOwnerKey}',
      )) {
        web.window.location.reload();
      }
    }.toJS,
  );
}
