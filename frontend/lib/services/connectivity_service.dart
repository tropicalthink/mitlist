import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';

import '../config/api_config.dart';
import 'dio_platform.dart';
import 'retry_backoff.dart';

/// Connectivity state manager.
///
/// `connectivity_plus` only reports the OS network *interface* state — a
/// captive-portal/hotel wifi or a dead uplink reads as "connected" even though
/// no request can reach the server. That produced the offline/syncing banner
/// flicker and pointless drain attempts that immediately time out.
///
/// So [isOnline] gates the interface check behind a real **reachability probe**
/// (a short-timeout `GET /healthz`), run only when there is no recent
/// evidence: real API responses count as evidence ([reportRequestOutcome]),
/// concurrent callers share one probe, and status-change events are
/// debounced + probed before reporting online. Nothing probes on a timer
/// while the server is believed reachable, so an idle app sends nothing.
///
/// A probe failure is *soft* evidence: it can equally mean a genuinely dead
/// uplink, a radio still waking from a low-power state, or an OS that suspended
/// our network while the app sat in the background. Reporting offline off a
/// single soft failure is how the app ended up showing a stale "you are
/// offline" bar on resume, so [isOnline] requires [_failureThreshold]
/// consecutive probe failures before it will report offline. Losing the
/// interface outright stays instant — that one is hard evidence from the OS.
class ConnectivityService {
  final Connectivity _connectivity;
  final Future<bool> Function() _probe;
  final Duration _cacheTtl;
  final Duration _debounce;
  final int _failureThreshold;

  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _debounceTimer;

  /// The probe running now; concurrent callers share it instead of each
  /// sending their own `/healthz`.
  Future<bool>? _probeInFlight;

  /// While the verdict is offline with an interface up, nothing else will
  /// notice the server coming back (a known-offline client serves reads from
  /// cache and skips drains), so this probes on a backoff until it answers.
  /// Jittered, so phones that lost the same server do not all probe it in the
  /// same second when it returns.
  Timer? _recoveryTimer;
  final RetryBackoff _recoveryBackoff;

  /// Until when our server asked to be left alone; see [reportRetryAfter].
  DateTime? _askedToWaitUntil;
  final _controller = StreamController<bool>.broadcast();

  bool? _cachedReachable;
  DateTime? _cachedAt;
  int _consecutiveFailures = 0;
  bool _reported = true;

  /// What listeners were last told; an untested network counts as online.
  bool _announced = true;

  /// See [reportReadMissed].
  Timer? _readAgainTimer;
  DateTime? _readAgainAt;
  final RetryBackoff _readAgainBackoff;
  final _readsMissed = StreamController<void>.broadcast();

  ConnectivityService({
    Connectivity? connectivity,
    Future<bool> Function()? reachabilityProbe,
    Duration cacheTtl = const Duration(seconds: 8),
    Duration debounce = const Duration(milliseconds: 600),
    int failureThreshold = 2,
    Duration recoveryInterval = const Duration(seconds: 5),
    Duration readAgainInterval = const Duration(seconds: 2),
    Random? random,
  })  : _connectivity = connectivity ?? Connectivity(),
        _probe = reachabilityProbe ?? _defaultProbe,
        _cacheTtl = cacheTtl,
        _debounce = debounce,
        _failureThreshold = failureThreshold,
        _recoveryBackoff = RetryBackoff(
            base: recoveryInterval, cap: _maxRecoveryDelay, random: random),
        _readAgainBackoff = RetryBackoff(
            base: readAgainInterval, cap: _readAgainCap, random: random) {
    _sub = _connectivity.onConnectivityChanged.listen(_onInterfaceChange);
  }

  static const _probeTimeout = Duration(seconds: 6);

  /// One long-lived client for probes. Building a fresh [Dio] per probe forced
  /// a full DNS + TCP + TLS handshake every time, which on a cold radio (right
  /// after the app is resumed) regularly costs more than the whole timeout
  /// budget — so the probe failed for reasons that had nothing to do with
  /// connectivity. Reusing one client keeps the connection warm.
  /// It uses the app's own connections, so what a probe opened serves the
  /// requests after it.
  static final Dio _probeClient = _makeProbeClient();

  static Dio _makeProbeClient() {
    final dio = Dio(BaseOptions(
      connectTimeout: _probeTimeout,
      receiveTimeout: _probeTimeout,
      sendTimeout: _probeTimeout,
      responseType: ResponseType.plain,
      // A portal's redirect is an answer to read, not a page to fetch.
      followRedirects: false,
      validateStatus: (_) => true,
    ));
    shareServerConnections(dio);
    return dio;
  }

  static Future<bool> _defaultProbe() => probeServer(ApiConfig.baseUrl);

