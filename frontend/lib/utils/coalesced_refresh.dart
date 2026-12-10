import 'dart:async';

/// Turns a burst of "this changed, fetch it again" into one fetch per key.
///
/// [schedule] runs the refresh [window] after the last call for a key, so a
/// burst of live events costs one fetch. A call while that key's refresh is
/// in flight queues exactly one more run after it, because the fetch already
/// sent may predate the change. Refresh errors are swallowed: these are
/// best-effort live updates that the next event or screen open reconciles.
class CoalescedRefresh<K> {
  CoalescedRefresh(
    this._refresh, {
    this.window = const Duration(milliseconds: 250),
  });

  final Future<void> Function(K key) _refresh;
  final Duration window;
  final Map<K, Timer> _timers = {};
  final Set<K> _inFlight = {};
  final Set<K> _dirty = {};

  void schedule(K key) {
    _timers[key]?.cancel();
    _timers[key] = Timer(window, () => _run(key));
  }

  Future<void> _run(K key) async {
    _timers.remove(key);
    if (_inFlight.contains(key)) {
      _dirty.add(key);
      return;
    }
    _inFlight.add(key);
    try {
      await _refresh(key);
    } catch (_) {
      // Best effort: the next event or screen open reconciles.
    } finally {
      _inFlight.remove(key);
    }
    if (_dirty.remove(key)) {
      schedule(key);
    }
  }

  /// Drops every waiting and owed refresh. One already in flight finishes.
  void cancel() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _dirty.clear();
  }

  /// Runs every waiting refresh now (including any queued behind an
  /// in-flight one) and returns once they have all completed.
  Future<void> flush() async {
    while (_timers.isNotEmpty || _inFlight.isNotEmpty || _dirty.isNotEmpty) {
      final due = _timers.keys.toList();
      for (final key in due) {
        _timers.remove(key)?.cancel();
        _dirty.remove(key);
        await _run(key);
      }
      if (due.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
  }
}
