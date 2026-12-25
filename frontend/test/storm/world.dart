import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The real server the storm is lived against: two API processes on one
/// Postgres, kept open by backend/internal/storm (TestServe), with a clock
/// that can be moved and jobs that run when told.
///
/// APP_STORM_WORLD names the file of a world that already stands (see
/// TestServe); without it one is started here, which needs Go and
/// TEST_DATABASE_URL, and ended with the test. APP_STORM_OLD_WORLD names one
/// that stands on an older release (STORM_OLD).
class World {
  World._(this.nodes, this.control, this._process, this._file);

  final List<String> nodes;
  final String control;
  final Process? _process;
  final File? _file;
  final HttpClient _http = HttpClient()..maxConnectionsPerHost = 64;

  /// The release a self-host may still run, and the newest app meets there.
  static const oldRelease = 'v1.0.5';

  /// [old]: a world on the server of [oldRelease], until [upgrade].
  static Future<World> open({bool old = false}) async {
    final env = Platform.environment;
    final standing = env[old ? 'APP_STORM_OLD_WORLD' : 'APP_STORM_WORLD'];
    if (standing != null && standing.isNotEmpty) {
      return _read(File(standing), null, null);
    }
    final database = env['TEST_DATABASE_URL'];
    if (database == null || database.isEmpty) {
      throw StateError('TEST_DATABASE_URL is not set: the storm needs a '
          'Postgres whose user may create databases');
    }
    final dir = await Directory.systemTemp.createTemp('mitlist-app-storm-');
    final file = File('${dir.path}/world.json');
    final process = await Process.start(
      'go',
      [
        'test', './internal/storm', '-run', r'TestServe$', '-count=1', //
        '-timeout', '0',
      ],
      workingDirectory: env['APP_STORM_BACKEND'] ?? '../backend',
      environment: {
        'MITLIST_STORM': '1',
        if (old) 'STORM_OLD': oldRelease,
        'STORM_SERVE': file.path,
        'STORM_SERVE_PARENT': '$pid',
      },
    );
    final said = StringBuffer();
    process.stdout.transform(utf8.decoder).listen(said.write);
    process.stderr.transform(utf8.decoder).listen(said.write);
    var ended = false;
    unawaited(process.exitCode.then((_) => ended = true));
    // The first start builds the server.
    final until = DateTime.now().add(const Duration(minutes: 15));
    while (!file.existsSync()) {
      if (ended || DateTime.now().isAfter(until)) {
        process.kill();
        throw StateError('the world did not start:\n$said');
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return _read(file, process, file);
  }

  static World _read(File file, Process? process, File? own) {
    final info = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    return World._((info['nodes'] as List).cast<String>(),
        info['control'] as String, process, own);
  }

  Future<void> close() async {
    _http.close(force: true);
    final process = _process;
    if (process == null) return;
    try {
      await _tell('/stop');
    } catch (_) {
      _file?.deleteSync();
    }
    await process.exitCode.timeout(const Duration(seconds: 30), onTimeout: () {
      process.kill();
      return -1;
    });
    try {
      // The server took its file away as it ended.
      _file?.parent.deleteSync();
    } catch (_) {}
  }

  int _asked = 0;

  /// An address of its own for each request, as the server's limits count
  /// by address and here everybody comes from this machine.
  String address() {
    final n = ++_asked;
    return '10.${n >> 16 & 255}.${n >> 8 & 255}.${n & 255}';
  }

  /// One request past the app, as [token]'s person.
  Future<Answer> ask(
    String method,
    String path, {
    int node = 0,
    String? token,
    Object? body,
    String? key,
  }) async {
    final request = await _http.openUrl(
        method, Uri.parse('${nodes[node % nodes.length]}/api/v1$path'));
    request.headers.contentType = ContentType.json;
    request.headers.set('X-Forwarded-For', address());
    if (key != null) request.headers.set('Idempotency-Key', key);
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    if (body != null) request.add(utf8.encode(jsonEncode(body)));
    final answer = await request.close();
    final text = await utf8.decodeStream(answer);
    Object? json;
    try {
      json = text.isEmpty ? null : jsonDecode(text);
    } catch (_) {
      json = text;
    }
    return Answer(answer.statusCode, json);
  }

  Future<String> _tell(String path) async {
    final request = await _http.getUrl(Uri.parse('$control$path'));
    final answer = await request.close();
    final text = await utf8.decodeStream(answer);
    if (answer.statusCode != 200) {
      throw StateError('$path: ${answer.statusCode} $text');
    }
    return text;
  }

  /// What is in the database, past the API.
  Future<List<Map<String, dynamic>>> rows(String sql) async =>
      (jsonDecode(await _tell('/rows?sql=${Uri.encodeQueryComponent(sql)}'))
              as List)
          .cast<Map<String, dynamic>>();

  /// Changes the database past the API: time that passes for one person
  /// alone.
  Future<void> exec(String sql) =>
      _tell('/exec?sql=${Uri.encodeQueryComponent(sql)}');

  /// Moves the clock of the database and both servers.
  Future<void> clock(DateTime at) => _tell(
      '/clock?at=${Uri.encodeQueryComponent(at.toUtc().toIso8601String())}');

  /// Runs a job now, on one of the servers.
  Future<void> job(String name, {int node = 0}) =>
      _tell('/job?node=$node&name=$name');

  /// The older servers end, and this checkout's stand in their place, on the
  /// same database.
  Future<void> upgrade() => _tell('/upgrade');

  /// Everything begins again: an empty database, on the older servers.
  Future<void> renew() => _tell('/renew');

  /// What the servers logged since this was last asked.
  Future<String> logs() => _tell('/logs');
}

class Answer {
  const Answer(this.status, this.body);
  final int status;
  final Object? body;

  bool get ok => status >= 200 && status < 300;
  Map<String, dynamic> get map => (body as Map).cast<String, dynamic>();

  /// The rows of a list answer, whatever it wraps them in.
  List<Map<String, dynamic>> get rows {
    final b = body;
    final list = b is List
        ? b
        : b is Map
            ? (b.values.firstWhere((v) => v is List, orElse: () => const [])
                as List)
            : const [];
    return list.cast<Map<String, dynamic>>();
  }

  @override
  String toString() {
    final text = jsonEncode(body);
    return '$status ${text.length > 300 ? '${text.substring(0, 300)}…' : text}';
  }
}