  /// Whether the mitlist server at [baseUrl] answers: its `/healthz` says
  /// 200 "ok" (backend/cmd/api/main.go). Any other answer is not our server
  /// (a captive portal's page or redirect, a proxy's error page, a website
  /// that is not mitlist), and neither is a timeout or a socket error.
  static Future<bool> probeServer(String baseUrl, {Dio? client}) async {
    try {
      final res = await (client ?? _probeClient).getUri<Object?>(
        Uri.parse('$baseUrl/healthz'),
        options: Options(responseType: ResponseType.plain),
      );
      return res.statusCode == 200 && res.data.toString().trim() == 'ok';
    } catch (_) {
      return false;
    }
  }

  bool _interfaceUp(List<ConnectivityResult> results) => results.any((r) =>
      r == ConnectivityResult.wifi ||
      r == ConnectivityResult.mobile ||
      r == ConnectivityResult.ethernet);

  /// The last verdict, read synchronously: true once the OS has dropped the
  /// interface or the probe streak has flipped to offline, false otherwise
  /// (including before any verdict exists, so an untested network is assumed
  /// usable). The API client consults this before sending a `GET` so a device
  /// that is already known to be offline is answered from cache at once
  /// instead of after the connect timeout.
  bool get isKnownOffline => !_reported;

  void _onInterfaceChange(List<ConnectivityResult> results) {
    // Connections made on the network before are of no use on this one.
    renewServerConnections();
    _invalidateCache();
    _debounceTimer?.cancel();
    _stopRecovery();
    if (!_interfaceUp(results)) {
      // Losing the interface is unambiguous — report offline immediately.
      _consecutiveFailures = 0;
      _reported = false;
      _announce(false);
      return;
    }
    // Gaining an interface is not the same as having internet. Debounce (links
    // flap) then probe before announcing we're back online.
    _debounceTimer = Timer(_debounce, () async {
      final online = await isOnline();
      _announced = online;
      if (!_controller.isClosed) _controller.add(online);
    });
  }

  void _invalidateCache() {
    _cachedReachable = null;
    _cachedAt = null;
  }

  /// Emits whenever connectivity changes. A `true` event has been verified by a
  /// reachability probe; a `false` event fires as soon as the interface drops.
  Stream<bool> get onStatusChange => _controller.stream;

  /// True only when an interface is up AND the server is actually reachable.
  ///
  /// The verdict is cached for [_cacheTtl] so back-to-back callers share one
  /// ping, callers that arrive while a probe runs share that probe, and real
  /// API responses ([reportRequestOutcome]) refresh the cache, so an app
  /// that is talking to the server never pings it. Pass [forceProbe] to
  /// bypass the cache.
  ///
  /// Probe failures are damped: see the class doc for why a single one is not
  /// enough to report offline.
  Future<bool> isOnline({bool forceProbe = false}) async {
    if (forceProbe) _invalidateCache();

    final results = await _connectivity.checkConnectivity();
    if (!_interfaceUp(results)) {
      // Hard evidence from the OS — report immediately, and drop the streak so
      // the interface coming back is evaluated from a clean slate.
      _invalidateCache();
      _consecutiveFailures = 0;
      _reported = false;
      _announce(false);
      return false;
    }

    if (!forceProbe &&
        _cachedReachable != null &&
        _cachedAt != null &&
        clock.now().difference(_cachedAt!) < _cacheTtl) {
      // Replay the last verdict without touching the streak, so hysteresis
      // counts independent probes rather than poll ticks sharing one result.
      return _reported;
    }

    return _probeShared();
  }

  Future<bool> _probeShared() {
    final running = _probeInFlight;
    if (running != null) return running;
    final probe = () async {
      final reachable = await _probe();
      _remember(reachable);
      return _record(reachable);
    }();
    _probeInFlight = probe;
    probe.whenComplete(() {
      if (identical(_probeInFlight, probe)) _probeInFlight = null;
    }).ignore();
    return probe;
  }

  void _remember(bool reachable) {
    _cachedReachable = reachable;
    _cachedAt = clock.now();
  }

  /// Evidence from a real API request: any HTTP response proves the server
  /// answered; a connection failure counts like a failed probe. This is what
  /// keeps the verdict current without a timer pinging `/healthz`.
  void reportRequestOutcome({required bool reachable}) {
    _remember(reachable);
    _record(reachable);
  }

