import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/calendar_models.dart';
import '../repositories/calendar_repository.dart';
import '../services/calendar_service.dart';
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
  final repo = CalendarRepository(db: db, remote: service);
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
    FutureProvider.family<List<CalendarEvent>, CalendarRange>(
        (ref, range) async {
  final link = ref.keepAlive();
  final expiry = Timer(const Duration(minutes: 5), link.close);
  ref.onDispose(expiry.cancel);

  // Cache-backed: every window fetched is persisted, so the first visit after
  // a cold start paints the last known window at once and the network copy
  // replaces it when it lands (offline, the cached one simply stays). Only a
  // window never fetched waits for the network. The in-memory keepAlive above
  // still handles same-session paging.
  final repo = await ref.read(calendarRepositoryProvider.future);
  final cached = await repo.getCached(range.groupId, range.from, range.to);
  if (cached == null) return repo.load(range.groupId, range.from, range.to);
  var disposed = false;
  ref.onDispose(() => disposed = true);
  unawaited(repo.load(range.groupId, range.from, range.to).then((fresh) {
    if (!disposed) ref.state = AsyncData(fresh);
  }).catchError((Object _) {}));
  return cached;
});
