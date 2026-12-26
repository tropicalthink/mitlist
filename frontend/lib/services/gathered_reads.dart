import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../config/api_config.dart';

/// A body kept from an earlier answer, and the mark the server gave it.
typedef SavedAnswer = ({String etag, String bodyJson});

/// What the app asks at one moment goes to the server in one request (POST
/// /reads, contracts/live), and an answer the device still has comes back as
/// "nothing changed", without its body.
///
/// Opening the app asks a dozen things within a few milliseconds. Each used to
/// be a request of its own, with its own headers, its own look at the session
/// and its whole answer, changed or not.
///
/// Under the interceptors, so nothing above knows: every read keeps its own
/// time limit, errors, saved copy and sign-in retry. A server without the
/// route, and whatever else is not a plain read, is asked as before.
class GatheredReads implements HttpClientAdapter {
  GatheredReads(this._inner, {this.saved, this.unchanged});

  final HttpClientAdapter _inner;

  /// The kept bodies among these cache keys that came with a mark.
  final Future<Map<String, SavedAnswer>> Function(List<String> keys)? saved;

  /// Told which kept bodies are still what the server has.
  final void Function(List<String> keys)? unchanged;

  /// How long the first read waits for others: what one frame starts, starts
  /// within this. Nobody sees it.
  static const window = Duration(milliseconds: 6);

  /// The most reads the server takes at once.
  static const most = 40;

  /// Set on an answer whose kept body stands: there is nothing to keep anew.
  static const unchangedExtra = 'unchanged';

  /// Servers that said they have no such route, for this run of the app.
  final Set<String> _without = {};
  _Gathering? _open;

  static const _path = '/reads';

  static const Symbol _aheadZoneKey = #mitlistReadAhead;

  /// How long what was read ahead stands for the first who asks: the person
  /// opens Money a moment after its answers came in, and nothing changed.
  static const aheadStands = Duration(seconds: 30);

  /// What [ahead] has just read, by cache key.
  static final Map<String, DateTime> _readAhead = {};

