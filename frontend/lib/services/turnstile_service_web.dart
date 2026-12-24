// ignore_for_file: avoid_web_libraries_in_flutter

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../config/turnstile_config.dart';
import 'guest_check.dart';
import 'turnstile_provider.dart';

/// `window.turnstile`, present once the Cloudflare script has loaded
/// ([TurnstileService.warm]). Explicit rendering (`?render=explicit`) means the script never hunts
/// the DOM for widgets on its own, so nothing appears until we ask.
@JS('turnstile')
external _TurnstileApi? get _turnstileApi;

extension type _TurnstileApi._(JSObject _) implements JSObject {
  external String render(web.HTMLElement container, JSObject options);
  external void remove(String widgetId);
}

/// Fetches Turnstile tokens for web guest sign-up.
///
/// Each call renders a fresh widget: Turnstile tokens are single-use and
/// short-lived, so caching one would produce a token the API has already seen.
class TurnstileService implements TurnstileTokenProvider {
  TurnstileService._();

  static final TurnstileService instance = TurnstileService._();

  /// How long to wait for the Cloudflare script, then for the challenge. The
  /// script is small, so one that takes longer is blocked; the challenge wait is generous because an invisible widget may still be
  /// working through a proof.
  static const Duration _scriptTimeout = Duration(seconds: 10);
  static const Duration _challengeTimeout = Duration(seconds: 20);

  static const _script =
      'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
  web.HTMLScriptElement? _asked;

  /// Starts loading Cloudflare's script. Only a page that is about to make a
  /// guest asks for it, so nobody else's first load waits for it (and nobody
  /// else's browser talks to Cloudflare).
  void warm() {
    if (!TurnstileConfig.enabled || _turnstileApi != null || _asked != null) {
      return;
    }
    final script = web.document.createElement('script') as web.HTMLScriptElement
      ..src = _script
      ..async = true;
    // Blocked or offline: the next guest asks again.
    script.onerror = ((JSAny? _) {
      script.remove();
      _asked = null;
    }).toJS;
    _asked = script;
    web.document.head!.append(script);
  }

  @override
  Future<String?> getToken() async {
    if (!TurnstileConfig.enabled) return null;
    warm();

    final api = await _waitForScript();
    if (api == null) {
      throw const GuestCheckException(
        GuestCheckFailure.blocked,
        'The Turnstile script did not load',
      );
    }

    // Off-screen rather than display:none — a display:none container makes
    // some browsers skip layout for the iframe, and Turnstile needs it laid
    // out to run.
    final container = web.document.createElement('div') as web.HTMLElement;
    container.style.position = 'absolute';
    container.style.left = '-9999px';
    container.style.top = '0';
    container.style.width = '300px';
    container.style.height = '65px';
    web.document.body?.append(container);

    final completer = Completer<String?>();
    String? widgetId;

    void finish(String? token) {
      if (!completer.isCompleted) completer.complete(token);
    }

    try {
      // Built property by property rather than with jsify(): the values are
      // already-converted JS callbacks, which jsify() is not specified to pass
      // through untouched.
      final options = JSObject();
      options.setProperty('sitekey'.toJS, TurnstileConfig.siteKey.toJS);
      options.setProperty('action'.toJS, 'guest'.toJS);
      options.setProperty(
        'callback'.toJS,
        ((JSString token) => finish(token.toDart)).toJS,
      );
      options.setProperty(
        'error-callback'.toJS,
        ((JSAny? _) => finish(null)).toJS,
      );
      options.setProperty(
        'timeout-callback'.toJS,
        ((JSAny? _) => finish(null)).toJS,
      );

      widgetId = api.render(container, options);

      final token = await completer.future.timeout(
        _challengeTimeout,
        onTimeout: () => null,
      );
      if (token == null || token.isEmpty) {
        throw const GuestCheckException(
          GuestCheckFailure.failed,
          'Turnstile gave no token',
        );
      }
      return token;
    } finally {
      if (widgetId != null) {
        api.remove(widgetId);
      }
      container.remove();
    }
  }

  /// [warm] only starts the script, so `window.turnstile` may not exist yet.
  Future<_TurnstileApi?> _waitForScript() async {
    const step = Duration(milliseconds: 100);
    var waited = Duration.zero;
    while (waited < _scriptTimeout) {
      final api = _turnstileApi;
      if (api != null) return api;
      await Future<void>.delayed(step);
      waited += step;
    }
    return _turnstileApi;
  }
}
