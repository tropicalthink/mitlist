import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'app_worker_web.dart';

/// The build this page came from: tool/finish_web_build.dart writes it into
/// index.html. Null in a build it did not finish (`flutter run`).
String? get _runningBuild => _buildIn(web.document);

String? _buildIn(web.Document document) => document
    .querySelector('meta[name="mitlist-build"]')
    ?.getAttribute('content');

const _reloadedForKey = 'mitlist_reloaded_for';

/// Loads the page again, at the address the person is on, when the server
/// has another build than the one running: its files replaced this one's, so
/// a part not fetched yet cannot be had any more. Once per build, so a server
/// that is halfway through an update never puts the page in a loop.
Future<bool> reloadIfAppUpdated() async {
  final running = _runningBuild;
  if (running == null) return false;
  try {
    final response = await web.window
        .fetch(
          Uri.base.resolve('/index.html').toString().toJS,
          web.RequestInit(cache: 'no-store'),
        )
        .toDart
        .timeout(const Duration(seconds: 10));
    if (!response.ok) return false;
    final html = (await response.text().toDart).toDart;
    final latest =
        _buildIn(web.DOMParser().parseFromString(html.toJS, 'text/html'));
    if (latest == null || latest == running) return false;
    final session = web.window.sessionStorage;
    if (session.getItem(_reloadedForKey) == latest) return false;
    session.setItem(_reloadedForKey, latest);
    web.window.location.reload();
    return true;
  } catch (_) {
    // Offline, most likely; the page offers Retry.
    return false;
  }
}

@JS('mitlistStuck')
external JSFunction? get _stuck;

@JS('mitlistWaits')
external JSFunction? get _waits;

var _waiting = 0;

/// Keeps the page's own waiting view (web/index.html) over the app, or lets it
/// go: once for each who asked for it (widgets/nothing_to_show_yet.dart).
void keepWaitingPage(bool on) {
  _waiting += on ? 1 : -1;
  _waits?.callAsFunction(null, (_waiting > 0).toJS);
}

/// The app cannot draw its first frame: the page says so and offers a retry
/// (web/invite_page.js).
void sayAppCannotStart() => _stuck?.callAsFunction();

/// The browser's next idle moment, at most two seconds away; never while a page
/// drawn before the app (web/invite_page.js, web/first_list.js) is up, as what
/// takes its place goes first.
Future<void> whenBrowserIsIdle() async {
  while (web.document.querySelector('#invite, #first-list') != null) {
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  final done = Completer<void>();
  // Safari has no requestIdleCallback before 18.
  if (!web.window.hasProperty('requestIdleCallback'.toJS).toDart) {
    return Future<void>.delayed(const Duration(milliseconds: 300));
  }
  web.window.requestIdleCallback(
    ((JSObject _) => done.complete()).toJS,
    web.IdleRequestOptions(timeout: 2000),
  );
  return done.future;
}

/// Saves the app on this device once it runs and has gone quiet, so it opens
/// without a connection from then on.
Future<void> saveAppForOffline() async {
  final running = _runningBuild;
  if (running == null) return;
  await whenBrowserIsIdle();
  await saveAppInWorker(running, saveData: savesData());
}

/// The person asked their browser to save data.
bool savesData() {
  final connection = (web.window.navigator as JSObject)
      .getProperty<JSObject?>('connection'.toJS);
  return connection?.getProperty<JSBoolean?>('saveData'.toJS)?.toDart ?? false;
}
