import 'dart:async';
import 'dart:convert';
// Only the date format, which is plain Dart: the rest of dart:io throws in a
// browser (the connection is in sse_connection.dart).
import 'dart:io' show HttpDate;
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:logger/logger.dart';

import '../config/api_config.dart';
import 'list_service.dart' show listSyncClientHeader, listSyncClientId;
import 'sse_connection.dart';
import 'token_refresh_coordinator.dart';
import 'token_store.dart';

/// A single SSE event parsed from the server stream.
class SseEvent {
  final String type;
  final String groupId;
  final Map<String, dynamic> payload;

  /// What the event is about as the server had it when it sent the event
  /// (contracts/live), so nobody has to ask. Null from a server that does not
  /// say, or for an event that has to be asked about; empty when a later
  /// event of the same burst brings it.
  final Map<String, dynamic>? contents;

  /// The event's place in the server's order; null for one that is not kept.
  final int? order;

  const SseEvent({
    required this.type,
    required this.groupId,
    required this.payload,
    this.contents,
    this.order,
  });

  factory SseEvent.fromJson(Map<String, dynamic> json, {String? id}) {
    return SseEvent(
      type: json['type'] as String? ?? '',
      groupId: json['group_id'] as String? ?? '',
      payload: (json['payload'] as Map<String, dynamic>?) ?? {},
      contents: json['contents'] as Map<String, dynamic>?,
      order: id == null ? null : int.tryParse(id),
    );
  }

  /// Sent by [SseService] itself when the stream for [groupId] opened again
  /// but could not replay what it missed: the server's replay window had
  /// passed, or there was no cursor to replay from. Whatever keeps a live
  /// copy of the household refetches it once.
  static const resyncType = 'sse:resync';

  /// Sent by [SseService] itself when the server refused the stream for
  /// [groupId] because this person is no longer a member: the household was
  /// deleted, or they were removed or left, while the app was not listening.
  static const notAMemberType = 'sse:not_a_member';

  bool get isResync => type == resyncType;
}

/// How one connect attempt ended.
sealed class _Attempt {
  const _Attempt();
}

/// The stream opened and delivered at least one frame, then ended (the
/// server, the network, or the read-idle watchdog closed it).
final class _Streamed extends _Attempt {
  const _Streamed();
}

/// No stream: a connect error, a timeout, a status other than 200, or a
/// page that is not an event stream (a captive portal's login page).
final class _Failed extends _Attempt {
  const _Failed([this.retryAfter]);

  /// What the server asked for with `Retry-After` (429, 503).
  final Duration? retryAfter;
}

/// The server refused the replay cursor; it has been dropped.
final class _CursorRefused extends _Attempt {
  const _CursorRefused();
}

final class _Unauthorized extends _Attempt {
  const _Unauthorized();
}

/// Our server refused the household: the person left it or was removed.
final class _NotAMember extends _Attempt {
  const _NotAMember();
}

final class _SignedOut extends _Attempt {
  const _SignedOut();
}

/// Connects to the backend SSE endpoint and exposes a broadcast stream of
/// [SseEvent]s for a single group.
///
/// Usage:
///   final svc = SseService();
///   await svc.connect(groupId);
///   svc.events.listen((e) { ... });
///
/// Built for a bad network. Every durable event carries an `id:`; the
/// service keeps the last one per household and sends it back as
/// `Last-Event-ID` when it reconnects, so the server replays what the gap
/// missed through the normal listeners (and a little from before it, of which
/// what was heard already is left out). When it cannot (the cursor expired,
/// or there was none), it emits one [SseEvent.resyncType] event instead. A
/// connection that has been silent for [_readIdleTimeout] (the server sends
/// a keep-alive every 25 s) is dead, typically half-open after the phone
/// moved between wifi and mobile, and is replaced. Retries back off with
/// jitter, follow `Retry-After`, and stop entirely while the device is
/// known to be offline: [renew] restarts them.
///
/// Call [dispose] when the stream is no longer needed (e.g. screen removed).
class SseService {
  final Logger _log = Logger();
  final TokenStore _tokenStore;
  final TokenRefreshCoordinator _refreshCoordinator;
  final bool Function() _isKnownOffline;
  final Random _random;
  final SseConnection Function(Duration connectTimeout) _open;

