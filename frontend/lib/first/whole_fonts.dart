/// The app's fonts, every letter, icon and picture of them. A phone has them. A
/// browser draws the first list with small cuts (tool/subset_web_fonts.py).
library;

export 'whole_fonts_direct.dart'
    if (dart.library.js_interop) 'whole_fonts_web.dart';
