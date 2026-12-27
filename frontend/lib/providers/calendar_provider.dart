import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/calendar_models.dart';
import '../repositories/calendar_repository.dart';
import '../repositories/meal_plan_repository.dart';
import '../services/calendar_service.dart';
import '../services/sse_service.dart';
import '../services/tabs_ahead.dart';
import '../utils/live_events.dart';
import 'external_calendar_provider.dart' show currentUserIdProvider;
import 'list_provider.dart' show appDatabaseProvider, sseServiceProvider;

final calendarServiceProviderAsync =
    FutureProvider<CalendarService>((ref) async {
  return await CalendarService.create(ref);
});

/// Key for a cached calendar fetch. A record so it has value equality —
/// revisiting the same (group, range) reuses the cached provider instead of
/// refetching, and the screen keeps showing the last data while a new range
/// loads (no skeleton flash on navigation).
typedef CalendarRange = ({String groupId, DateTime from, DateTime to});

/// Cached, keep-alive calendar events for a (group, from, to) window. Kept
/// alive so paging back and forth is instant; a stale range self-disposes
/// after a few minutes to bound memory.
final calendarRepositoryProvider =
    FutureProvider<CalendarRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(calendarServiceProviderAsync.future);
  final repo = CalendarRepository(
    db: db,
    remote: service,
    currentUserId: () => ref.read(currentUserIdProvider).valueOrNull,
  );
  // Known by the time a window is read.
  ref.listen(currentUserIdProvider, (_, __) {});
  // A housemate's shared calendar changed: cached windows must stop showing
  // what they may no longer share, also while the calendar is not open.
  final sub = ref.read(sseServiceProvider).events.listen((event) {
    if (event.type != 'calendar:external_changed' && !event.isResync) return;
    unawaited(repo.forgetExternal(event.groupId).catchError((Object _) {}));
  });
  ref.onDispose(sub.cancel);
  return repo;
});

final calendarEventsProvider =
    FutureProvider.family<List<CalendarEvent>, CalendarRange>((ref, range) {
  final link = ref.keepAlive();
  final expiry = Timer(const Duration(minutes: 5), link.close);
  ref.onDispose(expiry.cancel);
  _readAgainOnChange(ref, range.groupId);

  // The first window was read before anyone opened the calendar: it is there
  // in the first frame, and asked for like any cached one.
  final ahead = ref
      .read(tabsAheadProvider)
      .takeCalendar(range.groupId, range.from, range.to);
  void show(List<CalendarEvent> events) => ref.state = AsyncData(events);
  if (ahead == null) return _readWindow(ref, range, show);
  unawaited(ref
      .read(calendarRepositoryProvider.future)
      .then((repo) => _askWindow(ref, repo, range, show)));
  return ahead;
});

Future<List<CalendarEvent>> _readWindow(Ref ref, CalendarRange range,
    void Function(List<CalendarEvent>) show) async {
  // Cache-backed: every window fetched is persisted, so the first visit after
  // a cold start paints the last known window at once and the network copy
  // replaces it when it lands (offline, the cached one simply stays). Only a
  // window never fetched waits for the network. The in-memory keepAlive above
  // still handles same-session paging.
  final repo = await ref.read(calendarRepositoryProvider.future);
  final cached = await repo.getCached(range.groupId, range.from, range.to);
  if (cached == null) return repo.load(range.groupId, range.from, range.to);
  _askWindow(ref, repo, range, show);
  return cached;
}

/// Puts the server's copy of a window over the one shown, when it lands.
void _askWindow(Ref ref, CalendarRepository repo, CalendarRange range,
    void Function(List<CalendarEvent>) show) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  unawaited(repo.load(range.groupId, range.from, range.to).then((fresh) {
    if (!disposed) show(fresh);
  }).catchError((Object _) {}));
}

/// A kept window reads again when what it shows changes: a housemate's (or
/// this person's, from another screen or device) meal, chore, expense,
/// recurring expense or reminder, a stream that had to resync, or a meal
/// planned on this phone. Once per burst, so a week planned in one go is
/// one request; a window nobody watches reads again when next shown.
void _readAgainOnChange(Ref ref, String groupId) {
  Timer? burst;
  void readAgain() {
    burst?.cancel();
    burst = Timer(_liveBurst, ref.invalidateSelf);
  }

  final live = ref.read(sseServiceProvider).events.listen((event) {
    if (event.groupId == groupId && _changesCalendar(event)) readAgain();
  });
  final local = MealPlanRepository.localChanges.listen((_) => readAgain());
  ref.onDispose(() {
    burst?.cancel();
    live.cancel();
    local.cancel();
  });
}

bool _changesCalendar(SseEvent event) {
  final type = event.type;
  return event.isResync ||
      type.startsWith('meal_plan:') ||
      // A planned recipe's name is on its day.
      type == 'recipe:updated' ||
      event.changesChores ||
      type.startsWith('expense:') ||
      type.startsWith('recurring_expense:') ||
      // A list's reminder is on the calendar.
      type == 'list:updated' ||
      type == 'list:deleted' ||
      // Moving a note on the board changes no reminder.
      (type.startsWith('pinwall:post_') && type != 'pinwall:post_moved');
}

const _liveBurst = Duration(milliseconds: 300);
