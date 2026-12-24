// The promise never_lost_lists_test.dart holds the lists to, for money,
// chores, meals, notes and recipes: what a person adds, edits or deletes is
// never lost, doubled, brought back or reverted, whatever the timing. What
// the screens read is watched all along; at the end the device, without
// asking again, shows exactly what the server has.

import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart' show AppDatabase;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/sync_harness.dart';
import '../support/sync_server.dart';

const _group = SyncServer.groupId;
const _me = SyncServer.me;
final _date = DateTime.utc(2026, 12, 20);

/// One thing on screen: its id, what names it and the one value edited here.
typedef _Seen = ({String id, String name, String value});

/// A feature as this test drives it: its repository over one app run.
abstract class _Feature {
  String get label;
  RowsApi api();
  _Seen onServer(Map<String, dynamic> row);

  /// What a housemate posts.
  Map<String, dynamic> body(String name, String value);
  bool get editable => true;
  String newName(int n) => '$label$n';
  String newValue(int n) => '${n + 1}';

  /// Whether a refresh takes off what a housemate deleted.
  bool get dropsWhatIsGone => true;

  Future<void> open(AppRun run, Future<T> Function<T>(Create<T>) service,
      void Function() onLocalWrite);
  Future<List<_Seen>> shown();

  /// False while the screen still waits for its first answer.
  Future<bool> hasRead() async => true;
  Future<void> refresh();
  Future<void> drain();
  Future<void> add(String name, String value);
  Future<void> edit(String id, {String? name, String? value});
  Future<void> remove(String id);
}

typedef Create<T> = Future<T> Function(Ref ref);

class _Expenses extends _Feature {
  late FinanceRepository repo;

  @override
  String get label => 'expense';
  @override
  RowsApi api() => RowsApi('/expenses', also: _summary);
  static const _summary = {
    '/finance/summary': {'balances': [], 'reimbursements': []},
  };
  @override
  _Seen onServer(Map<String, dynamic> row) => (
        id: row['id'] as String,
        name: row['description'] as String,
        value: '${row['amount']}',
      );
  @override
  Map<String, dynamic> body(String name, String value) => _create(name, value)
      .toJson()
      .map((key, value) => MapEntry(key, key == 'payer_id' ? 'sam' : value));

  CreateExpenseRequest _create(String name, String value) =>
      CreateExpenseRequest(
        groupId: _group,
        payerId: _me,
        amount: int.parse(value),
        baseAmount: int.parse(value),
        description: name,
        date: _date,
      );

  @override
  Future<void> open(run, service, onLocalWrite) async {
    repo = FinanceRepository(
        db: run.db,
        uuid: run.device.scenario.uuid,
        remote: await service(FinanceService.create),
        onLocalWrite: onLocalWrite);
  }

  @override
  Future<List<_Seen>> shown() async => [
        for (final e in await repo.getExpensesByGroupOnce(_group))
          (id: e.id, name: e.description, value: '${e.amount}'),
      ];
  @override
  Future<void> refresh() => repo.refreshGroup(_group);
  @override
  Future<void> drain() => repo.drainOutboxOnce();
  @override
  Future<void> add(String name, String value) =>
      repo.createExpenseOfflineFirst(_create(name, value));
  @override
  Future<void> edit(String id, {String? name, String? value}) =>
      repo.updateExpenseOfflineFirst(
          id,
          UpdateExpenseRequest(
              description: name,
              amount: value == null ? null : int.parse(value)));
  @override
  Future<void> remove(String id) => repo.deleteExpenseOfflineFirst(id);
}

