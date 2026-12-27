// Nothing a person adds, ticks, edits or deletes on a list is lost, doubled,
// brought back or reverted, whatever the timing (see
// test/support/sync_harness.dart). Every committed state of the device's
// database is held to what the person did; at the end the device, without
// asking again, shows exactly what the server has.

import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart' show AppDatabase;

import '../support/sync_harness.dart';
import '../support/sync_server.dart';

final _service = FutureProvider<ListService>((ref) => ListService.create(ref));

enum _Is { onTheList, gone, theirs }

/// One line as the person expects to see it.
class _Line {
  _Line(this.name, this.list, {this.mine = true});
  String name;
  final _List list;
  final bool mine;

  /// [_Is.theirs]: a housemate took it off (or may have), so this device
  /// shows it until it hears.
  _Is get state => _state;
  _Is _state = _Is.onTheList;
  set state(_Is now) =>
      _state = now == _Is.onTheList && deletedByThem ? _Is.theirs : now;

  /// Put back by an undo after a housemate deleted it, it may be there or not.
  bool deletedByThem = false;

  /// A housemate's line, once it has been on this screen.
  bool seen = false;

  /// While above zero the person is changing it.
  int busy = 0;

  /// What the person last set, and saw: their tick, amount, note.
  final Map<String, Object?> want = {};

  /// The name a rename under way gives it.
  String? renamingTo;

  @override
  String toString() => '$name (${state.name}${busy > 0 ? ', busy' : ''})';
}

class _List {
  _List(this.name, {this.mine = false});
  String name;
  final bool mine;
  _Is state = _Is.onTheList;
  int busy = 0;
  String? renamingTo;
}

class _Lists {
  _Lists(int seed, {bool tells = false}) {
    api = ListsApi();
    s = SyncScenario(seed, SyncServer([api], tells: tells));
  }

  late final ListsApi api;
  late final SyncScenario s;
  late ListRepository repo;
  final lines = <_Line>[];
  final lists = <_List>[];
  int _named = 0;

  /// What the person can still undo, newest last. Gone with the app's run.
  final undo = <({List<_Line> on, Future<void> Function() step})>[];

  Random get random => s.random;

  String _name(String of) => '$of${++_named}';

  // -- the app ---------------------------------------------------------------

  Future<void> start() async {
    final run = s.device.run;
    final container =
        ProviderContainer(overrides: [dioProvider.overrideWithValue(run.dio)]);
    final remote = await container.read(_service.future);
    if (!run.alive) return;
    // Some runs send each change a moment after it is made (someone else is
    // looking), others only when a drain comes round.
    final live = s.chance(0.5);
    late final ListRepository made;
    made = ListRepository(
      db: run.db,
      remote: remote,
      uuid: s.uuid,
      onLocalWrite: () {
        if (!live) return;
        unawaited(s.wait(random.nextInt(1200)).then((_) async {
          if (run.alive) await made.drainOutboxOnce();
        }));
      },
    );
    // An older server refuses the one question for everything, once.
    made.syncsLists = true;
    made.listenSseForTest(run.live.stream, SyncServer.groupId);
    repo = made;
    undo.clear();
    _launchLanded = false;
    _background('launch refresh', () async {
      await _readAll(made);
      _launchLanded = made == repo;
    });
  }

  bool _launchLanded = false;

  Future<void> _readAll(ListRepository from) async {
    await from.refreshLists(SyncServer.groupId);
    if (s.server.tells) return from.fetchUnsyncedItems(SyncServer.groupId);
    for (final list in rowsOf('SELECT id FROM lists_table')) {
      await from.refreshItems(list['id'] as String);
    }
  }

  /// Runs [work] beside everything else; the network's errors are its own.
  void _background(String what, Future<void> Function() work) {
    s.note('$what ...');
    unawaited(work().then<void>((_) => s.note('... $what done'),
        onError: (Object e) => s.note('... $what failed: ${e.runtimeType}')));
  }

  List<Map<String, Object?>> rowsOf(String sql) => s.device.select(sql);

  List<Map<String, Object?>> get rows =>
      rowsOf('SELECT i.id, i.list_id, i.name, i.checked, i.quantity, i.note, '
          'i.position, l.name AS list FROM list_items_table i '
          'LEFT JOIN lists_table l ON l.id = i.list_id');

  // -- what must hold --------------------------------------------------------

