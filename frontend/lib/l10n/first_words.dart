/// The few words the first list says. A phone takes them from the app's words;
/// a browser has them before those, from a file of their own
/// (tool/gen_first_words.dart). What the first list draws says its words
/// through [firstWordsOf], never through `AppLocalizations`, which would hold
/// the first screen until all the app's words are there.
library;

export 'first/first_words.dart';
export 'first_words_direct.dart'
    if (dart.library.js_interop) 'first_words_deferred.dart';
