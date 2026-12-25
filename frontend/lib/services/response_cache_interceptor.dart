import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException;

import 'package:dio/dio.dart';

import '../config/api_config.dart';
import '../storage/app_database.dart';
import '../utils/saved_answers.dart';
import 'gathered_reads.dart';

/// Where [ResponseCacheInterceptor] keeps bodies. Abstract so the interceptor
/// can be tested without a database.
abstract class ResponseCacheStore {
  Future<CachedResponseBody?> read(String key);
  Future<void> write(String key, int statusCode, String bodyJson,
      {String? etag});
}

class CachedResponseBody {
  final int statusCode;
  final String bodyJson;
  final DateTime updatedAt;

  const CachedResponseBody({
    required this.statusCode,
    required this.bodyJson,
    required this.updatedAt,
  });
}

/// [ResponseCacheStore] backed by the app's Drift database.
class DriftResponseCacheStore implements ResponseCacheStore {
  final AppDatabase _db;

  DriftResponseCacheStore(this._db);

  @override
  Future<CachedResponseBody?> read(String key) async {
    final row = await _db.getResponseCache(key);
    if (row == null) return null;
    return CachedResponseBody(
      statusCode: row.statusCode,
      bodyJson: row.bodyJson,
      updatedAt: row.updatedAt,
    );
  }

  @override
  Future<void> write(String key, int statusCode, String bodyJson,
      {String? etag}) {
    return _db.upsertResponseCache(
      cacheKey: key,
      statusCode: statusCode,
      bodyJson: bodyJson,
      etag: etag,
    );
  }
}

/// Read-through offline cache for JSON `GET` requests.
///
/// Every successful JSON `GET` is stored under its method + full URL. When a
/// later identical request cannot reach the server — connection refused, DNS
/// failure, connect/receive timeout — the stored body is returned instead of
/// the error, so a screen that has no cache of its own still paints what it
/// showed last time rather than an error page.
///
/// Two things keep this honest:
///
///  * Only transport failures are masked. A real server answer (401, 404,
///    500…) is passed through untouched, because serving a stale body over a
///    "you were removed from this household" would be a lie.
///  * When [isKnownOffline] already says the device has no network, the
///    request is answered from the cache *before* it is sent, so the caller
///    does not wait out the connect timeout to learn what it could have known
///    up front. With a cache miss the request still goes out and fails on its
///    own; nothing is invented.
///  * A request with a saved copy gets a short response budget
///    ([ApiConfig.savedCopyReceiveTimeout]) instead of the full one: on a
///    stalled link the screen shows what it had after a few seconds rather
///    than half a minute. Without a copy, and for [liveOnly] refreshes, the
///    full budget stands, so a slow link still gets its answer.
///
/// A served body is marked with `response.extra['fromCache'] == true` and an
/// `x-mitlist-cache: stale` header for callers that want to show it as such.
///
/// Writes (POST/PATCH/DELETE) are never cached: the outbox owns those.
///
/// A stale body must never reach code that *persists* what it is handed. The
/// repositories keep their own Drift copy, which is usually newer than the
/// last raw `GET` (write responses, SSE events and the optimistic outbox all
/// update it without one), and they prune rows missing from a refresh. Fed a
/// stale list, a refresh therefore reverted synced edits and deleted
/// households and lists created since, exactly while the user could not get
/// them back. Such callers run their requests through [liveOnly] (or send
/// [liveOnlyExtra]): the body is still stored for the screens that have no
/// cache of their own, but a transport failure stays a failure, so the
/// refresh fails and the Drift copy stands.
class ResponseCacheInterceptor extends Interceptor {
  final ResponseCacheStore Function() _store;
  final bool Function() _isKnownOffline;

  /// Bodies above this size are not stored. Nothing the app lists comes close;
  /// the bound is there so a runaway payload cannot bloat the database.
  static const int maxBodyBytes = 512 * 1024;

  static const String fromCacheExtra = 'fromCache';
  static const String noCacheExtra = 'noCache';

  /// Request extra: store the fresh body as usual, but never answer this
  /// request with a cached one. Set implicitly inside [liveOnly].
  static const String liveOnlyExtra = 'liveOnly';
  static const String cacheHeader = 'x-mitlist-cache';

  ResponseCacheInterceptor({
    required ResponseCacheStore Function() store,
    bool Function()? isKnownOffline,
  })  : _store = store,
        _isKnownOffline = isKnownOffline ?? (() => false);

  /// Request extra: answer from the cache alone, never the network. A miss
  /// fails with a [DioExceptionType.cancel] error. Set implicitly inside
  /// [savedOnly].
  static const String savedOnlyExtra = 'savedOnly';

  static const Symbol _liveOnlyZoneKey = #mitlistResponseCacheLiveOnly;
  static const Symbol _savedOnlyZoneKey = #mitlistResponseCacheSavedOnly;

