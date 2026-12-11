import 'package:shared_preferences/shared_preferences.dart';

/// The day this device first showed Home. Prompts that sell something the
/// person did not ask for (the widget promo, the calendar tour) wait until a
/// later day: the first session is for the one next step (plans/059).
class HomeFirstVisit {
  const HomeFirstVisit._();

  static const key = 'home_first_visit_at';

  /// Whether [now] is on a later calendar day than [firstVisit].
  static bool promptsAllowed(DateTime firstVisit, DateTime now) {
    final first = DateTime(firstVisit.year, firstVisit.month, firstVisit.day);
    final today = DateTime(now.year, now.month, now.day);
    return today.isAfter(first);
  }

  /// The first visit, recorded as [now] when there is none yet. Kept across
  /// sign-out, like the promo's own date: it is about this phone.
  static Future<DateTime> recordAndRead(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    final millis = prefs.getInt(key);
    if (millis != null) return DateTime.fromMillisecondsSinceEpoch(millis);
    await prefs.setInt(key, now.millisecondsSinceEpoch);
    return now;
  }
}
