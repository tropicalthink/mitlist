import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/calendar_models.dart';
import '../models/finance_models.dart';
import '../models/group_models.dart';
import '../models/recipe_models.dart';
import '../pages/page_area.dart';

/// Kitchen as this device has it.
typedef KitchenCopy = ({
  String groupId,
  List<Recipe> recipes,
  List<RecipeCollection> collections,
  List<RecipeTagCount> tags,
});

/// Money as this device has it.
typedef MoneyCopy = ({
  String groupId,
  String? me,
  String currency,
  List<GroupMemberProfile> members,
  List<Expense> expenses,
  FinanceSummary? summary,
  List<Settlement> settlements,
  int recurring,
});

/// The calendar's first window as this device has it.
typedef CalendarCopy = ({
  String groupId,
  DateTime from,
  DateTime to,
  List<CalendarEvent> events,
});

/// What Kitchen, Money and the calendar open with, held in memory from the
/// app's first quiet moment ([TabsAheadReader] in read_tabs_ahead.dart reads
/// it), so the frame a tap brings has it: from the database it is three or
/// four frames away, and a server a dozen.
///
/// Each is given once, to the screen as it opens, which then reads the device
/// and asks the server as always. One that something changed since is dropped.
class TabsAhead {
  KitchenCopy? _kitchen;
  MoneyCopy? _money;
  CalendarCopy? _calendar;

  /// What keeps a provider alive that nobody watches until its screen does.
  final Map<PageArea, List<ProviderSubscription>> _held = {};

  set kitchen(KitchenCopy? copy) => _kitchen = copy;
  set money(MoneyCopy? copy) => _money = copy;
  set calendar(CalendarCopy? copy) => _calendar = copy;

  bool get hasKitchen => _kitchen != null;
  bool get hasMoney => _money != null;
  bool get hasCalendar => _calendar != null;

  KitchenCopy? takeKitchen(String? groupId) {
    final copy = _kitchen;
    _kitchen = null;
    _letGoOnceShown(PageArea.kitchen);
    return copy?.groupId == groupId ? copy : null;
  }

  MoneyCopy? takeMoney(String? groupId) {
    final copy = _money;
    _money = null;
    return copy?.groupId == groupId ? copy : null;
  }

  List<CalendarEvent>? takeCalendar(
      String groupId, DateTime from, DateTime to) {
    final copy = _calendar;
    _letGoOnceShown(PageArea.calendar);
    if (copy == null ||
        copy.groupId != groupId ||
        copy.from != from ||
        copy.to != to) {
      return null;
    }
    _calendar = null;
    return copy.events;
  }

  void hold(PageArea screen, ProviderSubscription subscription) =>
      (_held[screen] ??= []).add(subscription);

  /// Once [screen] has built it watches for itself.
  void _letGoOnceShown(PageArea screen) {
    if (!_held.containsKey(screen)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _letGo(screen));
  }

  void _letGo(PageArea screen) {
    for (final subscription in _held.remove(screen) ?? const []) {
      subscription.close();
    }
  }

  /// Another household, or nobody signed in: none of it is theirs.
  void forget() {
    _kitchen = null;
    _money = null;
    _calendar = null;
    _held.keys.toList().forEach(_letGo);
  }
}

/// What fills [TabsAhead] (a file of its own on the web).
abstract interface class AheadReader {
  /// [firstWeekday]: the language's first day of a week, 1 (Monday) to 7.
  Future<void> read({required int firstWeekday});

  void close();
}

final tabsAheadProvider = Provider<TabsAhead>((ref) {
  final ahead = TabsAhead();
  ref.onDispose(ahead.forget);
  return ahead;
});

/// Where a kitchen without a recipe is remembered: nothing kept would else
/// look like nothing read.
String kitchenEmptyPref(String? groupId) => 'kitchen_empty.${groupId ?? ''}';

/// How many recipes, and cookbooks, Kitchen asks for as it opens.
const kitchenPage = 50;
