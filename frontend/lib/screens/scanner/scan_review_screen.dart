/// The page that reviews a scan. The list opens it, so in a browser it is its
/// own file.
library;

export 'scan_review_view.dart'
    if (dart.library.js_interop) 'scan_review_deferred.dart';
