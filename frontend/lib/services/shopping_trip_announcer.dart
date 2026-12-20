import 'dart:async';

import 'package:flutter/foundation.dart';

/// Keeps the household told that this person is on a shopping trip, so
/// housemates see "Sam is shopping now" on the lists it covers.
///
/// The server forgets a trip 15 minutes after its last word, so this speaks
/// when the trip starts, when its lists change, on a tick at most once a
/// minute, every five minutes while the trip is open and when the app comes
/// back; and says it is over when the trip finishes or the screen closes.
/// Best effort: a failed word is dropped (offline, or a server without the
/// route), never queued, so a stale "shopping" can never arrive late.
class ShoppingTripAnnouncer {
  ShoppingTripAnnouncer({
    required this.send,
    required this.end,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Future<void> Function(List<String> listIds) send;
  final Future<void> Function() end;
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
    unawaited(_quietly(end));
  }

  void _say() {
    _lastSaid = _clock();
    final ids = _lists;
    unawaited(_quietly(() => ids.isEmpty ? end() : send(ids)));
  }

  static Future<void> _quietly(Future<void> Function() call) async {
    try {
      await call();
    } catch (_) {
      // Presence is best-effort; the shopping trip works without it.
    }
  }
}
