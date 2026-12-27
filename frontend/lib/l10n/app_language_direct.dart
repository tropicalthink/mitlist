import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

/// Gets [locale]'s words for the first list ready, so the first frame has them.
Future<void> loadFirstWords(Locale locale) async {}

/// Gets every word of [locale] ready, before the rest of the app is drawn.
Future<void> loadAppLanguage(Locale locale) async {}

/// The words of [locale], outside the widget tree.
AppLocalizations appLocalizationsFor(Locale locale) =>
    lookupAppLocalizations(locale);

/// The words the first list needs.
const firstLocalizationsDelegates = appLocalizationsDelegates;

const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates =
    AppLocalizations.localizationsDelegates;
