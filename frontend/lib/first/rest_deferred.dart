import 'package:flutter/widgets.dart';

import '../l10n/app_language.dart';
import '../pages/app_part.dart';
import '../services/words/known_words.dart';
import 'rest_of_app.dart';
import 'the_rest.dart' deferred as rest;
import 'whole_fonts.dart';

final _part = AppPart('rest', rest.loadLibrary);
final _things = AppPart('things', loadThings);
RestOfApp? _rest;

/// The rest of the app, once [loadRest] has brought it.
RestOfApp? get restOfApp => _rest;

/// Brings the rest of the app, every word of [locale] and what there is to buy.
Future<RestOfApp> loadRest(Locale locale) async {
  await [_part.load(), loadAppLanguage(locale), _things.load()].wait;
  return _rest ??= rest.theRest();
}

/// What there is to buy, and before it the font its pictures are in.
Future<void> loadThings() async {
  await loadWholeFonts();
  await loadKnownWords();
}