  /// Told whether an attempt reached the server at all.
  final void Function(bool reachable)? _evidence;
  final StreamController<SseEvent> _controller =
      StreamController<SseEvent>.broadcast();

  SseConnection? _connection;
  bool _disposed = false;
  String? _currentGroupId;
  int _generation = 0;
  bool _loopRunning = false;

  /// The server's stream is open.
  bool _streaming = false;

  /// Set by [wake]: the retry loop skips what is left of its backoff and
  /// starts again from the shortest one.
  bool _wakeRequested = false;

  /// Set by [suspend] (the app went to the background): no stream is open
  /// and none is attempted until [reconnect].
  bool _suspended = false;

  /// Completes the wait the retry loop is in (a backoff, or parked while
  /// offline or signed out).
  Completer<void>? _nap;

  /// The last event id seen per household: where a reconnect picks up.
  final Map<String, String> _cursors = {};

  /// The events heard lately per household, by their id and time. A replay
  /// starts a moment before the cursor, as events can come in the wrong
  /// order, so most of its first ones were heard before. (The time, too: a
  /// server put back from a backup hands out its last ids again.)
  final Map<String, Set<String>> _heard = {};
  static const _heardKept = 1000;

  /// Households this service has had an open stream to. Opening one of these
  /// again without a cursor means a gap nothing can replay.
  final Set<String> _streamedGroups = {};

  /// Households whose screens read while the server could not be reached
  /// (the network was known gone, or the first stream did not open): the
  /// next stream that opens tells them to read again, replayed or not.
  final Set<String> _readAgainOwed = {};

  /// When a stream to each household was first asked for: about when its
  /// screens first read.
  final Map<String, DateTime> _firstAsked = {};

  /// A stream that opens without a cursor starts with what the household
  /// did in the server's last 15 seconds, which holds what happened between
  /// the screens' first reads and the stream opening. One that took longer
  /// than this to open may have a gap before that.
  static const _openingCovered = Duration(seconds: 10);

  /// Bounds the TCP connect on a dead uplink. Without it a captive or
  /// silently dropped network held each attempt for the OS default (over a
  /// minute) before the backoff even started.
  static const _connectTimeout = Duration(seconds: 10);

  /// A server that took the connection but never answers (a blackholed
  /// uplink, a stuck proxy) is given up after this.
  static const _responseTimeout = Duration(seconds: 20);

  /// About 2.5 keep-alive intervals (the server sends one every 25 s): no
  /// byte for this long and the connection is dead, whatever the socket says.
  static const _readIdleTimeout = Duration(seconds: 65);

  static const _initialBackoff = Duration(seconds: 2);
  static const _maxBackoff = Duration(seconds: 60);
  static const _maxRetryAfter = Duration(minutes: 10);

  // Most recent event per `type|groupId`, so a listener that subscribes after
  // an event was emitted (e.g. a presence snapshot delivered at connect time)
  // can seed itself instead of waiting for the next change.
  final Map<String, SseEvent> _lastEventByKey = {};
  final Map<String, DateTime> _lastEventAtByKey = {};

  /// [isKnownOffline] is the connectivity verdict; while it holds, the
  /// service makes no attempts until [wake] or [reconnect]. [open] makes the
  /// connection of one attempt: the platform's own unless a test brings its
  /// network. [evidence] hears whether each attempt reached the server:
  /// with nothing else asking, the stream is the only one to notice that it
  /// is gone, and its own retries wait up to a minute after it is back.
  SseService([
    TokenStore? tokenStore,
    TokenRefreshCoordinator? refreshCoordinator,
    bool Function()? isKnownOffline,
    Random? random,
    SseConnection Function(Duration connectTimeout)? open,
    void Function(bool reachable)? evidence,
  ])  : _tokenStore = tokenStore ?? SecureTokenStore.shared,
        _open = open ?? _platformConnection,
        _evidence = evidence,
        _refreshCoordinator =
            refreshCoordinator ?? TokenRefreshCoordinator.shared,
        _isKnownOffline = isKnownOffline ?? _never,
        _random = random ?? Random();

