import 'package:flutter/foundation.dart' show kIsWeb;

/// Hands "an op was just queued" signals from the repositories to the
/// `OutboxCoordinator`'s sync session, and owns the outbox *holds*.
///
/// The repositories are built before the coordinator (the coordinator needs
/// them to drain), so they cannot hold the coordinator directly. They get this
/// holder's [noteLocalWrite] instead, and the coordinator provider points the
/// holder at itself once it exists. A write that lands before that is
/// remembered and replayed on [attach], so it still opens a session.
///
/// A hold ([hold]) keeps the outbox from draining on its own while a screen
/// that edits in batches is open (the list detail screen): writes stay queued
/// on the device and go out in one flush when the last hold is released. The
/// coordinator listens ([addHoldListener]) and does the actual deferring and
/// flushing; holds are counted here so a screen can take one synchronously,
/// before the coordinator exists.
///
/// In a browser nothing waits ([alwaysLive]): a phone app is told that it is
/// being left and flushes then, but a closed tab is gone at once. What someone
/// added before closing it stayed in that browser until they came back, and
/// their housemates did not see it.
class SyncScheduler {
  SyncScheduler({this.alwaysLive = kIsWeb});

  /// Writes always go out within moments ([isLive]) and [hold] does not hold.
  final bool alwaysLive;

  void Function()? _target;
  bool _missedWrite = false;
  final Set<SyncHold> _holds = {};
  final Set<SyncHold> _live = {};
  final List<void Function(bool held)> _holdListeners = [];

  /// Routes future local-write signals to [target]. Replays one signal if a
  /// write was noted while nothing was attached.
  void attach(void Function() target) {
    _target = target;
    if (_missedWrite) {
      _missedWrite = false;
      target();
    }
  }

  /// Stops routing to [target] (no-op if a newer target replaced it).
  void detach(void Function() target) {
    if (_target == target) _target = null;
  }

  /// Records that an op was queued. Never drains by itself.
  void noteLocalWrite() {
    final target = _target;
    if (target == null) {
      _missedWrite = true;
      return;
    }
    target();
  }

  /// True while at least one [SyncHold] is active.
  bool get isHeld => _holds.isNotEmpty;

  /// Takes a hold on the outbox. Holds nest: the outbox stays held until
  /// every one of them is released. Release each exactly once with
  /// [SyncHold.release] (repeat calls are no-ops).
  SyncHold hold(String reason) {
    if (alwaysLive) return live(reason);
    final hold = SyncHold._(this, reason);
    final wasHeld = isHeld;
    _holds.add(hold);
    if (!wasHeld) _notifyHold(true);
    return hold;
  }

  void _release(SyncHold hold) {
    if (_live.remove(hold)) return;
    if (!_holds.remove(hold)) return;
    if (!isHeld) _notifyHold(false);
  }

  /// True while at least one live handle ([live]) is active.
  bool get isLive => alwaysLive || _live.isNotEmpty;

  /// Asks for the device's writes to go out within moments rather than after
  /// the idle window (`kLiveSessionWindow`): someone else is looking at the
  /// same things right now (a housemate on the list's household). Released
  /// like a hold, with [SyncHold.release]; a hold still wins while one is
  /// active.
  SyncHold live(String reason) {
    final handle = SyncHold._(this, reason);
    _live.add(handle);
    return handle;
  }

  /// Called with true when the first hold is taken and with false when the
  /// last one is released.
  void addHoldListener(void Function(bool held) listener) =>
      _holdListeners.add(listener);

  void removeHoldListener(void Function(bool held) listener) =>
      _holdListeners.remove(listener);

  void _notifyHold(bool held) {
    for (final listener in List.of(_holdListeners)) {
      listener(held);
    }
  }
}

/// One hold on the outbox, from [SyncScheduler.hold].
class SyncHold {
  SyncHold._(this._scheduler, this.reason);

  final SyncScheduler _scheduler;

  /// What took the hold, for logs.
  final String reason;
  bool _released = false;

  /// False once [release] has been called.
  bool get isActive => !_released;

  /// Gives the hold back. When it was the last one, the coordinator flushes
  /// everything that waited for it. Safe to call more than once.
  void release() {
    if (_released) return;
    _released = true;
    _scheduler._release(this);
  }
}