  void check() {
    final byName = <String, List<Map<String, Object?>>>{};
    for (final row in rows) {
      (byName[row['name'] as String] ??= []).add(row);
    }
    final shownLists = <String, int>{};
    for (final row in rowsOf('SELECT name FROM lists_table')) {
      shownLists.update(row['name'] as String, (n) => n + 1, ifAbsent: () => 1);
    }
    for (final list in lists) {
      if (list.busy > 0) continue;
      final shown = shownLists[list.name] ?? 0;
      if (shown > 1) fail('list "${list.name}" is shown $shown times');
      if (list.mine && list.state == _Is.onTheList && shown == 0) {
        fail('list "${list.name}", made here, is gone');
      }
      if (list.state == _Is.gone && shown > 0) {
        fail('list "${list.name}", deleted here, is back');
      }
    }
    for (final line in lines) {
      if (line.busy > 0 || line.list.busy > 0) continue;
      final shown = byName[line.name] ?? const [];
      if (shown.length > 1) fail('"${line.name}" is shown twice: $shown');
      if (line.list.state != _Is.onTheList) continue;
      switch (line.state) {
        case _Is.gone:
          if (shown.isNotEmpty) {
            fail('"${line.name}", taken off here, is back: $shown');
          }
        case _Is.onTheList:
          if (shown.isEmpty) {
            if (!line.mine && !line.seen) continue;
            fail('"${line.name}" has gone missing');
          }
          line.seen = true;
          for (final MapEntry(:key, :value) in line.want.entries) {
            if (shown.single[key] != value) {
              fail('"${line.name}": $key was set to $value and shows '
                  '${shown.single[key]}');
            }
          }
        case _Is.theirs:
          break;
      }
    }
  }

  /// A kill can land before or after a change was written: what the database
  /// kept is what the person finds on the next start.
  void adoptWhatWasWritten() {
    final byName = {for (final row in rows) row['name'] as String: row};
    for (final line in lines) {
      if (line.busy == 0) continue;
      line.busy = 0;
      var row = byName[line.name];
      final renamed = line.renamingTo;
      if (row == null && renamed != null && byName.containsKey(renamed)) {
        line.name = renamed;
        row = byName[renamed];
      }
      if (row == null) {
        // One of the housemate's this device never had was not cleared here.
        line.state = line.mine || line.seen ? _Is.gone : _Is.theirs;
        continue;
      }
      if (line.state == _Is.gone) line.state = _Is.onTheList;
      for (final key in line.want.keys.toList()) {
        line.want[key] = row[key];
      }
    }
    final shown = {
      for (final row in rowsOf('SELECT name FROM lists_table')) row['name']
    };
    for (final list in lists) {
      if (list.busy == 0) continue;
      list.busy = 0;
      final renamed = list.renamingTo;
      if (renamed != null && shown.contains(renamed)) list.name = renamed;
      list.state = shown.contains(list.name) ? _Is.onTheList : _Is.gone;
    }
  }

  // -- the person ------------------------------------------------------------

  /// Made in [play], so it belongs to the scenario's own clock.
  late Future<void> _last;

  /// The person does [work] to [on]. Nobody waits for the last tap to be
  /// written before the next, but two taps on one line come in turn.
  void _do(String what, List<_Line> on, Future<void> Function() work,
      {_List? list}) {
    final run = s.device.run;
    s.note('person: $what');
    for (final line in on) {
      line.busy++;
    }
    list?.busy++;
    final before = s.chance(0.6) ? _last : Future<void>.value();
    final previous = _last;
    final mine = before.then((_) => work()).then((_) {
      if (!run.alive) return;
      for (final line in on) {
        line.busy--;
      }
      list?.busy--;
      s.note('  written: $what');
      s.look();
    });
    _last = Future.wait([previous, mine]).then((_) {});
  }

  /// A line on screen the person can act on, with its row.
  (_Line, Map<String, Object?>)? _pickLine({bool Function(_Line)? where}) {
    final byName = {for (final row in rows) row['name'] as String: row};
    final open = [
      for (final line in lines)
        if (line.busy == 0 &&
            line.list.busy == 0 &&
            line.list.state == _Is.onTheList &&
            line.state == _Is.onTheList &&
            byName.containsKey(line.name) &&
            (where == null || where(line)))
          line,
    ];
    if (open.isEmpty) return null;
    final line = s.pick(open);
    return (line, byName[line.name]!);
  }

  (_List, String)? _pickList({bool Function(_List)? where}) {
    final ids = {
      for (final row in rowsOf('SELECT id, name FROM lists_table'))
        row['name'] as String: row['id'] as String,
    };
    final open = [
      for (final list in lists)
        if (list.busy == 0 &&
            list.state == _Is.onTheList &&
            ids.containsKey(list.name) &&
            (where == null || where(list)))
          list,
    ];
    if (open.isEmpty) return null;
    final list = s.pick(open);
    return (list, ids[list.name]!);
  }