/// Payments have no name: the amount is unique here.
class _Payments extends _Expenses {
  @override
  String get label => 'payment';
  @override
  bool get editable => false;
  @override
  String newName(int n) => '${1000 + n}';
  @override
  String newValue(int n) => 'pending';
  @override
  RowsApi api() => RowsApi('/finance/settlements', also: _Expenses._summary);
  @override
  _Seen onServer(Map<String, dynamic> row) => (
        id: row['id'] as String,
        name: '${row['amount']}',
        value: row['status'] as String? ?? 'pending',
      );
  @override
  Map<String, dynamic> body(String name, String value) => {
        ...CreateSettlementRequest(
                groupId: _group,
                fromUserId: SyncServer.sam,
                toUserId: _me,
                amount: int.parse(name))
            .toJson(),
        'group_id': _group,
      };
  @override
  Future<List<_Seen>> shown() async => [
        for (final p in await repo.getSettlementsOnce(_group))
          (id: p.id, name: '${p.amount}', value: p.status.name),
      ];
  @override
  Future<void> refresh() => repo.loadSettlements(_group);
  @override
  Future<void> add(String name, String value) =>
      repo.recordSettlementOfflineFirst(
          groupId: _group,
          createdBy: _me,
          req: CreateSettlementRequest(
              groupId: _group,
              fromUserId: _me,
              toUserId: SyncServer.sam,
              amount: int.parse(name)));
  @override
  Future<void> remove(String id) =>
      repo.cancelSettlementOfflineFirst(_group, id);
}

class _Bills extends _Expenses {
  @override
  String get label => 'bill';
  @override
  RowsApi api() => RowsApi('/recurring-expenses', also: _Expenses._summary);
  @override
  Map<String, dynamic> body(String name, String value) =>
      _bill(name, value).toJson();

  CreateRecurringExpenseRequest _bill(String name, String value) =>
      CreateRecurringExpenseRequest(
          groupId: _group,
          payerId: _me,
          amount: int.parse(value),
          description: name,
          nextDue: _date);

  @override
  Future<List<_Seen>> shown() async => [
        for (final e in await repo.getRecurringExpensesOnce(_group) ?? const [])
          (id: e.id, name: e.description, value: '${e.amount}'),
      ];
  @override
  Future<void> refresh() => repo.loadRecurringExpenses(_group);
  @override
  Future<void> add(String name, String value) =>
      repo.createRecurringExpenseOfflineFirst(_bill(name, value));
  @override
  Future<void> edit(String id, {String? name, String? value}) =>
      repo.updateRecurringExpenseOfflineFirst(
          _group,
          id,
          UpdateRecurringExpenseRequest(
              description: name,
              amount: value == null ? null : int.parse(value)));
  @override
  Future<void> remove(String id) =>
      repo.deleteRecurringExpenseOfflineFirst(_group, id);
}

class _Chores extends _Feature {
  late ChoreRepository repo;

  @override
  String get label => 'chore';
  @override
  RowsApi api() => RowsApi('/chores',
      listPath: '/chores/current',
      seen: (row) => {
            'chore': row,
            'pending_assignment': null,
            'last_assignment': null,
            'due_status': 'unscheduled',
          });
  @override
  _Seen onServer(Map<String, dynamic> row) => (
        id: row['id'] as String,
        name: row['name'] as String,
        value: row['description'] as String? ?? '',
      );
  @override
  Map<String, dynamic> body(String name, String value) =>
      CreateChoreRequest(groupId: _group, name: name, description: value)
          .toJson();

  @override
  Future<void> open(run, service, onLocalWrite) async {
    repo = ChoreRepository(
        db: run.db,
        uuid: run.device.scenario.uuid,
        remote: await service(ChoreService.create),
        onLocalWrite: onLocalWrite);
  }

  @override
  Future<List<_Seen>> shown() async => [
        for (final c in await repo.getCurrentChoresOnce(_group))
          (
            id: c.chore.id,
            name: c.chore.name,
            value: c.chore.description ?? '',
          ),
      ];
  @override
  Future<void> refresh() => repo.refreshCurrentChores(_group);
  @override
  Future<void> drain() => repo.drainOutboxOnce();
  @override
  Future<void> add(String name, String value) => repo.createOfflineFirst(
      CreateChoreRequest(groupId: _group, name: name, description: value));
  @override
  Future<void> edit(String id, {String? name, String? value}) async {
    final now = (await repo.getCachedChore(_group, id))!.chore;
    await repo.updateOfflineFirst(
        now,
        UpdateChoreRequest(
            name: name ?? now.name, description: value ?? now.description));
  }

  @override
  Future<void> remove(String id) =>
      repo.deleteOfflineFirst(id, groupId: _group);
}

/// A meal is named by the recipe it is of; its servings are edited.
class _Meals extends _Feature {
  late MealPlanRepository repo;
  static const _from = '2026-12-14', _to = '2026-12-27';

