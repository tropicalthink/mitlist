import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        BatchedStatements,
        DatabaseConnection,
        QueryExecutor,
        QueryExecutorUser,
        QueryInterceptor,
        TransactionExecutor;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/list_service.dart' show listSyncClientId;
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:uuid/data.dart';
import 'package:uuid/rng.dart';
import 'package:uuid/uuid.dart';

import 'sync_server.dart';

/// Randomised timing for the sync code: real repositories over a real
/// database and the real services, against [SyncServer], with local writes,
/// refreshes, drains, live events, a housemate, bad networks, a slow device
/// and app restarts falling between each other in an order drawn from a seed.
///
/// Everything runs on a fake clock, so a seed replays exactly:
///
///     MITLIST_FUZZ_SEEDS=417 flutter test test/offline/never_lost_...
///     MITLIST_FUZZ_SEEDS=1-2000 flutter test test/offline/never_lost_...
///     MITLIST_FUZZ_SEEDS=417x50 flutter test test/offline/never_lost_...
///
/// The last plays one seed in 50 takes: each draws the network, the device's
/// pace and the ids made on it anew (the first take is the seed itself). A
/// failure prints its seed and what happened up to it.
Iterable<int> fuzzSeeds(int committed) {
  final asked = Platform.environment['MITLIST_FUZZ_SEEDS'];
  if (asked == null || asked.isEmpty) {
    return Iterable.generate(committed, (i) => i + 1);
  }
  if (asked.contains('x')) {
    final [seed, takes] = asked.split('x').map(int.parse).toList();
    return Iterable.generate(takes, (take) => seed + take * _take);
  }
  final ends = asked.split('-').map(int.parse).toList();
  return Iterable.generate(ends.last - ends.first + 1, (i) => ends.first + i);
}

/// What a take adds to its seed.
const _take = 1000000;

/// What the network is doing to requests now.
class Weather {
  const Weather({
    this.offline = false,
    this.latency = 40,
    this.lostRequest = 0,
    this.lostReply = 0,
    this.serverError = 0,
  });

  static const good = Weather();

  factory Weather.random(Random random) => switch (random.nextInt(8)) {
        0 || 1 || 2 => const Weather(),
        3 => const Weather(latency: 1500),
        4 => const Weather(offline: true),
        5 => const Weather(latency: 300, lostReply: 0.5),
        6 => const Weather(latency: 300, lostRequest: 0.3, lostReply: 0.2),
        _ => const Weather(latency: 100, serverError: 0.4),
      };

  final bool offline;

  /// The most milliseconds a request, and its answer, each take.
  final int latency;
  final double lostRequest;
  final double lostReply;
  final double serverError;

  @override
  String toString() => offline
      ? 'offline'
      : 'latency $latency, lost requests $lostRequest, '
          'lost replies $lostReply, 500s $serverError';
}

/// One run of the app on [SyncDevice]: from its start until it is killed.
class AppRun {
  AppRun(this.device, this.number) : client = 'client-$number';
  AppRun._tab(AppRun first)
      : device = first.device,
        number = first.number,
        client = '${first.client}-tab' {
    _database = first._database;
  }

  final SyncDevice device;
  final int number;
  final String client;
  bool alive = true;

  /// A killed app's code goes no further: what it awaits never comes.
  Future<void> _whileAlive() =>
      alive ? Future<void>.value() : Completer<void>().future;

  late QueryExecutor _database =
      NativeDatabase.opened(device.raw, closeUnderlyingOnClose: false)
          .interceptWith(_SlowDevice(this));

  late final AppDatabase db = AppDatabase(
      DatabaseConnection(_database, closeStreamsSynchronously: true));

  /// The web app open in a second tab: an app of its own, in memory and
  /// towards the server, over the same database.
  /// ([AppDatabase.tabsShareDatabase] must be on.)
  late final AppRun otherTab = _tab = AppRun._tab(this);
  AppRun? _tab;

  late final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
    ..httpClientAdapter = _Network(this);

  /// The household's live stream, as this run receives it.
  late final StreamController<SseEvent> live = StreamController<SseEvent>();
}

/// A phone: its database file outlives the app's runs.
class SyncDevice {
  SyncDevice(this.scenario);
  final SyncScenario scenario;
  final sqlite.Database raw = sqlite.sqlite3.openInMemory();
  int _runs = 0;
  late AppRun run = AppRun(this, ++_runs);

  /// The most milliseconds a statement waits: over 0 on a busy device.
  int slowness = 0;

  /// Kills the app wherever it is and starts it again. An open transaction
  /// is rolled back, as SQLite does with a journal it finds.
  Future<void> restart() async {
    run.alive = false;
    // A statement handed over just before runs still.
    await Future<void>.delayed(Duration.zero);
    if (!raw.autocommit) raw.execute('ROLLBACK');
    run = AppRun(this, ++_runs);
  }

  List<Map<String, Object?>> select(String sql) => raw.select(sql);
}