  void add({int count = 1}) {
    final on = _pickList();
    if (on == null) return;
    final (list, listId) = on;
    for (var i = 0; i < count; i++) {
      final line = _Line(_name('add'), list)..want['checked'] = 0;
      lines.add(line);
      final amount = s.chance(0.3);
      _do('add ${line.name}', [line], () async {
        final item = amount
            ? await repo.addItemAmountOfflineFirst(listId,
                name: line.name, amount: 2)
            : await repo.createItemOfflineFirst(
                listId, CreateListItemRequest(name: line.name));
        line.want['quantity'] = amount ? 2.0 : 1.0;
        // The word is recognised a moment later, as the composer does it.
        if (s.chance(0.5)) {
          final id = '00000000-0000-4000-8000-'
              '${(++_named).toString().padLeft(12, '0')}';
          _background('recognise ${line.name}', () async {
            await s.wait(random.nextInt(900));
            await repo.setCanonicalItemIdLocal(
                repo.resolveListId(listId), repo.resolveItemId(item.id), id);
          });
        }
      });
    }
  }

  void addMore() {
    final on = _pickLine(where: (l) => l.mine && l.want['checked'] == 0);
    if (on == null) return;
    final (line, row) = on;
    _do('2 more ${line.name}', [line], () async {
      await repo.addItemAmountOfflineFirst(row['list_id'] as String,
          name: line.name, amount: 2);
      line.want['quantity'] = (line.want['quantity'] as double) + 2;
    });
  }

  void tick() {
    final on = _pickLine();
    if (on == null) return;
    final (line, row) = on;
    final checked = row['checked'] == 0;
    Future<void> set(bool to) async {
      if (s.chance(0.5)) {
        await repo.updateItemOfflineFirst(row['list_id'] as String,
            row['id'] as String, UpdateListItemRequest(checked: to));
      } else {
        await repo.setItemsCheckedOfflineFirst(
            row['list_id'] as String, [repo.resolveItemId(row['id'] as String)],
            checked: to);
      }
      line.want['checked'] = to ? 1 : 0;
    }

    final back = s.chance(0.2);
    _do(
        '${checked ? 'tick' : 'untick'} ${line.name}'
        '${back ? ' and straight back' : ''}',
        [line], () async {
      final since = DateTime.now().subtract(const Duration(minutes: 1));
      await set(checked);
      if (!back) return;
      await set(!checked);
      await repo.withdrawQueuedPurchases([row['id'] as String], since: since);
    });
  }

  void edit() {
    final on = _pickLine();
    if (on == null) return;
    final (line, row) = on;
    final listId = row['list_id'] as String, id = row['id'] as String;
    if (line.mine && s.chance(0.3)) {
      final to = _name('renamed');
      line.renamingTo = to;
      _do('rename ${line.name} to $to', [line], () async {
        await repo.updateItemOfflineFirst(
            listId, id, UpdateListItemRequest(name: to));
        line.name = to;
      });
      return;
    }
    final quantity = 3.0 + random.nextInt(20);
    _do('${line.name}: $quantity', [line], () async {
      await repo.updateItemOfflineFirst(
          listId, id, UpdateListItemRequest(quantity: quantity));
      line.want['quantity'] = quantity;
    });
  }

  void delete() {
    final on = _pickLine();
    if (on == null) return;
    final (line, row) = on;
    ListItem? was;
    _do('delete ${line.name}', [line], () async {
      final id = repo.resolveItemId(row['id'] as String);
      was = (await repo.getItemsByListOnce(row['list_id'] as String))
          .where((i) => i.id == id)
          .firstOrNull;
      await repo.deleteItemOfflineFirst(row['list_id'] as String, id);
      line.state = _Is.gone;
    });
    undo.add((
      on: [line],
      step: () async {
        final item = was;
        if (item == null || line.state != _Is.gone) return;
        await repo.restoreItemsOfflineFirst(item.listId, [item]);
        line.state = _Is.onTheList;
      }
    ));
  }

  void clear() {
    final on = _pickList();
    if (on == null) return;
    final (list, listId) = on;
    // Everything ticked on it goes, so nothing on it may be half way.
    final its = [
      for (final line in lines)
        if (line.list == list) line
    ];
    if (its.any((line) => line.busy > 0)) return;
    ClearedListItems? cleared;
    final all = s.chance(0.3);
    _do('clear ${all ? 'all of ' : ''}${list.name}', its, () async {
      cleared = await repo.clearItemsOfflineFirst(listId, onlyChecked: !all);
      final names = {for (final item in cleared!.items) item.name};
      for (final line in its) {
        if (names.contains(line.name)) line.state = _Is.gone;
      }
    });
    undo.add((
      on: its,
      step: () async {
        final gone = cleared;
        if (gone == null || gone.items.isEmpty) return;
        final names = {for (final item in gone.items) item.name};
        await repo.restoreItemsOfflineFirst(listId, gone.items);
        for (final line in its) {
          // One a housemate has taken off since stays theirs.
          if (names.contains(line.name) && line.state == _Is.gone) {
            line.state = _Is.onTheList;
          }
        }
      }
    ));
  }

