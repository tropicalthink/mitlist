import 'package:shared_preferences/shared_preferences.dart';

/// Decides whether to offer the home screen widgets (the promo sheet), on a
/// visit to a list (D-79): the offer comes to someone who keeps coming back
/// to their lists, where the shopping list widget is the obvious next step.
///
/// Pure, so every rule is unit tested without a widget tree:
/// - never on a platform without widgets;
/// - never before this visit is at least the [ListVisitLog.needed]th list
///   visit within [ListVisitLog.window];
/// - never when a mitlist widget is already on the home screen;
/// - the first time: shown, even when native code cannot say what is
///   installed;
/// - after that: again every [repeatAfter], and only while native code
///   reports a known empty home screen. An unknown state is not asked twice.
class WidgetPromoDecision {
  const WidgetPromoDecision._();

  /// Six weeks between showings.
  static const Duration repeatAfter = Duration(days: 42);

  static bool shouldShow({
    required DateTime now,
    required DateTime? lastShownAt,
    required List<String>? installedKinds,
    required bool supported,
    required int listVisitsThisWeek,
  }) {
    if (!supported) return false;
    if (listVisitsThisWeek < ListVisitLog.needed) return false;
    if (installedKinds != null && installedKinds.isNotEmpty) return false;
    if (lastShownAt == null) return true;
    if (installedKinds == null) return false;
    return !now.isBefore(lastShownAt.add(repeatAfter));
  }
}

/// The visits to a list's screen in the last week, oldest first. Pure: the
/// store below keeps it in prefs.
///
/// Opening a list, leaving it and opening it again a minute later is one
/// visit, not two: a visit within [sameVisit] of the last one counts with
/// it, so three visits mean three separate times someone came back.
class ListVisitLog {
  const ListVisitLog._();

  /// How far back visits count.
  static const Duration window = Duration(days: 7);

  /// Visits closer together than this are one visit.
  static const Duration sameVisit = Duration(minutes: 30);

  /// The visit that earns the offer: the third in [window].
  static const int needed = 3;

  /// [visits] with a visit at [now] added (unless it continues the last
  /// one), and anything older than [window] dropped. A clock moved back
  /// leaves no visit "in the future".
  static List<DateTime> record(List<DateTime> visits, DateTime now) {
    final kept = prune(visits, now);
    if (kept.isNotEmpty && now.difference(kept.last) < sameVisit) {
      return kept;
    }
    return [...kept, now];
  }

  /// [visits] within [window] before [now], oldest first.
  static List<DateTime> prune(List<DateTime> visits, DateTime now) {
    final from = now.subtract(window);
    return [
      for (final v in visits)
        if (v.isAfter(from) && !v.isAfter(now)) v,
    ]..sort();
  }
}

/// The list visit log on this device, next to when the promo last showed:
/// both are about this phone's home screen, not the account, and both are
/// kept across sign-out.
class ListVisitStore {
  const ListVisitStore._();

  static const key = 'widget_promo_list_visits';

  static Future<List<DateTime>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final s in prefs.getStringList(key) ?? const <String>[])
        if (int.tryParse(s) case final millis?)
          DateTime.fromMillisecondsSinceEpoch(millis),
    ];
  }

  /// Records a visit at [now]; resolves the week's visits, this one included.
  static Future<List<DateTime>> noteVisit(DateTime now) async {
    final visits = ListVisitLog.record(await load(), now);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, [
      for (final v in visits) '${v.millisecondsSinceEpoch}',
    ]);
    return visits;
  }
}

/// When the widget promo was last shown on this device. Kept across
/// sign-out on purpose: it is about this phone's home screen, not the
/// account.
class WidgetPromoStore {
  const WidgetPromoStore._();

  static const key = 'widget_promo_last_shown_at';

  static Future<DateTime?> lastShownAt() async {
    final prefs = await SharedPreferences.getInstance();
    final millis = prefs.getInt(key);
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  static Future<void> markShown(DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(key, at.millisecondsSinceEpoch);
  }
}
