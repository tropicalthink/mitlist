// Which picture the app's hand-written word table gives each name, for the
// model to learn from: dart teach_pictures.dart names.txt out.tsv
import 'dart:io';
import '../../frontend/lib/utils/item_glyph.dart';

void main(List<String> args) {
  final out = StringBuffer();
  for (final line in File(args[0]).readAsLinesSync()) {
    final found = itemGlyphFor(name: line);
    if (found != null && found.match == ItemGlyphMatch.item) {
      out.writeln('$line\t${found.glyph.emoji}\t${found.glyph.category}');
    }
  }
  File(args[1]).writeAsStringSync('$out');
}
