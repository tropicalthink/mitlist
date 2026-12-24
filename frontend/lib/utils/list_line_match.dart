import '../models/list_models.dart';
import '../services/scan/everyday_groceries.dart' show sameEverydayThing;
import '../services/scan/resolution/string_sim.dart' show normaliseText;
import 'item_glyph.dart' show foldItemWords;

/// The line [items] already has for an add of [name], or null: the same
/// words, ignoring case and spacing, an open line before a ticked one (if it
/// is already waiting to be bought there is nothing to bring back), then the
/// first by position.
///
/// With no [unit] (a bare add, "milk") a line of any unit matches, so "milk"
/// finds "2 l milk". With one, an amount ("2 kg rice"), only a line of the
/// same unit words does: the rule `ListRepository.addItemAmountOfflineFirst`
/// and the server top a line up by, so "2 KG rice" tops up "Rice 1 kg" and
/// "2 rice" is not "Rice 2 kg".
ListItem? matchingLine(Iterable<ListItem> items, String name, {String? unit}) {
  final target = normaliseText(name);
  if (target.isEmpty) return null;
  return _first(items, unit, (item) => normaliseText(item.name) == target);
}

/// [matchingLine] for what a person types: the same words first, else a line
/// that names the same thing another way ("tomato" finds "Tomatoes", "milk"
/// finds "Milch"). The amount then goes onto that line, under its own name.
ListItem? matchingThing(Iterable<ListItem> items, String name,
        {String? unit}) =>
    matchingLine(items, name, unit: unit) ??
    _first(items, unit, (item) => sameEverydayThing(item.name, name));

ListItem? _first(
  Iterable<ListItem> items,
  String? unit,
  bool Function(ListItem) matches,
) {
  final unitWords = unit == null ? null : normaliseText(unit);
  ListItem? open;
  ListItem? checked;
  for (final item in items) {
    if (unitWords != null && normaliseText(item.unit) != unitWords) continue;
    if (!matches(item)) continue;
    if (item.checked) {
      if (checked == null || item.position < checked.position) checked = item;
    } else {
      if (open == null || item.position < open.position) open = item;
    }
  }
  return open ?? checked;
}

/// The lines of [items] the words being typed may mean, to offer them back
/// rather than a second one: those a word of whose name starts that way
/// (accents aside), and the one that is the same thing under another name.
/// Ticked ones first, as an open one is on screen already, then names that
/// start with the words, then their place on the list.
List<ListItem> linesLike(Iterable<ListItem> items, String query) {
  final folded = foldItemWords(query);
  final plain = normaliseText(query);
  if (plain.isEmpty) return const [];
  final found = <(ListItem, bool)>[];
  for (final item in items) {
    // Words of another alphabet do not fold.
    final name =
        folded.isEmpty ? normaliseText(item.name) : foldItemWords(item.name);
    final words = folded.isEmpty ? plain : folded;
    if (name.startsWith(words)) {
      found.add((item, true));
    } else if (name.contains(' $words')) {
      found.add((item, false));
    }
  }
  if (found.isEmpty && folded.length >= 3) {
    final same =
        _first(items, null, (item) => sameEverydayThing(item.name, query));
    return [if (same != null) same];
  }
  found.sort((a, b) {
    if (a.$1.checked != b.$1.checked) return a.$1.checked ? -1 : 1;
    if (a.$2 != b.$2) return a.$2 ? -1 : 1;
    return a.$1.position.compareTo(b.$1.position);
  });
  return [for (final (item, _) in found) item];
}
