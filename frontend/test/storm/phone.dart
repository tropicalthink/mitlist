// ignore_for_file: implementation_imports, invalid_use_of_internal_member
// (drift's own table of watched queries, which two tabs share by message)
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:drift/drift.dart'
    show
        BatchedStatements,
        DatabaseConnection,
        QueryExecutor,
        QueryExecutorUser,
        QueryInterceptor,
        TableUpdate,
        TransactionExecutor,
        ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:drift/src/runtime/executor/stream_queries.dart'
    show StreamQueryStore;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mitlist/config/api_config.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/home_widgets_provider.dart'
    show widgetBridgeProvider;
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/app_check_service.dart'
    show AppCheckTokenProvider;
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/services/live_follows_network.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/services/sse_connection.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/services/sync_scheduler.dart';
import 'package:mitlist/services/token_refresh_coordinator.dart';
import 'package:mitlist/services/turnstile_provider.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/app_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../services/widgets/fake_widget_bridge.dart';
import '../support/fakes.dart' show FakeTokenStore;
import 'world.dart';

/// What the phones need of the life they are in.
abstract class Surroundings {
  World get world;

  /// How long things take and what the network loses.
  Random get timing;
  void note(String line);
  void wrong(String what);

  /// How often a request left a phone or was over. See [Patience].
  int moves = 0;

  /// Every request of an app, as it leaves the phone: whether it gets
  /// anywhere is the network's to say.
  void leaves(AppRun run, RequestOptions options, List<Uint8List>? body);

  /// Every answer of a server, as it leaves it.
  void heard(AppRun run, RequestOptions options, List<Uint8List>? body,
      int status, Uint8List answer);
}

/// How long is waited for what must come by itself. It is counted from the
/// last request of any phone, not from the start: a slow machine gets the
/// time it takes, and phones that ask for nothing more are not waited for.
class Patience {
  Patience(this._around, this._still) : _seen = _around.moves;
  final Surroundings _around;
  final Duration _still;
  final _whole = Stopwatch()..start();
  final _quiet = Stopwatch()..start();
  int _seen;

  /// Whether nothing moved for that long, or things go round without an end.
  bool get over {
    if (_around.moves != _seen) {
      _seen = _around.moves;
      _quiet.reset();
    }
    return _quiet.elapsed > _still ||
        _whole.elapsed > const Duration(minutes: 5);
  }
}

/// The preferences of one phone. The app's own singleton is one for the whole
/// process, which here holds several phones: what says who is signed in must
/// not be shared.
class PhonePrefs implements SharedPreferences {
  final Map<String, Object> _values = {};

  @override
  Set<String> getKeys() => _values.keys.toSet();
  @override
  Object? get(String key) => _values[key];
  @override
  bool? getBool(String key) => _values[key] as bool?;
  @override
  int? getInt(String key) => _values[key] as int?;
  @override
  double? getDouble(String key) => _values[key] as double?;
  @override
  String? getString(String key) => _values[key] as String?;
  @override
  List<String>? getStringList(String key) =>
      (_values[key] as List?)?.cast<String>().toList();
  @override
  bool containsKey(String key) => _values.containsKey(key);
  Future<bool> _set(String key, Object value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) => _set(key, value);
  @override
  Future<bool> setInt(String key, int value) => _set(key, value);
  @override
  Future<bool> setDouble(String key, double value) => _set(key, value);
  @override
  Future<bool> setString(String key, String value) => _set(key, value);
  @override
  Future<bool> setStringList(String key, List<String> value) =>
      _set(key, List.of(value));
  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    _values.clear();
    return true;
  }

  @override
  Future<bool> commit() async => true;
  @override
  Future<void> reload() async {}
}

/// The preferences as one page of a browser knows them: read once when it
/// loads, and written through. What another tab writes after that, it does
/// not see.
class PagePrefs extends PhonePrefs {
  PagePrefs(this._browser) {
    _values.addAll(_browser._values);
  }
  final PhonePrefs _browser;

  @override
  Future<bool> _set(String key, Object value) {
    _browser._values[key] = value;
    return super._set(key, value);
  }

  @override
  Future<bool> remove(String key) {
    _browser._values.remove(key);
    return super.remove(key);
  }

  @override
  Future<bool> clear() {
    _browser._values.clear();
    return super.clear();
  }
}

/// The phone's own link to a network: wifi, or none.
class Radio implements Connectivity {
  bool up = true;
  final _changes = StreamController<List<ConnectivityResult>>.broadcast();

  List<ConnectivityResult> get _now =>
      [up ? ConnectivityResult.wifi : ConnectivityResult.none];