  void undoLast() {
    if (undo.isEmpty) return;
    final (:on, :step) = undo.removeLast();
    if (on.any((line) =>
        line.busy > 0 ||
        line.list.busy > 0 ||
        line.list.state != _Is.onTheList)) {
      return;
    }
    _do('undo, for $on', on, step);
  }

  void reorder() {
    final on = _pickList();
    if (on == null) return;
    final (list, listId) = on;
    final ids = [
      for (final row in rows)
        if (row['list_id'] == listId) row['id'] as String
    ]..shuffle(random);
    if (ids.length < 2) return;
    _do('reorder ${list.name}', const [],
        () => repo.reorderItemsOfflineFirst(listId, ids));
  }

  void newList() {
    final list = _List(_name('list'), mine: true);
    lists.add(list);
    _do('new list ${list.name}', const [], () async {
      await repo.createListOfflineFirst(
          CreateListRequest(groupId: SyncServer.groupId, name: list.name));
    }, list: list);
  }

  void renameList() {
    final on = _pickList(where: (l) => l.mine);
    if (on == null) return;
    final (list, listId) = on;
    final to = _name('relisted');
    list.renamingTo = to;
    _do('rename list ${list.name} to $to', const [], () async {
      await repo.updateListOfflineFirst(listId, UpdateListRequest(name: to));
      list.name = to;
    }, list: list);
  }

  void deleteList() {
    final on = _pickList(where: (l) => l.mine);
    if (on == null) return;
    final (list, listId) = on;
    if (lines.any((l) => l.list == list && l.busy > 0)) return;
    final archive = s.chance(0.5);
    _do('${archive ? 'archive' : 'delete'} list ${list.name}', const [],
        () async {
      if (archive) {
        await repo.archiveListOfflineFirst(listId);
      } else {
        await repo.deleteListOfflineFirst(listId);
      }
      list.state = _Is.gone;
    }, list: list);
  }

  // -- the housemate, on the server ------------------------------------------

  void housemate() {
    final list = s.pick(api.openLists.toList());
    final listId = list['id'] as String;
    final model = lists.where((l) => l.name == list['name']).firstOrNull;
    if (model == null || model.state != _Is.onTheList || model.busy > 0) return;
    SyncReply ask(String method, String path, [Map<String, dynamic>? body]) =>
        s.server.handle(SyncRequest(method, path,
            body: body, client: 'sam', user: SyncServer.sam));
    final items = api.itemsOf(listId);
    final roll = random.nextInt(10);
    if (roll < 5 || items.isEmpty) {
      final line = _Line(_name('sam'), model, mine: false);
      lines.add(line);
      s.note('sam: add ${line.name}');
      ask('POST', '/lists/$listId/items', {'name': line.name, 'quantity': 1});
      return;
    }
    final item = s.pick(items);
    final line = lines.where((l) => l.name == item['name']).firstOrNull;
    if (line == null) return;
    final path = '/lists/$listId/items/${item['id']}';
    if (roll < 8) {
      final note = _name('note');
      s.note('sam: ${line.name} note $note');
      ask('PATCH', path, {'note': note});
    } else if (line.busy == 0) {
      s.note('sam: delete ${line.name}');
      line
        ..state = _Is.theirs
        ..deletedByThem = true;
      ask('DELETE', path);
    }
  }

  // -- the run ---------------------------------------------------------------

  Future<void> step() async {
    final roll = random.nextInt(100);
    final list = _pickList();
    if (roll < 18) {
      add(count: s.chance(0.3) ? 2 + random.nextInt(4) : 1);
    } else if (roll < 21) {
      addMore();
    } else if (roll < 31) {
      tick();
    } else if (roll < 37) {
      edit();
    } else if (roll < 42) {
      delete();
    } else if (roll < 44) {
      clear();
    } else if (roll < 48) {
      undoLast();
    } else if (roll < 51) {
      reorder();
    } else if (roll < 53) {
      newList();
    } else if (roll < 55) {
      renameList();
    } else if (roll < 56) {
      deleteList();
    } else if (roll < 66) {
      housemate();
    } else if (roll < 78) {
      if (list == null) return;
      final (model, listId) = list;
      switch (random.nextInt(4)) {
        case 0:
          _background('refresh detail ${model.name}',
              () => repo.refreshListDetail(listId));
        case 1:
          _background('refresh trip',
              () => repo.refreshShoppingTrip(SyncServer.groupId, [listId]));
        default:
          _background(
              'refresh items ${model.name}', () => repo.refreshItems(listId));
      }
    } else if (roll < 82) {
      _background('refresh lists', () => repo.refreshLists(SyncServer.groupId));
    } else if (roll < 92) {
      _background('drain', repo.drainOutboxOnce);
    } else if (roll < 96) {
      s.weather = Weather.random(random);
      s.note('weather: ${s.weather}');
    } else if (roll < 98) {
      s.device.slowness = s.chance(0.5) ? 0 : random.nextInt(120);
      s.note('slowness: ${s.device.slowness}');
    } else {
      s.note('=== the app is killed and started again');
      await s.device.restart();
      adoptWhatWasWritten();
      _last = Future<void>.value();
      unawaited(start());
    }
  }

