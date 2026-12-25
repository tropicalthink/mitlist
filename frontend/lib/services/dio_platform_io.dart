import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

void configureDioForPlatform(Dio dio) => shareServerConnections(dio);

void shareServerConnections(Dio dio) =>
    dio.httpClientAdapter = const ServerConnections();

void renewServerConnections() => ServerConnections.renew();

/// The connections to the server, one set for the whole app and kept open
/// between two taps.
///
/// Opening one takes three trips to the server before the first byte of an
/// answer, so a request on an open one takes a third to half of the time.
/// Dio on its own closes a connection after 3 s of quiet, and gives each of
/// its clients (the API, the token refresh, the probe) connections of its own.
///
/// A connection kept longer can be dead without anybody having said so: they
/// are let go when the network changes and when the app comes back from the
/// background ([renew]), and a request that finds one dead goes out once more
/// on a new one, at once and unseen. Only what does no harm when asked twice
/// goes this way; the rest (a sign-in, a new account) keeps to connections as
/// fresh as Dio's own.
class ServerConnections implements HttpClientAdapter {
  const ServerConnections();

  /// Shorter than the 60 s or more that proxies, nginx and phone networks
  /// keep a quiet connection.
  static const quiet = Duration(seconds: 50);

  /// A dead connection says so at once. One that breaks later was at work.
  static const _saysSoWithin = Duration(seconds: 3);

  static IOHttpClientAdapter _open = _make();

  static IOHttpClientAdapter _make() => IOHttpClientAdapter(
      createHttpClient: () => HttpClient()..idleTimeout = quiet);

  static final _forOnce = IOHttpClientAdapter();

  static bool _repeatable(RequestOptions options) =>
      options.method == 'GET' ||
      // Many GETs in one ([GatheredReads]).
      options.path == '/reads' ||
      options.headers.containsKey('Idempotency-Key') ||
      // The server takes the same refresh token again while the one it gave
      // for it was not used.
      options.path.endsWith('/auth/token/refresh');

  static void renew() {
    final before = _open;
    _open = _make();
    before.close();
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (!_repeatable(options)) {
      return _forOnce.fetch(options, requestStream, cancelFuture);
    }

    final body = await requestStream?.toList();
    var cancelled = false;
    unawaited(cancelFuture?.then((_) => cancelled = true));
    Future<ResponseBody> ask() => _open.fetch(
        options, body == null ? null : Stream.fromIterable(body), cancelFuture);

    final used = _open;
    final since = Stopwatch()..start();
    try {
      return await ask();
    } on IOException {
      // Dio's own exceptions (no connection could be made, a timeout) are not
      // among these: only a connection that was there and broke.
      if (cancelled || since.elapsed > _saysSoWithin) rethrow;
      // The others are as old as this one.
      if (identical(used, _open)) renew();
      return ask();
    }
  }

  /// Nobody's to close: every client in the app is on them.
  @override
  void close({bool force = false}) {}
}
