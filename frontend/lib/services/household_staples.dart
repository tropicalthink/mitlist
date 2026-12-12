import 'package:shared_preferences/shared_preferences.dart';

import '../utils/grocery_merge.dart';

/// A pantry staple as a list flow sees it: its name and, when linked, the
/// household's grocery item.
typedef StapleLine = ({String name, String? canonicalItemId});

/// The pantry staples a household buys after all, learned on this device
/// from what the person added anyway ([stapleLessonKey]s), per household
/// in SharedPreferences. Kept across sign-out, like the household's other
/// preferences.
abstract final class HouseholdStaples {
  static String prefKey(String groupId) => 'staples_bought:$groupId';

  static Future<Set<String>> read(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    return {...?prefs.getStringList(prefKey(groupId))};
  }

  /// Learns that [groupId] buys [bought], and that it no longer buys
  /// [leftOff].
  static Future<void> update(
    String groupId, {
    Iterable<StapleLine> bought = const [],
    Iterable<StapleLine> leftOff = const [],
  }) async {
    if (bought.isEmpty && leftOff.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final keys = {...?prefs.getStringList(prefKey(groupId))};
    for (final s in leftOff) {
      keys.removeAll(stapleLessonKeys(s.name, s.canonicalItemId));
    }
    for (final s in bought) {
      keys.add(stapleLessonKey(s.name, s.canonicalItemId));
    }
    await prefs.setStringList(prefKey(groupId), keys.toList());
  }
}
