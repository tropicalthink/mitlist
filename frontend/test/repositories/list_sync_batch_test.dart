import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

const _groupId = 'group-1';
const _listId = 'list-1';
const _stamp = '2026-01-01T00:00:00Z';

/// The list API as the app sees it over HTTP: item creates and edits, the
/// item listing, and (unless [batchRoute] is off, as on an older server)
/// `POST /lists/ops`, which runs each op as its own request would.
class _Server implements HttpClientAdapter {
  _Server({this.batchRoute = true});

  bool batchRoute;
  final List<RequestOptions> requests = [];
  final Map<String, Map<String, dynamic>> items = {};
  int _ids = 0;

  int count(String method, String pathSuffix) => requests
      .where((r) => r.method == method && r.uri.path.endsWith(pathSuffix))
      .length;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final path = options.uri.path.replaceFirst('/api/v1', '');
    if (path == '/lists/ops') {
      if (!batchRoute) return _json(405, {'error': 'method_not_allowed'});
      final ops = ((options.data as Map)['ops'] as List).cast<Map>();
      return _json(200, {
        'results': [
          for (final op in ops)
            _result(_route(op['method'] as String, op['path'] as String,
                op['body'] as Map?)),
        ],
      });
    }
    final answer = _route(options.method, path, options.data as Map?);
    return _json(answer.status, answer.body);
  }

  Map<String, dynamic> _result(({int status, Object? body}) answer) =>
      {'status': answer.status, if (answer.body != null) 'body': answer.body};

  ({int status, Object? body}) _route(String method, String path, Map? body) {
    final seg = path.split('/');
    if (method == 'GET' && seg.length == 4 && seg[3] == 'items') {
      return (
        status: 200,
        body: [
          for (final item in items.values)
            if (item['list_id'] == seg[2]) item
        ],
      );
    }
    if (method == 'POST' && seg.length == 4 && seg[3] == 'items') {
      final id = 'srv-${++_ids}';
      final item = <String, dynamic>{
        'id': id,
        'list_id': seg[2],
        'name': body!['name'],
        'quantity': body['quantity'],
        'unit': body['unit'] ?? '',
        'checked': false,
        'position': 100 + _ids,
        'created_at': _stamp,
        'updated_at': _stamp,
      };
      items[id] = item;
      return (status: 201, body: item);
    }
    if (method == 'PATCH' && seg.length == 5) {
      final item = items[seg[4]];
      if (item == null) return (status: 404, body: {'error': 'not_found'});
      if (body!['checked'] != null) item['checked'] = body['checked'];
      return (status: 200, body: item);
    }
    return (status: 404, body: {'error': 'not_found'});
  }

  ResponseBody _json(int status, Object? body) => ResponseBody.fromString(
        body == null ? '' : jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

class _Fixture {
  _Fixture(this.server, this.db, this.repo, this.container);
  final _Server server;
  final AppDatabase db;
  final ListRepository repo;
  final ProviderContainer container;

  Future<void> dispose() async {
    container.dispose();
    await db.close();
  }
}

/// A list of [existing] items, on the server and cached here.
Future<_Fixture> _open(_Server server, {int existing = 12}) async {
  final db = AppDatabase(DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
    ..httpClientAdapter = server;
  final container =
      ProviderContainer(overrides: [dioProvider.overrideWithValue(dio)]);
  final remote = await container.read(listServiceProviderAsync.future);
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const Value(_listId),
      groupId: const Value(_groupId),
      name: const Value('Groceries'),
      type: const Value('shopping'),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ),
  ]);
  final rows = <ListItemsTableCompanion>[];
  for (var i = 0; i < existing; i++) {
    final id = 'old-$i';
    server.items[id] = {
      'id': id,
      'list_id': _listId,
      'name': 'thing $i',
      'quantity': 1,
      'unit': '',
      'checked': false,
      'position': i,
      'created_at': _stamp,
      'updated_at': _stamp,
    };
    rows.add(ListItemsTableCompanion(
      id: Value(id),
      listId: const Value(_listId),
      name: Value('thing $i'),
      quantity: const Value(1.0),
      unit: const Value(''),
      checked: const Value(false),
      position: Value(i),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ));
  }
  await db.upsertListItemsRows(rows);
  final repo = ListRepository(db: db, remote: remote, autoSync: false);
  return _Fixture(server, db, repo, container);
}

