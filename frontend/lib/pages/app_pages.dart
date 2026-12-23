/// The router's pages outside the first screen, by area and route name.
///
/// Import a screen here (or in an area's own file) and nowhere in what the
/// first screen draws: one direct import puts the whole screen back in what
/// every visitor downloads first (test/structure/first_load_test.dart).
library;

export 'app_pages_direct.dart'
    if (dart.library.js_interop) 'app_pages_deferred.dart';
export 'page_area.dart';
