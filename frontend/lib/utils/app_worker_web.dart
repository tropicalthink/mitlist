import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Whether this browser has service workers for this page: none on a plain
/// http address, nor in some private windows.
bool get _hasWorkers =>
    (web.window.navigator as JSObject)
        .getProperty<JSAny?>('serviceWorker'.toJS) !=
    null;

/// The app's one service worker (web/service_worker.js): notifications, and
/// the app without a connection (web/offline_worker.js).
Future<web.ServiceWorkerRegistration> registerAppWorker() =>
    web.window.navigator.serviceWorker
        .register(
          '/service_worker.js'.toJS,
          web.RegistrationOptions(scope: '/', updateViaCache: 'none'),
        )
        .toDart;

/// Has the worker save this app, [build], so that it opens without a
/// connection. Asked once a visit, when the app runs and has gone quiet: what
/// the page has fetched comes from the browser's own cache, and when all of it
/// is saved already nothing is fetched at all.
Future<void> saveAppInWorker(String build, {required bool saveData}) async {
  if (!_hasWorkers) return;
  final container = web.window.navigator.serviceWorker;
  // Data is dear here: nothing new is started.
  if (saveData && container.controller == null) return;
  try {
    final registration = await registerAppWorker();
    await registration.update().toDart;
    final next = registration.installing ?? registration.waiting;
    if (next != null) {
      // One that cannot (of an older build, going) does not hold the saving up.
      await _takenOver(next)
          .timeout(const Duration(seconds: 10), onTimeout: () {});
    }
    final wish = JSObject()
      ..['build'] = build.toJS
      ..['variant'] = _engineVariant?.toJS
      ..['switched'] =
          (web.document.querySelector('meta[name="mitlist-engine"]') != null)
              .toJS
      ..['saveData'] = saveData.toJS;
    registration.active?.postMessage(JSObject()..['mitlistSave'] = wish);
  } catch (_) {
    // Offline, or a browser that keeps nothing: another visit will do.
  }
}

/// Has a new worker take over from the one before, now that nothing loads.
Future<void> _takenOver(web.ServiceWorker worker) {
  final done = Completer<void>();
  void look() {
    if (done.isCompleted) return;
    if (worker.state == 'installed') {
      worker.postMessage(JSObject()..['mitlistTakeOver'] = true.toJS);
    }
    if (worker.state == 'activated' || worker.state == 'redundant') {
      done.complete();
    }
  }

  worker.addEventListener('statechange', ((web.Event _) => look()).toJS);
  look();
  return done.future;
}

/// What draws the app in this browser: our own engine (web_engine), or one of
/// CanvasKit's two cuts, by what the page fetched.
String? get _engineVariant {
  final names = [
    for (final entry
        in web.window.performance.getEntriesByType('resource').toDart)
      entry.name,
  ];
  if (names.any((name) => name.contains('/ck/'))) {
    return names.any((name) => name.contains('/chromium/'))
        ? 'chromium'
        : 'full';
  }
  return names.any((name) => name.contains('/js/engine.')) ? 'light' : null;
}
