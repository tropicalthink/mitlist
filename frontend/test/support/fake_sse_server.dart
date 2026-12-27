import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What the network between the app and the event stream does to a connect.
enum SseLink {
  /// The server answers and streams.
  up,

  /// No route: every connect fails at once (airplane mode, no signal).
  down,

  /// Connects never answer: the request is sent and nothing comes back.
  hang,

  /// A captive portal answers in the server's place with its login page:
  /// 200, text/html, then the connection closes.
  captivePortal,
}

/// One connect attempt the app made, with the headers it sent.
class FakeSseRequest {
  FakeSseRequest(this.uri);
  final Uri uri;
  final Map<String, String> headers = {};

  String? get lastEventId => headers['last-event-id'];
  String? get authorization => headers['authorization'];
}

/// A fake of the backend's event stream (`GET /api/v1/events`,
/// backend/internal/api/handlers/sse.go) behind a scripted network, served
/// to `dart:io` through [HttpOverrides] so the app's real [HttpClient] code
/// runs against it. Pure Dart, so a widget test's fake clock drives it:
/// keep-alives, the app's timeouts and backoff all run on fake time.
///
/// Like the server it keeps an event log with increasing ids, replays what a
/// reconnect missed from `Last-Event-ID`, answers 409 with
/// `X-SSE-Cursor-Reset` for a cursor older than [cursorFloor] and sends a
/// `: keep-alive` comment every [keepAlive]. [sendsHeadId] is the server
/// that tells a fresh stream where the log stands (an `id:` frame after the
/// replay); without it a stream has no cursor until its first event.
class FakeSseServer extends HttpOverrides {
  FakeSseServer({
    this.sendsHeadId = true,
    this.keepAlive = const Duration(seconds: 25),
  });

  final bool sendsHeadId;
  final Duration keepAlive;

  /// What the next connects meet.
  SseLink link = SseLink.up;

  /// How long a connect that reaches the server waits for its answer.
  Duration answersAfter = Duration.zero;

  /// When set, connects that reach the server get this answer instead of a
  /// stream (429 with Retry-After, a proxy's 502).
  ({int status, Map<String, String> headers, String body})? refuseWith;

  /// One-off answers for the next connects that reach the server, first
  /// one first (a 401 the app should refresh its token for).
  final List<({int status, Map<String, String> headers, String body})>
      nextAnswers = [];

  /// How many events before the cursor a replay starts, as the server's does
  /// (its measure is a few seconds): the cursor may have passed one.
  int replaysBefore = 0;

  /// Cursors below this have left the server's replay window.
  int cursorFloor = 0;

  /// Every connect attempt, in order.
  final List<FakeSseRequest> requests = [];

  final List<({int id, String groupId, String data})> _log = [];
  final List<_FakeStream> _streams = [];
  var _nextId = 1;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeHttpClient(this);

  /// Streams open from the server's side and still delivering.
  int get liveStreams => _streams.where((s) => !s.closed && !s.dead).length;

  /// A housemate's change: logged under the next id and sent down every
  /// live stream of [groupId]. One that is [overtaken] has not reached any
  /// stream when the next one does (the other server wrote it).
  void publish(String type, String groupId,
      [Map<String, dynamic> payload = const {}, bool overtaken = false]) {
    final id = _nextId++;
    final data = jsonEncode({
      'id': '$id',
      'version': 1,
      'type': type,
      'group_id': groupId,
      'payload': payload,
    });
    _log.add((id: id, groupId: groupId, data: data));
    if (overtaken) return;
    for (final stream in [..._streams]) {
      if (stream.groupId == groupId) stream.send('id: $id\ndata: $data\n\n');
    }
  }

  /// A transient event (presence): no id, not logged, never replayed.
  void publishTransient(String type, String groupId,
      [Map<String, dynamic> payload = const {}]) {
    final data =
        jsonEncode({'type': type, 'group_id': groupId, 'payload': payload});
    for (final stream in [..._streams]) {
      if (stream.groupId == groupId) stream.send('data: $data\n\n');
    }
  }

  /// The phone moved from wifi to mobile (or the NAT forgot it): every open
  /// connection is now half-open. Nothing reaches it again and nothing
  /// tells the app; new connects work.
  void strandOpenStreams() {
    for (final stream in _streams) {
      stream.dead = true;
    }
  }

  /// Ends every open stream from the server's side (a deploy, a proxy
  /// timeout).
  void endOpenStreams() {
    for (final stream in [..._streams]) {
      stream.end();
    }
  }

  /// Stops keep-alive timers and ends streams, so a test leaves no timer.
  void shutDown() {
    link = SseLink.down;
    endOpenStreams();
  }

