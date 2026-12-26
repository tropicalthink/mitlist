import 'dart:async';

import 'connectivity_service.dart';
import 'sse_service.dart';

/// Keeps the live stream in step with the network, for as long as the app
/// runs.
///
/// The stream backs off up to a minute while the network is gone, and one
/// that was open may be dead without knowing it: a fresh one as soon as the
/// network is back or has changed. After the network was known gone, events
/// arrived whose reads failed, so every live screen reads again once
/// ([SseService.backOnline]); the same when a single read was lost without
/// the network ever being known gone ([ConnectivityService.onReadsMissed]).
class LiveFollowsNetwork {
  LiveFollowsNetwork(ConnectivityService connectivity, this._sse)
      // Made after the network was found gone (an app opened without one),
      // it never hears that flip: what was read then failed all the same.
      : _wasOffline = connectivity.isKnownOffline {
    _subs = [
      connectivity.onStatusChange.listen((online) {
        if (!online) {
          _wasOffline = true;
          return;
        }
        final sse = _sse();
        _wasOffline ? sse.backOnline() : sse.renew();
        _wasOffline = false;
      }),
      connectivity.onReadsMissed.listen((_) => _sse().readAgain()),
    ];
  }

  final SseService Function() _sse;
  late final List<StreamSubscription<Object?>> _subs;
  bool _wasOffline;

  void dispose() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
  }
}
