import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// For the State of a whole screen that does something when it comes on
/// screen or is put away: a tab the shell keeps while another is open, a page
/// under another one.
///
/// Asking `TickerMode.valuesOf(context)` in a screen's build answers the same,
/// but builds the whole screen again whenever the answer changes, so a tap on a
/// tab built the tab being left in the very frame that opens the other one.
mixin OnScreen<T extends StatefulWidget> on State<T> {
  ValueListenable<TickerModeData>? _mode;
  bool _onScreen = true;

  /// Whether this is what the person sees now.
  bool get onScreen => _onScreen;

  /// It is on screen again. Called after the frame that brings it back.
  @protected
  void cameOnScreen() {}

  /// Another tab or page took its place. Called after the frame that did.
  @protected
  void leftScreen() {}

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void activate() {
    super.activate();
    _follow();
  }

  @override
  void dispose() {
    _mode?.removeListener(_changed);
    super.dispose();
  }

  void _follow() {
    final mode = TickerMode.getValuesNotifier(context);
    if (mode == _mode) return;
    final first = _mode == null;
    _mode?.removeListener(_changed);
    _mode = mode..addListener(_changed);
    if (first) {
      _onScreen = mode.value.enabled;
    } else {
      _changed();
    }
  }

  void _changed() {
    final now = _mode!.value.enabled;
    if (now == _onScreen) return;
    _onScreen = now;
    // The answer changes in the middle of a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _onScreen != now) return;
      now ? cameOnScreen() : leftScreen();
    });
  }
}
