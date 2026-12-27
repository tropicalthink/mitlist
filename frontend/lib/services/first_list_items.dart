import '../models/list_models.dart';
import '../utils/list_composer_parser.dart';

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