  /// Runs [body] for a screen nobody has opened yet. When it is opened soon
  /// after, its own reads of the same are answered with what is kept here,
  /// once, and go to no server.
  static Future<T> ahead<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_aheadZoneKey: true});

  /// Something changed, here or at a housemate's: the server is asked again.
  static void forgetAhead() => _readAhead.clear();

  /// The server's API that [options] asks, when it can go with others.
  static String? _apiOf(RequestOptions options) {
    if (options.method != 'GET' || options.responseType != ResponseType.json) {
      return null;
    }
    if (!options.headers.containsKey(ApiConfig.authorizationHeader)) {
      return null;
    }
    final url = options.uri.toString();
    final at = url.indexOf('${ApiConfig.apiPrefix}/');
    if (at < 0) return null;
    final path = url.substring(at + ApiConfig.apiPrefix.length);
    // Not among what a signed-in reader's app reads together.
    if (path.startsWith('/auth/') && path != '/auth/me') return null;
    return url.substring(0, at + ApiConfig.apiPrefix.length);
  }

  /// What must be the same for two reads to go together: who asks, in which
  /// language.
  static String _asker(String api, RequestOptions options) => [
        api,
        for (final header in options.headers.entries)
          if (!_ofOne.contains(header.key.toLowerCase()))
            '${header.key.toLowerCase()}: ${header.value}',
      ].join('\n');
  static const _ofOne = {'if-none-match', 'content-type', 'content-length'};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final api = _apiOf(options);
    // A read that goes over POST changes nothing; whatever else does may
    // change any answer.
    if (options.method != 'GET') forgetAhead();
    if (api == null || _without.contains(api)) {
      return _inner.fetch(options, requestStream, cancelFuture);
    }
    final asker = _asker(api, options);
    var open = _open;
    if (open == null || open.asker != asker || open.reads.length >= most) {
      open = _open = _Gathering(api, asker);
      final opened = open;
      Timer(window, () {
        if (identical(_open, opened)) _open = null;
        unawaited(_send(opened));
      });
    }
    final read = _Read(options, requestStream, cancelFuture,
        ahead: Zone.current[_aheadZoneKey] == true);
    open.reads.add(read);
    return read.answer.future;
  }

  Future<void> _send(_Gathering gathering) async {
    final reads = [
      for (final read in gathering.reads)
        if (!read.cancelled) read,
    ];
    try {
      final kept = await _keptFor(reads);
      reads.removeWhere((read) => _answeredAhead(read, kept[read.key]));
      if (reads.isEmpty) return;
      if (reads.length == 1 && kept.isEmpty) return await _alone(reads.single);
      await _together(gathering.api, reads, kept);
    } catch (e, st) {
      for (final read in reads) {
        read.fail(e, st);
      }
    }
  }

  /// Answers [read] with [copy] when that was read ahead a moment ago.
  bool _answeredAhead(_Read read, SavedAnswer? copy) {
    if (read.ahead) return false;
    final at = _readAhead.remove(read.key);
    if (at == null || copy == null) return false;
    if (DateTime.now().difference(at) > aheadStands) return false;
    if (read.options.headers['If-None-Match'] case final String mark) {
      if (mark != copy.etag) return false;
      read.complete(ReadBody(null, 304, {
        'etag': [mark],
      }));
      return true;
    }
    read.complete(ReadBody(jsonDecode(copy.bodyJson), 200, {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      'etag': [copy.etag],
    })
      ..extra = {unchangedExtra: true});
    return true;
  }

  Future<Map<String, SavedAnswer>> _keptFor(List<_Read> reads) async {
    final look = saved;
    if (look == null) return const {};
    try {
      return await look([for (final read in reads) read.key]);
    } catch (_) {
      return const {};
    }
  }

  Future<void> _alone(_Read read) async {
    try {
      read.complete(await _inner.fetch(
          read.options, read.requestStream, read.cancelFuture));
    } catch (e, st) {
      read.fail(e, st);
    }
  }

  Future<void> _together(
      String api, List<_Read> reads, Map<String, SavedAnswer> kept) async {
    final first = reads.first.options;
    // One that asks with a mark of its own reads "not modified" itself.
    String? markOf(_Read read) =>
        read.options.headers['If-None-Match'] as String? ??
        kept[read.key]?.etag;
    final asked = {
      'reads': [
        for (final read in reads)
          {
            'path': read.options.uri.toString().substring(api.length),
            if (markOf(read) case final etag?) 'etag': etag,
          },
      ],
    };
    final body = utf8.encode(jsonEncode(asked));
    final limits = [for (final read in reads) read.options.receiveTimeout];
    final options = RequestOptions(
      baseUrl: api,
      path: _path,
      method: 'POST',
      data: asked,
      headers: {
        for (final header in first.headers.entries)
          if (!_ofOne.contains(header.key.toLowerCase()))
            header.key: header.value,
        Headers.contentTypeHeader: Headers.jsonContentType,
        Headers.contentLengthHeader: '${body.length}',
      },
      responseType: ResponseType.json,
      connectTimeout: first.connectTimeout,
      sendTimeout: first.sendTimeout,
      // As patient as the most patient of them; the others give up alone.
      receiveTimeout: limits.contains(null) || limits.contains(Duration.zero)
          ? null
          : limits.reduce((a, b) => a! > b! ? a : b),
      extra: first.extra,
    );
    for (final read in reads) {
      read.startClock();
    }
    final sent = await _inner.fetch(options, Stream.value(body),
        Future.wait([for (final read in reads) read.over]));
    for (final read in reads) {
      read.stopClock();
    }
    final bytes = await _allOf(sent, options);

    if (sent.statusCode == 404 || sent.statusCode == 405) {
      _without.add(api);
      await Future.wait(reads.map(_alone));
      return;
    }
    final answers = sent.statusCode == 200 ? _answersIn(bytes) : null;
    if (sent.statusCode == 200 && answers == null && !_isPage(sent) ||
        answers != null && answers.length != reads.length ||
        sent.statusCode == 400) {
      await Future.wait(reads.map(_alone));
      return;
    }
    if (answers == null) {
      // Refused, or nobody we know: the same for each of them.
      for (final read in reads) {
        read.complete(ResponseBody.fromBytes(bytes, sent.statusCode,
            statusMessage: sent.statusMessage,
            isRedirect: sent.isRedirect,
            headers: sent.headers)
          ..redirects = sent.redirects);
      }
      return;
    }
    final still = <String>[];
    for (var i = 0; i < reads.length; i++) {
      final read = reads[i];
      final answer = answers[i];
      final status = answer['status'] as int;
      final etag = answer['etag'] as String?;
      final retryAfter = answer['retry_after'] as String?;
      final headers = {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        if (etag != null) 'etag': [etag],
        if (retryAfter != null) 'retry-after': [retryAfter],
      };
      final copy = kept[read.key];
      if (read.ahead && etag != null && status < 400) {
        _readAhead[read.key] = DateTime.now();
      }
      if (status == 304 &&
          copy != null &&
          !read.options.headers.containsKey('If-None-Match')) {
        still.add(read.key);
        read.complete(ReadBody(jsonDecode(copy.bodyJson), 200, headers)
          ..extra = {unchangedExtra: true});
      } else if (status >= 400 && !answer.containsKey('body')) {
        // Not one of the routes read together, or no JSON.
        unawaited(_alone(read));
      } else {
        read.complete(ReadBody(answer['body'], status, headers));
      }
    }
    if (still.isNotEmpty) unchanged?.call(still);
  }

  static Future<Uint8List> _allOf(ResponseBody sent, RequestOptions options) {
    final limit = options.receiveTimeout;
    final chunks = limit == null || limit == Duration.zero
        ? sent.stream
        : sent.stream.timeout(limit,
            onTimeout: (sink) => sink
              ..addError(DioException.receiveTimeout(
                  timeout: limit, requestOptions: options))
              ..close());
    return chunks
        .fold(BytesBuilder(copy: false), (all, chunk) => all..add(chunk))
        .then((all) => all.takeBytes());
  }

  static bool _isPage(ResponseBody sent) =>
      sent.headers[Headers.contentTypeHeader]
          ?.any((type) => type.toLowerCase().contains('html')) ??
      false;

  static List<Map<String, dynamic>>? _answersIn(Uint8List bytes) {
    try {
      final answers = (jsonDecode(utf8.decode(bytes)) as Map)['answers'];
      return (answers as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return null;
    }
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

/// An answer that is unpacked already ([ReadBodyTransformer] passes it on).
class ReadBody extends ResponseBody {
  ReadBody(this.data, int statusCode, Map<String, List<String>> headers)
      : super(const Stream.empty(), statusCode, headers: headers);

  final Object? data;
}

/// Dio's own transformer, which leaves alone what came unpacked.
class ReadBodyTransformer implements Transformer {
  ReadBodyTransformer(this._inner);

  final Transformer _inner;

  @override
  Future<String> transformRequest(RequestOptions options) =>
      _inner.transformRequest(options);

  @override
  Future<dynamic> transformResponse(
          RequestOptions options, ResponseBody body) async =>
      body is ReadBody ? body.data : _inner.transformResponse(options, body);
}

class _Gathering {
  _Gathering(this.api, this.asker);

  final String api;
  final String asker;
  final List<_Read> reads = [];
}

class _Read {
  _Read(this.options, this.requestStream, this.cancelFuture,
      {required this.ahead}) {
    unawaited(cancelFuture?.then((_) {
      cancelled = true;
      _finish();
    }));
  }

  final RequestOptions options;
  final Stream<Uint8List>? requestStream;
  final Future<void>? cancelFuture;

  /// For a screen nobody has opened yet ([GatheredReads.ahead]).
  final bool ahead;
  final Completer<ResponseBody> answer = Completer();
  final Completer<void> _over = Completer();
  bool cancelled = false;
  Timer? _clock;

  /// The response cache's key ([ResponseCacheInterceptor.cacheKey]).
  late final String key = 'GET ${options.uri}';

  /// Once nobody waits for this one any more.
  Future<void> get over => _over.future;

  void startClock() {
    final limit = options.receiveTimeout;
    if (limit == null || limit <= Duration.zero) return;
    _clock = Timer(
        limit,
        () => fail(
            DioException.receiveTimeout(
                timeout: limit, requestOptions: options),
            StackTrace.current));
  }

  void stopClock() => _clock?.cancel();

  void complete(ResponseBody body) {
    if (!answer.isCompleted) answer.complete(body);
    _finish();
  }

  void fail(Object error, StackTrace stack) {
    if (!answer.isCompleted) {
      answer.completeError(
          error is DioException
              ? error.copyWith(requestOptions: options)
              : error,
          stack);
    }
    _finish();
  }

  void _finish() {
    stopClock();
    if (!_over.isCompleted) _over.complete();
  }
}
