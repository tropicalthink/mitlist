import 'package:flutter/widgets.dart';

import '../l10n/app_language.dart';
import '../pages/app_part.dart';
import '../services/words/known_words.dart';
import 'rest_of_app.dart';
import 'the_rest.dart' deferred as rest;

final _part = AppPart('rest', rest.loadLibrary);
final _words = AppPart('known words', loadKnownWords);
RestOfApp? _rest;

/// The rest of the app, once [loadRest] has brought it.
RestOfApp? get restOfApp => _rest;

/// Brings the rest of the app, every word of [locale] and what there is to buy.
Future<RestOfApp> loadRest(Locale locale) async {
  await [_part.load(), loadAppLanguage(locale), _words.load()].wait;
  return _rest ??= rest.theRest();
}