  @override
  String get label => 'meal';
  @override
  String newName(int n) =>
      '77777777-7777-4777-8777-${n.toString().padLeft(12, '0')}';
  @override
  RowsApi api() => RowsApi('/meal-plans');
  @override
  _Seen onServer(Map<String, dynamic> row) => (
        id: row['id'] as String,
        name: row['recipe_id'] as String,
        value: '${row['servings']}',
      );
  @override
  Map<String, dynamic> body(String name, String value) =>
      _meal(name, value).toJson();

  CreateMealPlanRequest _meal(String name, String value) =>
      CreateMealPlanRequest(
          groupId: _group,
          date: '2026-12-20',
          entry: RecipeMeal(name),
          servings: int.parse(value));

  @override
  Future<void> open(run, service, onLocalWrite) async {
    MealPlanRepository.startAnew();
    repo = MealPlanRepository(
        db: run.db,
        uuid: run.device.scenario.uuid,
        remote: await service(MealPlanService.create),
        onLocalWrite: onLocalWrite);
  }

  Future<List<MealPlan>> _plans() async =>
      await repo.getCached(_group, from: _from, to: _to) ?? const [];
  @override
  Future<bool> hasRead() async =>
      await repo.getCached(_group, from: _from, to: _to) != null;

  @override
  Future<List<_Seen>> shown() async => [
        for (final m in await _plans())
          (id: m.id, name: m.cookedRecipeId!, value: '${m.servings}'),
      ];
  @override
  Future<void> refresh() => repo.load(_group, from: _from, to: _to);
  @override
  Future<void> drain() => repo.drainOutboxOnce();
  @override
  Future<void> add(String name, String value) =>
      repo.createOfflineFirst(_meal(name, value));

  Future<MealPlan> _plan(String id) async => (await _plans()).firstWhere(
      (m) => m.id == id || m.id == MealPlanRepository.resolveId(id));

  @override
  Future<void> edit(String id, {String? name, String? value}) async {
    await repo.updateOfflineFirst(
        await _plan(id),
        UpdateMealPlanRequest(
            recipeId: name, servings: value == null ? null : int.parse(value)));
  }

  @override
  Future<void> remove(String id) async =>
      repo.deleteOfflineFirst(await _plan(id));
}

/// A note is named by its words; its colour is edited.
class _Notes extends _Feature {
  late PinwallRepository repo;

  @override
  String get label => 'note';
  @override
  RowsApi api() => RowsApi('/pinwall/posts');
  @override
  _Seen onServer(Map<String, dynamic> row) => (
        id: row['id'] as String,
        name: row['content'] as String,
        value: row['color'] as String? ?? '',
      );
  @override
  Map<String, dynamic> body(String name, String value) =>
      {'group_id': _group, 'content': name, 'color': value};
  @override
  String newValue(int n) => n == 0 ? '' : 'colour$n';

  @override
  Future<void> open(run, service, onLocalWrite) async {
    repo = PinwallRepository(
        db: run.db,
        uuid: run.device.scenario.uuid,
        remote: await service(PinwallService.create),
        onLocalWrite: onLocalWrite);
  }

  @override
  Future<List<_Seen>> shown() async => [
        for (final p in await repo.getPostsOnce(_group))
          (id: p.id, name: p.content, value: p.color ?? ''),
      ];
  @override
  Future<void> refresh() => repo.refreshPosts(_group);
  @override
  Future<void> drain() => repo.drainOutboxOnce();
  @override
  Future<void> add(String name, String value) async {
    await repo.createPostOfflineFirst(_group, content: name, userId: _me);
    repo.noteLocalWrite();
  }

  @override
  Future<void> edit(String id, {String? name, String? value}) async {
    final now = (await repo.getPostsOnce(_group))
        .firstWhere((p) => p.id == id || p.id == repo.resolveId(id));
    await repo.updatePostOfflineFirst(_group, id,
        content: name ?? now.content,
        color: value ?? now.color ?? '',
        size: '');
    repo.noteLocalWrite();
  }

  @override
  Future<void> remove(String id) async {
    await repo.deletePostOfflineFirst(_group, id);
    repo.noteLocalWrite();
  }
}

