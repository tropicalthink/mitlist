import 'dart:async' show unawaited;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:logger/logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/api_config.dart';
import '../providers/auth_provider.dart';
import '../providers/list_provider.dart' show appDatabaseProvider;
import '../providers/locale_provider.dart';
import '../providers/outbox_provider.dart' show connectivityServiceProvider;
import 'api_error_mapper.dart';
import 'gathered_reads.dart';
import 'response_cache_interceptor.dart';
import 'server_language_sync.dart' show effectiveLanguageCode;
import 'token_refresh_coordinator.dart';
import 'token_store.dart';
import 'dio_platform.dart';
import 'early_answers.dart';

/// Set on a request whose 401 is only an answer: no refresh, no sign-out.
const noRefreshExtra = 'has_retried';

bool _isPublicAuthPath(String path) {
  final normalized = Uri.tryParse(path)?.path ?? path;
  return normalized.endsWith('/auth/login') ||
      normalized.endsWith('/auth/register') ||
      normalized.endsWith('/auth/verify-email') ||
      normalized.endsWith('/auth/verify-email/resend') ||
      normalized.endsWith('/auth/password-reset') ||
      normalized.endsWith('/auth/password-reset/confirm') ||
      normalized.endsWith('/auth/guest') ||
      normalized.contains('/oauth/');
}

String _redactedDioError(Object error) {
  if (error is DioException) {
    final status = error.response?.statusCode;
    final method = error.requestOptions.method;
    final path = error.requestOptions.path;
    return 'DioException(type: ${error.type}, status: $status, request: $method $path)';
  }
  return error.runtimeType.toString();
}

class AuthInterceptor extends Interceptor {
  final Logger _logger = Logger();
  final TokenStore _tokenStore;

  AuthInterceptor([TokenStore? tokenStore])
      : _tokenStore = tokenStore ?? SecureTokenStore();

  @override
  void onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    if (_isPublicAuthPath(options.path)) {
      options.headers.remove(ApiConfig.authorizationHeader);
      handler.next(options);
      return;
    }
    final token = await _tokenStore.getAccessToken();

    if (token != null) {
      options.headers[ApiConfig.authorizationHeader] =
          '${ApiConfig.authorizationPrefix}$token';
    }

    if (kDebugMode) {
      _logger.d('Request: ${options.method} ${options.path}');
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (kDebugMode) {
      _logger.d(
        'Response: ${response.statusCode} ${response.requestOptions.path}',
      );
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (kDebugMode) {
      _logger.e(_redactedDioError(err));
    }
    handler.next(err);
  }
}

/// Sends the language the app shows as `Accept-Language` on every request,
/// so what the server writes before it knows the account's language (a
/// sign-up code, a guest's upgrade) is in it. An older server ignores it.
class AcceptLanguageInterceptor extends Interceptor {
  AcceptLanguageInterceptor(this._language);

  final String Function() _language;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.headers['Accept-Language'] = _language();
    handler.next(options);
  }
}

/// Who answered [response] in our server's place, or null when it is our
/// server's answer.
///
/// Our API answers JSON (a few routes plain text, CSV or iCal) and never
/// redirects, so these did not come from it: an HTML page (a captive
/// portal's sign-in, a firewall's block page, a proxy's error page), a
/// redirect (a portal sending the request to its login, followed or not),
/// and a 502/503/504 without our `{"error": ...}` body (a proxy or CDN whose
/// backend is down). A plain-text 404 is still ours: it is how the router
/// answers a route an older server does not have.
ForeignAnswerKind? foreignAnswerKind(Response<dynamic> response) {
  final status = response.statusCode ?? 0;
  if ((status >= 300 && status < 400 && status != 304) ||
      (response.redirects.isNotEmpty &&
          response.realUri.host != response.requestOptions.uri.host)) {
    return ForeignAnswerKind.intercepted;
  }
  final type =
      response.headers.value(Headers.contentTypeHeader)?.toLowerCase() ?? '';
  final html = type.contains('text/html') || type.contains('xhtml');
  if (status == 502 || status == 503 || status == 504) {
    final data = response.data;
    return data is Map && data['error'] != null
        ? null
        : ForeignAnswerKind.gateway;
  }
  if (!html) return null;
  return status >= 500
      ? ForeignAnswerKind.gateway
      : ForeignAnswerKind.intercepted;
}

/// Turns an answer that did not come from our server ([foreignAnswerKind])
/// into a connection failure carrying [NotOurServer], before any other
/// interceptor or service sees it. First in the chain, so reachability, the
/// response cache and the outbox all read it as "the server was not
/// reached", and no service is handed an HTML page where it expects JSON.
class ForeignAnswerInterceptor extends Interceptor {
  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final kind = foreignAnswerKind(response);
    if (kind == null) {
      handler.next(response);
    } else {
      handler.reject(_notOurServer(response, kind), true);
    }
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final response = err.response;
    final kind = response == null ? null : foreignAnswerKind(response);
    handler.next(kind == null ? err : _notOurServer(response!, kind));
  }

  static DioException _notOurServer(
          Response<dynamic> response, ForeignAnswerKind kind) =>
      DioException(
        requestOptions: response.requestOptions,
        type: DioExceptionType.connectionError,
        error: NotOurServer(kind, response.statusCode),
        message: 'Answered by something other than the server '
            '(${kind.name}, ${response.statusCode})',
      );
}

