import 'dart:async';

import 'package:drift/drift.dart'
    show ApplyInterceptor, DatabaseConnection, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_controller.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/web/stored_writes.dart';

import '../../support/fakes.dart';

/// A line changed before the device, or the server, has answered its add:
/// every change ends up on the line once, here and on the server.

const _lid = 'list-1';

String _show(Iterable<ListItem> items) => [
      for (final i
          in items.toList()..sort((a, b) => a.position.compareTo(b.position)))
        '${i.name}${i.quantity == 1 ? '' : ' ${i.quantity.toInt()}'}'
            '${i.checked ? ' x' : ''}',
    ].join(', ');

/// Keeps the list as the server does, and answers after [takes].
class _Server extends FakeListService {
  _Server(Iterable<ListItem> lines) {
    for (final line in lines) {
      this.lines[line.id] = line;
    }
  }

  final Map<String, ListItem> lines = {};
  final Map<String, ListItem> _deleted = {};
  Duration takes = Duration.zero;

  /// Ids it was sent and never gave out.
  final unknown = <String>{};

  Future<void> _answer() async {
    if (takes > Duration.zero) await Future<void>.delayed(takes);
  }

  int get _last =>
      lines.values.fold(-1, (m, i) => i.position > m ? i.position : m);

  @override
  Future<ListItem> createItem(String listId, CreateListItemRequest req,
      {String? idempotencyKey}) async {
    final made =
        await super.createItem(listId, req, idempotencyKey: idempotencyKey);
    final line = UpdateListItemRequest(position: _last + 1)
        .applyTo(made, at: made.updatedAt);
    lines[line.id] = line;
    await _answer();
    return line;
  }

  @override
  Future<ListItem> addItemAmount(String listId, AddListItemAmountRequest req,
      {String? idempotencyKey}) async {
    final onto = lines.values
        .where((i) => !i.checked && i.name == req.name && i.unit == req.unit)
        .firstOrNull;
    final ListItem line;
    if (onto != null) {
      line = UpdateListItemRequest(quantity: onto.quantity + req.amount)
          .applyTo(onto, at: onto.updatedAt);
    } else {
      final made = await super
          .addItemAmount(listId, req, idempotencyKey: idempotencyKey);
      line = UpdateListItemRequest(quantity: req.amount, position: _last + 1)
          .applyTo(made, at: made.updatedAt);
    }
    lines[line.id] = line;
    await _answer();
    return line;
  }

  @override
  Future<ListItem> updateItem(
      String listId, String itemId, UpdateListItemRequest req,
      {String? idempotencyKey}) async {
    final line = lines[itemId];
    if (line == null) {
      unknown.add(itemId);
      throw StateError('no line $itemId');
    }
    final after = lines[itemId] = req.applyTo(line, at: line.updatedAt);
    await _answer();
    return after;
  }

  @override
  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    final line = lines.remove(itemId);
    if (line == null) {
      unknown.add(itemId);
    } else {
      _deleted[itemId] = line;
    }
    await _answer();
  }

  @override
  Future<ListItem> restoreItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    final line = _deleted.remove(itemId);
    if (line == null) unknown.add(itemId);
    if (line != null) lines[itemId] = line;
    await _answer();
    return line ?? lines[itemId]!;
  }

  @override
  Future<void> reorderItems(String listId, ReorderItemsRequest req,
      {String? idempotencyKey}) async {
    for (final (i, id) in req.itemIds.indexed) {
      final line = lines[id];
      if (line == null) {
        unknown.add(id);
        continue;
      }
      lines[id] =
          UpdateListItemRequest(position: i).applyTo(line, at: line.updatedAt);
    }
    await _answer();
  }

  @override
  Future<List<ListItem>> listItems(String listId,
      {int limit = 50, int offset = 0}) async {
    final now = lines.values.toList();
    await _answer();
    return now.skip(offset).take(limit).toList();
  }
}

class _NoSavedUser implements AuthService {
  @override
  User? get cachedMe => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('offline');
}