/// Delays statements at random, holds those of a dead run for good, and lets
/// the scenario look at every state the database commits.
class _SlowDevice extends QueryInterceptor {
  _SlowDevice(this._run);
  final AppRun _run;

  Future<T> _go<T>(Future<T> Function() statement) async {
    final device = _run.device;
    final random = device.scenario.timing;
    if (random.nextInt(4) == 0) {
      await Future<void>.delayed(
          Duration(milliseconds: random.nextInt(3 + device.slowness)));
    }
    await _run._whileAlive();
    final result = await statement();
    await _run._whileAlive();
    return result;
  }

  /// Written, and not yet looked at (a transaction shows at its end).
  bool _wrote = false;

  Future<T> _write<T>(Future<T> Function() statement) async {
    final result = await _go(statement);
    _wrote = true;
    _look();
    return result;
  }

  void _look() {
    if (!_wrote || !_run.device.raw.autocommit) return;
    _wrote = false;
    _run.device.scenario._committed();
  }

  @override
  Future<bool> ensureOpen(
      QueryExecutor executor, QueryExecutorUser user) async {
    // A transaction begins here.
    await _run._whileAlive();
    return executor.ensureOpen(user);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _go(() => executor.runSelect(statement, args));

  @override
  Future<int> runInsert(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _write(() => executor.runInsert(statement, args));

  @override
  Future<int> runUpdate(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _write(() => executor.runUpdate(statement, args));

  @override
  Future<int> runDelete(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _write(() => executor.runDelete(statement, args));

  @override
  Future<void> runBatched(
          QueryExecutor executor, BatchedStatements statements) =>
      _write(() => executor.runBatched(statements));

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    await _run._whileAlive();
    await inner.send();
    _look();
    await _run._whileAlive();
  }
}

class _Network implements HttpClientAdapter {
  _Network(this._run);
  final AppRun _run;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final scenario = _run.device.scenario;
    final random = scenario.timing;
    Map<String, dynamic>? body;
    if (requestStream != null) {
      final bytes = await requestStream
          .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
      final decoded = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
      body = decoded is Map ? decoded.cast<String, dynamic>() : null;
    }
    Future<void> travel(Weather weather) => Future<void>.delayed(
        Duration(milliseconds: 1 + random.nextInt(weather.latency)));
    Future<Never> silence() async {
      await Future<void>.delayed(const Duration(seconds: 8));
      await _run._whileAlive();
      throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 8), requestOptions: options);
    }

    Future<Never> dropped() async {
      await _run._whileAlive();
      throw DioException.connectionError(
          requestOptions: options, reason: 'no route');
    }

    await _run._whileAlive();
    var weather = scenario.weather;
    if (weather.offline) return dropped();
    await travel(weather);
    if (random.nextDouble() < weather.lostRequest) return silence();
    final uri = options.uri;
    final request = SyncRequest(
      options.method.toUpperCase(),
      uri.path.replaceFirst('/api/v1', ''),
      query: {
        for (final e in uri.queryParametersAll.entries)
          e.key.replaceAll('[]', ''): e.value.join(','),
      },
      body: body,
      key: options.headers['Idempotency-Key'] as String?,
      client: _run.client,
    );
    final reply = random.nextDouble() < weather.serverError
        ? const SyncReply(500, {'error': 'server error'})
        : scenario.signedOut
            ? const SyncReply(401, {'error': 'signed out'})
            : scenario.server.handle(request);
    scenario.note('  server: ${request.method} ${request.path} '
        '${body == null ? '' : jsonEncode(body)} -> ${reply.status}');
    final text = reply.body == null ? '' : jsonEncode(reply.body);
    // The answer comes back through the weather of its own moment.
    weather = scenario.weather;
    await travel(weather);
    if (scenario.weather.offline) return dropped();
    if (random.nextDouble() < weather.lostReply) {
      scenario.note('  answer lost: ${request.method} ${request.path}');
      return silence();
    }
    await _run._whileAlive();
    return ResponseBody.fromString(text, reply.status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      for (final e in reply.headers.entries) e.key: [e.value],
    });
  }
}

/// One seeded run. A test builds the [server], says what must hold at every
/// committed state ([invariant]) and drives [device] from [play].
class SyncScenario {
  SyncScenario(this.seed, this.server) : random = Random(seed % _take);

  final int seed;
  final SyncServer server;

  /// What people do.
  final Random random;

  /// How long things take: its own in a further take (see [fuzzSeeds]).
  late final Random timing = seed < _take ? random : Random(seed);

  /// The ids the app makes. Rows of one moment are ordered by them. Another
  /// [mode] of a seed makes others: the app remembers for good what became of
  /// each.
  late final Uuid uuid = Uuid(
      goptions: GlobalOptions(MathRNG(
          seed: mode.codeUnits.fold<int>(
              seed, (sum, unit) => (sum * 31 + unit) & 0x3fffffff))));
  String mode = '';
  late final SyncDevice device = SyncDevice(this);
  Weather weather = Weather.good;

  /// The server knows this device's session no more.
  bool signedOut = false;

