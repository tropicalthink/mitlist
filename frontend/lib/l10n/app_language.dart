/// The app's words in the reader's language.
///
/// A phone build has all five languages in it. In a browser each is two files
/// of its own, and only the reader's are loaded: what the first list says with
/// Flutter's own words, and the rest of the app's words after it. So
/// nothing in the web build may use `AppLocalizations.localizationsDelegates`
/// or `lookupAppLocalizations`: either brings all of them (and Flutter's
/// hundred others) back into what every visitor downloads.
library;

export 'app_language_direct.dart'
    if (dart.library.js_interop) 'app_language_deferred.dart';