class _Recipes extends _Feature {
  late RecipeRepository repo;

  @override
  String get label => 'recipe';
  @override
  RowsApi api() => RowsApi('/recipes');
  @override
  _Seen onServer(Map<String, dynamic> row) => (
        id: row['id'] as String,
        name: row['title'] as String,
        value: '${row['servings']}',
      );
  @override
  Map<String, dynamic> body(String name, String value) =>
      _recipe(name, value).toJson();

  CreateRecipeRequest _recipe(String name, String value) =>
      CreateRecipeRequest(title: name, servings: int.parse(value));

  @override
  Future<void> open(run, service, onLocalWrite) async {
    RecipeRepository.startAnew();
    repo = RecipeRepository(
        db: run.db,
        uuid: run.device.scenario.uuid,
        remote: await service(RecipeService.create),
        onLocalWrite: onLocalWrite);
  }

  @override
  Future<List<_Seen>> shown() async => [
        for (final r
            in (await repo.cachedRecipesPage())?.recipes ?? const <Recipe>[])
          (id: r.id, name: r.title, value: '${r.servings}'),
      ];
  @override
  Future<void> refresh() => repo.loadRecipesPage();
  @override
  Future<void> drain() => repo.drainOutboxOnce();
  @override
  Future<void> add(String name, String value) =>
      repo.createRecipeOfflineFirst(_recipe(name, value));
  @override
  Future<void> edit(String id, {String? name, String? value}) async {
    final now = (await repo.loadRecipeLocal(id))!;
    await repo.updateRecipeOfflineFirst(
        now,
        UpdateRecipeRequest(
            title: name, servings: value == null ? null : int.parse(value)));
  }

  @override
  Future<void> remove(String id) => repo.deleteRecipeOfflineFirst(id);

  /// The kitchen reads recipes by the page; none says which are gone.
  @override
  bool get dropsWhatIsGone => false;
}

class _Thing {
  _Thing(this.name, this.value, {this.mine = true});
  String name;
  String value;
  final bool mine;

  /// Taken off here; [theirs]: a housemate took it off, or may have.
  bool gone = false;
  bool theirs = false;

  /// On screen here once.
  bool seen = false;

  /// Changes on their way into the database, and how many there ever were.
  int busy = 0;
  int changes = 0;
  String? renamingTo;

  @override
  String toString() => name;
}

class _Things {
  _Things(this.feature, int seed) {
    api = feature.api();
    s = SyncScenario(seed, SyncServer([api]))..mode = feature.label;
  }

  final _Feature feature;
  late final RowsApi api;
  late final SyncScenario s;
  final things = <_Thing>[];
  int _named = 0;

  /// Made in [play], so it belongs to the scenario's own clock.
  late Future<void> _last;

  /// Makes a service the way the app does, over [run]'s network.
  Future<T> Function<T>(Create<T>) _service(AppRun run) {
    final container =
        ProviderContainer(overrides: [dioProvider.overrideWithValue(run.dio)]);
    return <T>(create) =>
        container.read(FutureProvider<T>((ref) => create(ref)).future);
  }

  Future<void> start() async {
    final run = s.device.run;
    // Some runs send each change a moment after it is made, others only when
    // a drain comes round.
    final live = s.chance(0.5);
    await feature.open(
      run,
      _service(run),
      () {
        if (!live) return;
        unawaited(s.wait(s.random.nextInt(1200)).then((_) async {
          if (run.alive) await feature.drain();
        }).catchError((Object _) {}));
      },
    );
    run.live.stream
        .listen((_) => _background('event refresh', feature.refresh));
    await adoptWhatWasWritten();
    _background('launch refresh', feature.refresh);
  }

  void _background(String what, Future<void> Function() work) {
    s.note('$what ...');
    unawaited(work().then<void>((_) => s.note('... $what done'),
        onError: (Object e) => s.note('... $what failed: ${e.runtimeType}')));
  }

  // -- what must hold --------------------------------------------------------