  void play() {
    s.server.handle(SyncRequest('POST', '/lists',
        body: {'group_id': SyncServer.groupId, 'name': 'Groceries'}));
    s.deliverEvents();
    lists.add(_List('Groceries'));
    s.invariant = check;
    s.play(() async {
      _last = Future<void>.value();
      await start();
      await s.wait(500);
      final steps = 30 + random.nextInt(60);
      for (var i = 0; i < steps; i++) {
        await step();
        // Mostly on top of each other, now and then with a pause.
        final pause = random.nextInt(10);
        await s.wait(pause < 5
            ? random.nextInt(8)
            : pause < 9
                ? random.nextInt(400)
                : random.nextInt(12000));
      }
      await settle();
    });
  }

  /// Groceries with a line "milk" of Sam's, read here; [body] gets the list's
  /// and the line's id.
  void _withMilk(Future<void> Function(String listId, String milk) body) {
    _withGroceries(() async {
      final listId = api.openLists.single['id'] as String;
      _sam('POST', '/lists/$listId/items', {'name': 'milk', 'quantity': 1});
      await repo.refreshItems(listId);
      await s.wait(2000);
      await body(listId, api.liveItems.single['id'] as String);
    });
  }

  void _sam(String method, String path, [Map<String, dynamic>? body]) =>
      s.server.handle(SyncRequest(method, path,
          body: body, client: 'sam', user: SyncServer.sam));

  /// A tick meets a housemate's note (409) and goes again, by when its line
  /// is deleted. The undo, [after] milliseconds later, puts the line back as
  /// it was: ticked, and with the note.
  void playUndoOfMissedTick(int after) => _withMilk((listId, milk) async {
        _sam('PATCH', '/lists/$listId/items/$milk', {'note': 'oat'});
        await repo.updateItemOfflineFirst(
            listId, milk, const UpdateListItemRequest(checked: true));
        final was = (await repo.getItemsByListOnce(listId)).single;
        await repo.deleteItemOfflineFirst(listId, milk);
        _background('drain', repo.drainOutboxOnce);
        await s.wait(after);
        await repo.restoreItemsOfflineFirst(listId, [was]);
        await settle();
        expect(api.liveItems.single, containsPair('checked', true));
        expect(api.liveItems.single, containsPair('note', 'oat'));
      });

  /// An amount goes onto a line a housemate deleted, which makes a new line;
  /// the undone delete queued behind it must not put the old one back too.
  void playUndoAfterTheirDelete() => _withMilk((listId, milk) async {
        s.weather = const Weather(lostRequest: 1, latency: 300);
        await repo.addItemAmountOfflineFirst(listId, name: 'milk', amount: 2);
        final was = (await repo.getItemsByListOnce(listId)).single;
        // While something is on its way, an undo takes nothing back.
        _background('drain', repo.drainOutboxOnce);
        await s.wait(100);
        await repo.deleteItemOfflineFirst(listId, milk);
        await repo.restoreItemsOfflineFirst(listId, [was]);
        _sam('DELETE', '/lists/$listId/items/$milk');
        await settle();
        expect(api.liveItems, hasLength(1));
      });

  /// Deleted, put back, added to, deleted again and put back again, all
  /// before anything but the first delete went out: one line, all of it.
  void playUndoTwice() => _withMilk((listId, milk) async {
        Future<ListItem> line() async =>
            (await repo.getItemsByListOnce(listId)).single;
        final first = await line();
        await repo.deleteItemOfflineFirst(listId, milk);
        await repo.drainOutboxOnce();
        await s.wait(2000);
        s.weather = const Weather(offline: true);
        await repo.restoreItemsOfflineFirst(listId, [first]);
        await repo.addItemAmountOfflineFirst(listId, name: 'milk', amount: 2);
        final second = await line();
        await repo.deleteItemOfflineFirst(listId, milk);
        await repo.restoreItemsOfflineFirst(listId, [second]);
        await settle();
        expect(api.liveItems.single, containsPair('quantity', 3));
      });

  /// Two amounts set in a row meet a housemate's note, and the answer is
  /// lost: the second one is on the server when they go again, and is no
  /// clash with the first.
  void playOwnLaterEdit() => _withMilk((listId, milk) async {
        _sam('PATCH', '/lists/$listId/items/$milk', {'note': 'oat'});
        for (final quantity in [20.0, 17.0]) {
          await repo.updateItemOfflineFirst(
              listId, milk, UpdateListItemRequest(quantity: quantity));
        }
        s.weather = const Weather(lostReply: 1);
        await repo.drainOutboxOnce();
        await s.wait(60000);
        await settle();
        expect(api.liveItems.single, containsPair('quantity', 17));
      });