class _NoService implements ListService {
  @override
  Future<void> flushListNotifications(String listId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('offline');
}

class _NoLinks implements CanonicalLinkService {
  @override
  Future<String?> resolveHighConfidence(String itemName, String groupId,
          {Object? context}) async =>
      null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

typedef _Change = Future<Object?> Function(ListDetailController c);

ListItem _bread(ListDetailController c) =>
    c.items.singleWhere((i) => i.name == 'Bread');

Future<void> _tick(ListDetailController c, [bool to = true]) =>
    c.toggleItem(_bread(c), to, disableAnimations: true);

Future<void> _toTop(ListDetailController c) =>
    c.reorderOpen(c.openItemsSorted.indexWhere((i) => i.name == 'Bread'), 0);

/// The changes, and what the list says after.
final _changes = <String, (_Change, String)>{
  'a tick': (_tick, 'Apples, Butter, Bread x'),
  'a tick undone at once': (
    (c) => Future.wait([_tick(c), c.undo()]),
    'Apples, Butter, Bread'
  ),
  'a tick and an amount': (
    (c) => Future.wait([_tick(c), c.updateItemFields(_bread(c), quantity: 3)]),
    'Apples, Butter, Bread 3 x'
  ),
  'a delete': ((c) => c.deleteItem(_bread(c)), 'Apples, Butter'),
  'a delete undone at once': (
    (c) => Future.wait([c.deleteItem(_bread(c)), c.undo()]),
    'Apples, Butter, Bread'
  ),
  'an amount': (
    (c) => c.updateItemFields(_bread(c), quantity: 3),
    'Apples, Butter, Bread 3'
  ),
  'an amount undone at once': (
    (c) => Future.wait([c.updateItemFields(_bread(c), quantity: 3), c.undo()]),
    'Apples, Butter, Bread'
  ),
  'a move': (_toTop, 'Bread, Apples, Butter'),
  'a move undone at once': (
    (c) => Future.wait([_toTop(c), c.undo()]),
    'Apples, Butter, Bread'
  ),
  'the same again': ((c) => c.addItem('2 Bread'), 'Apples, Butter, Bread 3'),
  'the same again undone at once': (
    (c) => Future.wait([c.addItem('2 Bread'), c.undo()]),
    'Apples, Butter, Bread'
  ),
  'a tick, then the same again': (
    (c) => Future.wait([_tick(c), c.addItem('Bread')]),
    'Apples, Butter, Bread'
  ),
  'check all': ((c) => c.completeAll(), 'Apples x, Butter x, Bread x'),
  'check all undone at once': (
    (c) => Future.wait([c.completeAll(), c.undo()]),
    'Apples, Butter, Bread'
  ),
  'a tick undone and redone': (
    (c) => Future.wait([_tick(c), c.undo().then((_) => c.redo())]),
    'Apples, Butter, Bread x'
  ),
  'more of another line, deleted at once': (
    (c) {
      final add = c.addItem('2 Butter');
      return Future.wait([add, c.deleteItem(c.items.last)]);
    },
    'Apples, Butter, Bread'
  ),
  'a suggestion undone at once': (
    (c) => Future.wait([
          c.addRestockSuggestion(const RestockSuggestion(
              canonicalItemId: 'salt',
              name: 'Salt',
              intervalDays: 7,
              daysSince: 8)),
          c.undo(),
        ]),
    'Apples, Butter, Bread'
  ),
  'a new name undone at once': (
    (c) => Future.wait([c.renameList('Other things'), c.undo()]),
    'Apples, Butter, Bread'
  ),
  'clear': ((c) => c.clearItems(onlyChecked: false), ''),
  'clear undone at once': (
    (c) => Future.wait([c.clearItems(onlyChecked: false), c.undo()]),
    'Apples, Butter, Bread'
  ),
};

void main() {
  late AppDatabase db;
  late _Server server;
  late ListRepository repo;
  late Duration storageTakes;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    storageTakes = Duration.zero;
  });

  ListItem line(String id, String name, int position) => ListItem(
        id: id,
        listId: _lid,
        name: name,
        quantity: 1,
        unit: '',
        checked: false,
        position: position,
        createdAt: DateTime.utc(2026, 1, 5),
        updatedAt: DateTime.utc(2026, 1, 5),
      );