  /// What the screen reads, against what the person did. A thing changed while
  /// it was read is looked at the next time.
  Future<void> look() async {
    final run = s.device.run;
    final before = {
      for (final t in things)
        if (t.busy == 0) t: t.changes,
    };
    if (!await feature.hasRead()) return;
    final shown = await feature.shown();
    if (!run.alive) return;
    for (final t in things) {
      if (t.busy > 0 || before[t] != t.changes || t.theirs) continue;
      final its = shown.where((x) => x.name == t.name).toList();
      if (its.length > 1) fail('"$t" is shown twice: $its');
      if (t.gone) {
        if (its.isNotEmpty) fail('"$t", taken off here, is back: $its');
        continue;
      }
      if (its.isEmpty) {
        // A housemate's thing comes when it comes, and then stays.
        if (!t.mine && !t.seen) continue;
        fail('"$t" has gone missing');
      }
      t.seen = true;
      // Picked by the app as it is made (a note's colour), and kept.
      if (t.mine && t.value.isEmpty) t.value = its.single.value;
      if (t.mine && its.single.value != t.value) {
        fail('"$t" was set to ${t.value} and shows ${its.single.value}');
      }
    }
  }

  /// Looks whenever something was written.
  Future<void> watch() async {
    final run = s.device.run;
    s.invariant = () {
      if (!_written.isCompleted) _written.complete();
    };
    while (!_done && run.alive) {
      final written = _written = Completer<void>();
      await look();
      await written.future;
    }
  }

  Completer<void> _written = Completer<void>();

  bool _done = false;

  /// A kill can land before or after a change was written: what the database
  /// kept is what the person finds on the next start.
  Future<void> adoptWhatWasWritten() async {
    if (things.every((t) => t.busy == 0)) return;
    final shown = {for (final x in await feature.shown()) x.name: x};
    for (final t in things) {
      if (t.busy == 0) continue;
      t.busy = 0;
      t.changes++;
      final renamed = t.renamingTo;
      if (renamed != null && shown.containsKey(renamed)) t.name = renamed;
      final now = shown[t.name];
      t.gone = now == null;
      if (now != null) t.value = now.value;
    }
  }

  // -- the person ------------------------------------------------------------

  void _do(String what, _Thing on, Future<void> Function() work) {
    final run = s.device.run;
    s.note('person: $what');
    on.busy++;
    on.changes++;
    // Nobody waits for the last tap to be written before the next.
    final before = s.chance(0.6) ? _last : Future<void>.value();
    final previous = _last;
    final mine = before.then((_) => work()).then((_) {
      if (!run.alive) return;
      on.busy--;
      s.note('  written: $what');
    });
    _last = Future.wait([previous, mine]).then((_) {});
  }

  Future<(_Thing, _Seen)?> _pick() async {
    final shown = {for (final x in await feature.shown()) x.name: x};
    final open = [
      for (final t in things)
        if (t.mine &&
            t.busy == 0 &&
            !t.gone &&
            !t.theirs &&
            shown.containsKey(t.name))
          t,
    ];
    if (open.isEmpty) return null;
    final t = s.pick(open);
    return (t, shown[t.name]!);
  }

  void add() {
    final t = _Thing(feature.newName(++_named), feature.newValue(0));
    things.add(t);
    _do('add $t', t, () => feature.add(t.name, t.value));
  }

  Future<void> change() async {
    if (!feature.editable) return;
    final on = await _pick();
    if (on == null) return;
    final (t, row) = on;
    if (s.chance(0.3)) {
      final to = feature.newName(++_named);
      t.renamingTo = to;
      _do('rename $t to $to', t, () async {
        await feature.edit(row.id, name: to);
        t.name = to;
      });
      return;
    }
    final to = feature.newValue(++_named);
    _do('set $t to $to', t, () async {
      await feature.edit(row.id, value: to);
      t.value = to;
    });
  }

  Future<void> remove() async {
    final on = await _pick();
    if (on == null) return;
    final (t, row) = on;
    _do('remove $t', t, () async {
      await feature.remove(row.id);
      t.gone = true;
    });
  }