/// Reports each request's outcome to the connectivity service, so whether the
/// server is reachable is learned from traffic the app sends anyway instead
/// of from a timer pinging `/healthz`. Any answer from our server proves it
/// answered (answers from anything else were already turned into connection
/// failures by [ForeignAnswerInterceptor]); only a failure to connect counts
/// against it (a slow response or a cancelled request says nothing about
/// reachability). A `Retry-After` on our server's 429 or 503 is passed on,
/// so background sync waits as long as the server asked.
class ReachabilityInterceptor extends Interceptor {
  ReachabilityInterceptor(this._report,
      {void Function(Duration wait)? onRetryAfter,
      void Function()? onReadMissed})
      : _onRetryAfter = onRetryAfter,
        _onReadMissed = onReadMissed;

  final void Function({required bool reachable}) _report;
  final void Function(Duration wait)? _onRetryAfter;

  /// A GET got no answer at all, for whatever reason but being cancelled.
  final void Function()? _onReadMissed;

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (response.extra[ResponseCacheInterceptor.fromCacheExtra] != true) {
      _report(reachable: true);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final response = err.response;
    if (response != null) {
      _report(reachable: true);
      final status = response.statusCode;
      final wait =
          status == 429 || status == 503 ? retryAfterOf(response) : null;
      if (wait != null) _onRetryAfter?.call(wait);
      handler.next(err);
      return;
    }
    if (err.requestOptions.method == 'GET' &&
        err.type != DioExceptionType.cancel) {
      _onReadMissed?.call();
    }
    if (err.type == DioExceptionType.connectionError ||
        err.type == DioExceptionType.connectionTimeout ||
        // A captive portal breaking the TLS handshake.
        err.type == DioExceptionType.badCertificate) {
      _report(reachable: false);
    }
    handler.next(err);
  }
}

/// Custom Dio interceptor for token refresh.
///
/// On a 401, delegates to the shared [TokenRefreshCoordinator] (single-flight,
/// shared with the SSE service) so concurrent 401s collapse onto one refresh
/// against one rotated token, then retries the original request.
class TokenRefreshInterceptor extends Interceptor {
  final Dio dio;
  final Logger _logger = Logger();
  final Ref? _ref;
  final TokenStore _tokenStore;
  final TokenRefreshCoordinator _coordinator;

  TokenRefreshInterceptor(
    this.dio, [
    this._ref,
    TokenStore? tokenStore,
    TokenRefreshCoordinator? coordinator,
  ])  : _tokenStore = tokenStore ?? SecureTokenStore.shared,
        _coordinator = coordinator ?? TokenRefreshCoordinator.shared;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (err.response?.statusCode != 401) {
      handler.next(err);
      return;
    }
    if (_isPublicAuthPath(err.requestOptions.path)) {
      handler.next(err);
      return;
    }

    if (err.requestOptions.path.contains('/auth/token/refresh')) {
      handler.next(err);
      return;
    }

    if (err.requestOptions.extra[noRefreshExtra] == true) {
      handler.next(err);
      return;
    }

    // Sent without a session (signed out, or before sign-in finished): there
    // is nothing to refresh, and treating it as a dead session would wipe a
    // session saved since, e.g. by a sign-in racing a leftover outbox op.
    // The web keeps its refresh token in a cookie, so it may still refresh.
    if (!kIsWeb &&
        err.requestOptions.headers[ApiConfig.authorizationHeader] == null) {
      handler.next(err);
      return;
    }

    // Snapshot the token we're refreshing against so we can tell, on failure,
    // whether someone else rotated it underneath us.
    final attemptedRefreshToken = await _tokenStore.getRefreshToken();
    final refreshOutcome = await _coordinator.refreshDetailed();
    if (refreshOutcome.type == TokenRefreshOutcomeType.transportError) {
      handler.next(err);
      return;
    }
    if (refreshOutcome.type == TokenRefreshOutcomeType.authRejected) {
      await _onRefreshFailure(attemptedRefreshToken);
      handler.next(err);
      return;
    }
    final tokenPair = refreshOutcome.tokenPair!;

    // The coordinator already persisted the rotated pair to the shared store.
    final options = err.requestOptions;
    options.headers[ApiConfig.authorizationHeader] =
        '${ApiConfig.authorizationPrefix}${tokenPair.accessToken}';
    options.extra[noRefreshExtra] = true;

