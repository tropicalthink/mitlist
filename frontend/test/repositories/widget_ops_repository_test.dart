import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/widget_ops_repository.dart';
import 'package:mitlist/storage/app_database.dart';

import '../services/widgets/fake_widget_bridge.dart';
import '../support/fakes.dart';

const _household = '11111111-1111-4111-8111-111111111111';
const _list = '22222222-2222-4222-8222-222222222222';
const _milk = '33333333-3333-4333-8333-333333333331';
const _checkOp = '77777777-7777-4777-8777-777777777771';
const _addOp = '77777777-7777-4777-8777-777777777772';
const _deliveredAddOp = '77777777-7777-4777-8777-777777777773';
const _choreOp = '77777777-7777-4777-8777-777777777774';
const _failedOp = '77777777-7777-4777-8777-777777777775';

/// Records each request's exact bytes and answers from [respond].
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  final ResponseBody Function(RequestOptions options, String body) respond;
  final requests = <({RequestOptions options, String body})>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    final body = utf8.decode(bytes);
    requests.add((options: options, body: body));
    return respond(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _serverItem(String id, String name,
        {bool checked = false}) =>
    {
      'id': id,
      'list_id': _list,
      'name': name,
      'quantity': 1,
      'unit': '',
      'checked': checked,
      'position': 7,
      'created_at': '2026-10-02T09:10:00Z',
      'updated_at': '2026-10-02T09:10:00Z',
    };

void main() {
  late AppDatabase db;
  late ListRepository lists;
  late FakeListService listRemote;
  late ChoreRepository chores;
  late List<String> fixture;

  setUp(() async {
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    // Repositories that never drain on their own: the widget repository is
    // the only thing sending here.
    listRemote = FakeListService();
    lists = ListRepository(db: db, remote: listRemote, autoSync: false);
    chores = ChoreRepository(db: db, remote: FakeChoreService());
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const drift.Value(_list),
        groupId: const drift.Value(_household),
        name: const drift.Value('Groceries'),
        type: const drift.Value('shopping'),
        createdAt: drift.Value(DateTime.utc(2026, 1, 1)),
        updatedAt: drift.Value(DateTime.utc(2026, 1, 1)),
      ),
    ]);
    await db.upsertListItemsRows([
      ListItemsTableCompanion(
        id: const drift.Value(_milk),
        listId: const drift.Value(_list),
        name: const drift.Value('Oat milk'),
        quantity: const drift.Value(2.0),
        unit: const drift.Value('l'),
        checked: const drift.Value(false),
        position: const drift.Value(0),
        createdAt: drift.Value(DateTime.utc(2026, 1, 5)),
        updatedAt: drift.Value(DateTime.utc(2026, 1, 5)),
      ),
    ]);
    fixture = File('../contracts/widgets/pending_ops_v1.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .toList();
  });

  tearDown(() => db.close());

  WidgetOpsRepository repo(FakeWidgetBridge bridge, _RecordingAdapter adapter,
      {void Function()? onLocalWrite}) {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/api/v1'))
      ..httpClientAdapter = adapter;
    return WidgetOpsRepository(
      db: db,
      bridge: bridge,
      dio: dio,
      listRepo: lists,
      choreRepo: chores,
      onLocalWrite: onLocalWrite,
    );
  }

  Future<ListItemsTableData?> item(String id) =>
      (db.select(db.listItemsTable)..where((t) => t.id.equals(id)))
          .getSingleOrNull();

  test('imports the queue: pending ops replay, delivered ones update the cache',
      () async {
    final bridge =
        FakeWidgetBridge(queue: [...fixture, '{"op_id":"broken-1"}']);
    final adapter = _RecordingAdapter((_, __) => _json(500, {}));
    var localWrites = 0;
    final widgets = repo(bridge, adapter, onLocalWrite: () => localWrites++);

    expect(await widgets.importPending(), 6);

    // Everything was taken over, including the failed and the broken line.
    expect(bridge.acks.single.toSet(), {
      _checkOp,
      _addOp,
      _deliveredAddOp,
      _choreOp,
      _failedOp,
      'broken-1',
    });
    expect(adapter.requests, isEmpty, reason: 'importing never sends');
    expect(localWrites, 1);

    // Pending ops became outbox ops carrying the widget's exact request.
    final ops = await db.getOutboxOpsByType(WidgetOpsRepository.outboxType);
    expect(ops.map((o) => o.id).toSet(), {_checkOp, _addOp, _choreOp});
    final check = ops.firstWhere((o) => o.id == _checkOp);
    expect(check.idempotencyKey, _checkOp);
    expect(check.entityType, 'listItem');
    expect(check.entityId, _milk);
    final payload = jsonDecode(check.payloadJson) as Map<String, dynamic>;
    expect(payload['method'], 'PATCH');
    expect(payload['path'], '/lists/$_list/items/$_milk');
    expect(payload['body'], '{"checked":true}');
    expect(payload['householdId'], _household);

    // The cache shows the widget's changes at once.
    expect((await item(_milk))!.checked, isTrue);
    expect((await item(_addOp))!.name, 'Butter');
    // The delivered add is stored under the server's id, not resent.
    expect((await item('88888888-8888-4888-8888-888888888888'))!.name, 'Eggs');
  });

  // Undo in the app of a widget's Done not sent yet withdraws it: sent
  // after an undo that went first, the undo would take back the Done
  // before it (often a housemate's).
  test("undo of a widget's unsent Done sends nothing", () async {
    final bridge = FakeWidgetBridge(queue: [fixture[3]]); // chore.complete
    final adapter = _RecordingAdapter((_, __) => _json(204, {}));
    final widgets = repo(bridge, adapter);
    await widgets.importPending();

    await chores.undoOfflineFirst('44444444-4444-4444-8444-444444444441');
    await chores.drainOutboxOnce();
    await widgets.drainOutboxOnce();

    expect(adapter.requests, isEmpty);
    expect(await db.getOutboxOpsByType('undoChore'), isEmpty);
    expect(
        await db.getOutboxOpsByType(WidgetOpsRepository.outboxType), isEmpty);
  });

  const widgetChore = '44444444-4444-4444-8444-444444444441';

  // With a change of the chore queued here first (a move), the undo still
  // withdraws the widget's Done rather than going out ahead of it and
  // taking back the Done before it.
  test("undo of a widget's Done after a move queued here sends no undo",
      () async {
    await chores.rescheduleOfflineFirst(
        widgetChore, DateTime.now().add(const Duration(days: 1)));
    final widgets = repo(FakeWidgetBridge(queue: [fixture[3]]),
        _RecordingAdapter((_, __) => _json(204, {})));
    await widgets.importPending();

    await chores.undoOfflineFirst(widgetChore);

    expect(await db.getOutboxOpsByType('undoChore'), isEmpty);
    expect(
        await db.getOutboxOpsByType(WidgetOpsRepository.outboxType), isEmpty);
  });

  // An undo of a widget's Done that was tried already (maybe done on the
  // server) waits for it: sent first, it would take back the Done before.
  // Refused (a housemate finished that turn), the Done never happened, and
  // neither does its undo.
  test(
      "undo of a widget's tried Done waits for it, and goes when it is refused",
      () async {
    final widgets = repo(FakeWidgetBridge(queue: [fixture[3]]),
        _RecordingAdapter((_, __) => _json(409, {'error': 'turn moved on'})));
    await widgets.importPending();
    await db.markOutboxAttempt(_choreOp, error: 'offline');
    await db.customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');

    await chores.undoOfflineFirst(widgetChore);
    await chores.drainOutboxOnce();
    expect(await db.getOutboxOpsByType('undoChore'), hasLength(1),
        reason: 'held while the Done is queued');

    await widgets.drainOutboxOnce();
    expect(await db.getOutboxOpsByType('undoChore'), isEmpty);
  });

  // A widget's Done waiting to go out stays done when the chores refresh,
  // as a Done made in the app does.
  test("a widget's queued Done survives a refresh", () async {
    final remote = FakeChoreService()
      ..currentChores = [
        CurrentChore(
          chore: Chore(
            id: widgetChore,
            groupId: _household,
            name: 'Bins',
            rotationType: 'sequential',
            frequency: 'weekly',
            isActive: true,
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
          pendingAssignment: ChoreAssignment(
            id: 't1',
            choreId: widgetChore,
            userId: 'u1',
            status: 'pending',
            dueDate: DateTime.now(),
            assignedAt: DateTime.utc(2026, 1, 1),
            completedAt: null,
          ),
          dueStatus: 'due_today',
          assignedToMe: true,
        ),
      ];
    chores = ChoreRepository(db: db, remote: remote);
    await chores.refreshCurrentChores(_household);
    final widgets = repo(FakeWidgetBridge(queue: [fixture[3]]),
        _RecordingAdapter((_, __) => _json(500, {})));
    await widgets.importPending();

    await chores.refreshCurrentChores(_household);

    final turn = (await chores.getCurrentChoresOnce(_household))
        .single
        .pendingAssignment;
    expect(turn?.status, 'completed');
  });

  test('importing the same lines twice queues each op once', () async {
    final bridge = FakeWidgetBridge(queue: [fixture.first]);
    final widgets = repo(bridge, _RecordingAdapter((_, __) => _json(500, {})));
    await widgets.importPending();
    bridge.queue.add(fixture.first); // the app died before the ack
    await widgets.importPending();
    expect(await db.getOutboxOpsByType(WidgetOpsRepository.outboxType),
        hasLength(1));
  });

  test('replays the exact bytes with the op id as idempotency key', () async {
    final bridge = FakeWidgetBridge(queue: [fixture[1]]); // add "Butter"
    final adapter = _RecordingAdapter((options, body) => _json(
        201, _serverItem('99999999-9999-4999-8999-999999999999', 'Butter')));
    final widgets = repo(bridge, adapter);
    await widgets.importPending();
    await widgets.drainOutboxOnce();

    final sent = adapter.requests.single;
    expect(sent.options.method, 'POST');
    expect(sent.options.uri.toString(),
        'https://api.example.test/api/v1/lists/$_list/items');
    expect(sent.body, '{"name":"Butter"}');
    expect(sent.options.headers['Idempotency-Key'], _addOp);
    expect(sent.options.headers['X-Mitlist-Group-ID'], _household);

    // The optimistic row now carries the server id, and the op is gone.
    expect(await item(_addOp), isNull);
    expect(
        (await item('99999999-9999-4999-8999-999999999999'))!.name, 'Butter');
    expect(await db.outboxCount(), 0);
  });

  test('a tick of a widget-added item waits for the add, then reaches it',
      () async {
    const serverId = '99999999-9999-4999-8999-999999999999';
    final bridge = FakeWidgetBridge(queue: [fixture[1]]); // add "Butter"
    final widgets = repo(
        bridge,
        _RecordingAdapter(
            (_, __) => _json(201, _serverItem(serverId, 'Butter'))));
    await widgets.importPending();
    await lists.updateItemOfflineFirst(
        _list, _addOp, const UpdateListItemRequest(checked: true));

    // Lists drain before widget ops: the server has no item _addOp yet.
    await lists.drainOutboxOnce();
    expect(listRemote.updateItemCalls, isEmpty);

    await widgets.drainOutboxOnce();
    await lists.drainOutboxOnce();

    expect(listRemote.updateItemCalls.map((c) => (c.itemId, c.req.checked)),
        [(serverId, true)]);
    expect(await db.outboxCount(), 0);
  });

  // An untick in the app of an item ticked on a home screen widget stays
  // unticked: the widget queue drains after the app's, so the widget's
  // replayed tick went out last and the item came back ticked.
  for (final tried in [false, true]) {
    test(
        "an untick here of a widget's queued tick stays unticked"
        "${tried ? ' (tick tried before)' : ''}", () async {
      final adapter = _RecordingAdapter(
          (_, __) => _json(200, _serverItem(_milk, 'Oat milk', checked: true)));
      final widgets = repo(FakeWidgetBridge(queue: [fixture[0]]), adapter);
      await widgets.importPending();
      if (tried) {
        await db.markOutboxAttempt(_checkOp, error: 'offline');
        await db
            .customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');
      }

      await lists.updateItemOfflineFirst(
          _list, _milk, const UpdateListItemRequest(checked: false));
      // The coordinator's order: the app's list ops, then widget requests.
      await lists.drainOutboxOnce();
      await widgets.drainOutboxOnce();

      expect(listRemote.updateItemCalls.map((c) => (c.itemId, c.req.checked)),
          [(_milk, false)]);
      expect(adapter.requests.map((r) => r.body), isEmpty,
          reason: "the widget's tick went out after the untick");
      expect((await item(_milk))!.checked, isFalse);
    });
  }

  // The same through the bulk path: undo of a tick and "Uncheck all" set the
  // checked state of several rows at once (setItemsCheckedOfflineFirst).
  test("undoing a widget's queued tick here stays unticked", () async {
    final adapter = _RecordingAdapter(
        (_, __) => _json(200, _serverItem(_milk, 'Oat milk', checked: true)));
    final widgets = repo(FakeWidgetBridge(queue: [fixture[0]]), adapter);
    await widgets.importPending();

    await lists.setItemsCheckedOfflineFirst(_list, [_milk], checked: false);
    await lists.drainOutboxOnce();
    await widgets.drainOutboxOnce();

    expect(listRemote.updateItemCalls.map((c) => (c.itemId, c.req.checked)),
        [(_milk, false)]);
    expect(adapter.requests.map((r) => r.body), isEmpty,
        reason: "the widget's tick went out after the untick");
    expect((await item(_milk))!.checked, isFalse);
  });

  test('a refused replay is dropped and its optimistic row removed', () async {
    final bridge = FakeWidgetBridge(queue: [fixture[1]]);
    final widgets = repo(bridge,
        _RecordingAdapter((_, __) => _json(403, {'error': 'not a member'})));
    await widgets.importPending();
    expect(await item(_addOp), isNotNull);
    await widgets.drainOutboxOnce();
    expect(await db.outboxCount(), 0);
    expect(await item(_addOp), isNull);
  });

  test('an unreachable server keeps the op for later', () async {
    final bridge = FakeWidgetBridge(queue: [fixture.first]);
    final widgets = repo(
        bridge,
        _RecordingAdapter((options, _) => throw DioException.connectionError(
            requestOptions: options, reason: 'offline')));
    await widgets.importPending();
    await widgets.drainOutboxOnce();
    final ops = await db.getOutboxOpsByType(WidgetOpsRepository.outboxType);
    expect(ops, hasLength(1));
    expect(ops.single.attemptCount, 0, reason: 'offline is not the op’s fault');
  });

  test('an in-flight idempotent request is retried, not dropped', () async {
    final bridge = FakeWidgetBridge(queue: [fixture.first]);
    final widgets = repo(
        bridge,
        _RecordingAdapter((_, __) => ResponseBody.fromString(
              'request with this idempotency key is still processing',
              409,
              headers: {
                'retry-after': ['2']
              },
            )));
    await widgets.importPending();
    await widgets.drainOutboxOnce();
    expect(await db.getOutboxOpsByType(WidgetOpsRepository.outboxType),
        hasLength(1));
  });
}