  /// Throws when the database holds something it must never hold. Called at
  /// every commit, so a line that is gone for one frame is caught.
  void Function()? invariant;

  final List<String> _trace = [];
  void note(String line) => _trace.add(line);

  Object? _failure;
  StackTrace? _failureStack;
  void _committed() {
    if (_failure != null) return;
    try {
      invariant?.call();
    } catch (e, st) {
      _failure = e;
      _failureStack = st;
    }
  }

  /// Checks [invariant] now.
  void look() => _committed();

  bool chance(double p) => random.nextDouble() < p;
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  Future<void> wait(int milliseconds) =>
      Future<void>.delayed(Duration(milliseconds: milliseconds));

  /// Sends the server's events to the running app, late, and holds them back
  /// while there is no connection (the stream replays what it missed).
  void deliverEvents() {
    if (server.tells) return _deliverContents();
    server.listeners.add((event) {
      Future<void> deliver() async {
        await wait(5 + timing.nextInt(400));
        while (weather.offline) {
          await wait(500);
        }
        final run = device.run;
        if (run.live.isClosed) return;
        final mine = event.payload['client_id'] == run.client;
        run.live.add(SseEvent(
          type: event.type,
          groupId: SyncServer.groupId,
          payload: {
            ...event.payload,
            // This process has one client id for all its runs.
            if (event.payload.containsKey('client_id'))
              'client_id': mine ? listSyncClientId : event.payload['client_id'],
          },
        ));
      }

      unawaited(deliver());
    });
  }

  /// The same from a server that says what its events are about: that is read
  /// as the event leaves, and some time passes until the app has it. Now and
  /// then the stream breaks and replays, starts over, or says a thing twice;
  /// for some seeds, events overtake each other as well.
  void _deliverContents() {
    final inTurn = chance(0.6);
    // Whether a housemate has the app open: else the app's own changes are
    // told without contents.
    final heardByOthers = chance(0.7);
    Future<void>? before;
    server.listeners.add((event) {
      final run = device.run;
      Future<void> deliver(AppRun run) async {
        await wait(1 + timing.nextInt(60));
        final mine = event.payload['client_id'] == run.client;
        Map<String, dynamic>? contents() =>
            mine && !heardByOthers ? null : event.contents();
        var told = contents();
        await wait(1 + timing.nextInt(340));
        final fate = timing.nextInt(30);
        if (weather.offline || fate == 0) {
          do {
            await wait(500);
          } while (weather.offline);
          // The replay says how things are by then.
          told = contents();
        }
        void say(SseEvent event) {
          if (!run.live.isClosed && run.alive) run.live.add(event);
        }

        if (fate == 1) {
          note('  the live stream starts over');
          say(const SseEvent(
              type: SseEvent.resyncType,
              groupId: SyncServer.groupId,
              payload: {}));
          return;
        }
        final heard = SseEvent(
          type: event.type,
          groupId: SyncServer.groupId,
          order: event.order,
          contents: told,
          payload: {
            ...event.payload,
            // This process has one client id for all its runs.
            if (event.payload.containsKey('client_id'))
              'client_id': mine ? listSyncClientId : event.payload['client_id'],
          },
        );
        note('  live: ${event.order} ${event.type} ${jsonEncode(told)}');
        say(heard);
        if (fate == 2) {
          unawaited(wait(timing.nextInt(2000)).then((_) => say(heard)));
        }
      }

      if (inTurn) {
        before = (before ?? Future.value()).then((_) => deliver(device.run));
      } else {
        unawaited(deliver(run));
      }
      if (run._tab case final tab?) unawaited(deliver(tab));
    });
  }

  /// Runs [body] to its end on the fake clock.
  void play(Future<void> Function() body) {
    fakeAsync((async) {
      var done = false;
      runZonedGuarded(() {
        body().whenComplete(() => done = true);
      }, (e, st) {
        _failure ??= e;
        _failureStack ??= st;
      });
      final limit = async.elapsed + const Duration(hours: 20);
      while (!done && _failure == null) {
        async.elapse(const Duration(milliseconds: 20));
        if (async.elapsed > limit) {
          _failure = TestFailure('the scenario never ended');
        }
      }
      // Nothing of this seed runs into the next one.
      device.run.alive = false;
    });
    device.raw.dispose();
    final failure = _failure;
    if (failure == null) return;
    final from = _trace.length >
            (int.tryParse(Platform.environment["FUZZ_TRACE"] ?? "") ?? 160)
        ? _trace.length -
            (int.tryParse(Platform.environment["FUZZ_TRACE"] ?? "") ?? 160)
        : 0;
    // ignore: avoid_print
    print('--- seed $seed: what happened (last ${_trace.length - from})\n'
        '${_trace.skip(from).join('\n')}\n--- seed $seed: $failure');
    Error.throwWithStackTrace(
        TestFailure('seed $seed: $failure\n'
            'replay: MITLIST_FUZZ_SEEDS=$seed'),
        _failureStack ?? StackTrace.current);
  }
}
