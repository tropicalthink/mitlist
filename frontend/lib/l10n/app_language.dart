/// The app's words in the reader's language.
///
/// A phone build has all five languages in it. In a browser each is its own
/// file and only the reader's is loaded, with Flutter's own words for it, so
/// nothing in the web build may use `AppLocalizations.localizationsDelegates`
/// or `lookupAppLocalizations`: either brings all of them (and Flutter's
/// hundred others) back into what every visitor downloads.
library;

export 'app_language_direct.dart'
    if (dart.library.js_interop) 'app_language_deferred.dart';
