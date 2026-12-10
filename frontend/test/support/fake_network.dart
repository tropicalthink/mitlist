import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the network between the app and the server does to a request.
///
/// Each kind is a bad network a person meets in practice (a supermarket with
/// one bar, a hotel wifi, a proxy in front of a self-hosted server). The fake
/// honours the request's own connect and receive timeouts the way Dio's real
/// adapter does, so a test sees exactly what the app would: an error after
/// the budget, never a request that hangs forever.
sealed class FakeLink {
  const FakeLink();
}

/// The server answers after [latency]. A latency longer than the request's
/// receive timeout ends in a receive timeout, as on a real slow uplink.
final class Healthy extends FakeLink {
  const Healthy({this.latency = Duration.zero});
  final Duration latency;
}

/// No route to the server: DNS fails or the interface is down. Fails at once.
final class NoRoute extends FakeLink {
  const NoRoute();
}

/// Packets vanish: the connect never completes and times out after the
/// request's connect timeout.
final class Blackhole extends FakeLink {
  const Blackhole();
}

/// Connected, then silence: no answer until the request's receive timeout.
/// With [serverApplies] the server did get the request and applied it; only
/// the reply was lost (the case idempotency keys exist for).
final class Hang extends FakeLink {
  const Hang({this.serverApplies = false});
  final bool serverApplies;
}

/// A proxy in front of the server answers instead of it (nginx with the
/// backend down): an HTML error page with [status].
final class ProxyError extends FakeLink {
  const ProxyError([this.status = 502]);
  final int status;
}

/// A captive portal (hotel, train, supermarket wifi) intercepts the request
/// and answers with its own login page: 200 with HTML, or a redirect to it.
final class CaptivePortal extends FakeLink {
  const CaptivePortal({this.redirect = false});
  final bool redirect;
}

/// A link that drops a share of requests ([dropRate], 0..1) as connection
/// errors and delays the rest by [latency]. Seeded, so a test is repeatable.
final class Flaky extends FakeLink {
  Flaky({required this.dropRate, this.latency = Duration.zero, int seed = 58})
      : _random = Random(seed);
  final double dropRate;
  final Duration latency;
  final Random _random;
}

/// One answer from the fake server.
class FakeReply {
  const FakeReply(this.status, [this.body])
      : text = null,
        contentType = Headers.jsonContentType;
  const FakeReply.ok([Object? body]) : this(200, body);

  /// A body sent as it is, not as JSON: a plain-text 404 from the router of
  /// a server that predates a route, a CSV export.
  const FakeReply.text(this.status, String this.text,
      {this.contentType = 'text/plain; charset=utf-8'})
      : body = null;
  final int status;

  /// Encoded as JSON; null sends an empty body.
  final Object? body;

  /// Sent instead of [body] when set.
  final String? text;
  final String contentType;
}

/// A request the fake network saw, whether or not the server got it.
class SeenRequest {
  SeenRequest(
      this.method, this.path, this.headers, this.body, this.reachedServer);
  final String method;
  final String path;
  final Map<String, dynamic> headers;
  final Object? body;
  final bool reachedServer;

  String? get idempotencyKey => headers['Idempotency-Key'] as String?;
}

typedef FakeRoute = FutureOr<FakeReply> Function(RequestOptions request);

/// A scripted network for tests: plug it into a Dio as its
/// [HttpClientAdapter] and switch [link] to change conditions mid-test.
///
/// The server side is [routes], keyed `'METHOD /path'` with the path after
/// the base URL's prefix (query string excluded); a request with no route
/// gets 404. Everything the app sends is recorded in [requests].
class FakeNetwork implements HttpClientAdapter {
  FakeNetwork({Map<String, FakeRoute>? routes, this.link = const Healthy()})
      : routes = routes ?? {};

  final Map<String, FakeRoute> routes;
  FakeLink link;
  final List<SeenRequest> requests = [];

  /// Requests that reached the server (its handler ran).
  Iterable<SeenRequest> get served => requests.where((r) => r.reachedServer);

  static const _captivePage =
      '<!DOCTYPE html><html><head><title>Wi-Fi login</title></head>'
      '<body><form action="/login"><button>Accept and connect</button>'
      '</form></body></html>';

