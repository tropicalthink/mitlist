import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui' show loadFontFromList;

import 'package:flutter/services.dart' show rootBundle;

/// The list of the whole fonts, where the page began with the cuts
/// (tool/finish_web_build.dart).
@JS('mitlistFonts.whole')
external String? get _list;

@JS('mitlistFonts')
external JSAny? get _cuts;

Future<void>? _loading;

/// Puts the whole fonts in the place of the cuts. Both are from the same files,
/// so what is written stands where it stood. One that failed can be tried
/// again.
Future<void> loadWholeFonts() => _loading ??= () async {
      if (_cuts == null) return;
      try {
        final families =
            jsonDecode(await rootBundle.loadString(_list!)) as List;
        await Future.wait([
          for (final {'family': String family, 'fonts': List fonts}
              in families.cast<Map<String, dynamic>>())
            for (final {'asset': String asset} in fonts)
              rootBundle.load(asset).then((font) => loadFontFromList(
                  font.buffer
                      .asUint8List(font.offsetInBytes, font.lengthInBytes),
                  fontFamily: family)),
        ]);
      } catch (_) {
        _loading = null;
        rethrow;
      }
    }();
