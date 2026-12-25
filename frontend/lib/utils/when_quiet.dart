import 'dart:async';

import 'package:flutter/widgets.dart';

/// Does something once the app is up and has had nothing to draw for a moment: work done
/// ahead of being asked for, which must not take a frame from a launch, a
/// scroll or an animation still going on.
class WhenQuiet {
  WhenQuiet(this._then, {this.quiet = const Duration(milliseconds: 400)}) {
    _timer = Timer.periodic(_look, _tick);
  }

  static const _look = Duration(milliseconds: 100);

  /// Something on the page may never rest (a spinner while a server does not
  /// answer): then it is time all the same.
  static const _atMost = Duration(seconds: 8);

  final void Function() _then;
  final Duration quiet;
  late final Timer _timer;
  var _rested = Duration.zero;
  Duration? _frame;

  void cancel() => _timer.cancel();

  void _tick(Timer timer) {
    final binding = WidgetsBinding.instance;
    final frame = binding.currentSystemFrameTimeStamp;
    // Zero until the first frame has come.
    final still = frame > Duration.zero &&
        !binding.hasScheduledFrame &&
        frame == _frame;
    _frame = frame;
    _rested = still ? _rested + _look : Duration.zero;
    if (_rested < quiet && _look * timer.tick < _atMost) return;
    timer.cancel();
    _then();
  }
}