  static String _routeKey(RequestOptions o) {
    var path = o.uri.path;
    final prefix = Uri.tryParse(o.baseUrl)?.path ?? '';
    if (prefix.isNotEmpty && path.startsWith(prefix)) {
      path = path.substring(prefix.length);
    }
    return '${o.method.toUpperCase()} $path';
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final link = this.link;
    Object? body = options.data;
    if (requestStream != null) {
      final bytes = await requestStream
          .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
      final text = utf8.decode(bytes, allowMalformed: true);
      try {
        body = jsonDecode(text);
      } catch (_) {
        body = text;
      }
    }
    void record(bool reached) => requests.add(SeenRequest(options.method,
        _routeKey(options), Map.of(options.headers), body, reached));

    switch (link) {
      case NoRoute():
        record(false);
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'No route to host',
          error: const SocketException('No route to host'),
        );
      case Blackhole():
        record(false);
        await _wait(options.connectTimeout ?? const Duration(seconds: 60),
            options, cancelFuture);
        throw DioException.connectionTimeout(
            requestOptions: options,
            timeout: options.connectTimeout ?? Duration.zero);
      case Hang(:final serverApplies):
        record(serverApplies);
        if (serverApplies) await _serve(options);
        await _wait(options.receiveTimeout ?? const Duration(seconds: 60),
            options, cancelFuture);
        throw DioException.receiveTimeout(
            requestOptions: options,
            timeout: options.receiveTimeout ?? Duration.zero);
      case ProxyError(:final status):
        record(false);
        return ResponseBody.fromString(
          '<html><head><title>$status Bad Gateway</title></head>'
          '<body><center><h1>$status Bad Gateway</h1></center>'
          '<hr><center>nginx</center></body></html>',
          status,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      case CaptivePortal(:final redirect):
        record(false);
        if (redirect) {
          return ResponseBody.fromString('', 302, headers: {
            'location': ['http://portal.example/login'],
          });
        }
        return ResponseBody.fromString(_captivePage, 200, headers: {
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        });
      case Flaky(:final dropRate, :final latency, :final _random):
        if (_random.nextDouble() < dropRate) {
          record(false);
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'Connection reset by peer',
            error: const SocketException('Connection reset by peer'),
          );
        }
        return _answer(options, latency, cancelFuture, record);
      case Healthy(:final latency):
        return _answer(options, latency, cancelFuture, record);
    }
  }

  Future<ResponseBody> _answer(
    RequestOptions options,
    Duration latency,
    Future<void>? cancelFuture,
    void Function(bool) record,
  ) async {
    final budget = options.receiveTimeout;
    if (budget != null && budget > Duration.zero && latency > budget) {
      record(true);
      await _serve(options);
      await _wait(budget, options, cancelFuture);
      throw DioException.receiveTimeout(
          requestOptions: options, timeout: budget);
    }
    if (latency > Duration.zero) await _wait(latency, options, cancelFuture);
    record(true);
    final reply = await _serve(options);
    return ResponseBody.fromString(
      reply.text ?? (reply.body == null ? '' : jsonEncode(reply.body)),
      reply.status,
      headers: {
        Headers.contentTypeHeader: [reply.contentType],
      },
    );
  }

  Future<FakeReply> _serve(RequestOptions options) async {
    final route = routes[_routeKey(options)];
    if (route == null) return const FakeReply(404, {'error': 'not found'});
    return route(options);
  }

  static Future<void> _wait(
      Duration d, RequestOptions options, Future<void>? cancelFuture) async {
    if (cancelFuture == null) return Future<void>.delayed(d);
    var cancelled = false;
    await Future.any([
      Future<void>.delayed(d),
      cancelFuture.then((_) => cancelled = true),
    ]);
    if (cancelled) {
      throw DioException.requestCancelled(
          requestOptions: options, reason: 'cancelled');
    }
  }

  @override
  void close({bool force = false}) {}
}

/// Pumps [tester] in [step]s until [future] completes, and returns its value
/// with the (fake) time that took. For code that waits on timeouts and
/// backoffs, which only fake time can run in a test's budget.
Future<(T, Duration)> pumpUntilDone<T>(
  WidgetTester tester,
  Future<T> future, {
  Duration step = const Duration(milliseconds: 100),
  Duration max = const Duration(minutes: 10),
}) async {
  var done = false;
  T? value;
  Object? error;
  StackTrace? stack;
  unawaited(future.then((v) {
    value = v;
    done = true;
  }, onError: (Object e, StackTrace s) {
    error = e;
    stack = s;
    done = true;
  }));
  var elapsed = Duration.zero;
  while (!done) {
    if (elapsed > max) throw TimeoutException('still running', max);
    await tester.pump(step);
    elapsed += step;
  }
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return (value as T, elapsed);
}

/// Pumps [tester] in [step]s until [finder] finds something, and returns the
/// (fake) time that took, or null when [max] passed first. The before/after
/// number for "how long does this screen leave the person waiting".
Future<Duration?> timeUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration step = const Duration(milliseconds: 100),
  Duration max = const Duration(seconds: 60),
}) async {
  var elapsed = Duration.zero;
  while (elapsed <= max) {
    if (finder.evaluate().isNotEmpty) return elapsed;
    await tester.pump(step);
    elapsed += step;
  }
  return null;
}