  void housemate() {
    SyncReply ask(String method, String path, [Map<String, dynamic>? body]) =>
        s.server.handle(SyncRequest(method, path,
            body: body, client: 'sam', user: SyncServer.sam));
    if (s.chance(0.3) && api.rows.isNotEmpty && feature.dropsWhatIsGone) {
      final row = feature.onServer(s.pick(api.rows.values.toList()));
      final t = things.where((t) => t.name == row.name).firstOrNull;
      if (t == null || t.busy > 0) return;
      s.note('sam: remove $t');
      t.theirs = true;
      ask('DELETE', '${api.base}/${row.id}');
      return;
    }
    final t =
        _Thing(feature.newName(++_named), feature.newValue(0), mine: false);
    things.add(t);
    s.note('sam: add $t');
    ask('POST', api.base, feature.body(t.name, t.value));
  }

  // -- the run ---------------------------------------------------------------

  Future<void> step() async {
    final roll = s.random.nextInt(100);
    if (roll < 24) {
      add();
    } else if (roll < 40) {
      await change();
    } else if (roll < 48) {
      await remove();
    } else if (roll < 57) {
      housemate();
    } else if (roll < 74) {
      _background('refresh', feature.refresh);
    } else if (roll < 88) {
      _background('drain', feature.drain);
    } else if (roll < 94) {
      s.weather = Weather.random(s.random);
      s.note('weather: ${s.weather}');
    } else if (roll < 97) {
      s.device.slowness = s.chance(0.5) ? 0 : s.random.nextInt(120);
      s.note('slowness: ${s.device.slowness}');
    } else {
      s.note('=== the app is killed and started again');
      await s.device.restart();
      _last = Future<void>.value();
      await start();
      unawaited(watch());
    }
  }

  void play() {
    SharedPreferences.setMockInitialValues({});
    s.deliverEvents();
    s.play(() async {
      _last = Future<void>.value();
      await start();
      unawaited(watch());
      await s.wait(500);
      final steps = 30 + s.random.nextInt(50);
      for (var i = 0; i < steps; i++) {
        await step();
        final pause = s.random.nextInt(10);
        await s.wait(pause < 5
            ? s.random.nextInt(8)
            : pause < 9
                ? s.random.nextInt(400)
                : s.random.nextInt(12000));
      }
      await settle();
      _done = true;
    });
  }

  /// The web app open in two tabs on one database: both send what is queued
  /// and both read the server, in any order.
  void playInTwoTabs(_Feature otherTab) {
    s.mode += ' in two tabs';
    SharedPreferences.setMockInitialValues({});
    s.play(() async {
      _last = Future<void>.value();
      await start();
      final tab = s.device.run.otherTab;
      await otherTab.open(tab, _service(tab), () {});
      unawaited(watch());
      for (var i = 0; i < 40; i++) {
        final roll = s.random.nextInt(10);
        if (roll < 3) {
          add();
        } else if (roll < 6) {
          // Often at the same moment.
          _background('this tab sends', feature.drain);
          if (s.chance(0.7)) _background('the other sends', otherTab.drain);
        } else if (roll < 8) {
          _background('this tab reads', feature.refresh);
        } else if (roll < 9) {
          _background('the other reads', otherTab.refresh);
        } else {
          s.weather = Weather.random(s.random);
          s.note('weather: ${s.weather}');
        }
        await s.wait(s.random.nextInt(300));
      }
      await settle();
      _done = true;
    });
  }

  /// Signed out with requests on their way: the device stays empty, whatever
  /// answers come in, and nothing the person made is taken off the server.
  void playSignOut() {
    s.mode += ' signed out';
    SharedPreferences.setMockInitialValues({});
    s.play(() async {
      _last = Future<void>.value();
      await start();
      for (var i = 0; i < 12; i++) {
        s.chance(0.6)
            ? add()
            : _background(
                'drain', s.chance(0.5) ? feature.drain : feature.refresh);
        await s.wait(s.random.nextInt(40));
      }
      await _last;
      _background('drain', feature.drain);
      _background('refresh', feature.refresh);
      await s.wait(s.random.nextInt(60));
      s.note('=== signed out');
      s.signedOut = true;
      await s.device.run.db.clearAllUserData();
      await s.wait(120000);
      expect(await feature.shown(), isEmpty,
          reason: 'the next person here must not see it');
      expect(s.device.select('SELECT * FROM outbox_ops'), isEmpty);
      expect(api.rows, hasLength(api.created),
          reason: 'signing out deletes nothing on the server');
      _done = true;
    });
  }

