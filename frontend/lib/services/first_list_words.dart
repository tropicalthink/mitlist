// What the first list's page (web/first_list.js) knows about words, before
// the app is there: the same code that reads, pictures and offers a line in
// the app, compiled on its own (web/first_list_words.dart). Plain Dart only.
import '../models/list_models.dart';
import '../utils/item_glyph.dart';
import '../utils/list_composer_parser.dart';
import '../utils/list_line_match.dart';
import 'scan/everyday_groceries.dart';
import 'scan/suggestion_ranking.dart';
import 'words/display_lang.dart';

/// One question of the page: `{lang, lines, ticked, text}`, and with
/// `add` or `pick` what a person did.
///
/// Answers `rows` (each line's name, amount, unit, note and picture),
/// `picture` (what the "+" turns into) and `offers` (the lines under the
/// add line). `add` also answers the `lines` and `ticked` after it and
/// `already`, the name of the line that was there; `pick` the `text` that
/// is then added.
Map<String, Object?> firstListWords(Map<String, Object?> asked) {
  setGroceryDisplayLang(asked['lang'] as String?);
  final lines = [...(asked['lines']! as List).cast<String>()];
  final ticked = {
    ...(asked['ticked']! as List).cast<num>().map((n) => n.toInt())
  };
  final text = asked['text']! as String;
  final answer = <String, Object?>{};

  if (asked['pick'] case final String name?) {
    // On the list and typed as it stands, it is that line; with an amount,
    // or among others, it goes in as typed.
    final alone = splitComposerItems(text).length < 2;
    final typed = parseAddLine(composerWithName(text, name));
    answer['text'] = asked['here'] == true && alone && isBareItem(typed)
        ? name
        : composerWithName(text, name);
  }
  if (asked['add'] case final String words?) {
    final added = splitComposerItems(words.trim());
    for (final line in added) {
      final item = parseAddLine(line);
      final there = isBareItem(item)
          ? matchingThing(firstListItems(lines, ticked), item.name)
          : null;
      if (there == null) {
        lines.add(line);
      } else if (!ticked.remove(there.position) && added.length == 1) {
        answer['already'] = there.name;
      }
    }
    answer['lines'] = lines;
    answer['ticked'] = ticked.toList();
  }

  final items = firstListItems(lines, ticked);
  final words =
      text.trim().isEmpty || text.contains('\n') ? '' : composerQuery(text);
  final offered = (SuggestionRanking()
        ..beginQuery(words)
        ..setListItemSuggestions(linesLike(items, words))
        ..setEveryday(everydayGroceries(words, lang: groceryDisplayLang)))
      .suggestions
      .take(4);
  return {
    ...answer,
    'rows': [
      for (final item in items)
        {
          'name': item.name,
          'amount': _amount(item.quantity),
          'unit': item.unit,
          'note': item.note,
          'picture': itemGlyphFor(name: item.name)?.glyph.emoji,
        },
    ],
    'picture': words.runes.length < 3
        ? null
        : switch (itemGlyphFor(name: words)) {
            (:final glyph, match: ItemGlyphMatch.item) => glyph.emoji,
            _ => null,
          },
    'offers': [
      for (final offer in offered)
        {
          'name': offer.name,
          'here': offer.isOnList,
          'ticked': offer.onListChecked,
          'picture': itemGlyphFor(
            canonicalItemId: offer.canonicalItemId,
            name: offer.name,
            category: offer.category,
          )?.glyph.emoji,
        },
    ],
  };
}

/// Two decimals at most, with a point: the page writes the language's own.
/// Empty for one of something.
String _amount(double quantity) {
  final cents = (quantity * 100).round();
  if (cents % 100 == 0) return '${cents ~/ 100}';
  return (cents / 100).toString();
}

/// Just the thing, with no amount.
bool isBareItem(ParsedComposerItem item) =>
    item.quantity == 1 && item.unit.isEmpty;

final _shownAt = DateTime.now();

/// Line [i] of the first list as the real one will have it: "2 kg rice" is
/// rice, two kilos.
ListItem firstListItem(List<String> lines, Set<int> ticked, int i) {
  final parsed = parseAddLine(lines[i]);
  return ListItem(
    id: 'cold-start-$i',
    listId: 'cold-start',
    name: parsed.name,
    quantity: parsed.quantity,
    unit: parsed.unit,
    note: parsed.note,
    checked: ticked.contains(i),
    position: i,
    createdAt: _shownAt,
    updatedAt: _shownAt,
  );
}

List<ListItem> firstListItems(List<String> lines, Set<int> ticked) => [
      for (var i = 0; i < lines.length; i++) firstListItem(lines, ticked, i),
    ];
