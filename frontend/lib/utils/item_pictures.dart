import 'item_glyph.dart' show ItemGlyph;

/// The words behind the item pictures (item_glyph_words.dart).
class ItemPictures {
  const ItemPictures(this.words, {required this.romance});

  /// As [write] wrote it: a browser has the table as text.
  factory ItemPictures.parse(String text) {
    final [romance, ...lines] = text.split('\n');
    return ItemPictures(
      [
        for (final line in lines)
          if (line.split('\t')
              case [final emoji, final kind, final form, final words])
            PictureWords(
              emoji.isEmpty ? kKindOnly : ItemGlyph(emoji, kind),
              words,
              form: form.isNotEmpty,
            ),
      ],
      romance: romance.split('|').toSet(),
    );
  }

  final List<PictureWords> words;

  /// Known words only French or Spanish use: a name with one of them names
  /// the thing first ("Melon miel", "Yaourt fraise").
  final Set<String> romance;

  String write() => [
        romance.join('|'),
        for (final PictureWords(:glyph, :words, :form) in words)
          [glyph.emoji, glyph.category, if (form) 'form' else '', words]
              .join('\t'),
      ].join('\n');
}

class PictureWords {
  const PictureWords(this.glyph, this.words, {this.form = false});
  final ItemGlyph glyph;

  /// Folded words ([foldItemWords]), separated by `|`.
  final String words;

  /// The words say what the thing is, and win over the words of what it
  /// tastes of or is made from.
  final bool form;
}

/// Said of something no picture fits: its kind's picture is shown instead
/// ("sunflower oil" is no sunflower, "protein powder" no spice).
const kKindOnly = ItemGlyph('', '');
