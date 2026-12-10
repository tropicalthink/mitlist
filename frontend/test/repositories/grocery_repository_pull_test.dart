import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/repositories/grocery_repository.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

const _groupId = 'group-1';

/// No connection; the test pushes events by hand.
class _FakeSse extends SseService {
  _FakeSse() : super(FakeTokenStore());

  final _events = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => _events.stream;

  @override
  Future<void> connect(String groupId) async {}

  void emit(SseEvent event) => _events.add(event);

  @override
  void dispose() {
    _events.close();
  }
}

/// The server's grocery graph: counts every delta request and answers with
/// the version it had when the request arrived. While [hold] is set, answers
/// wait for it.
class _Server {
  int version = 0;
  int gets = 0;
  final cacheFlags = <Object?>[];
  Completer<void>? hold;

  Dio dio() => Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      gets++;
      cacheFlags.add(options.extra[ResponseCacheInterceptor.noCacheExtra]);
      final answered = version;
      await hold?.future;
      handler.resolve(Response(
        requestOptions: options,
        statusCode: 200,
        data: {'max_version': answered, 'has_more': false},
      ));
    }));
}

SseEvent _graphUpdated(int version) => SseEvent(
      type: 'grocery:graph_updated',
      groupId: _groupId,
      payload: {'group_id': _groupId, 'version': version},
    );

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 200));

void main() {
  late AppDatabase db;
  late _Server server;
  late GroceryRepository repo;
  late _FakeSse sse;

  setUp(() async {
    db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    await db.setGroceryVersion(_groupId, 5);
    server = _Server()..version = 5;
    repo = GroceryRepository(db: db, dio: server.dio());
    sse = _FakeSse();
    repo.attachSse(sse, _groupId);
  });

  tearDown(() async {
    server.hold?.complete();
    repo.detachSse();
    sse.dispose();
    await db.close();
  });

  test('a version this device already holds fetches nothing', () async {
    sse.emit(_graphUpdated(5));
    sse.emit(_graphUpdated(3));
    await _settle();

    expect(server.gets, 0);
  });

  test('a burst of updates starts one request and stores the newest version',
      () async {
    server.version = 10;
    for (var v = 6; v <= 10; v++) {
      sse.emit(_graphUpdated(v));
    }
    await _until(() => server.gets > 0);
    await _settle();

    expect(server.gets, 1);
    expect(await db.getGroceryVersion(_groupId), 10);
    expect(server.cacheFlags, [true], reason: 'a delta is never cached');
  });

  test(
      'updates during a request join it and make one follow-up, '
      'not one request each', () async {
    server
      ..version = 8
      ..hold = Completer<void>();
    sse.emit(_graphUpdated(8));
    await _until(() => server.gets > 0);

    // The household moves on while the first request is out.
    server.version = 12;
    for (var v = 9; v <= 12; v++) {
      sse.emit(_graphUpdated(v));
    }
    await _settle();
    expect(server.gets, 1, reason: 'still one request in flight');

    final held = server.hold!;
    server.hold = null;
    held.complete();
    await _until(() => server.gets > 1);
    await _settle();

    expect(server.gets, 2);
    expect(await db.getGroceryVersion(_groupId), 12);
  });

  test('a direct pull while one runs joins it', () async {
    server
      ..version = 7
      ..hold = Completer<void>();
    final first = repo.pullDelta(_groupId);
    await _until(() => server.gets > 0);
    final second = repo.pullDelta(_groupId, upTo: 7);

    final held = server.hold!;
    server.hold = null;
    held.complete();
    await Future.wait([first, second]);

    expect(server.gets, 1);
    expect(await db.getGroceryVersion(_groupId), 7);
  });
}
