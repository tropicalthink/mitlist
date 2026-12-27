/// The names of things [WordList.shipped] is made of (word_names.dart): in the
/// app itself on a phone, so they answer in the first frame. A browser draws
/// the first list without them and has them as a file, one for all that reads
/// them: the app and the scanner's worker.
library;

export 'names_direct.dart' if (dart.library.js_interop) 'names_web.dart';