  Future<ListDetailController> open(WidgetTester tester) async {
    db = AppDatabase(DatabaseConnection(
        NativeDatabase.memory().interceptWith(StoredWrites(() async {
          if (storageTakes > Duration.zero) {
            await Future<void>.delayed(storageTakes);
          }
        })),
        closeStreamsSynchronously: true));
    final lines = [line('a', 'Apples', 0), line('b', 'Butter', 1)];
    server = _Server(lines);
    repo = ListRepository(db: db, remote: server, autoSync: false);
    await db.upsertListsRows([
      ListsTableCompanion(
        id: const Value(_lid),
        groupId: const Value('group-1'),
        name: const Value('Things'),
        type: const Value('todo'),
        createdAt: Value(DateTime.utc(2026, 1, 1)),
        updatedAt: Value(DateTime.utc(2026, 1, 1)),
      ),
    ]);
    await db.upsertListItemsRows([
      for (final l in lines)
        ListItemsTableCompanion(
          id: Value(l.id),
          listId: Value(l.listId),
          name: Value(l.name),
          quantity: Value(l.quantity),
          unit: Value(l.unit),
          checked: Value(l.checked),
          position: Value(l.position),
          createdAt: Value(l.createdAt),
          updatedAt: Value(l.updatedAt),
        ),
    ]);
    ListDetailController? controller;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync.overrideWith((ref) async => _NoService()),
        listRepositoryProvider.overrideWith((ref) async => repo),
        authServiceProviderAsync.overrideWith((ref) async => _NoSavedUser()),
        canonicalLinkServiceProvider.overrideWithValue(_NoLinks()),
      ],
      child: MaterialApp(
        home: Consumer(builder: (context, ref, _) {
          controller ??= ListDetailController(ref: ref, listId: _lid);
          return const SizedBox.shrink();
        }),
      ),
    ));
    await controller!.load();
    await tester.pump();
    return controller!;
  }

  Future<void> until(WidgetTester tester, Future<Object?> work) async {
    var done = false;
    Object? failed;
    unawaited(work
        .then<void>((_) {}, onError: (Object e) => failed = e)
        .whenComplete(() => done = true));
    for (var i = 0; i < 300 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done, isTrue, reason: 'never finished');
    expect(failed, isNull);
  }

  /// The windows a change can fall in. Each starts from a list where Bread
  /// has just been added, and returns what has to finish.
  final windows = <String,
      Future<List<Future<Object?>>> Function(
          WidgetTester, ListDetailController, _Change)>{
    'before its line is on the device': (tester, c, change) async {
      final busy = Completer<void>();
      final unpacking = db.transaction(() => busy.future);
      final add = c.addItem('Bread');
      await tester.pump();
      final work = change(c);
      await tester.pump(const Duration(milliseconds: 300));
      busy.complete();
      return [unpacking, add, work];
    },
    'while its line is being stored': (tester, c, change) async {
      storageTakes = const Duration(milliseconds: 400);
      final add = c.addItem('Bread');
      await tester.pump(const Duration(milliseconds: 100));
      return [add, change(c)];
    },
    'while its line is on its way': (tester, c, change) async {
      await until(tester, c.addItem('Bread'));
      storageTakes = const Duration(milliseconds: 100);
      server.takes = const Duration(milliseconds: 300);
      final sent = repo.drainOutboxOnce();
      await tester.pump(const Duration(milliseconds: 150));
      return [sent, change(c)];
    },
    "while its server's id is being stored": (tester, c, change) async {
      await until(tester, c.addItem('Bread'));
      storageTakes = const Duration(milliseconds: 400);
      final sent = repo.drainOutboxOnce();
      await tester.pump(const Duration(milliseconds: 500));
      return [sent, change(c)];
    },
  };

  for (final MapEntry(key: moment, value: run) in windows.entries) {
    for (final MapEntry(key: what, value: (change, expected))
        in _changes.entries) {
      testWidgets('$what $moment', (tester) async {
        final c = await open(tester);
        await until(tester, Future.wait(await run(tester, c, change)));
        await tester.pump(const Duration(seconds: 1));

        final stored = await repo.getItemsByListOnce(_lid);
        expect(_show(stored), expected, reason: 'on the device');
        expect(_show(c.items), expected, reason: 'on the screen');
        expect({for (final i in c.items) i.id}, {for (final i in stored) i.id});
        expect(c.listName, 'Things');

        storageTakes = server.takes = Duration.zero;
        await until(tester, repo.drainOutboxOnce());
        await tester.pump(const Duration(seconds: 1));
        expect(_show(server.lines.values), expected, reason: 'on the server');
        expect(server.unknown, isEmpty);
        expect(_show(await repo.getItemsByListOnce(_lid)), expected);
        c.dispose();
      });
    }
  }
}
