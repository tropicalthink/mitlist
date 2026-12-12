import '../models/list_models.dart';
import '../services/scan/resolution/string_sim.dart' show normaliseText;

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
  final unitWords = unit == null ? null : normaliseText(unit);
  ListItem? open;
  ListItem? checked;
  for (final item in items) {
    if (normaliseText(item.name) != target) continue;
    if (unitWords != null && normaliseText(item.unit) != unitWords) continue;
    if (item.checked) {
      if (checked == null || item.position < checked.position) checked = item;
    } else {
      if (open == null || item.position < open.position) open = item;
    }
  }
  return open ?? checked;
}
