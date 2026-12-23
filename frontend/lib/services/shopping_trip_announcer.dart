import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/outbox_provider.dart' show connectivityServiceProvider;
import '../utils/connection_trouble.dart';

/// The end of a trip that could not be said for want of a connection.
final owedTripEndProvider = Provider<OwedTripEnd>((ref) {
  final owed =
      OwedTripEnd(ref.watch(connectivityServiceProvider).onStatusChange);
  ref.onDispose(owed.dispose);
  return owed;
});

/// Says the end of a trip once there is a connection again, so a trip that
/// ended in a shop's cellar does not linger on the housemates' screens. It
/// outlives the trip's screen. The server forgets the trip by itself after
/// [staleAfter], and a new word from a trip takes the owed end back.
class OwedTripEnd {
  OwedTripEnd(this._online);

  final Stream<bool> _online;

  /// The server's own rule (ShoppingStaleAfter).
  static const staleAfter = Duration(minutes: 15);
  static const retryEvery = Duration(seconds: 30);

  StreamSubscription<bool>? _back;
  Timer? _retry;
  Object? _owing;
  bool _gone = false;

  void owe(Future<void> Function() end) {
    // The end of a trip can fail after everything is closed.
    if (_gone) return;
    cancel();
    final owing = _owing = Object();
    var saying = false;
    Future<void> say() async {
      if (saying) return;
      saying = true;
      try {
        await end();
        if (identical(_owing, owing)) cancel();
      } catch (e) {
        if (!isConnectionTrouble(e) && identical(_owing, owing)) cancel();
      } finally {
        saying = false;
      }
    }

    _back = _online.listen((online) {
      if (online) unawaited(say());
    });
    // A connection lost for a moment is never announced as back.
    _retry = Timer.periodic(retryEvery, (timer) {
      if (timer.tick * retryEvery.inSeconds >= staleAfter.inSeconds) {
        cancel();
      } else {
        unawaited(say());
      }
    });
  }

  void dispose() {
    _gone = true;
    cancel();
  }

  void cancel() {
    _owing = null;
    unawaited(_back?.cancel());
    _back = null;
    _retry?.cancel();
    _retry = null;
  }
}

/// Keeps the household told that this person is on a shopping trip, so
/// housemates see "Sam is shopping now" on the lists it covers.
///
/// The server forgets a trip 15 minutes after its last word, so this speaks
/// when the trip starts, when its lists change, on a tick at most once a
/// minute, every five minutes while the trip is open and when the app comes
/// back; and says it is over when the trip finishes or the screen closes.
/// Best effort: a failed word is dropped (offline, or a server without the
/// route), never queued, so a stale "shopping" can never arrive late. Only
/// the end is said again once there is a connection ([OwedTripEnd]).
class ShoppingTripAnnouncer {
  ShoppingTripAnnouncer({
    required this.send,
    required this.end,
    this.owedEnd,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Future<void> Function(List<String> listIds) send;
  final Future<void> Function() end;
  final OwedTripEnd? owedEnd;
  final DateTime Function() _clock;

  static const keepAlive = Duration(minutes: 5);
  static const tickEvery = Duration(minutes: 1);

  static final _serverId = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      caseSensitive: false);

  List<String> _lists = const [];
  bool _active = false;
  DateTime? _lastSaid;
  Timer? _timer;

  bool get active => _active;

  /// The lists the trip covers now (those with something left to get).
  void lists(Iterable<String> listIds) {
    final ids = listIds.where(_serverId.hasMatch).toSet().toList()..sort();
    if (listEquals(ids, _lists)) return;
    _lists = ids;
    if (_active) _say();
  }

  /// The trip is on screen.
  void start() {
    if (_active) return;
    _active = true;
    _say();
    _timer ??= Timer.periodic(keepAlive, (_) => _say());
  }

  /// Something was ticked: a trip that was finished starts again.
  void ticked() {
    if (!_active) return start();
    final last = _lastSaid;
    if (last == null || _clock().difference(last) >= tickEvery) _say();
  }

  /// The app is back in front.
  void resumed() {
    if (_active) _say();
  }

  /// The trip is over: finished, or its screen closed.
  void stop() {
    _timer?.cancel();
    _timer = null;
    if (!_active) return;
    _active = false;
    _lastSaid = null;
    unawaited(_sayEnd());
  }

  void _say() {
    _lastSaid = _clock();
    unawaited(_lists.isEmpty ? _sayEnd() : _sayLists(_lists));
  }

  Future<void> _sayLists(List<String> ids) async {
    owedEnd?.cancel();
    try {
      await send(ids);
    } catch (_) {
      // Presence is best-effort; the shopping trip works without it.
    }
  }

  Future<void> _sayEnd() async {
    try {
      await end();
    } catch (e) {
      // Not over a trip that has spoken again meanwhile.
      if (isConnectionTrouble(e) && !(_active && _lists.isNotEmpty)) {
        owedEnd?.owe(end);
      }
    }
  }
}