    try {
      final retryResponse = await dio.fetch(options);
      handler.resolve(retryResponse);
      return;
    } on DioException catch (retryErr) {
      if (kDebugMode) {
        _logger.e('Retry failed: ${_redactedDioError(retryErr)}');
      }
      if (retryErr.response?.statusCode != 401) {
        handler.reject(retryErr);
        return;
      }
    } catch (retryErr) {
      if (kDebugMode) {
        _logger.e('Retry failed: ${_redactedDioError(retryErr)}');
      }
      handler.next(err);
      return;
    }

    await _onRefreshFailure(attemptedRefreshToken);
    handler.next(err);
  }

  Future<void> _onRefreshFailure(String? attemptedRefreshToken) async {
    // Only the session that was refused may be cleared. If the stored refresh
    // token changed since we started (another path rotated it, or the person
    // signed in again), that newer session is not ours to wipe.
    final current = await _tokenStore.getRefreshToken();
    if (current != attemptedRefreshToken) return;
    if (_ref != null) {
      final authService = await _ref.read(authServiceProviderAsync.future);
      await authService.sessionRefused();
    } else {
      await _tokenStore.clear();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(ApiConfig.userDataKey);
    }
    _ref?.read(sessionLostProvider.notifier).state = true;
    _ref?.read(authStateProvider.notifier).state = false;
  }
}

/// Shared Dio instance for all API services.
final dioProvider = Provider<Dio>((ref) {
  final dio = createApiClient(ref);
  ref.onDispose(() => dio.close());
  return dio;
});

/// Returns the shared Dio when [ref] is available, otherwise a standalone client.
Dio resolveDio([Ref? ref]) {
  if (ref != null) {
    return ref.read(dioProvider);
  }
  return createApiClient(ref);
}

/// Creates a configured Dio instance for API requests.
///
/// A test that runs several apps in one process gives each its own
/// [refresher], and puts a network of its own under everything with [wire],
/// which gets the platform's connections and answers what carries requests.
Dio createApiClient([
  Ref? ref,
  TokenStore? tokenStore,
  TokenRefreshCoordinator? refresher,
  HttpClientAdapter Function(HttpClientAdapter platform)? wire,
]) {
  final store = tokenStore ?? SecureTokenStore.shared;
  final dio = Dio(
    BaseOptions(
      baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}',
      connectTimeout: ApiConfig.connectTimeout,
      receiveTimeout: ApiConfig.requestTimeout,
      sendTimeout: ApiConfig.requestTimeout,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (kIsWeb) 'X-Mitlist-Client': 'web',
      },
    ),
  );

  configureDioForPlatform(dio);
  if (wire != null) dio.httpClientAdapter = wire(dio.httpClientAdapter);
  if (ref != null) {
    dio
      ..httpClientAdapter = GatheredReads(
        dio.httpClientAdapter,
        saved: (keys) => ref.read(appDatabaseProvider).getMarkedResponses(keys),
        unchanged: (keys) => unawaited(ref
            .read(appDatabaseProvider)
            .touchResponses(keys)
            .catchError((_) {})),
      )
      ..transformer = ReadBodyTransformer(dio.transformer);
  }

  // Before everything else, so no other interceptor or service ever sees an
  // answer that did not come from our server.
  dio.interceptors.add(ForeignAnswerInterceptor());
  if (kIsWeb) dio.interceptors.add(EarlyAnswerInterceptor());

  // Next in the chain so a transport failure is answered from the cache
  // before the refresh interceptor ever sees it (it only cares about 401s),
  // and so a known-offline GET never reaches the wire at all. Standalone
  // clients built without a [Ref] have no database to cache into.
  if (ref != null) {
    // Ahead of the cache so it sees the wire's own outcome, not a cached
    // answer standing in for a failure.
    dio.interceptors.add(ReachabilityInterceptor(
      ({required bool reachable}) => ref
          .read(connectivityServiceProvider)
          .reportRequestOutcome(reachable: reachable),
      onRetryAfter: (wait) =>
          ref.read(connectivityServiceProvider).reportRetryAfter(wait),
      onReadMissed: () =>
          ref.read(connectivityServiceProvider).reportReadMissed(),
    ));
    dio.interceptors.add(ResponseCacheInterceptor(
      store: () => DriftResponseCacheStore(ref.read(appDatabaseProvider)),
      isKnownOffline: () =>
          ref.read(connectivityServiceProvider).isKnownOffline,
    ));
  }
  dio.interceptors.add(TokenRefreshInterceptor(dio, ref, store, refresher));
  dio.interceptors.add(AuthInterceptor(store));
  // The language picked under You once the app has loaded it, else the
  // device's. Never starts the setting itself: a client used without the
  // app (a background isolate, a test) goes by the device.
  dio.interceptors.add(AcceptLanguageInterceptor(() => effectiveLanguageCode(
      ref != null && ref.exists(localeProvider)
          ? ref.read(localeProvider)
          : null,
      PlatformDispatcher.instance.locales)));

  return dio;
}
