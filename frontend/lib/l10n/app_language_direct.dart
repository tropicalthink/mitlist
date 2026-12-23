import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

/// Gets [locale]'s words ready, so the first frame has them.
Future<void> loadAppLanguage(Locale locale) async {}

/// The words of [locale], outside the widget tree.
AppLocalizations appLocalizationsFor(Locale locale) =>
    lookupAppLocalizations(locale);

const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates =
    AppLocalizations.localizationsDelegates;