/// What a visit queues: [adds] new items, ticks of [ticks] existing ones, and
/// a tick of the first item it added.
Future<void> _visit(ListRepository repo,
    {int adds = 20, int ticks = 10}) async {
  ListItem? first;
  for (var i = 0; i < adds; i++) {
    final item = await repo.createItemOfflineFirst(
        _listId, CreateListItemRequest(name: 'new $i'));
    first ??= item;
  }
  for (var i = 0; i < ticks; i++) {
    await repo.updateItemOfflineFirst(
        _listId, 'old-$i', const UpdateListItemRequest(checked: true));
  }
  await repo.updateItemOfflineFirst(
      _listId, first!.id, const UpdateListItemRequest(checked: true));
}

void main() {
  test('a visit\'s changes reach the server in one request per drain pass',
      () async {
    final f = await _open(_Server());
    await _visit(f.repo);

    await f.repo.drainOutboxOnce();

    // 31 ops: a pass takes 25, and the tick of an item added in the same
    // request waits for that request's answer.
    expect(f.server.requests, hasLength(lessThanOrEqualTo(3)));
    expect(f.server.items.values.where((i) => i['name'].startsWith('new ')),
        hasLength(20));
    expect(f.server.items.values.where((i) => i['checked'] == true),
        hasLength(11));
    final local = await f.repo.getItemsByListOnce(_listId);
    expect(local.where((i) => i.name.startsWith('new ')).map((i) => i.id),
        everyElement(startsWith('srv-')));
    expect(local.where((i) => i.checked), hasLength(11));
    expect(await f.db.select(f.db.outboxOps).get(), isEmpty);
    await f.dispose();
  });

  test('an older server without the batch route gets one request per change',
      () async {
    final f = await _open(_Server(batchRoute: false));
    await _visit(f.repo, adds: 3, ticks: 2);

    await f.repo.drainOutboxOnce();
    await _visit(f.repo, adds: 2, ticks: 2);
    await f.repo.drainOutboxOnce();

    expect(f.server.count('POST', '/lists/ops'), 1,
        reason: 'asked once, then remembered');
    expect(f.server.count('POST', '/items'), 5);
    expect(f.server.count('PATCH', ''), 2 + 1 + 2 + 1);
    expect(await f.db.select(f.db.outboxOps).get(), isEmpty);
    await f.dispose();
  });

  test('the echo of this app\'s own change is not refetched; a housemate\'s is',
      () async {
    final f = await _open(_Server());
    final added = await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'oat milk'));
    await f.repo.drainOutboxOnce();
    final write = f.server.requests.last;
    final sentAs = write.headers.entries
        .where((e) => e.key.toLowerCase() == 'x-mitlist-client-id')
        .map((e) => e.value as String?)
        .firstOrNull;
    final serverId = f.repo.resolveItemId(added.id);
    final events = StreamController<SseEvent>.broadcast();
    f.repo.listenSseForTest(events.stream, _groupId);
    f.server.requests.clear();

    // The server tags the events of a write with the app run that sent it.
    events.add(SseEvent(type: 'list:item_created', groupId: _groupId, payload: {
      'list_id': _listId,
      'item_id': serverId,
      'client_id': sentAs
    }));
    await Future<void>.delayed(Duration.zero);
    await f.repo.flushPendingSseRefreshes();
    expect(f.server.count('GET', '/items'), 0);

    events.add(SseEvent(type: 'list:item_updated', groupId: _groupId, payload: {
      'list_id': _listId,
      'item_id': serverId,
      'client_id': 'a-housemates-phone',
    }));
    await Future<void>.delayed(Duration.zero);
    await f.repo.flushPendingSseRefreshes();
    expect(f.server.count('GET', '/items'), 1);
    await events.close();
    await f.dispose();
  });
}