  /// The server takes an add, its answer is lost, and a housemate deletes
  /// the thing before the add goes out again: the server then says what it
  /// said the first time. The thing is gone, and nobody asks again.
  void playSecondAnswer() {
    s.mode += ' second answer';
    SharedPreferences.setMockInitialValues({});
    s.play(() async {
      _last = Future<void>.value();
      await start();
      await s.wait(1000);
      add();
      await _last;
      s.weather = const Weather(lostReply: 1);
      await feature.drain();
      await s.wait(60000);
      expect(api.rows, hasLength(1));
      s.server.handle(SyncRequest(
          'DELETE', '${api.base}/${api.rows.keys.single}',
          client: 'sam', user: SyncServer.sam));
      s.weather = Weather.good;
      await feature.drain();
      await s.wait(60000);
      expect(s.device.select('SELECT * FROM outbox_ops'), isEmpty);
      expect(await feature.shown(), isEmpty);
      _done = true;
    });
  }

  /// Made where the server was never read, and sent: it stays on screen.
  void playNeverRead() {
    s.mode += ' never read';
    SharedPreferences.setMockInitialValues({});
    s.weather = const Weather(offline: true);
    s.play(() async {
      _last = Future<void>.value();
      await start();
      await s.wait(1000);
      add();
      await _last;
      s.weather = Weather.good;
      await feature.drain();
      await s.wait(60000);
      expect(api.rows, hasLength(1));
      expect((await feature.shown()).map((x) => x.name), [things.single.name]);
      _done = true;
    });
  }

  Future<void> settle() async {
    s.note('=== all is well again');
    s.weather = Weather.good;
    s.device.slowness = 0;
    await _last;
    List<Map<String, Object?>> queued() => s.device.select(
        'SELECT type, entity_id, attempt_count, last_error, payload_json '
        'FROM outbox_ops');
    // The app drains when the connection is back, whatever is queued.
    var drains = 0;
    do {
      await feature.drain();
      await s.wait(60000);
    } while (queued().isNotEmpty && ++drains < 40);
    expect(queued(), isEmpty, reason: 'a change never went out');
    await s.wait(60000);
    expect(s.device.select('SELECT * FROM conflicts WHERE resolved_at IS NULL'),
        isEmpty,
        reason: 'nobody changed the same thing two ways');
    expect(s.server.keysWithAnotherBody, isEmpty);
    expect(s.server.unknownPaths, isEmpty);

    final onServer = [for (final row in api.rows.values) feature.onServer(row)];
    for (final t in things) {
      final its = onServer.where((x) => x.name == t.name).toList();
      if (t.theirs) {
        expect(its, isEmpty, reason: '"$t" was removed by a housemate');
      } else {
        expect(its, hasLength(t.gone ? 0 : 1), reason: '"$t" on the server');
        if (t.mine && !t.gone && t.value.isNotEmpty) {
          expect(its.single.value, t.value);
        }
      }
    }
    Future<void> same(String when) async =>
        expect((await feature.shown()).toSet(), onServer.toSet(),
            reason: 'the device and the server $when');
    await same('without asking again');
    await feature.refresh();
    await same('after a refresh');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Logger.level = Level.off;
  // Every run of the app opens the one database anew.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  for (final feature in [
    _Expenses.new,
    _Payments.new,
    _Bills.new,
    _Chores.new,
    _Meals.new,
    _Notes.new,
    _Recipes.new,
  ]) {
    final label = feature().label;
    test('a $label deleted before its add was answered does not come back',
        () => _Things(feature(), 1).playSecondAnswer());
    test('a $label made before anything was read stays once it is sent',
        () => _Things(feature(), 1).playNeverRead());
    for (final seed in fuzzSeeds(12)) {
      test('no $label is lost or doubled (seed $seed)',
          () => _Things(feature(), seed).play());
    }
    for (final seed in fuzzSeeds(3)) {
      test('no $label is lost or doubled in two tabs (seed $seed)', () {
        AppDatabase.tabsShareDatabase = true;
        addTearDown(() => AppDatabase.tabsShareDatabase = false);
        _Things(feature(), seed).playInTwoTabs(feature());
      });
      test('no $label comes back after a sign-out (seed $seed)',
          () => _Things(feature(), seed).playSignOut());
    }
  }
}
