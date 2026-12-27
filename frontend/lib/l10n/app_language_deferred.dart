import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../pages/app_part.dart';
import 'app_localizations.dart';
import 'first/first_words.dart';
import 'web/language_de.dart' deferred as de;
import 'web/language_en.dart' deferred as en;
import 'web/language_es.dart' deferred as es;
import 'web/language_fr.dart' deferred as fr;
import 'web/language_nl.dart' deferred as nl;
import 'web/web_language.dart';
import 'web/words_de.dart' deferred as words_de;
import 'web/words_en.dart' deferred as words_en;
import 'web/words_es.dart' deferred as words_es;
import 'web/words_fr.dart' deferred as words_fr;
import 'web/words_nl.dart' deferred as words_nl;

/// A file of a language, and what is in it once it is there.
class _File<T extends Object> {
  _File(String name, Future<void> Function() fetch, this._read)
      : _part = AppPart(name, fetch);

  final AppPart _part;
  final T Function() _read;
  T? _here;

  T? get here => _here;

  Future<T> load() {
    if (_here case final here?) return SynchronousFuture(here);
    return _part.load().then((_) => _here ??= _read());
  }
}

/// What the first list says and Flutter's own words.
final _first = {
  'de': _File('language_de', de.loadLibrary, () => de.language),
  'en': _File('language_en', en.loadLibrary, () => en.language),
  'es': _File('language_es', es.loadLibrary, () => es.language),
  'fr': _File('language_fr', fr.loadLibrary, () => fr.language),
  'nl': _File('language_nl', nl.loadLibrary, () => nl.language),
};

/// Every word of the app.
final _all = {
  'de': _File('words_de', words_de.loadLibrary, () => words_de.words),
  'en': _File('words_en', words_en.loadLibrary, () => words_en.words),
  'es': _File('words_es', words_es.loadLibrary, () => words_es.words),
  'fr': _File('words_fr', words_fr.loadLibrary, () => words_fr.words),
  'nl': _File('words_nl', words_nl.loadLibrary, () => words_nl.words),
};

/// The language on screen.
String? _last;

/// Gets [locale]'s words for the first list ready, so the first frame has them.
Future<void> loadFirstWords(Locale locale) =>
    _load(_first, locale.languageCode);

/// Gets every word of [locale] ready, before the rest of the app is drawn.
Future<void> loadAppLanguage(Locale locale) =>
    [_first, _all].map((files) => _load(files, locale.languageCode)).wait;

Future<T> _load<T extends Object>(Map<String, _File<T>> files, String code) {
  final loading = files[code]!.load();
  if (loading is SynchronousFuture<T>) {
    _last = code;
    return loading;
  }
  return loading.then((words) {
    _last = code;
    return words;
  });
}

/// The words of [locale], outside the widget tree. The app is on screen in
/// its language by then, so that one is loaded; if another is asked for, the
/// words are the ones on screen.
AppLocalizations appLocalizationsFor(Locale locale) =>
    (_all[locale.languageCode]?.here ?? _all[_last]!.here)!;

/// The words the first list needs.
final List<LocalizationsDelegate<dynamic>> firstLocalizationsDelegates = [
  _Delegate<WebLanguage, FirstWords>(_first, _words),
  _Delegate<WebLanguage, MaterialLocalizations>(_first, _material),
  _Delegate<WebLanguage, CupertinoLocalizations>(_first, _cupertino),
  _Delegate<WebLanguage, WidgetsLocalizations>(_first, _widgets),
];

final List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  _Delegate<AppLocalizations, AppLocalizations>(_all, _app),
  ...firstLocalizationsDelegates,
];

AppLocalizations _app(AppLocalizations words) => words;
FirstWords _words(WebLanguage l) => l.first;
MaterialLocalizations _material(WebLanguage l) => l.material;
CupertinoLocalizations _cupertino(WebLanguage l) => l.cupertino;
WidgetsLocalizations _widgets(WebLanguage l) => l.widgets;

/// One delegate per kind of words, from the language's files: ready at once
/// for a loaded language, so a rebuild never drops a frame.
class _Delegate<T extends Object, W> extends LocalizationsDelegate<W> {
  const _Delegate(this._files, this._pick);

  final Map<String, _File<T>> _files;
  final W Function(T) _pick;

  @override
  bool isSupported(Locale locale) => _files.containsKey(locale.languageCode);

  @override
  Future<W> load(Locale locale) {
    final loading = _load(_files, locale.languageCode);
    if (loading is SynchronousFuture<T>) return loading.then(_pick);
    // Chosen under You with the network gone: stay in the words on screen.
    return loading.then(_pick, onError: (Object e, StackTrace st) {
      final last = _files[_last]?.here;
      if (last == null) Error.throwWithStackTrace(e, st);
      return _pick(last);
    });
  }

  @override
  bool shouldReload(_Delegate<T, W> old) => false;
}