  /// A read did not reach the server. Whoever asked shows its saved copy,
  /// or what it had, and nothing asks again: a live event is told once, and
  /// one lost request is below what flips the verdict to offline (which is
  /// followed by reading everything again when it flips back). So a little
  /// later [onReadsMissed] says to read again; slower each time while reads
  /// keep failing, so a network that loses every fifth request is not asked
  /// for everything every second.
  void reportReadMissed() {
    if (_readAgainTimer != null || _readsMissed.isClosed) return;
    final last = _readAgainAt;
    if (last != null && clock.now().difference(last) > _readAgainCap * 2) {
      _readAgainBackoff.reset();
    }
    _readAgainTimer = Timer(_readAgainBackoff.next(), () {
      _readAgainTimer = null;
      _readAgainAt = clock.now();
      // Known offline: coming back reads everything again anyway.
      if (_reported && !_readsMissed.isClosed) _readsMissed.add(null);
    });
  }

  /// Fires a moment after a read was lost while the network is not known to
  /// be gone: whatever shows the server's data reads it again.
  Stream<void> get onReadsMissed => _readsMissed.stream;

  static const _readAgainCap = Duration(minutes: 1);

  /// Applies hysteresis to a fresh probe result.
  ///
  /// The asymmetry is deliberate: a wrong "offline" is expensive (the user
  /// stares at a banner contradicted by a working network) while a wrong
  /// "online" is cheap (one outbox drain attempt fails and is retried). So we
  /// clear the streak on the first success but need [_failureThreshold]
  /// failures in a row to flip the other way. A failure never ends an offline
  /// verdict: without an interface the streak is empty, and one request tried
  /// anyway used to read as "back online" and take the offline bar away.
  bool _record(bool reachable) {
    if (reachable) {
      _consecutiveFailures = 0;
      _reported = true;
    } else {
      _consecutiveFailures++;
      _reported = _reported && _consecutiveFailures < _failureThreshold;
    }
    if (_reported) {
      _stopRecovery();
    } else {
      _scheduleRecovery();
    }

    // Announce a verdict *flip*, not just an interface change.
    //
    // Previously the only source of `onStatusChange` events was the OS
    // interface state, so the server coming back while the interface stayed up
    // — the normal self-hosted recovery — emitted nothing at all, and the
    // outbox sat unsynced until the app was resumed or the user happened to
    // make another write. A flip seen by a probe or by a real request (and
    // the offline recovery probe) is now the recovery signal.
    // One failure below the threshold says nothing either way.
    if (reachable || !_reported) _announce(_reported);
    return _reported;
  }

  void _announce(bool online) {
    if (online == _announced || _controller.isClosed) return;
    _announced = online;
    _controller.add(online);
  }

  /// Drops the cached probe result and the failure streak, so the next
  /// [isOnline] re-evaluates from scratch.
  ///
  /// Call this when the app returns to the foreground. Any probe that ran while
  /// backgrounded may have failed only because the OS suspended the app's
  /// network — Xiaomi's HyperOS and similar skins do this aggressively — and
  /// such a result says nothing about connectivity now. Without this the stale
  /// `false` outlived the resume and painted an offline bar over a working app.
  void reset() {
    _invalidateCache();
    _stopRecovery();
    _consecutiveFailures = 0;
    _reported = true;
  }

  /// Our server asked (`Retry-After` on a 429 or 503) to be left alone for
  /// [wait]. Background sync holds off until then; see [serverAskedToWait].
  void reportRetryAfter(Duration wait) {
    final until = clock.now().add(wait);
    final current = _askedToWaitUntil;
    if (current == null || until.isAfter(current)) _askedToWaitUntil = until;
  }

  /// How much longer our server asked background work to wait, or null when
  /// it asked for nothing (or the wait is over).
  Duration? get serverAskedToWait {
    final until = _askedToWaitUntil;
    if (until == null) return null;
    final left = until.difference(clock.now());
    if (left > Duration.zero) return left;
    _askedToWaitUntil = null;
    return null;
  }

  void _scheduleRecovery() {
    if (_recoveryTimer?.isActive ?? false) return;
    _recoveryTimer = Timer(_recoveryBackoff.next(), () async {
      _recoveryTimer = null;
      if (_controller.isClosed || _reported) return;
      final results = await _connectivity.checkConnectivity();
      // No interface: the interface-up event probes when it comes back.
      if (!_interfaceUp(results) || _controller.isClosed) return;
      await _probeShared();
    });
  }

  /// Full jitter waits half the ceiling on average, so a two-minute cap
  /// probes about once a minute once the backoff is at its ceiling.
  static const _maxRecoveryDelay = Duration(minutes: 2);

  void _stopRecovery() {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _recoveryBackoff.reset();
  }

  void dispose() {
    _debounceTimer?.cancel();
    _stopRecovery();
    _readAgainTimer?.cancel();
    _sub?.cancel();
    _controller.close();
    _readsMissed.close();
  }
}