  static bool _never() => false;
  static SseConnection _platformConnection(Duration connectTimeout) =>
      SseConnection(connectTimeout: connectTimeout);

  Stream<SseEvent> get events => _controller.stream;

  /// The most recently received event of [type] for [groupId], or null if none
  /// has arrived yet. Lets late subscribers seed from the last known state.
  SseEvent? lastEvent(String type, String groupId) =>
      _lastEventByKey['$type|$groupId'];

  /// When [lastEvent] arrived, for events that age (who is shopping).
  DateTime? lastEventAt(String type, String groupId) =>
      _lastEventAtByKey['$type|$groupId'];

  /// Connect (or reconnect) to the SSE stream for [groupId].
  ///
  /// Already on [groupId], this only ends a wait the retry loop is in, so a
  /// screen opening after a sign-in or on a recovered network gets its
  /// stream without waiting out the backoff.
  Future<void> connect(String groupId) async {
    if (_disposed) return;
    if (_currentGroupId == groupId && _loopRunning) {
      _endNap();
      return;
    }
    _currentGroupId = groupId;
    _firstAsked.putIfAbsent(groupId, clock.now);
    _connection?.close();
    _connection = null;
    final gen = ++_generation;
    _endNap();
    if (_suspended) return;
    unawaited(_run(groupId, gen));
  }

  bool _isCurrent(int gen) => !_disposed && _generation == gen;

  Future<void> _run(String groupId, int gen) async {
    _loopRunning = true;
    var failures = 0;
    try {
      while (_isCurrent(gen)) {
        if (_isKnownOffline()) {
          // Nothing to try until the network is back: the app wakes this on
          // the connectivity flip, on resume and when a screen connects.
          // Nobody can be said to be here meanwhile; the server names them
          // all again on connect.
          final here = lastEvent('presence:state', groupId)?.payload;
          if ((here?['user_ids'] as List?)?.isNotEmpty ?? false) {
            _emit(SseEvent(
                type: 'presence:state',
                groupId: groupId,
                payload: const {'user_ids': <String>[]}));
          }
          if (await _wait(null, gen)) failures = 0;
          continue;
        }
        final attempt = await _attempt(groupId, gen);
        if (!_isCurrent(gen)) break;
        Duration? delay;
        switch (attempt) {
          case _Streamed():
            failures = 0;
            delay = _backoff(0);
          case _CursorRefused():
            delay = Duration.zero;
          case _Failed(:final retryAfter):
            failures++;
            // What the screens read at the same time failed as this did.
            if (!_streamedGroups.contains(groupId)) {
              _readAgainOwed.add(groupId);
            }
            delay = retryAfter != null
                ? retryAfter * (1 + 0.2 * _random.nextDouble())
                : _backoff(failures);
          case _SignedOut():
            delay = null; // until a signed-in screen connects
          case _NotAMember():
            // Asking again cannot help (it only costs battery); the app moves
            // off the household, and a screen connecting tries again.
            _emit(SseEvent(
                type: SseEvent.notAMemberType,
                groupId: groupId,
                payload: const {}));
            delay = null;
          case _Unauthorized():
            failures++;
            _log.i('SSE got 401 — attempting token refresh');
            final outcome = await _refreshCoordinator.refreshDetailed();
            delay = switch (outcome.type) {
              TokenRefreshOutcomeType.authRejected => null,
              // A fresh token is tried at once, but a server that keeps
              // refusing it is not asked again in a tight loop.
              TokenRefreshOutcomeType.success =>
                failures <= 1 ? Duration.zero : _backoff(failures),
              TokenRefreshOutcomeType.transportError => _backoff(failures),
            };
        }
        if (!_isCurrent(gen)) break;
        if (delay == Duration.zero) continue;
        _log.i('SSE stream down, next attempt in ${delay?.inSeconds ?? '–'}s');
        if (await _wait(delay, gen)) failures = 0;
      }
    } finally {
      if (_generation == gen) _loopRunning = false;
    }
  }

