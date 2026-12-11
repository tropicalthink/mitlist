import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/group_models.dart';
import '../services/sse_service.dart';
import 'external_calendar_provider.dart' show currentUserIdProvider;
import 'list_provider.dart' show sseServiceProvider;
import 'presence_provider.dart' show boardMembersProvider;

/// The server's "who is out shopping" event (`PUT /shopping/now`). A server
/// without it never sends one, and nothing shows.
const kShoppingNowEvent = 'presence:shopping';

/// A housemate on a shopping trip: which lists, and until when the line
/// shows without another word from their trip.
class Shopper {
  const Shopper({
    required this.userId,
    required this.listIds,
    required this.until,
  });

  final String userId;
  final Set<String> listIds;
  final DateTime until;

  /// The event's shoppers, aged from [receivedAt]: each one's `stale_in`
  /// counts from when the event arrived.
  static List<Shopper> fromEvent(SseEvent event, DateTime receivedAt) {
    final raw = event.payload['shoppers'];
    if (raw is! List) return const [];
    return [
      for (final s in raw)
        if (s is Map &&
            s['user_id'] is String &&
            s['list_ids'] is List &&
            s['stale_in'] is num)
          Shopper(
            userId: s['user_id'] as String,
            listIds: (s['list_ids'] as List).whereType<String>().toSet(),
            until: receivedAt
                .add(Duration(seconds: (s['stale_in'] as num).toInt())),
          ),
    ];
  }
}

/// The clock trips age by; tests move it.
final shoppingClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

/// Who in [groupId] is on a shopping trip right now, from the household's
/// live stream (the list repository keeps it open on every list screen). A
/// trip leaves when its person ends it or, without a word from it, when it
/// goes stale (15 minutes, the server's rule).
final shoppersProvider =
    StreamProvider.family<List<Shopper>, String>((ref, groupId) {
  final sse = ref.watch(sseServiceProvider);
  final clock = ref.watch(shoppingClockProvider);

  final controller = StreamController<List<Shopper>>();
  var shoppers = const <Shopper>[];
  Timer? expiry;

  void publish() {
    expiry?.cancel();
    final now = clock();
    shoppers = [
      for (final s in shoppers)
        if (s.until.isAfter(now)) s
    ];
    if (!controller.isClosed) controller.add(shoppers);
    if (shoppers.isEmpty) return;
    final next =
        shoppers.map((s) => s.until).reduce((a, b) => a.isBefore(b) ? a : b);
    expiry = Timer(next.difference(now), publish);
  }

  final seed = sse.lastEvent(kShoppingNowEvent, groupId);
  if (seed != null) {
    shoppers = Shopper.fromEvent(
      seed,
      sse.lastEventAt(kShoppingNowEvent, groupId) ?? clock(),
    );
  }
  publish();

  final sub = sse.events.listen((e) {
    if (e.groupId != groupId) return;
    if (e.type == kShoppingNowEvent) {
      shoppers = Shopper.fromEvent(e, clock());
      publish();
    }
  });

  ref.onDispose(() {
    expiry?.cancel();
    sub.cancel();
    controller.close();
  });
  return controller.stream;
});

/// Housemates shopping [listId] in [groupId] now, in roster order. Never the
/// reader, never someone the household roster does not hold as an active
/// member (a person who left mid-trip, or a roster not loaded yet).
final listShoppersProvider = Provider.family<List<GroupMemberProfile>,
    ({String groupId, String listId})>((ref, key) {
  final shoppers =
      ref.watch(shoppersProvider(key.groupId)).valueOrNull ?? const [];
  if (shoppers.isEmpty) return const [];
  final ids = {
    for (final s in shoppers)
      if (s.listIds.contains(key.listId)) s.userId,
  };
  if (ids.isEmpty) return const [];
  final me = ref.watch(currentUserIdProvider).valueOrNull;
  final roster =
      ref.watch(boardMembersProvider(key.groupId)).valueOrNull ?? const [];
  return [
    for (final m in roster)
      if (m.isActive && m.userId != me && ids.contains(m.userId)) m,
  ];
});
