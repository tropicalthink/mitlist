import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../config/api_config.dart';
import 'token_refresh_coordinator.dart';
import 'token_store.dart';

class _SseUnauthorizedException implements Exception {}

/// A single SSE event parsed from the server stream.
class SseEvent {
  final String type;
  final String groupId;
  final Map<String, dynamic> payload;

  const SseEvent({
    required this.type,
    required this.groupId,
    required this.payload,
  });

  factory SseEvent.fromJson(Map<String, dynamic> json) {
    return SseEvent(
      type: json['type'] as String? ?? '',
      groupId: json['group_id'] as String? ?? '',
      payload: (json['payload'] as Map<String, dynamic>?) ?? {},
    );
  }
}

/// Connects to the backend SSE endpoint and exposes a broadcast stream of
/// [SseEvent]s for a single group.
///
/// Usage:
///   final svc = SseService();
///   await svc.connect(groupId);
///   svc.events.listen((e) { ... });
///
/// Call [dispose] when the stream is no longer needed (e.g. screen removed).
class SseService {
  final Logger _log = Logger();
  final TokenStore _tokenStore;
  final TokenRefreshCoordinator _refreshCoordinator;
  final StreamController<SseEvent> _controller =
      StreamController<SseEvent>.broadcast();

  HttpClient? _httpClient;
  bool _disposed = false;
  String? _currentGroupId;
  int _generation = 0;

  /// Set by [wake]: the retry loop skips what is left of its backoff and
  /// starts again from the shortest one.
  bool _wakeRequested = false;

  /// Set by [suspend]: no stream is open until [reconnect].
  bool _suspended = false;

  /// The id of the last durable event received for [_currentGroupId], sent as
  /// `Last-Event-ID` so a reconnect replays what happened while closed.
  String? _lastEventId;

  /// Bounds the TCP connect on a dead uplink. Without it a captive or
  /// silently dropped network held each attempt for the OS default (over a
  /// minute) before the backoff even started.
  static const _connectTimeout = Duration(seconds: 10);

  // Most recent event per `type|groupId`, so a listener that subscribes after
  // an event was emitted (e.g. a presence snapshot delivered at connect time)
  // can seed itself instead of waiting for the next change.
  final Map<String, SseEvent> _lastEventByKey = {};

  SseService(
      [TokenStore? tokenStore, TokenRefreshCoordinator? refreshCoordinator])
      : _tokenStore = tokenStore ?? SecureTokenStore.shared,
        _refreshCoordinator =
            refreshCoordinator ?? TokenRefreshCoordinator.shared;

  Stream<SseEvent> get events => _controller.stream;

  /// The most recently received event of [type] for [groupId], or null if none
  /// has arrived yet. Lets late subscribers seed from the last known state.
  SseEvent? lastEvent(String type, String groupId) =>
      _lastEventByKey['$type|$groupId'];

  /// Connect (or reconnect) to the SSE stream for [groupId].
  Future<void> connect(String groupId) async {
    if (_currentGroupId == groupId) return;
    _currentGroupId = groupId;
    _lastEventId = null;
    _httpClient?.close(force: true);
    _httpClient = null;
    final gen = ++_generation;
    if (_suspended) return;
    unawaited(_startLoop(groupId, gen));
  }

  Future<void> _startLoop(String groupId, int gen) async {
    const initialBackoff = Duration(seconds: 2);
    var backoff = initialBackoff;

    while (!_disposed && _generation == gen) {
      if (_wakeRequested) {
        _wakeRequested = false;
        backoff = initialBackoff;
      }
      try {
        final connected = await _connectOnce(groupId, gen);
        if (_disposed || _generation != gen) break;
        if (connected) {
          backoff = initialBackoff;
        }
        _log.i('SSE stream closed, reconnecting in ${backoff.inSeconds}s');
        await _delayUnlessCancelled(backoff, gen);
        backoff = Duration(seconds: (backoff.inSeconds * 2).clamp(2, 60));
      } on _SseUnauthorizedException {
        if (_disposed || _generation != gen) break;
        _log.i('SSE got 401 — attempting token refresh');
        final refreshOutcome = await _tryRefreshToken();
        if (refreshOutcome.type == TokenRefreshOutcomeType.authRejected) {
          _log.w('Token refresh failed; stopping SSE loop');
          break;
        }
        if (refreshOutcome.type == TokenRefreshOutcomeType.transportError) {
          _log.w(
            'Token refresh transportError; retrying SSE in ${backoff.inSeconds}s',
          );
          await _delayUnlessCancelled(backoff, gen);
          backoff = Duration(seconds: (backoff.inSeconds * 2).clamp(2, 60));
          continue;
        }
        // New token saved — retry immediately and reset the failure backoff.
        backoff = initialBackoff;
      } catch (e) {
        if (_disposed || _generation != gen) break;
        _log.w('SSE disconnected, retrying in ${backoff.inSeconds}s: $e');
        await _delayUnlessCancelled(backoff, gen);
        backoff = Duration(seconds: (backoff.inSeconds * 2).clamp(2, 60));
      }
    }
  }

