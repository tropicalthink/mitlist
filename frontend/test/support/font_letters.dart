import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// The characters [font] maps, from its cmap (format 4 and 12 subtables).
Set<int> lettersOf(Uint8List font) {
  final data = ByteData.sublistView(font);
  final tables = data.getUint16(4);
  var cmap = -1;
  for (var i = 0; i < tables; i++) {
    final at = 12 + 16 * i;
    if (String.fromCharCodes(font.sublist(at, at + 4)) == 'cmap') {
      cmap = data.getUint32(at + 8);
    }
  }
  expect(cmap, isNot(-1), reason: 'the font has a cmap');
  final mapped = <int>{};
  final subtables = data.getUint16(cmap + 2);
  for (var i = 0; i < subtables; i++) {
    final at = cmap + data.getUint32(cmap + 4 + 8 * i + 4);
    switch (data.getUint16(at)) {
      case 4:
        final segments = data.getUint16(at + 6) ~/ 2;
        final ends = at + 14, starts = ends + 2 * segments + 2;
        for (var s = 0; s < segments; s++) {
          final end = data.getUint16(ends + 2 * s);
          final start = data.getUint16(starts + 2 * s);
          if (start == 0xffff) continue;
          for (var c = start; c <= end; c++) {
            mapped.add(c);
          }
        }
      case 12:
        final groups = data.getUint32(at + 12);
        for (var g = 0; g < groups; g++) {
          final from = data.getUint32(at + 16 + 12 * g);
          final to = data.getUint32(at + 20 + 12 * g);
          for (var c = from; c <= to; c++) {
            mapped.add(c);
          }
        }
    }
  }
  return mapped;
}
