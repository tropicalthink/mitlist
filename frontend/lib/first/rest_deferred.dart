import 'package:flutter/widgets.dart';

import '../l10n/app_language.dart';
import '../pages/app_part.dart';
import '../services/words/names.dart';
import 'rest_of_app.dart';
import 'the_rest.dart' deferred as rest;

final _part = AppPart('rest', rest.loadLibrary);
final _names = AppPart('names', loadWordNames);
RestOfApp? _rest;

/// The rest of the app, once [loadRest] has brought it.
RestOfApp? get restOfApp => _rest;

/// Brings the rest of the app, every word of [locale] and the names of things.
Future<RestOfApp> loadRest(Locale locale) async {
  await [_part.load(), loadAppLanguage(locale), _names.load()].wait;
  return _rest ??= rest.theRest();
}