  Future<void> _delayUnlessCancelled(Duration delay, int gen) async {
    var remaining = delay;
    const tick = Duration(milliseconds: 250);
    while (remaining > Duration.zero &&
        !_disposed &&
        _generation == gen &&
        !_wakeRequested) {
      final slice = remaining < tick ? remaining : tick;
      await Future.delayed(slice);
      remaining -= slice;
    }
  }

  Future<TokenRefreshOutcome> _tryRefreshToken() async {
    // Delegate to the shared single-flight coordinator so an SSE refresh and a
    // concurrent Dio refresh collapse onto one request against one rotated
    // token, rather than racing and invalidating each other.
    return _refreshCoordinator.refreshDetailed();
  }

  Future<bool> _connectOnce(String groupId, int gen) async {
    final token = await _tokenStore.getAccessToken();
    if (token == null) return false;

    final baseUrl = kIsWeb ? ApiConfig.baseUrl : ApiConfig.baseUrl;
    final uri = Uri.parse(
      '$baseUrl${ApiConfig.apiPrefix}/events?group_id=$groupId',
    );

    final client = HttpClient()..connectionTimeout = _connectTimeout;
    _httpClient = client;
    try {
      return await _streamFrom(client, uri, token, groupId, gen);
    } finally {
      // Every attempt gets a fresh client; close this one whether the stream
      // ended or the connect failed, so a long offline stretch does not pile
      // up one abandoned client per retry.
      client.close(force: true);
      if (identical(_httpClient, client)) _httpClient = null;
    }
  }

  Future<bool> _streamFrom(
    HttpClient client,
    Uri uri,
    String token,
    String groupId,
    int gen,
  ) async {
    final request = await client.getUrl(uri);
    request.headers.set('Authorization', 'Bearer $token');
    request.headers.set('Accept', 'text/event-stream');
    request.headers.set('Cache-Control', 'no-cache');
    final lastEventId = _lastEventId;
    if (lastEventId != null) {
      request.headers.set('Last-Event-ID', lastEventId);
    }

    final response = await request.close();
    if (response.statusCode == 401) {
      throw _SseUnauthorizedException();
    }
    if (response.statusCode == 409 && lastEventId != null) {
      // The server no longer holds events that old: start from now.
      _lastEventId = null;
      throw const HttpException('SSE cursor expired');
    }
    if (response.statusCode != 200) {
      throw HttpException('SSE returned ${response.statusCode}');
    }

    _log.i('SSE connected for group $groupId');

    final buffer = StringBuffer();
    await for (final chunk in response.transform(utf8.decoder)) {
      if (_disposed || _generation != gen) return true;
      buffer.write(chunk);

      // SSE events are separated by double newlines.
      final raw = buffer.toString();
      final parts = raw.split('\n\n');
      for (var i = 0; i < parts.length - 1; i++) {
        _parseAndEmit(parts[i].trim());
      }
      buffer.clear();
      buffer.write(parts.last);
    }
    return true;
  }

  void _parseAndEmit(String raw) {
    if (raw.isEmpty || raw.startsWith(':')) return; // comment / keep-alive
    for (final line in raw.split('\n')) {
      if (line.startsWith('id:')) {
        final id = line.substring(3).trim();
        if (id.isNotEmpty) _lastEventId = id;
        continue;
      }
      if (line.startsWith('data:')) {
        final json = line.substring(5).trim();
        try {
          final map = jsonDecode(json) as Map<String, dynamic>;
          final event = SseEvent.fromJson(map);
          _lastEventByKey['${event.type}|${event.groupId}'] = event;
          if (!_controller.isClosed) {
            _controller.add(event);
          }
        } catch (e) {
          _log.w('SSE: dropping malformed event: $e');
        }
        return;
      }
    }
  }

  /// Force-close the current SSE connection so the retry loop re-establishes it.
  ///
  /// Call on app resume to recover from connections silently dropped by the OS
  /// while the app was backgrounded.
  void reconnect() {
    final groupId = _currentGroupId;
    if (groupId == null || _disposed) return;
    if (_suspended) {
      _suspended = false;
      unawaited(_startLoop(groupId, ++_generation));
      return;
    }
    _httpClient?.close(force: true);
    _httpClient = null;
    // A loop sitting out a long backoff (the app was offline for a while)
    // would otherwise stay disconnected for up to a minute after resume.
    _wakeRequested = true;
  }

  /// The app went to the background: close the stream, so the phone is not
  /// woken by every keep-alive and housemates stop seeing this person as
  /// present. [reconnect] opens it again and replays what was missed.
  void suspend() {
    if (_suspended || _disposed) return;
    _suspended = true;
    _generation++;
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  /// The network is back: retry now instead of finishing the current backoff.
  /// Leaves a live connection alone.
  void wake() {
    if (_currentGroupId == null || _disposed) return;
    _wakeRequested = true;
  }

  /// Stop the SSE connection and free resources.
  void dispose() {
    _disposed = true;
    _httpClient?.close(force: true);
    _httpClient = null;
    _controller.close();
  }
}
