import 'package:shared_preferences/shared_preferences.dart';

import '../utils/grocery_merge.dart';
import 'learning_service.dart';

/// A pantry staple as a list flow sees it: its name and, when linked, the
/// household's grocery item.
typedef StapleLine = ({String name, String? canonicalItemId});

/// The pantry staples a household buys after all, learned from what anyone
/// in it added anyway ([stapleLessonKey]s).
class HouseholdStaples {
  const HouseholdStaples(this._learning);

  final LearningService _learning;

  /// Where a device kept them before the household shared them.
  static String prefKey(String groupId) => 'staples_bought:$groupId';

  Future<Set<String>> read(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    final kept = prefs.getStringList(prefKey(groupId));
    if (kept != null) {
      final known = await _learning.staplesBought(groupId);
      for (final key in kept) {
        if (known.contains(key)) continue;
        await _learning.staple(
            groupId: groupId, userId: '', key: key, bought: true);
      }
      await prefs.remove(prefKey(groupId));
    }
    return _learning.staplesBought(groupId);
  }

  /// Learns that [groupId] buys [bought], and that it no longer buys
  /// [leftOff].
  Future<void> update(
    String groupId, {
    Iterable<StapleLine> bought = const [],
    Iterable<StapleLine> leftOff = const [],
  }) async {
    if (bought.isEmpty && leftOff.isEmpty) return;
    final known = await read(groupId);
    for (final s in leftOff) {
      for (final key in stapleLessonKeys(s.name, s.canonicalItemId)) {
        if (!known.remove(key)) continue;
        await _learning.staple(
            groupId: groupId, userId: '', key: key, bought: false);
      }
    }
    for (final s in bought) {
      final key = stapleLessonKey(s.name, s.canonicalItemId);
      if (!known.add(key)) continue;
      await _learning.staple(
          groupId: groupId, userId: '', key: key, bought: true);
    }
  }
}
