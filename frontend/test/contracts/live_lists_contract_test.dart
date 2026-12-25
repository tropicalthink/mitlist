// What the server says of lists, live and when asked (contracts/live), read by
// the code that reads it: the fixture is written from a running server.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/ink_makers.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

class _Server extends FakeListService {
  List<SyncedList> lists = const [];
  final asked = <List<int>>[];

  @override
  Future<List<SyncedList>?> syncLists(
      String groupId, Iterable<int> held) async {
    asked.add(held.toList());
    return lists;
  }
}

void main() {
  final contract =
      jsonDecode(File('../contracts/live/lists_v1.json').readAsStringSync())
          as Map<String, dynamic>;
  final events = [
    for (final e in (contract['events'] as List).cast<Map<String, dynamic>>())
      SseEvent.fromJson(e, id: e['id'] as String),
  ];
  final groupId = events.first.groupId;
  final synced =
      ((contract['sync'] as Map)['lists'] as List).cast<Map<String, dynamic>>();

  late AppDatabase db;
  late _Server server;
  late ListRepository repo;
  late StreamController<SseEvent> live;

  setUp(() {
    InkMakers.instance.clear();
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    server = _Server();
    repo = ListRepository(db: db, remote: server, autoSync: false)
      ..syncsLists = true;
    live = StreamController<SseEvent>();
    repo.listenSseForTest(live.stream, groupId);
  });
  tearDown(() async {
    repo.detachSse();
    await live.close();
    await db.close();
  });

  Future<void> hear(Iterable<SseEvent> events) async {
    events.forEach(live.add);
    await Future<void>.delayed(Duration.zero);
    await repo.flushPendingSseRefreshes();
  }

  test('events alone bring the list to where the server has it', () async {
    final order = events.indexWhere((e) => e.type == 'list:items_reordered');
    for (final event in events.take(order + 1)) {
      await hear([event]);
    }
    final list = synced.single;
    final its = (list['items'] as List).cast<Map<String, dynamic>>();
    final rows = (await db.getItemsByListOnce(list['id'] as String))
      ..sort((a, b) => a.position.compareTo(b.position));
    expect(rows.map((r) => (r.id, r.name, r.checked, r.note, r.priceCents)), [
      for (final i in its)
        (i['id'], i['name'], i['checked'], i['note'] ?? '', i['price_cents'])
    ]);
    expect(rows.map((r) => r.serverTag), its.map((i) => i['tag']));
    for (final i in its) {
      expect(InkMakers.instance.of(i['id'] as String), i['checked_by']);
    }
    final card = (await repo.getListsByGroupOnce(groupId)).single;
    expect(card.name, 'Groceries');
    expect(card.itemCount, 2);
    expect(card.itemPreview, ['Bread']);
    expect(server.asked, isEmpty);
    expect(server.listItemsCalls, 0);

    // A clear, a new name, and put away.
    await hear(events.skip(order + 1).take(1));
    expect((await db.getItemsByListOnce(card.id)).single.name, 'Bread');
    await hear(events.where((e) => e.type == 'list:updated'));
    expect((await repo.getListsByGroupOnce(groupId)).single.name, 'Market');
    await hear(events.where((e) => e.type == 'list:archived'));
    expect(await repo.getListsByGroupOnce(groupId), isEmpty);
    expect(server.asked, isEmpty);
    expect(server.listItemsCalls, 0);
  });

  test('news that comes together is drawn once', () async {
    final of = events.take(4).toList();
    await hear(of.take(1));
    final listId = of[1].payload['list_id'] as String;
    final drawn = <List<String>>[];
    final watch = db.watchItemsByList(listId).listen((rows) =>
        drawn.add([for (final r in rows) '${r.name} ${r.checked}']..sort()));
    addTearDown(watch.cancel);
    await pumpEventQueue();
    drawn.clear();
    await hear(of.skip(1));
    await pumpEventQueue();
    expect(drawn, [
      ['Bread false', 'Milk true']
    ]);
    expect(server.asked, isEmpty);
  });

  test('one question brings every list, and then says what is here', () async {
    server.lists = [
      for (final list in synced)
        (
          list: ItemList.fromJson(list),
          items: [
            for (final i in list['items'] as List)
              ListItem.fromJson(i as Map<String, dynamic>)
          ],
          later: false,
        ),
    ];
    await repo.refreshLists(groupId);
    await repo.fetchUnsyncedItems(groupId);
    expect(server.asked, [<int>[]]);
    await repo.refreshLists(groupId);
    expect(server.asked.last, [
      (synced.single['items'] as List)
          .fold<int>(0, (sum, i) => sum + ((i as Map)['tag'] as int))
    ]);
    expect(server.listItemsCalls, 0);
  });
}