  Future<HttpClientResponse> _answer(
      FakeSseRequest request, _FakeHttpClient client) async {
    final refusal =
        nextAnswers.isNotEmpty ? nextAnswers.removeAt(0) : refuseWith;
    if (refusal != null) {
      return _FakeResponse.closed(
          refusal.status, refusal.headers, refusal.body);
    }
    if (link == SseLink.captivePortal) {
      return _FakeResponse.closed(200, {'content-type': 'text/html'},
          '<html><body>Log in to the free wifi</body></html>');
    }
    final groupId = request.uri.queryParameters['group_id'] ?? '';
    final cursorText = request.lastEventId;
    final cursor = cursorText == null ? null : int.tryParse(cursorText);
    if (cursorText != null && (cursor == null || cursor < 0)) {
      return _FakeResponse.closed(
          400, {'content-type': 'application/json'}, '{"error":"invalid"}');
    }
    if (cursor != null && cursor > 0 && cursor < cursorFloor) {
      return _FakeResponse.closed(
          409,
          {
            'content-type': 'application/json',
            'x-sse-cursor-reset': 'true',
          },
          '{"error":"cursor_expired","reset_required":true}');
    }
    final stream = _FakeStream(this, groupId);
    _streams.add(stream);
    client._streams.add(stream);
    stream.send(': ping\n\n');
    if (cursor != null) {
      for (final e in _log) {
        if (e.groupId == groupId && e.id > cursor - replaysBefore) {
          stream.send('id: ${e.id}\ndata: ${e.data}\n\n');
        }
      }
    }
    if (sendsHeadId) stream.send('id: ${_nextId - 1}\n\n');
    return _FakeResponse(200, {'content-type': 'text/event-stream'}, stream);
  }
}

class _FakeStream {
  _FakeStream(this.server, this.groupId) {
    _keepAlive =
        Timer.periodic(server.keepAlive, (_) => send(': keep-alive\n\n'));
  }

  final FakeSseServer server;
  final String groupId;
  final controller = StreamController<List<int>>();
  late final Timer _keepAlive;
  bool closed = false;
  bool dead = false;

  void send(String frame) {
    if (closed || dead) return;
    controller.add(utf8.encode(frame));
  }

  /// The server ends the response.
  void end() {
    if (closed) return;
    closed = true;
    _keepAlive.cancel();
    server._streams.remove(this);
    unawaited(controller.close());
  }

  /// The app closed the connection under the response.
  void abort() {
    if (closed) return;
    closed = true;
    _keepAlive.cancel();
    server._streams.remove(this);
    controller.addError(const HttpException('Connection closed by client'));
    unawaited(controller.close());
  }
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this.server);

  final FakeSseServer server;
  final List<_FakeStream> _streams = [];
  final List<Completer<HttpClientResponse>> _hanging = [];
  bool _closed = false;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final request = FakeSseRequest(url);
    server.requests.add(request);
    if (_closed) throw const HttpException('client closed');
    if (server.link == SseLink.down) {
      throw const SocketException('No route to host');
    }
    return _FakeRequest(this, request);
  }

  @override
  void close({bool force = false}) {
    _closed = true;
    for (final stream in [..._streams]) {
      stream.abort();
    }
    for (final pending in _hanging) {
      if (!pending.isCompleted) {
        pending.completeError(const HttpException('Connection closed'));
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      'FakeSseServer HttpClient: ${invocation.memberName}');
}

class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this.client, this.request)
      : headers = _FakeHeaders(request.headers);

  final _FakeHttpClient client;
  final FakeSseRequest request;

  @override
  final HttpHeaders headers;

  @override
  Future<HttpClientResponse> close() {
    if (client.server.link == SseLink.hang) {
      final pending = Completer<HttpClientResponse>();
      client._hanging.add(pending);
      return pending.future;
    }
    final wait = client.server.answersAfter;
    if (wait > Duration.zero) {
      return Future<void>.delayed(wait)
          .then((_) => client.server._answer(request, client));
    }
    return client.server._answer(request, client);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      'FakeSseServer request: ${invocation.memberName}');
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  _FakeResponse(this.statusCode, Map<String, String> headers, _FakeStream body)
      : headers = _FakeHeaders(headers),
        _body = body.controller.stream;

  _FakeResponse.closed(
      this.statusCode, Map<String, String> headers, String body)
      : headers = _FakeHeaders(headers),
        _body = Stream.value(utf8.encode(body));

  final Stream<List<int>> _body;

  @override
  final int statusCode;

  @override
  final HttpHeaders headers;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _body.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      'FakeSseServer response: ${invocation.memberName}');
}

class _FakeHeaders implements HttpHeaders {
  _FakeHeaders(this._values);

  /// Lower-cased names, one value each: all the event stream needs.
  final Map<String, String> _values;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      _values[name.toLowerCase()] = '$value';

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) =>
      _values[name.toLowerCase()] = '$value';

  @override
  String? value(String name) => _values[name.toLowerCase()];

  @override
  List<String>? operator [](String name) {
    final v = _values[name.toLowerCase()];
    return v == null ? null : [v];
  }

  @override
  ContentType? get contentType {
    final v = _values['content-type'];
    return v == null ? null : ContentType.parse(v);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      'FakeSseServer headers: ${invocation.memberName}');
}
