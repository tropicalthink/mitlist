import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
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

  /// Lists a housemate deleted: everything under them answers 404.
  final Set<String> deletedLists = {};

  /// Item names the server refuses to create (400).
  final Set<String> refusedNames = {};

  /// Item names the server is too busy to create once: it answers that op
  /// 503 with Retry-After and, as the real server does, runs nothing after
  /// it in the same batch.
  final Set<String> busyNames = {};

  /// False on a server older than the grocery link on `/items/add`: it
  /// refuses a body that carries one, as v1.0.5 decodes bodies strictly.
  bool addTakesLink = true;
  int refusedAdds = 0;

  /// While set, every request waits for it (a slow network mid-drain).
  Completer<void>? gate;

  /// The idempotency key of each op sent through `POST /lists/ops`.
  final List<String?> batchKeys = [];
  final Map<String, Map<String, dynamic>> items = {};
  int _ids = 0;

  int count(String method, String pathSuffix) => requests
      .where((r) => r.method == method && r.uri.path.endsWith(pathSuffix))
      .length;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    await gate?.future;
    final path = options.uri.path.replaceFirst('/api/v1', '');
    if (path == '/lists/ops') {
      if (!batchRoute) return _json(405, {'error': 'method_not_allowed'});
      final ops = ((options.data as Map)['ops'] as List).cast<Map>();
      batchKeys
          .addAll([for (final op in ops) op['idempotency_key'] as String?]);
      final results = <Map<String, dynamic>>[];
      for (final op in ops) {
        final body = op['body'] as Map?;
        if (op['method'] == 'POST' && busyNames.remove(body?['name'])) {
          results.add({'status': 503, 'retry_after': '5'});
          break;
        }
        results.add(_result(
            _route(op['method'] as String, op['path'] as String, body)));
      }
      return _json(200, {'results': results});
    }
    final answer = _route(options.method, path, options.data as Map?,
        query: options.uri.queryParameters);
    return _json(answer.status, answer.body);
  }

  Map<String, dynamic> _result(({int status, Object? body}) answer) =>
      {'status': answer.status, if (answer.body != null) 'body': answer.body};

  ({int status, Object? body}) _route(String method, String path, Map? body,
      {Map<String, String> query = const {}}) {
    final seg = path.split('/');
    if (seg.length >= 3 && deletedLists.contains(seg[2])) {
      return (status: 404, body: {'error': 'list ${seg[2]} not found'});
    }
    if (method == 'GET' && seg.length == 3) {
      return (
        status: 200,
        body: {
          'id': seg[2],
          'group_id': _groupId,
          'name': 'Groceries',
          'type': 'shopping',
          'created_at': _stamp,
          'updated_at': _stamp,
        },
      );
    }
    if (method == 'GET' && seg.length == 4 && seg[3] == 'items') {
      final all = [
        for (final item in items.values)
          if (item['list_id'] == seg[2]) item
      ];
      final offset = int.tryParse(query['offset'] ?? '') ?? 0;
      final limit = int.tryParse(query['limit'] ?? '') ?? all.length;
      return (status: 200, body: all.skip(offset).take(limit).toList());
    }
    if (method == 'POST' &&
        seg.length == 5 &&
        seg[3] == 'items' &&
        seg[4] == 'clear') {
      final onlyChecked = body?['only_checked'] == true;
      final removed = [
        for (final item in items.values)
          if (item['list_id'] == seg[2] &&
              (!onlyChecked || item['checked'] == true))
            item['id'] as String
      ];
      removed.forEach(items.remove);
      return (
        status: 200,
        body: {'deleted': removed.length, 'deleted_ids': removed}
      );
    }
    if (method == 'POST' &&
        seg.length == 5 &&
        seg[3] == 'items' &&
        seg[4] == 'add') {
      if (!addTakesLink && body!.containsKey('canonical_item_id')) {
        refusedAdds++;
        return (
          status: 400,
          body: {'error': 'validation_error', 'message': 'invalid request body'}
        );
      }
      final name = (body!['name'] as String).toLowerCase();
      final link = body['canonical_item_id'];
      for (final item in items.values) {
        if (item['list_id'] != seg[2] ||
            (item['name'] as String).toLowerCase() != name) {
          continue;
        }
        // As the server does: more of a line ticked off is a fresh need.
        if (item['checked'] == true) {
          item['quantity'] = body['amount'];
          item['checked'] = false;
        } else {
          item['quantity'] =
              (item['quantity'] as num) + (body['amount'] as num);
        }
        item['canonical_item_id'] ??= link;
        return (status: 200, body: item);
      }
      final id = 'srv-${++_ids}';
      final item = <String, dynamic>{
        'id': id,
        'list_id': seg[2],
        'name': body['name'],
        'quantity': body['amount'],
        'unit': body['unit'] ?? '',
        if (link != null) 'canonical_item_id': link,
        'checked': false,
        'position': 100 + _ids,
        'created_at': _stamp,
        'updated_at': _stamp,
      };
      items[id] = item;
      return (status: 200, body: item);
    }
    if (method == 'POST' && seg.length == 4 && seg[3] == 'items') {
      if (refusedNames.contains(body!['name'])) {
        return (status: 400, body: {'error': 'validation_error'});
      }
      final id = 'srv-${++_ids}';
      final item = <String, dynamic>{
        'id': id,
        'list_id': seg[2],
        'name': body['name'],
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
    if (method == 'DELETE' && seg.length == 5 && seg[3] == 'items') {
      if (items.remove(seg[4]) == null) {
        return (status: 404, body: {'error': 'not_found'});
      }
      return (status: 204, body: null);
    }
    if (method == 'POST' && seg.length == 4 && seg[3] == 'reorder') {
      // Ids that are not live items of the list are skipped.
      return (status: 204, body: null);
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

  test('a refresh keeps the items past the first page of a long list',
      () async {
    final f = await _open(_Server(), existing: 600);

    await f.repo.refreshItems(_listId);

    expect(await f.repo.getItemsByListOnce(_listId), hasLength(600));
    await f.dispose();
  });

  test('clearing checked items drops the ones a housemate checked unseen',
      () async {
    final f = await _open(_Server());
    await f.repo.updateItemOfflineFirst(
        _listId, 'old-0', const UpdateListItemRequest(checked: true));
    // Checked on a housemate's phone; this device never heard.
    f.server.items['old-1']!['checked'] = true;

    await f.repo.clearItemsOfflineFirst(_listId, onlyChecked: true);
    await f.repo.drainOutboxOnce();

    final left = (await f.repo.getItemsByListOnce(_listId)).map((i) => i.id);
    expect(left, isNot(contains('old-0')));
    expect(left, isNot(contains('old-1')),
        reason: 'the server cleared it; this device skips its own echo');
    expect(left, hasLength(10));
    await f.dispose();
  });

  test('changes to a list a housemate deleted are dropped, not failed',
      () async {
    final f = await _open(_Server());
    await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'oat milk'));
    await f.repo.updateItemOfflineFirst(
        _listId, 'old-2', const UpdateListItemRequest(checked: true));
    f.server.deletedLists.add(_listId);

    await f.repo.drainOutboxOnce();

    expect(await f.db.select(f.db.outboxOps).get(), isEmpty,
        reason: 'nothing left to retry or to show as failed');
    expect(
        await (f.db.select(f.db.listsTable)..where((t) => t.id.equals(_listId)))
            .get(),
        isEmpty);
    expect(await f.repo.getItemsByListOnce(_listId), isEmpty);
    await f.dispose();
  });

  test('changes to items a housemate removed are dropped, not failed',
      () async {
    final f = await _open(_Server());
    await f.repo.updateItemOfflineFirst(
        _listId, 'old-2', const UpdateListItemRequest(checked: true));
    await f.repo.deleteItemOfflineFirst(_listId, 'old-3');
    await f.repo.updateItemOfflineFirst(
        _listId, 'old-4', const UpdateListItemRequest(checked: true));
    // A housemate deleted the first two, or ticked and cleared them.
    f.server.items
      ..remove('old-2')
      ..remove('old-3');

    await f.repo.drainOutboxOnce();

    expect(await f.db.select(f.db.outboxOps).get(), isEmpty,
        reason: 'nothing left to retry or to show as failed');
    final left = (await f.repo.getItemsByListOnce(_listId)).map((i) => i.id);
    expect(left, isNot(contains('old-2')));
    expect(left, isNot(contains('old-3')));
    expect(f.server.items['old-4']!['checked'], isTrue);
    expect(left, hasLength(10));
    await f.dispose();
  });

  test('a change the server asks to retry later waits, with the ones behind it',
      () async {
    final server = _Server()..busyNames.add('oat milk');
    final f = await _open(server);
    await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'oat milk'));
    await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'bread'));

    await f.repo.drainOutboxOnce();

    expect(await f.db.getFailedOutboxOps(), isEmpty,
        reason: 'the server refused nothing; it asked to be asked later');
    expect(await f.db.select(f.db.outboxOps).get(), hasLength(2));
    expect(server.items.values.map((i) => i['name']), isNot(contains('bread')));

    // After the wait it asked for, both go out.
    await withClock(Clock.fixed(DateTime.now().add(const Duration(minutes: 5))),
        () => f.repo.drainOutboxOnce());

    expect(server.items.values.map((i) => i['name']),
        containsAll(['oat milk', 'bread']));
    expect(await f.db.select(f.db.outboxOps).get(), isEmpty);
    await f.dispose();
  });

  test('a change to an item whose add failed waits with it; the item stays',
      () async {
    final f = await _open(_Server()..refusedNames.add('bad'));
    final item = await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'bad'));
    await f.repo.updateItemOfflineFirst(
        _listId, item.id, const UpdateListItemRequest(checked: true));

    await f.repo.drainOutboxOnce();
    await f.repo.drainOutboxOnce();

    final left = (await f.repo.getItemsByListOnce(_listId)).map((i) => i.id);
    expect(left, contains(item.id), reason: 'Retry on the add still has it');
    expect(f.server.count('PATCH', item.id), 0,
        reason: 'never sent under an id the server does not know');
    // Both wait in the sync sheet, for Retry or Discard; nothing keeps the
    // app draining in the meantime.
    final failed = await f.db.getFailedOutboxOps();
    expect(
        failed.map((op) => op.type), containsAll(['createItem', 'updateItem']));
    expect(await f.db.outboxPendingIds(), isEmpty);
    await f.dispose();
  });

  test('once the failed add goes through on Retry, its waiting changes follow',
      () async {
    final server = _Server()..refusedNames.add('bad');
    final f = await _open(server);
    final item = await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'bad'));
    await f.repo.updateItemOfflineFirst(
        _listId, item.id, const UpdateListItemRequest(checked: true));
    await f.repo.drainOutboxOnce();
    final add = (await f.db.getFailedOutboxOps())
        .firstWhere((op) => op.type == 'createItem');

    // The server takes it now; the person retries just the add.
    server.refusedNames.clear();
    await f.db.resetFailedOutboxOps(id: add.id);
    await f.repo.drainOutboxOnce();
    await f.repo.drainOutboxOnce();

    final made = server.items.values.firstWhere((i) => i['name'] == 'bad');
    expect(made['checked'], isTrue);
    expect(await f.db.getFailedOutboxOps(), isEmpty);
    await f.dispose();
  });

  test('sending a list now waits for a drain already under way', () async {
    final server = _Server();
    final f = await _open(server);
    await f.repo.updateItemOfflineFirst(
        _listId, 'old-1', const UpdateListItemRequest(checked: true));
    server.gate = Completer<void>();
    final earlier = f.repo.drainOutboxOnce();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // Made while that drain is on the wire (a price, before Generate expense).
    await f.repo.updateItemOfflineFirst(
        _listId, 'old-2', const UpdateListItemRequest(checked: true));

    final sending = f.repo.sendListOpsNow(_listId);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    server.gate!.complete();
    server.gate = null;
    await sending;

    expect(server.items['old-2']!['checked'], isTrue,
        reason: 'what the server sums must include it');
    await earlier;
    await f.dispose();
  });

  test('only unsent changes to what the list sums hold up Generate expense',
      () async {
    final f = await _open(_Server());
    expect(await f.repo.unsentSumChanges(_listId), UnsentSumChanges.none);
    // A reminder that failed for good changes no total.
    await f.db.enqueueOutbox(
      id: 'op-reminder',
      type: 'setListReminder',
      payload: {'listId': _listId, 'remindAt': _stamp},
      idempotencyKey: 'op-reminder',
      entityType: 'list',
      entityId: _listId,
    );
    await f.db.markOutboxPermanentFailure('op-reminder', error: 'past');
    expect(await f.repo.unsentSumChanges(_listId), UnsentSumChanges.none);

    // A home screen widget's add still queued.
    await f.db.enqueueOutbox(
      id: 'widget-op-9',
      type: 'widgetRequest',
      payload: {'type': 'list_item.add', 'listId': _listId, 'name': 'milk'},
      idempotencyKey: 'widget-op-9',
      entityType: 'listItem',
      entityId: 'widget-op-9',
    );
    expect(await f.repo.unsentSumChanges(_listId), UnsentSumChanges.queued);

    // A price edit that failed: retrying or discarding it is the way out.
    await f.db.deleteOutboxOp('widget-op-9');
    await f.repo.updateItemOfflineFirst(
        _listId, 'old-1', const UpdateListItemRequest(priceCents: 250));
    final edit = (await f.db.getOutboxOpsByType('updateItem')).single;
    await f.db.markOutboxPermanentFailure(edit.id, error: 'refused');
    expect(await f.repo.unsentSumChanges(_listId), UnsentSumChanges.failed);
    await f.dispose();
  });

  test('a failed add holds up nothing else on the list', () async {
    final f = await _open(_Server()..refusedNames.add('bad'));
    final bad = await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'bad'));
    await f.repo.drainOutboxOnce();
    // Every reorder names it; the server skips ids it does not know.
    for (var i = 0; i < 30; i++) {
      await f.repo.reorderItemsOfflineFirst(_listId, [bad.id, 'old-1']);
    }
    await f.repo.createItemOfflineFirst(
        _listId, const CreateListItemRequest(name: 'milk'));

    await f.repo.drainOutboxOnce();
    await f.repo.drainOutboxOnce();

    expect(f.server.items.values.map((i) => i['name']), contains('milk'));
    expect(await f.db.outboxPendingIds(), isEmpty);
    await f.dispose();
  });

  test('an item a home screen widget added answers to its old id once synced',
      () async {
    final f = await _open(_Server());
    await f.repo.applyExternalAdd(_listId, tempId: 'widget-op-1', name: 'eggs');
    final server = ListItem.fromJson({
      'id': 'srv-eggs',
      'list_id': _listId,
      'name': 'eggs',
      'quantity': 1,
      'unit': '',
      'checked': false,
      'position': 99,
      'created_at': _stamp,
      'updated_at': _stamp,
    });

    await f.repo.applyServerItem(server, tempId: 'widget-op-1');

    // Undo, or an edit begun on the line, still holds the old id.
    expect(f.repo.resolveItemId('widget-op-1'), 'srv-eggs');
    await f.repo.updateItemOfflineFirst(
        _listId, 'widget-op-1', const UpdateListItemRequest(checked: true));
    final eggs = (await f.repo.getItemsByListOnce(_listId))
        .firstWhere((i) => i.id == 'srv-eggs');
    expect(eggs.checked, isTrue);
    await f.dispose();
  });

  test('"keep mine" sends the edit again under a key of its own', () async {
    final f = await _open(_Server());
    await f.db.insertConflict(ConflictsCompanion.insert(
      id: 'conflict-1',
      entityType: 'updateItem',
      entityId: 'old-3',
      localPayloadJson: jsonEncode({
        'listId': _listId,
        'itemId': 'old-3',
        'patch': {'name': 'mine'},
        'expectedUpdatedAt': _stamp,
      }),
      serverPayloadJson: jsonEncode({'updated_at': '2026-01-02T00:00:00Z'}),
      createdAt: DateTime.utc(2026),
    ));

    await f.repo.resolveConflictKeepLocal((await f.db.getConflicts()).single);
    final requeued = (await f.db.getOutboxOpsByType('updateItem')).single;

    expect(requeued.idempotencyKey, isNotNull,
        reason: 'a retry of the request must not apply the edit twice');
    await f.repo.drainOutboxOnce();
    expect(f.server.batchKeys, [requeued.idempotencyKey]);
    await f.dispose();
  });

  const milkLink = '4b0c3a1e-6f0d-5c1a-9a51-1f2e3d4c5b6a';
  const eggsLink = '9d8e7f6a-5b4c-5d3e-8f2a-1b0c9d8e7f6a';

  test('an added amount carries the item\'s grocery link to the server',
      () async {
    final f = await _open(_Server(), existing: 1);
    await f.repo.addItemAmountOfflineFirst(_listId,
        name: 'Milk', amount: 2, canonicalItemId: milkLink);
    await f.repo.addItemAmountOfflineFirst(_listId,
        name: 'thing 0', amount: 1, canonicalItemId: eggsLink);

    await f.repo.drainOutboxOnce();

    final byName = {
      for (final item in f.server.items.values) item['name']: item
    };
    expect(byName['Milk']?['canonical_item_id'], milkLink,
        reason: 'a new line takes the link');
    expect(byName['thing 0']?['canonical_item_id'], eggsLink,
        reason: 'a line without one takes it on a top-up');
    expect(await f.db.select(f.db.outboxOps).get(), isEmpty);
    await f.dispose();
  });

  for (final batchRoute in [true, false]) {
    test(
        'a server older than links on adds still gets the adds, without the '
        'link (batch route: $batchRoute)', () async {
      final server = _Server(batchRoute: batchRoute)..addTakesLink = false;
      final f = await _open(server, existing: 0);

      await f.repo.addItemAmountOfflineFirst(_listId,
          name: 'Milk', amount: 2, canonicalItemId: milkLink);
      await f.repo.drainOutboxOnce();
      await f.repo.addItemAmountOfflineFirst(_listId,
          name: 'Eggs', amount: 6, canonicalItemId: eggsLink);
      await f.repo.drainOutboxOnce();

      expect(server.items.values.map((i) => i['name']),
          unorderedEquals(['Milk', 'Eggs']));
      expect(server.refusedAdds, 1, reason: 'refused once, then remembered');
      expect(await f.db.select(f.db.outboxOps).get(), isEmpty);
      final local = await f.repo.getItemsByListOnce(_listId);
      expect(local.map((i) => i.id), everyElement(startsWith('srv-')));
      await f.dispose();
    });
  }

  // The first linked add of a run went out after the ops queued behind it:
  // the server refused it for its link, applied the tick, and then took the
  // add sent again later as more Milk, unticking it.
  for (final batchRoute in [true, false]) {
    test(
        'a top-up refused for its link goes out before the tick behind it '
        '(batch route: $batchRoute)', () async {
      final server = _Server(batchRoute: batchRoute)..addTakesLink = false;
      final f = await _open(server, existing: 0);
      await f.repo.addItemAmountOfflineFirst(_listId, name: 'Milk', amount: 1);
      await f.repo.drainOutboxOnce();
      final milk = (await f.repo.getItemsByListOnce(_listId)).single;

      await f.repo.addItemAmountOfflineFirst(_listId,
          name: 'Milk', amount: 1, canonicalItemId: milkLink);
      await f.repo.updateItemOfflineFirst(
          _listId, milk.id, const UpdateListItemRequest(checked: true));
      for (var pass = 0; pass < 3; pass++) {
        await f.repo.drainOutboxOnce();
      }

      expect(await f.db.select(f.db.outboxOps).get(), isEmpty);
      final onServer = server.items.values.single;
      expect(onServer['name'], 'Milk');
      expect(onServer['checked'], isTrue, reason: 'the tick came last');
      expect(onServer['quantity'], 2);
      await f.dispose();
    });
  }
}