  /// The wait before attempt [failures] + 1: doubling from 2 s to a minute,
  /// each spread uniformly over half to one and a half times that, so a
  /// server restart does not bring every phone back in the same second while
  /// the average pace stays that of the plain doubling.
  Duration _backoff(int failures) {
    final step = _initialBackoff * pow(2, (failures - 1).clamp(0, 6)).toInt();
    final ceiling = step > _maxBackoff ? _maxBackoff : step;
    return ceiling * (0.5 + _random.nextDouble());
  }

  /// Waits [delay] (null: until woken). Returns true when [wake] or
  /// [reconnect] ended it, which also resets the backoff.
  Future<bool> _wait(Duration? delay, int gen) async {
    if (!_isCurrent(gen)) return false;
    if (!_wakeRequested) {
      final nap = _nap = Completer<void>();
      final timer = delay == null ? null : Timer(delay, _endNap);
      await nap.future;
      timer?.cancel();
      if (!_isCurrent(gen)) return false;
    }
    final woken = _wakeRequested;
    _wakeRequested = false;
    return woken;
  }

  void _endNap() {
    final nap = _nap;
    _nap = null;
    if (nap != null && !nap.isCompleted) nap.complete();
  }

  Future<_Attempt> _attempt(String groupId, int gen) async {
    final token = await _tokenStore.getAccessToken();
    if (token == null) return const _SignedOut();
    if (!_isCurrent(gen)) return const _Streamed();

    final uri = Uri.parse(
      // presence=delta: a server that knows it sends who came or went
      // instead of everyone online on every change; an older one ignores it.
      '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}/events?group_id=$groupId'
      '&presence=delta',
    );
    final cursor = _cursors[groupId];
    final client = _open(_connectTimeout);
    _connection = client;
    var frames = 0;
    var answered = false;
    try {
      final response = await client.open(uri, {
        'Authorization': 'Bearer $token',
        'Accept': 'text/event-stream',
        'Cache-Control': 'no-cache',
        if (cursor != null) 'Last-Event-ID': cursor,
        // A line this app sent itself needs no telling back unless someone
        // else hears of it, too.
        listSyncClientHeader: listSyncClientId,
      }).timeout(_connectTimeout + _responseTimeout);
      answered = true;
      _evidence?.call(true);
      final status = response.status;
      if (status == 401) return const _Unauthorized();
      if (status == 403 && response.mime == 'application/json') {
        return const _NotAMember();
      }
      if (cursor != null && (status == 409 || status == 400)) {
        // cursor_expired (or a cursor this server cannot read): start over
        // from now, and resync once the new stream is open.
        _cursors.remove(groupId);
        return const _CursorRefused();
      }
      if (status != 200) {
        return _Failed(
          status == 429 || status == 503
              ? _retryAfter(response.retryAfter)
              : null,
        );
      }
      final mime = response.mime;
      if (mime != null && mime != 'text/event-stream') {
        // A captive portal or a proxy answered in the server's place.
        return const _Failed();
      }

      _log.i('SSE connected for group $groupId');
      _streaming = true;
      final streamedBefore = !_streamedGroups.add(groupId);
      final asked = _firstAsked[groupId];
      final openedLate = !streamedBefore &&
          asked != null &&
          clock.now().difference(asked) > _openingCovered;
      if (_readAgainOwed.remove(groupId) ||
          cursor == null && (streamedBefore || openedLate)) {
        _emit(SseEvent(
            type: SseEvent.resyncType, groupId: groupId, payload: const {}));
      }

      // The watchdog: closing the client ends the stream below with an error.
      void silenceEndsIt() => client.close();
      var idle = Timer(_readIdleTimeout, silenceEndsIt);
      try {
        final decoder = _FrameDecoder();
        await for (final chunk in utf8.decoder.bind(response.body)) {
          idle.cancel();
          idle = Timer(_readIdleTimeout, silenceEndsIt);
          if (!_isCurrent(gen)) break;
          for (final frame in decoder.add(chunk)) {
            frames++;
            final id = frame.id;
            if (id != null) _cursors[groupId] = id;
            final data = frame.data;
            if (data != null) _emitData(data, id);
          }
        }
      } finally {
        idle.cancel();
      }
      return frames > 0 ? const _Streamed() : const _Failed();
    } catch (e) {
      // A connect error, a timeout (connect, first answer, read-idle), or
      // the connection closed under the stream.
      _log.w('SSE disconnected: $e');
      // Not when this service closed the attempt itself.
      if (!answered && _isCurrent(gen) && identical(_connection, client)) {
        _evidence?.call(false);
      }
      if (cursor != null && !answered && client.cursorMayBeRefusedUnread) {
        // Start over from now; the new stream resyncs once.
        _cursors.remove(groupId);
      }
      return frames > 0 ? const _Streamed() : const _Failed();
    } finally {
      // Every attempt gets a fresh client; close this one whether the stream
      // ended or the connect failed, so a long offline stretch does not pile
      // up one abandoned client per retry.
      client.close();
      if (identical(_connection, client)) {
        _connection = null;
        _streaming = false;
      }
    }
  }