  /// Runs [body] with every request it makes answered from the cache only,
  /// for a screen that paints what it showed last time while its real
  /// request is still out. Never use it for anything that persists.
  static Future<T> savedOnly<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_savedOnlyZoneKey: true});

  /// Whether the caller runs inside [savedOnly]. For fakes standing in for a
  /// service, which must not answer a request the cache alone may answer.
  static bool get inSavedOnly => Zone.current[_savedOnlyZoneKey] == true;

  /// Runs [body] with every request it makes marked [liveOnlyExtra], however
  /// deep in a service the request is built. For refreshes that write the
  /// answer into Drift; see the class doc for why they must not get a stale
  /// one.
  static Future<T> liveOnly<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_liveOnlyZoneKey: true});

  static bool _cacheable(RequestOptions options) {
    if (options.method.toUpperCase() != 'GET') return false;
    if (options.responseType != ResponseType.json) return false;
    if (options.extra[noCacheExtra] == true) return false;
    return true;
  }

  /// Whether a cached body may stand in for this request's answer.
  static bool _mayServe(RequestOptions options) =>
      _cacheable(options) && options.extra[liveOnlyExtra] != true;

  static String cacheKey(RequestOptions options) =>
      '${options.method.toUpperCase()} ${options.uri}';

  /// True for failures that mean "the server was never reached", the only
  /// class of error a cached body may legitimately stand in for.
  static bool isTransportFailure(DioException err) {
    switch (err.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      // A captive portal breaking TLS: our server was never reached.
      case DioExceptionType.badCertificate:
        return true;
      case DioExceptionType.unknown:
        // A raw SocketException, a connection closed before the response
        // headers (HttpException) or a captive portal breaking the TLS
        // handshake: none of them is an answer from our server.
        return err.error is IOException;
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
        return false;
    }
  }

  @override
  void onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    // Interceptors run in the zone the request was made from, so this is
    // where a [liveOnly] caller is recognised. Recorded on the options so the
    // error path sees it too.
    if (Zone.current[_liveOnlyZoneKey] == true) {
      options.extra[liveOnlyExtra] = true;
    }
    if (Zone.current[_savedOnlyZoneKey] == true) {
      options.extra[savedOnlyExtra] = true;
    }
    if (options.extra[savedOnlyExtra] == true) {
      final hit = _cacheable(options) && !SavedAnswers.none
          ? await _readSafely(cacheKey(options))
          : null;
      if (hit != null) {
        handler.resolve(_toResponse(options, hit));
      } else {
        handler.reject(DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
          message: 'Nothing saved for this request',
        ));
      }
      return;
    }
    if (!_mayServe(options)) {
      handler.next(options);
      return;
    }
    // A device that never saved an answer is not asked for one: its database
    // may not even be there yet.
    final hit = SavedAnswers.none ? null : await _readSafely(cacheKey(options));
    if (hit == null) {
      handler.next(options);
      return;
    }
    if (_isKnownOffline()) {
      handler.resolve(_toResponse(options, hit), true);
      return;
    }
    // A saved copy can stand in, so a stalled link must not hold the screen
    // for the whole response budget before it is shown.
    final budget = options.receiveTimeout;
    if (budget == null ||
        budget <= Duration.zero ||
        budget > ApiConfig.savedCopyReceiveTimeout) {
      options.receiveTimeout = ApiConfig.savedCopyReceiveTimeout;
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final options = response.requestOptions;
    final data = response.data;
    if (_cacheable(options) &&
        response.extra[fromCacheExtra] != true &&
        response.extra[GatheredReads.unchangedExtra] != true &&
        response.statusCode == 200 &&
        (data is Map || data is List)) {
      final encoded = jsonEncode(data);
      if (encoded.length <= maxBodyBytes) {
        // Fire-and-forget: a slow disk must not delay the caller, and a failed
        // write only costs the next offline read.
        _store()
            .write(cacheKey(options), response.statusCode!, encoded,
                etag: response.headers.value('etag'))
            .catchError((_) {});
      }
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (!_mayServe(err.requestOptions) || !isTransportFailure(err)) {
      handler.next(err);
      return;
    }
    final hit = await _readSafely(cacheKey(err.requestOptions));
    if (hit == null) {
      handler.next(err);
      return;
    }
    handler.resolve(_toResponse(err.requestOptions, hit));
  }

  Future<CachedResponseBody?> _readSafely(String key) async {
    try {
      return await _store().read(key);
    } catch (_) {
      return null;
    }
  }

  Response<dynamic> _toResponse(
      RequestOptions options, CachedResponseBody hit) {
    return Response<dynamic>(
      requestOptions: options,
      data: jsonDecode(hit.bodyJson),
      statusCode: hit.statusCode,
      headers: Headers.fromMap({
        cacheHeader: const ['stale'],
        Headers.contentTypeHeader: const [Headers.jsonContentType],
      }),
      extra: {...options.extra, fromCacheExtra: true},
    );
  }
}
