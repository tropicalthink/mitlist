import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../pages/app_part.dart';
import 'app_localizations.dart';
import 'web/language_de.dart' deferred as de;
import 'web/language_en.dart' deferred as en;
import 'web/language_es.dart' deferred as es;
import 'web/language_fr.dart' deferred as fr;
import 'web/language_nl.dart' deferred as nl;
import 'web/web_language.dart';

final _parts = {
  'de': (AppPart('language_de', de.loadLibrary), () => de.language),
  'en': (AppPart('language_en', en.loadLibrary), () => en.language),
  'es': (AppPart('language_es', es.loadLibrary), () => es.language),
  'fr': (AppPart('language_fr', fr.loadLibrary), () => fr.language),
  'nl': (AppPart('language_nl', nl.loadLibrary), () => nl.language),
};

final _loaded = <String, WebLanguage>{};
String? _last;

/// Loads [locale]'s words, so the first frame has them.
Future<void> loadAppLanguage(Locale locale) => _load(locale);

Future<WebLanguage> _load(Locale locale) {
  final code = locale.languageCode;
  final ready = _loaded[code];
  if (ready != null) {
    _last = code;
    return SynchronousFuture(ready);
  }
  final (part, language) = _parts[code]!;
  return part.load().then((_) {
    _last = code;
    return _loaded[code] = language();
  });
}

/// The words of [locale], outside the widget tree. The app is on screen in
/// its language by then, so that one is loaded; if another is asked for, the
/// words are the ones on screen.
AppLocalizations appLocalizationsFor(Locale locale) =>
    (_loaded[locale.languageCode] ?? _loaded[_last]!).app;

const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  _Delegate<AppLocalizations>(_app),
  _Delegate<MaterialLocalizations>(_material),
  _Delegate<CupertinoLocalizations>(_cupertino),
  _Delegate<WidgetsLocalizations>(_widgets),
];

AppLocalizations _app(WebLanguage l) => l.app;
MaterialLocalizations _material(WebLanguage l) => l.material;
CupertinoLocalizations _cupertino(WebLanguage l) => l.cupertino;
WidgetsLocalizations _widgets(WebLanguage l) => l.widgets;

/// One delegate per kind of words, all from the same [WebLanguage]: ready at
/// once for a loaded language, so a rebuild never drops a frame.
class _Delegate<T> extends LocalizationsDelegate<T> {
  const _Delegate(this._pick);

  final T Function(WebLanguage) _pick;

  @override
  bool isSupported(Locale locale) => _parts.containsKey(locale.languageCode);

  @override
  Future<T> load(Locale locale) {
    final loading = _load(locale);
    if (loading is SynchronousFuture<WebLanguage>) return loading.then(_pick);
    // Chosen under You with the network gone: stay in the words on screen.
    return loading.then(_pick, onError: (Object e, StackTrace st) {
      final last = _loaded[_last];
      if (last == null) Error.throwWithStackTrace(e, st);
      return _pick(last);
    });
  }

  @override
  bool shouldReload(_Delegate<T> old) => false;
}