  Duration? _retryAfter(String? header) {
    final raw = header?.trim();
    if (raw == null || raw.isEmpty) return null;
    final seconds = int.tryParse(raw);
    Duration wait;
    if (seconds != null) {
      wait = Duration(seconds: seconds);
    } else {
      try {
        wait = HttpDate.parse(raw).difference(DateTime.now());
      } catch (_) {
        return null;
      }
    }
    if (wait < const Duration(seconds: 1)) return const Duration(seconds: 1);
    return wait > _maxRetryAfter ? _maxRetryAfter : wait;
  }

  void _emitData(String data, String? id) {
    try {
      final map = jsonDecode(data) as Map<String, dynamic>;
      final event = SseEvent.fromJson(map, id: id);
      if (id != null) {
        final heard = _heard[event.groupId] ??= {};
        if (!heard.add('$id ${map['time']}')) return;
        if (heard.length > _heardKept) heard.remove(heard.first);
      }
      _emit(event);
    } catch (e) {
      _log.w('SSE: dropping malformed event: $e');
    }
  }

  void _emit(SseEvent event) {
    if (event.type == presenceDeltaType) {
      event = _applyPresenceDelta(event);
    }
    _lastEventByKey['${event.type}|${event.groupId}'] = event;
    _lastEventAtByKey['${event.type}|${event.groupId}'] = DateTime.now();
    if (!_controller.isClosed) _controller.add(event);
  }

  /// Who came or went since the last presence: applied to the last full set,
  /// so everything downstream keeps reading `presence:state`.
  static const presenceDeltaType = 'presence:delta';

  SseEvent _applyPresenceDelta(SseEvent delta) {
    final last = _lastEventByKey['presence:state|${delta.groupId}'];
    final online = <String>{
      ...((last?.payload['user_ids'] as List?) ?? const []).whereType<String>(),
    };
    final joined = delta.payload['joined'];
    final left = delta.payload['left'];
    if (left is List) online.removeAll(left.whereType<String>());
    if (joined is List) online.addAll(joined.whereType<String>());
    return SseEvent(
      type: 'presence:state',
      groupId: delta.groupId,
      payload: {'user_ids': online.toList()},
    );
  }