  /// The news of our own delete comes late, to a run of the app that no longer
  /// knows it for its own: the line was put back and renamed since.
  void playLateNewsOfAnUndoneDelete() => _withMilk((listId, milk) async {
        final was = (await repo.getItemsByListOnce(listId)).single;
        await repo.deleteItemOfflineFirst(listId, milk);
        await repo.drainOutboxOnce();
        await s.wait(2000);
        await repo.restoreItemsOfflineFirst(listId, [was]);
        await repo.drainOutboxOnce();
        await s.wait(2000);
        s.weather = const Weather(offline: true);
        await repo.updateItemOfflineFirst(
            listId, milk, const UpdateListItemRequest(name: 'oat milk'));
        s.device.run.live.add(SseEvent(
            type: 'list:item_deleted',
            groupId: SyncServer.groupId,
            payload: {'list_id': listId, 'item_id': milk}));
        await s.wait(100);
        expect((await repo.getItemsByListOnce(listId)).single.name, 'oat milk');
      });

  /// A tick, taken back, meets a housemate's note (409); the amount added
  /// after it goes out in the same request. The copy the 409 brings is from
  /// before that amount, which never leaves the screen.
  void playAmountAfterAMetTick() => _withMilk((listId, milk) async {
        _sam('PATCH', '/lists/$listId/items/$milk', {'note': 'oat'});
        for (final checked in [true, false]) {
          await repo.updateItemOfflineFirst(
              listId, milk, UpdateListItemRequest(checked: checked));
        }
        await repo.addItemAmountOfflineFirst(listId, name: 'milk', amount: 2);
        final shown = <Object?>[];
        s.invariant = () => shown.add(rows.single['quantity']);
        await repo.drainOutboxOnce();
        await s.wait(60000);
        expect(shown, everyElement(3));
        expect(rows.single, containsPair('note', 'oat'));
      });

  /// More of a line Sam has just deleted: the server makes a new line of it,
  /// and the news of that one is here before the answer. It is never on the
  /// list beside the old one.
  void playAmountOntoADeletedLine() => _withMilk((listId, milk) async {
        await repo.addItemAmountOfflineFirst(listId, name: 'milk', amount: 2);
        _sam('DELETE', '/lists/$listId/items/$milk');
        await repo.refreshItems(listId);
        s.deliverEvents();
        s.weather = const Weather(latency: 1500);
        final shown = <int>{};
        s.invariant = () => shown.add(rows.length);
        await repo.drainOutboxOnce();
        await s.wait(60000);
        expect(shown, {1});
        expect(rows.single, containsPair('quantity', 2));
        expect(rows.single['id'], isNot(milk));
      });

  /// Two refreshes at once, answered in either order, and a line of Sam's
  /// [after] milliseconds into them, which the app is told of live: it shows,
  /// without anyone asking again.
  void playCrossingRefreshes(int after) => _withMilk((listId, milk) async {
        s.deliverEvents();
        s.weather = const Weather(latency: 1500);
        _background('one', () => repo.refreshItems(listId));
        _background('two', () => repo.refreshItems(listId));
        await s.wait(after);
        _sam('POST', '/lists/$listId/items', {'name': 'ice', 'quantity': 1});
        await s.wait(60000);
        expect({
          for (final item in await repo.getItemsByListOnce(listId)) item.name
        }, {
          'milk',
          'ice'
        });
      });

  /// A line taken off a list made here before either went out, and put back
  /// once the list has: it goes to that list, a restart later too.
  void playUndoAfterTheListWent() => _withGroceries(() async {
        s.weather = const Weather(offline: true);
        final made = await repo.createListOfflineFirst(
            CreateListRequest(groupId: SyncServer.groupId, name: 'Party'));
        final ice = await repo.createItemOfflineFirst(
            made.id, const CreateListItemRequest(name: 'ice'));
        await repo.deleteItemOfflineFirst(made.id, ice.id);
        s.weather = Weather.good;
        await repo.drainOutboxOnce();
        await s.wait(2000);
        await repo.restoreItemsOfflineFirst(made.id, [ice]);
        await s.device.restart();
        await start();
        await settle();
        expect(api.liveItems.single, containsPair('name', 'ice'));
      });