  void set(bool on) {
    if (up == on) return;
    up = on;
    _changes.add(_now);
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => _now;
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _changes.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoProof implements AppCheckTokenProvider, TurnstileTokenProvider {
  const _NoProof();
  @override
  Future<String?> getToken() async => null;
}

/// A phone, or a browser: its database, keychain and preferences outlive
/// the app's runs on it.
class Phone {
  Phone(this.around, this.number, {this.web = false, this.node = 0});

  final Surroundings around;
  final int number;

  /// A browser: nothing is held back, and a second tab may be open on the
  /// same database.
  final bool web;

  /// The server its requests mostly reach.
  final int node;

  final sqlite.Database raw = sqlite.sqlite3.openInMemory();
  final FakeTokenStore tokens = FakeTokenStore();
  final PhonePrefs prefs = PhonePrefs();
  final Radio radio = Radio();

  /// The server answers this phone (the wifi may be up and lead nowhere).
  bool reaches = true;

  /// How often an answer to a change is lost after the server took it, and
  /// a request before it got there.
  double losesAnswers = 0;
  double losesRequests = 0;

  /// The most milliseconds a request, and its answer, each take.
  int latency = 3;

  /// The app is killed while the next so many answers to changes are on
  /// their way back: the server has the change, the app never hears.
  int diesOnAnswer = 0;

  /// The live stream's next reconnect is told its cursor is too old.
  bool cursorExpires = false;

  /// How long a live stream takes to reach the server, in milliseconds.
  int streamTakes = 0;

  /// The app was killed and not opened since.
  bool killed = false;

  bool get online => radio.up && reaches;

  String get name => web ? 'browser $number' : 'phone $number';

  int _runs = 0;
  late AppRun run = AppRun(this, ++_runs);

  /// A second tab of a browser, once opened.
  AppRun? tab;

  /// The app wherever it is open here.
  List<AppRun> get pages => [
        for (final r in [run, tab])
          if (r != null && r.alive) r
      ];

  /// Kills the app wherever it is. An open transaction is rolled back, as
  /// SQLite does with a journal it finds.
  Future<void> kill() async {
    for (final r in [run, tab]) {
      r?._die();
    }
    tab = null;
    // A statement handed over just before runs still.
    await Future<void>.delayed(Duration.zero);
    if (!raw.autocommit) raw.execute('ROLLBACK');
  }

  /// Opens the app again after [kill].
  Future<AppRun> open() async {
    killed = false;
    // It may have died in a transaction, as [kill] has it.
    if (!raw.autocommit) raw.execute('ROLLBACK');
    run = AppRun(this, ++_runs);
    await run.start();
    return run;
  }

  /// Opens the app in a second tab of this browser.
  Future<AppRun> openTab() async {
    final second = tab = AppRun(this, ++_runs, tabOf: run);
    await second.start();
    return second;
  }

  /// One of two tabs is closed, wherever it is: the other goes on. What the
  /// closed one had begun to write is undone by the database's worker, which
  /// notices that the page is gone (lib/storage/web/departed_pages.dart).
  Future<void> closeTab(AppRun gone) async {
    if (identical(gone, run)) run = tab!;
    tab = null;
    gone._die();
    await gone._gate.undo();
  }

  void dispose() {
    for (final r in [run, tab]) {
      r?._die();
    }
    raw.dispose();
  }

  List<Map<String, Object?>> select(String sql) => raw.select(sql);
}

/// One run of the app on a [Phone], from its start until it is killed: its
/// own providers, repositories, API client and live stream over the phone's
/// database, in a zone of its own.
class AppRun {
  AppRun(this.phone, this.number, {AppRun? tabOf}) {
    final guarded = Zone.current.fork(
      specification: ZoneSpecification(
        handleUncaughtError: (self, parent, zone, error, stack) {
          if (!alive) return;
          // dart:io now and then lets the end of a connection attempt that
          // was closed under it (a live stream replaced, about one life in
          // 600) reach the zone instead of the request that made it; the
          // request itself has failed properly by then. Seen, never
          // explained: not a fault of the life, so it is only written down.
          if (error is SocketException &&
              error.message.startsWith('Connection attempt cancelled')) {
            phone.around.note('  $label: a cancelled connection attempt '
                'reached the zone');
            return;
          }
          phone.around.wrong('$label threw, and nothing caught it: '
              '$error\n${_top(stack)}');
        },
      ),
    );
    final prefs = phone.web ? PagePrefs(phone.prefs) : phone.prefs;
    zone = guarded.run(() => AppMemory.fork(preferences: prefs));
    _connection = tabOf?._connection ??
        NativeDatabase.opened(phone.raw, closeUnderlyingOnClose: false);
    db = AppDatabase(DatabaseConnection(_connection.interceptWith(_gate),
        streamQueries: _told));
    app = zone.run(() => ProviderContainer(overrides: [
          appDatabaseProvider.overrideWithValue(db),
          widgetBridgeProvider.overrideWithValue(FakeWidgetBridge()),
          if (phone.web)
            syncSchedulerProvider
                .overrideWith((ref) => SyncScheduler(alwaysLive: true)),
          connectivityServiceProvider.overrideWith((ref) {
            final service = ConnectivityService(
              connectivity: phone.radio,
              reachabilityProbe: () async {
                await _travel();
                return phone.online;
              },
              debounce: const Duration(milliseconds: 20),
              recoveryInterval: const Duration(milliseconds: 400),
              readAgainInterval: const Duration(milliseconds: 300),
              random: Random(number),
            );
            ref.onDispose(service.dispose);
            return service;
          }),
          dioProvider.overrideWith((ref) {
            final dio = createApiClient(
                ref, phone.tokens, _refresher, (real) => _Wire(this, real));
            ref.onDispose(dio.close);
            return dio;
          }),
          sseServiceProvider.overrideWith((ref) {
            final service = SseService(
              phone.tokens,
              _refresher,
              () => ref.read(connectivityServiceProvider).isKnownOffline,
              Random(number),
              (timeout) =>
                  _LiveWire(this, SseConnection(connectTimeout: timeout)),
              (reachable) => ref
                  .read(connectivityServiceProvider)
                  .reportRequestOutcome(reachable: reachable),
            );
            ref.onDispose(service.dispose);
            return service;
          }),
          authServiceProviderAsync.overrideWith((ref) async =>
              AuthService.forTest(ref.read(dioProvider), prefs, phone.tokens,
                  wipeLocalData: localDataWipe(ref),
                  appCheck: const _NoProof(),
                  turnstile: const _NoProof(),
                  endDevicePush: () async {})),
        ]));
  }

  final Phone phone;
  final int number;
  bool alive = true;
  late final Zone zone;
  late final AppDatabase db;
  late final ProviderContainer app;
  late final OutboxCoordinator coordinator;
  late final AuthService auth;

  /// The phone's database as this process holds it; a browser's tabs share
  /// one, in the worker.
  late final QueryExecutor _connection;
  late final _Gate _gate = _Gate(this);
  late final _Told _told = _Told(this);

  /// The live streams this run has open.
  final Set<_LiveWire> _streams = {};

  /// Requests on their way.
  int underWay = 0;

  String get label => '${phone.name} (run $number)';

  static String _top(StackTrace stack) =>
      stack.toString().split('\n').take(8).join('\n');

  late final TokenRefreshCoordinator _refresher = TokenRefreshCoordinator(
    phone.tokens,
    Dio(BaseOptions(
      baseUrl: '${ApiConfig.baseUrl}${ApiConfig.apiPrefix}',
      connectTimeout: ApiConfig.connectTimeout,
      receiveTimeout: ApiConfig.requestTimeout,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ))
      ..httpClientAdapter = _Wire(this, IOHttpClientAdapter()),
  );

  final _died = Completer<void>();

  /// What the app is asked to do, by its person or the life around it:
  /// null when the app was killed before it was done, and when it threw.
  Future<T?> does<T>(String what, Future<T> Function() body,
      {bool mayFail = false}) async {
    if (!alive) return null;
    // An error of the app's does not leave the app's zone by itself: the
    // one waiting here would wait for good, and the error would count as
    // one nobody caught.
    final done = Completer<T?>();
    unawaited(zone.run(() async {
      try {
        final value = await body();
        if (!done.isCompleted) done.complete(value);
      } catch (e, st) {
        if (!done.isCompleted) done.completeError(e, st);
      }
    }));
    final patience = Patience(phone.around, const Duration(seconds: 40));
    final watch = Timer.periodic(const Duration(seconds: 1), (_) {
      if (done.isCompleted || !patience.over) return;
      phone.around.wrong('$label: $what does not end');
      done.complete(null);
    });
    try {
      return await Future.any<T?>([
        done.future,
        _died.future.then((_) => null),
      ]);
    } catch (e, st) {
      if (!alive) return null;
      if (mayFail) {
        phone.around.note('  $label: $what failed: $e');
      } else {
        phone.around.wrong('$label: $what threw $e\n${_top(st)}');
      }
      return null;
    } finally {
      watch.cancel();
    }
  }

  /// A killed app's code goes no further: what it awaits never comes.
  Future<void> whileAlive() =>
      alive ? Future<void>.value() : Completer<void>().future;

  Future<void> _travel() async {
    final most = phone.latency;
    if (most > 0) {
      await Future<void>.delayed(
          Duration(milliseconds: phone.around.timing.nextInt(most + 1)));
    }
    await whileAlive();
  }

  /// Runs [body] as this run of the app.
  T inside<T>(T Function() body) => zone.run(body);

  /// What the app does when it starts: the saved session, the outbox, and
  /// the live stream following the network (app.dart).
  Future<void> start() => inside(() async {
        auth = await app.read(authServiceProviderAsync.future);
        final signedIn = await auth.bootstrapSession();
        app.read(authStateProvider.notifier).state = signedIn;
        coordinator = await app.read(outboxCoordinatorProvider.future);
        LiveFollowsNetwork(app.read(connectivityServiceProvider),
            () => app.read(sseServiceProvider));
      });

  /// The network takes this run's live streams away.
  void cutStreams() {
    for (final stream in _streams.toList()) {
      stream.cut();
    }
  }

  void _die() {
    if (!alive) return;
    alive = false;
    _died.complete();
    cutStreams();
    // The process is gone: its timers with it, and its sockets closed.
    try {
      app.dispose();
    } catch (_) {}
  }
}

/// What one tab writes, the database's worker tells the other tabs, whose
/// watched queries then read again.
class _Told extends StreamQueryStore {
  _Told(this._run) : super(closeStreamsSynchronously: true);
  final AppRun _run;

  @override
  void handleTableUpdates(Set<TableUpdate> updates) {
    super.handleTableUpdates(updates);
    for (final other in _run.phone.pages) {
      if (identical(other, _run)) continue;
      other.zone.scheduleMicrotask(() => other._told._hear(updates));
    }
  }

  void _hear(Set<TableUpdate> updates) => super.handleTableUpdates(updates);
}

/// Holds the statements of a dead run for good.
class _Gate extends QueryInterceptor {
  _Gate(this._run);
  final AppRun _run;

  /// The transactions this run has begun and not ended, the innermost last,
  /// each with its beginning: it may still wait for another tab's to end.
  final Map<TransactionExecutor, Future<bool>> _begun = {};

  /// Undoes what a closed tab had begun to write.
  Future<void> undo() async {
    for (final MapEntry(key: transaction, value: begun)
        in _begun.entries.toList().reversed) {
      await begun;
      await transaction.rollback();
    }
    _begun.clear();
  }

  Future<T> _go<T>(Future<T> Function() statement) async {
    await _run.whileAlive();
    final result = await statement();
    await _run.whileAlive();
    return result;
  }

  @override
  Future<bool> ensureOpen(
      QueryExecutor executor, QueryExecutorUser user) async {
    await _run.whileAlive();
    final opened = executor.ensureOpen(user);
    if (executor is TransactionExecutor) _begun[executor] ??= opened;
    return opened;
  }

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) async {
    await _run.whileAlive();
    _begun.remove(inner)?.ignore();
    await inner.rollback();
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _go(() => executor.runSelect(statement, args));

  @override
  Future<int> runInsert(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _go(() => executor.runInsert(statement, args));

  @override
  Future<int> runUpdate(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _go(() => executor.runUpdate(statement, args));

  @override
  Future<int> runDelete(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _go(() => executor.runDelete(statement, args));

  @override
  Future<void> runCustom(
          QueryExecutor executor, String statement, List<Object?> args) =>
      _go(() => executor.runCustom(statement, args));

  @override
  Future<void> runBatched(
          QueryExecutor executor, BatchedStatements statements) =>
      _go(() => executor.runBatched(statements));

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    await _run.whileAlive();
    _begun.remove(inner)?.ignore();
    await inner.send();
    await _run.whileAlive();
  }
}

/// The network between one run of the app and the servers: the real
/// connections, which can be gone, slow, or lose a request or its answer.
class _Wire implements HttpClientAdapter {
  _Wire(this._run, this._real);
  final AppRun _run;
  final HttpClientAdapter _real;

  @override
  void close({bool force = false}) {}

  Never _gone(RequestOptions options, String why) =>
      throw DioException.connectionError(requestOptions: options, reason: why);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final phone = _run.phone;
    final around = phone.around;
    final random = around.timing;
    final body = await requestStream?.toList();
    await _run.whileAlive();
    around.leaves(_run, options, body);
    if (!phone.online) _gone(options, 'storm: no network');
    final write = options.method != 'GET';
    final what = '${options.method} ${options.uri.path}';
    _run.underWay++;
    around.moves++;
    try {
      await _run._travel();
      if (!phone.online) _gone(options, 'storm: no network');
      if (random.nextDouble() < phone.losesRequests) {
        around.note('  ${_run.label}: $what never got there');
        _gone(options, 'storm: the request was lost');
      }
      // Mostly its own server, now and then the other one.
      final nodes = around.world.nodes;
      final node = random.nextInt(5) == 0 ? phone.node + 1 : phone.node;
      final sent = options.copyWith(
        baseUrl: options.baseUrl
            .replaceFirst(ApiConfig.baseUrl, nodes[node % nodes.length]),
        headers: {
          ...options.headers,
          'X-Forwarded-For': around.world.address(),
        },
      );
      final ResponseBody answer;
      final Uint8List bytes;
      try {
        answer = await _real.fetch(
            sent, body == null ? null : Stream.fromIterable(body), null);
        final all = BytesBuilder(copy: false);
        await answer.stream.forEach(all.add);
        bytes = all.takeBytes();
      } on DioException catch (e) {
        throw e.copyWith(requestOptions: options);
      }
      around.heard(_run, options, body, answer.statusCode, bytes);
      await _run._travel();
      if (write && phone.diesOnAnswer > 0 && answer.statusCode < 400) {
        phone.diesOnAnswer--;
        around.note('  ${_run.label} is killed before it hears of $what');
        if (phone.pages.length > 1) {
          await phone.closeTab(_run);
        } else {
          _run._die();
          phone.killed = true;
        }
      }
      await _run.whileAlive();
      if (!phone.online) _gone(options, 'storm: no network for the answer');
      if (write && random.nextDouble() < phone.losesAnswers) {
        around.note('  ${_run.label}: the answer to $what was lost');
        _gone(options, 'storm: the answer was lost');
      }
      return ResponseBody.fromBytes(
        bytes,
        answer.statusCode,
        headers: answer.headers,
        statusMessage: answer.statusMessage,
        isRedirect: answer.isRedirect,
      );
    } finally {
      _run.underWay--;
      around.moves++;
    }
  }
}

/// The same network for the live stream.
class _LiveWire implements SseConnection {
  _LiveWire(this._run, this._real);
  final AppRun _run;
  final SseConnection _real;
  final _out = StreamController<List<int>>();
  StreamSubscription<List<int>>? _in;
  bool _cut = false;

  @override
  bool get cursorMayBeRefusedUnread => false;

  @override
  Future<SseAnswer> open(Uri uri, Map<String, String> headers) async {
    final phone = _run.phone;
    await _run.whileAlive();
    if (!phone.online) throw const SocketException('storm: no network');
    await _run._travel();
    if (phone.cursorExpires && headers.containsKey('Last-Event-ID')) {
      phone.cursorExpires = false;
      phone.around.note('  ${_run.label}: the live stream cannot be replayed');
      return const SseAnswer(
          status: 409,
          mime: 'application/json',
          retryAfter: null,
          body: Stream.empty());
    }
    if (phone.streamTakes > 0) {
      await Future<void>.delayed(Duration(milliseconds: phone.streamTakes));
      await _run.whileAlive();
    }
    final node = Uri.parse(
        phone.around.world.nodes[phone.node % phone.around.world.nodes.length]);
    final answer = await _real.open(
        uri.replace(host: node.host, port: node.port),
        {...headers, 'X-Forwarded-For': phone.around.world.address()});
    await _run.whileAlive();
    if (_cut || !phone.online) {
      _real.close();
      throw const SocketException('storm: no network');
    }
    _run._streams.add(this);
    _in = answer.body.listen(
      (chunk) {
        if (!_cut && _run.alive) _out.add(chunk);
      },
      onError: (Object e, StackTrace st) {
        if (!_out.isClosed) _out.addError(e, st);
      },
      onDone: close,
    );
    return SseAnswer(
        status: answer.status,
        mime: answer.mime,
        retryAfter: answer.retryAfter,
        body: _out.stream);
  }

  /// The connection breaks under the stream.
  void cut() {
    if (_cut) return;
    _cut = true;
    if (!_out.isClosed) {
      _out.addError(const SocketException('storm: the stream was cut'));
    }
    close();
  }

  @override
  void close() {
    _cut = true;
    _run._streams.remove(this);
    unawaited(_in?.cancel());
    _real.close();
    if (!_out.isClosed) unawaited(_out.close());
  }
}