  /// The network is back after being known gone. A stream that outlived the
  /// outage brought events whose reads failed, and nothing sends those again:
  /// start over from now, so every live screen reads once. A stream that
  /// ended is replayed from its cursor, and the screens read again as well:
  /// it had brought events before it ended, and their reads failed, too.
  void backOnline() {
    final groupId = _currentGroupId;
    if (groupId != null) {
      // Whether or not a stream is open: one that ended had brought events
      // before, and the reads a screen made on its own were lost as well.
      _readAgainOwed.add(groupId);
      if (_streaming) {
        _cursors.remove(groupId);
        _connection?.close();
      }
    }
    wake();
  }

  /// A read that a live event asked for never reached the server, and
  /// nothing asks again (ConnectivityService.onReadsMissed): every live
  /// screen reads once more. The stream itself stays as it is.
  void readAgain() {
    final groupId = _currentGroupId;
    if (groupId == null || _disposed || _suspended) return;
    _emit(SseEvent(
        type: SseEvent.resyncType, groupId: groupId, payload: const {}));
  }

  /// Call on app resume. After [suspend] this opens the stream again, and
  /// its cursor replays what happened while it was closed. Otherwise it
  /// force-closes the current connection so the retry loop re-establishes
  /// it, recovering one the OS dropped silently.
  void reconnect() {
    final groupId = _currentGroupId;
    if (groupId == null || _disposed) return;
    if (_suspended) {
      _suspended = false;
      unawaited(_run(groupId, ++_generation));
      return;
    }
    _connection?.close();
    _connection = null;
    // A loop sitting out a long backoff (the app was offline for a while)
    // would otherwise stay disconnected for up to a minute after resume.
    wake();
  }

  /// The app went to the background: close the stream, so the phone is not
  /// woken by every keep-alive and housemates stop seeing this person as
  /// present. [reconnect] opens it again and replays what was missed.
  void suspend() {
    if (_suspended || _disposed) return;
    _suspended = true;
    _generation++;
    _loopRunning = false;
    _connection?.close();
    _connection = null;
    _endNap();
  }

  /// The network is back: retry now instead of finishing the current backoff.
  /// Leaves a live connection alone.
  void wake() {
    if (_currentGroupId == null || _disposed) return;
    _wakeRequested = true;
    _endNap();
  }

  /// The network came back or changed (wifi to mobile): replaces the stream,
  /// whose socket may be dead without saying so, instead of waiting out
  /// [_readIdleTimeout]. The cursor replays what the gap missed. Nothing
  /// while [suspend]ed.
  void renew() {
    if (!_suspended) reconnect();
  }

  /// Stop the SSE connection and free resources.
  void dispose() {
    _disposed = true;
    _connection?.close();
    _connection = null;
    _endNap();
    _controller.close();
  }
}

/// One SSE frame: its `id:` and its `data:` lines joined, either absent.
typedef _Frame = ({String? id, String? data});

/// Splits the response text into frames (blank-line separated). A frame of
/// comments only (`: ping`, `: keep-alive`) still counts: it proves the
/// stream is alive.
class _FrameDecoder {
  String _pending = '';

  List<_Frame> add(String chunk) {
    final parts = (_pending + chunk.replaceAll('\r', '')).split('\n\n');
    _pending = parts.removeLast();
    return [
      for (final raw in parts)
        if (raw.isNotEmpty) _parse(raw),
    ];
  }

  static _Frame _parse(String raw) {
    String? id;
    List<String>? data;
    for (final line in raw.split('\n')) {
      if (line.isEmpty || line.startsWith(':')) continue;
      final colon = line.indexOf(':');
      final field = colon < 0 ? line : line.substring(0, colon);
      var value = colon < 0 ? '' : line.substring(colon + 1);
      if (value.startsWith(' ')) value = value.substring(1);
      switch (field) {
        case 'id':
          id = value;
        case 'data':
          (data ??= []).add(value);
      }
    }
    return (id: id, data: data?.join('\n'));
  }
}