  /// A list whose create was answered on a second try: a housemate has put
  /// something on it since the first.
  void playSecondAnswer() => _withGroceries(() async {
        s.weather = const Weather(lostReply: 1);
        await repo.createListOfflineFirst(
            CreateListRequest(groupId: SyncServer.groupId, name: 'Party'));
        await repo.drainOutboxOnce();
        await s.wait(60000);
        final listId = api.openLists
            .singleWhere((list) => list['name'] == 'Party')['id'] as String;
        s.server.listeners.clear();
        _sam('POST', '/lists/$listId/items', {'name': 'ice', 'quantity': 1});
        await settle();
        expect((await repo.getItemsByListOnce(listId)).single.name, 'ice');
      });

  /// The web app open in two tabs on one database: both send what is queued
  /// and both read the server, in any order.
  void playInTwoTabs() {
    s.mode = 'in two tabs';
    _withGroceries(() async {
      final tab = s.device.run.otherTab;
      final container = ProviderContainer(
          overrides: [dioProvider.overrideWithValue(tab.dio)]);
      final other = ListRepository(
          db: tab.db,
          remote: await container.read(_service.future),
          uuid: s.uuid,
          onLocalWrite: () {})
        ..syncsLists = true;
      if (s.server.tells) {
        s.deliverEvents();
        other.listenSseForTest(tab.live.stream, SyncServer.groupId);
      }
      for (var i = 0; i < 40; i++) {
        final roll = random.nextInt(10);
        final list = _pickList();
        if (roll < 4) {
          add();
        } else if (roll < 7) {
          // Often at the same moment.
          _background('this tab sends', repo.drainOutboxOnce);
          if (s.chance(0.7)) {
            _background('the other sends', other.drainOutboxOnce);
          }
        } else if (roll < 9 && list != null) {
          _background(
              'a tab reads', () => s.pick([repo, other]).refreshItems(list.$2));
        } else {
          s.weather = Weather.random(random);
          s.note('weather: ${s.weather}');
        }
        await s.wait(random.nextInt(300));
      }
      await settle();
    });
  }

  /// Signed out with requests on their way: the device stays empty, whatever
  /// answers come in, and nothing the person made is taken off the server.
  void playSignOut() {
    s.mode = 'signed out';
    _withGroceries(() async {
      for (var i = 0; i < 12; i++) {
        if (s.chance(0.7)) {
          s.chance(0.8) ? add() : newList();
        } else {
          _background('drain', repo.drainOutboxOnce);
        }
        await s.wait(random.nextInt(40));
      }
      await _last;
      s.invariant = null;
      _background('drain', repo.drainOutboxOnce);
      _background('refresh', () => repo.refreshLists(SyncServer.groupId));
      await s.wait(random.nextInt(60));
      s.note('=== signed out');
      s.signedOut = true;
      await s.device.run.db.clearAllUserData();
      await s.wait(120000);
      for (final table in ['lists_table', 'list_items_table', 'outbox_ops']) {
        expect(rowsOf('SELECT * FROM $table'), isEmpty,
            reason: 'the next person here must not see it');
      }
      final made = api.creates.values.fold(0, (a, b) => a + b);
      expect(api.liveItems, hasLength(made),
          reason: 'signing out deletes nothing on the server');
    });
  }

  void _withGroceries(Future<void> Function() body) {
    if (s.mode.isEmpty) s.mode = 'by hand';
    s.server.handle(SyncRequest('POST', '/lists',
        body: {'group_id': SyncServer.groupId, 'name': 'Groceries'}));
    lists.add(_List('Groceries'));
    s.invariant = check;
    s.play(() async {
      _last = Future<void>.value();
      await start();
      await s.wait(500);
      await body();
    });
  }

  Future<void> settle() async {
    s.note('=== all is well again');
    s.weather = Weather.good;
    s.device.slowness = 0;
    await _last;
    List<Map<String, Object?>> queued() => rowsOf(
        'SELECT type, entity_id, attempt_count, last_error, payload_json '
        'FROM outbox_ops');
    // What was under way comes in or fails. The app reads the lists again
    // when its launch could not, and with the next drain what an event or a
    // screen asked for in vain.
    await s.wait(60000);
    if (!_launchLanded) await _readAll(repo);
    var i = 0;
    do {
      await repo.drainOutboxOnce();
      await s.wait(60000);
    } while (++i < 40 && queued().isNotEmpty);
    expect(queued(), isEmpty, reason: 'a change never went out');
    await s.wait(60000);
    expect(rowsOf('SELECT * FROM conflicts WHERE resolved_at IS NULL'), isEmpty,
        reason: 'nobody changed the same thing two ways');
    expect(s.server.keysWithAnotherBody, isEmpty);
    expect(s.server.unknownPaths, isEmpty);

    final onServer = <String, List<Map<String, dynamic>>>{};
    for (final item in api.liveItems) {
      (onServer[item['name'] as String] ??= []).add(item);
    }
    for (final line in lines) {
      final found = onServer[line.name] ?? const [];
      if (line.list.state != _Is.onTheList) continue;
      switch (line.state) {
        case _Is.onTheList:
          expect(found, hasLength(1),
              reason: '"${line.name}" is on the server once');
          for (final MapEntry(:key, :value) in line.want.entries) {
            final there = found.single[key];
            expect(there is bool ? (there ? 1 : 0) : there, value,
                reason: '"${line.name}" $key on the server');
          }
        case _Is.gone:
          expect(found, isEmpty,
              reason: '"${line.name}" is off the list on the server');
        case _Is.theirs:
          expect(found.length, lessThan(2));
      }
    }
    for (final list in lists) {
      expect(api.openLists.where((l) => l['name'] == list.name),
          hasLength(list.state == _Is.onTheList ? 1 : 0),
          reason: 'list "${list.name}" on the server');
    }

    // The device, as it stands, shows what the server has.
    // (Two lines at one place may stand either way round until it is read.)
    expectSame('without asking again', inOrder: false);
    await repo.refreshLists(SyncServer.groupId);
    for (final list in api.openLists) {
      await repo.refreshItems(list['id'] as String);
    }
    expectSame('after a refresh');
  }

  void expectSame(String when, {bool inOrder = true}) {
    expect({
      for (final row in rowsOf('SELECT id FROM lists_table')) row['id']
    }, {
      for (final l in api.openLists) l['id']
    }, reason: 'the lists $when');
    for (final list in api.openLists) {
      final there = [
        for (final i in api.itemsOf(list['id'] as String))
          '${i['id']} ${i['name']} ${i['checked'] == true ? 1 : 0} '
              '${(i['quantity'] as num).toDouble()} "${i['note']}"'
      ];
      final mine = rows.where((r) => r['list_id'] == list['id']).toList()
        ..sort((a, b) {
          final by = (a['position'] as int).compareTo(b['position'] as int);
          return by != 0
              ? by
              : (a['id'] as String).compareTo(b['id'] as String);
        });
      final here = [
        for (final i in mine)
          '${i['id']} ${i['name']} ${i['checked']} '
              '${i['quantity']} "${i['note']}"'
      ];
      expect(here, inOrder ? there : unorderedEquals(there),
          reason: '"${list['name']}" $when');
    }
  }
}

void main() {
  Logger.level = Level.off;
  // Every run of the app opens the one database anew.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  for (final seed in fuzzSeeds(40)) {
    test('nothing on a list is lost or doubled (seed $seed)',
        () => _Lists(seed).play());
    test('nor with a server that says what changed (seed $seed)',
        () => _Lists(seed, tells: true).play());
  }
  test('an undone delete brings back the tick that met the line deleted', () {
    for (var after = 0; after < 600; after += 20) {
      _Lists(after + 1).playUndoOfMissedTick(after);
    }
  });
  test('an undone delete does not bring a line back beside its new one',
      () => _Lists(2001).playUndoAfterTheirDelete());
  test('a line deleted and put back twice keeps the amount added between',
      () => _Lists(2002).playUndoTwice());
  test('an older edit of ours is no clash with a newer one',
      () => _Lists(2003).playOwnLaterEdit());
  test('the late news of a delete undone since takes no line away',
      () => _Lists(2006).playLateNewsOfAnUndoneDelete());
  test('an older copy a clash brings does not take an amount back',
      () => _Lists(2007).playAmountAfterAMetTick());
  test('more of a line deleted meanwhile is never there twice', () {
    for (var seed = 2008; seed < 2048; seed++) {
      _Lists(seed, tells: seed.isEven).playAmountOntoADeletedLine();
    }
  });
  test("a housemate's line shows whatever refreshes it crosses", () {
    for (var after = 0; after < 1500; after += 15) {
      _Lists(after + 1).playCrossingRefreshes(after);
      _Lists(after + 1, tells: true).playCrossingRefreshes(after);
    }
  });
  test('a line put back after its list went out goes to that list',
      () => _Lists(2004).playUndoAfterTheListWent());
  test('a list answered on a second try shows what a housemate put on it',
      () => _Lists(2005).playSecondAnswer());
  for (final seed in fuzzSeeds(6)) {
    test('nothing is lost or doubled in two tabs (seed $seed)', () {
      AppDatabase.tabsShareDatabase = true;
      addTearDown(() => AppDatabase.tabsShareDatabase = false);
      _Lists(seed).playInTwoTabs();
    });
    test('nor in two tabs that are told what changed (seed $seed)', () {
      AppDatabase.tabsShareDatabase = true;
      addTearDown(() => AppDatabase.tabsShareDatabase = false);
      _Lists(seed, tells: true).playInTwoTabs();
    });
    for (final tells in [false, true]) {
      test('nothing comes back after a sign-out (seed $seed, told: $tells)',
          () => _Lists(seed, tells: tells).playSignOut());
    }
  }
}
