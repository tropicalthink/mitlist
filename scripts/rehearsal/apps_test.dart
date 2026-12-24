// The app of one version, run without a screen: its own repositories, outbox,
// API client and database, against a real server. scripts/rehearsal/server/apps.sh
// copies this into the checkout of each version (1.0.5 on), so it only uses
// what they all have.
//
// MODE=all    makes changes of every kind online and sends them
// MODE=queue  makes them offline and stops: DB and STATE keep them
// MODE=send   opens what queue left, as the updated app does, and sends it
//
// LOSE=1 drops every third answer after the server applied the request.
// SERVER=live or v1.0.5 allows the refusals by which the app learns that the
// server is older (it sends the change again in the older form), and leaves out
// what the app does not offer on that server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart' show FakeTokenStore;

const _base = String.fromEnvironment('API_BASE_URL');
final _env = Platform.environment;
final _mode = _env['MODE'] ?? 'all';
final _lose = _env['LOSE'] == '1';
final _server = _env['SERVER'] ?? 'new';
final _first = _server == 'v1.0.5';

class _Wifi implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const [ConnectivityResult.wifi];
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The real network, which can go away, and lose an answer on its way back.
class _Network implements HttpClientAdapter {
  final _real = IOHttpClientAdapter();
  bool offline = false;
  int writes = 0, lost = 0;
  final refused = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body,
      Future<void>? cancel) async {
    if (offline) {
      throw DioException.connectionError(
          requestOptions: o, reason: 'no network');
    }
    final answer = await _real.fetch(o, body, cancel);
    if (answer.statusCode >= 400) {
      final text = await utf8.decodeStream(answer.stream);
      refused.add('${answer.statusCode} ${o.method} ${o.uri} '
          'sent ${jsonEncode(o.data)} got $text');
      return ResponseBody.fromString(text, answer.statusCode,
          headers: answer.headers);
    }
    if (_lose && o.method != 'GET' && ++writes % 3 == 0) {
      await answer.stream.drain<void>();
      lost++;
      throw DioException.connectionError(
          requestOptions: o, reason: 'the answer was lost');
    }
    return answer;
  }

  @override
  void close({bool force = false}) => _real.close(force: force);
}

int _key = 0;
final _run = DateTime.now().microsecondsSinceEpoch;

Future<dynamic> _ask(String method, String path,
    {Object? body, String? token}) async {
  final client = HttpClient();
  try {
    final r = await client.openUrl(method, Uri.parse('$_base/api/v1$path'));
    r.headers.contentType = ContentType.json;
    r.headers.set('Idempotency-Key', 'rehearsal-$_run-${_key++}');
    if (token != null) r.headers.set('Authorization', 'Bearer $token');
    if (body != null) r.write(jsonEncode(body));
    final a = await r.close();
    final text = await utf8.decodeStream(a);
    if (a.statusCode >= 300) {
      throw StateError('$method $path: ${a.statusCode} $text');
    }
    return text.isEmpty ? null : jsonDecode(text);
  } finally {
    client.close(force: true);
  }
}

String _day(int n) =>
    DateTime.now().toUtc().add(Duration(days: n)).toIso8601String().substring(0, 10);

/// Two people, and one thing of every kind to change and to delete.
Future<Map<String, dynamic>> _household() async {
  Future<dynamic> guest(String name) => _ask('POST', '/auth/guest',
      body: {'first_name': name});
  final sam = await guest('Sam'), alex = await guest('Alex');
  final t = sam['access_token'] as String;
  Future<dynamic> post(String path, Object body) =>
      _ask('POST', path, body: body, token: t);
  final g = (await post('/groups', {'name': 'Rehearsal', 'currency': 'EUR'}))['id'];
  final invite = await _ask('POST', '/groups/$g/members', body: {}, token: t);
  await _ask('POST', '/groups/join',
      body: {'code': invite['code']}, token: alex['access_token'] as String);
  Future<String> me(String token) async {
    final a = await _ask('GET', '/auth/me', token: token);
    return (a['id'] ?? a['user']['id']) as String;
  }

  final a = await me(t), b = await me(alex['access_token'] as String);
  final list = (await post('/lists', {'group_id': g, 'name': 'Shop', 'type': 'shopping'}))['id'];
  final items = [
    for (var i = 0; i < 6; i++)
      (await post('/lists/$list/items', {'name': 'seed $i', 'quantity': 1}))['id'],
  ];
  Future<dynamic> expense(String what) async => (await post('/expenses', {
        'group_id': g, 'payer_id': a, 'amount': 1000, 'base_amount': 1000,
        'fx_rate': 1, 'description': what, 'category': 'other',
        'currency': 'EUR', 'date': '${_day(0)}T08:00:00Z', 'split_mode': 'equal',
        'splits': [{'user_id': a}, {'user_id': b}],
      }))['id'];
  final rent = await expense('rent'), mistake = await expense('mistake');
  Future<dynamic> chore(String name) async => (await post('/chores', {
        'group_id': g, 'name': name, 'rotation_type': 'round-robin',
        'frequency': 'weekly', 'period_interval': 1,
        'assignment_type': 'round-robin', 'assignment_config': [a, b],
        'start_date': '${_day(0)}T00:00:00Z', 'is_active': true,
      }))['id'];
  final bins = await chore('bins'), floor = await chore('floor');
  final soup = (await post('/recipes', {'title': 'Soup', 'group_id': g, 'visibility': 'household', 'servings': 2}))['id'];
  Future<dynamic> meal(int d) async => (await post('/meal-plans',
      {'group_id': g, 'date': _day(d), 'slot': 'dinner', 'recipe_id': soup, 'servings': 2}))['id'];
  final monday = await meal(1), tuesday = await meal(2);
  Future<dynamic> note(String text) async =>
      (await post('/pinwall/posts', {'group_id': g, 'content': text}))['id'];
  final keep = await note('keep'), drop = await note('drop'), edit = await note('edit');
  return {
    'access': t, 'refresh': sam['refresh_token'], 'g': g, 'a': a, 'b': b,
    'list': list, 'items': items, 'rent': rent, 'mistake': mistake,
    'bins': bins, 'floor': floor, 'soup': soup, 'monday': monday,
    'tuesday': tuesday, 'keep': keep, 'drop': drop, 'edit': edit,
  };
}

void main() {
  test('every change arrives once ($_mode)', () async {
    HttpOverrides.global = null;
    final state = File(_env['STATE'] ?? '/tmp/rehearsal-state.json');
    final file = File(_env['DB'] ?? '/tmp/rehearsal.sqlite');
    final Map<String, dynamic> s;
    if (_mode == 'send') {
      s = jsonDecode(state.readAsStringSync()) as Map<String, dynamic>;
    } else {
      if (file.existsSync()) file.deleteSync();
      s = await _household();
      state.writeAsStringSync(jsonEncode(s));
    }
    final g = s['g'] as String, a = s['a'] as String, b = s['b'] as String;
    final list = s['list'] as String;
    final items = (s['items'] as List).cast<String>();

    final net = _Network();
    final tokens = FakeTokenStore();
    await tokens.save(
        accessToken: s['access'] as String,
        refreshToken: s['refresh'] as String);
    final db = AppDatabase(DatabaseConnection(NativeDatabase(file),
        closeStreamsSynchronously: true));
    final reach = ConnectivityService(
        connectivity: _Wifi(),
        reachabilityProbe: () async => !net.offline);
    final app = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      connectivityServiceProvider.overrideWithValue(reach),
      dioProvider.overrideWith(
          (ref) => createApiClient(ref, tokens)..httpClientAdapter = net),
    ]);
    void later() {}
    final lists = ListRepository(
        db: db,
        remote: await app.read(listServiceProviderAsync.future),
        onLocalWrite: later);
    final money = FinanceRepository(
        db: db,
        remote: await app.read(financeServiceProviderAsync.future),
        onLocalWrite: later);
    final chores = ChoreRepository(
        db: db,
        remote: await app.read(choreServiceProviderAsync.future),
        onLocalWrite: later);
    final meals = MealPlanRepository(
        db: db,
        remote: await app.read(mealPlanServiceProviderAsync.future),
        onLocalWrite: later,
        entriesSupported: () async => true);
    final board = PinwallRepository(
        db: db,
        remote: await app.read(pinwallServiceProviderAsync.future),
        onLocalWrite: later);
    final recipes = RecipeRepository(
        db: db,
        remote: await app.read(recipeServiceProviderAsync.future),
        onLocalWrite: later);

    if (_mode != 'send') {
      await lists.refreshLists(g);
      await lists.refreshItems(list);
      await money.refreshGroup(g);
      await chores.refreshCurrentChores(g);
      final planned = await meals.load(g, from: _day(-1), to: _day(12));
      await board.refreshPosts(g);
      await recipes.refreshRecipes();
      final floor = await (await app.read(choreServiceProviderAsync.future))
          .getChore(s['floor'] as String);
      final soup = await recipes.loadRecipe(s['soup'] as String);
      net.offline = _mode == 'queue';

      for (var i = 0; i < 12; i++) {
        await lists.createItemOfflineFirst(
            list,
            CreateListItemRequest(
                name: i == 0 ? 'Käse & Crème' : 'new $i',
                quantity: i + 0.5,
                unit: 'kg',
                note: i == 1 ? 'the good one' : '',
                priceCents: i == 2 ? 250 : null),
            addedBy: a);
      }
      await lists.addItemAmountOfflineFirst(list, name: 'seed 0', amount: 2);
      await lists.updateItemOfflineFirst(list, items[1],
          const UpdateListItemRequest(name: 'seed one', quantity: 9));
      await lists.updateItemOfflineFirst(
          list, items[2], const UpdateListItemRequest(checked: true));
      await lists.completeItemsOfflineFirst({
        list: [items[3]],
      });
      await lists.deleteItemOfflineFirst(list, items[4]);
      final second = await lists.createListOfflineFirst(
          CreateListRequest(groupId: g, name: 'Drugstore'));
      for (var i = 0; i < 3; i++) {
        await lists.createItemOfflineFirst(
            second.id, CreateListItemRequest(name: 'drug $i'));
      }
      await lists.updateListOfflineFirst(
          list, const UpdateListRequest(name: 'Weekly shop'));

      CreateExpenseRequest paid(String what, int cents,
              {String mode = 'equal', int? first}) =>
          CreateExpenseRequest(
              groupId: g,
              payerId: a,
              amount: cents,
              baseAmount: cents,
              description: what,
              currency: 'EUR',
              date: DateTime.now().toUtc(),
              splitMode: mode,
              splits: [
                CreateExpenseSplitRequest(userId: a, amount: first),
                CreateExpenseSplitRequest(
                    userId: b, amount: first == null ? null : cents - first),
              ]);
      await money.createExpenseOfflineFirst(paid('equal', 1001));
      await money
          .createExpenseOfflineFirst(paid('exact', 900, mode: 'exact', first: 300));
      await money.updateExpenseOfflineFirst(
          s['rent'] as String,
          UpdateExpenseRequest(
              amount: 2000,
              baseAmount: _first ? null : 2000,
              description: 'rent, new'));
      await money.deleteExpenseOfflineFirst(s['mistake'] as String);
      await money.recordSettlementOfflineFirst(
          groupId: g,
          req: CreateSettlementRequest(
              groupId: g, fromUserId: b, toUserId: a, amount: 150),
          createdBy: a);
      await money.createRecurringExpenseOfflineFirst(
          CreateRecurringExpenseRequest(
              groupId: g,
              payerId: a,
              amount: 3000,
              description: 'internet',
              currency: 'EUR',
              nextDue: DateTime.now().toUtc().add(const Duration(days: 20)),
              splitMode: 'equal',
              splitInputs: [
            RecurringSplitInput(userId: a),
            RecurringSplitInput(userId: b),
          ]));

      final made = CreateChoreRequest(
          groupId: g,
          name: 'windows',
          frequency: 'weekly',
          rotationType: 'round-robin',
          startDate: DateTime.now().toUtc(),
          assignmentConfig: [a, b]);
      await chores.createOfflineFirst(made);
      await chores.updateOfflineFirst(
          floor, const UpdateChoreRequest(name: 'floors'));
      await chores.completeOfflineFirst(s['bins'] as String, groupId: g);

      final stew = await recipes.createRecipeOfflineFirst(CreateRecipeRequest(
          title: 'Stew',
          groupId: g,
          visibility: RecipeVisibility.household,
          servings: 4,
          ingredients: const [
            CreateIngredientRequest(
                name: 'carrots', quantity: '3', rawText: '3 carrots'),
          ]));
      await recipes.updateRecipeOfflineFirst(
          soup, const UpdateRecipeRequest(title: 'Better soup'));
      if (!_first) {
        await recipes.recordCookOfflineFirst(
            groupId: g, recipeId: s['soup'] as String, servings: 2);
      }

      await meals.createOfflineFirst(CreateMealPlanRequest(
          groupId: g, date: _day(3), entry: RecipeMeal(stew.id), servings: 4));
      if (!_first) {
        await meals.createOfflineFirst(CreateMealPlanRequest(
            groupId: g, date: _day(4), entry: const EatingOut(note: 'Thai')));
      }
      MealPlan plan(String id) => planned.firstWhere((p) => p.id == s[id]);
      await meals.updateOfflineFirst(
          plan('monday'), const UpdateMealPlanRequest(servings: 5));
      await meals.deleteOfflineFirst(plan('tuesday'));

      for (var i = 0; i < 2; i++) {
        await board.createPostOfflineFirst(g, content: 'note $i', userId: a);
      }
      await board.updatePostOfflineFirst(g, s['edit'] as String,
          content: 'edited', color: 'yellow', size: 'medium');
      await board.updatePostPositionOfflineFirst(
          g, s['keep'] as String, 0.25, 0.75);
      await board.deletePostOfflineFirst(g, s['drop'] as String);
    }

    final queued = await db.select(db.outboxOps).get();
    print('${queued.length} changes waiting: '
        '${(queued.map((o) => o.type).toSet().toList()..sort()).join(' ')}');
    if (_mode == 'queue') {
      expect(queued.length, greaterThan(30));
      app.dispose();
      await db.close();
      return;
    }

    final deadline = DateTime.now().add(const Duration(minutes: 4));
    var left = queued;
    while (left.isNotEmpty && DateTime.now().isBefore(deadline)) {
      await lists.drainOutboxOnce();
      await money.drainOutboxOnce();
      await chores.drainOutboxOnce();
      await recipes.drainOutboxOnce();
      await meals.drainOutboxOnce();
      await board.drainOutboxOnce();
      left = await db.select(db.outboxOps).get();
      if (left.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    print('sent, ${net.lost} answers lost on the way');
    for (final r in net.refused) {
      print('REFUSED $r');
    }
    for (final o in left) {
      print('STILL WAITING ${o.type} after ${o.attemptCount}: ${o.lastError} ${o.payloadJson}');
    }

    // What the server has, asked without the app.
    final t = await tokens.getAccessToken();
    Future<List<Map<String, dynamic>>> all(String path) async {
      final answer = await _ask('GET', path, token: t);
      final rows = answer is List
          ? answer
          : (answer as Map).values.firstWhere((v) => v is List) as List;
      return rows.cast<Map<String, dynamic>>();
    }

    List<String> sorted(Iterable<Object?> of) =>
        of.map((e) => '$e').toList()..sort();
    final got = <String, Object?>{};
    final onServer = await all('/lists?group_id=$g&limit=100');
    got['lists'] = sorted(onServer.map((l) => l['name']));
    final shop = await all('/lists/$list/items?limit=200');
    num n(Object? v) => v is num ? v : num.parse('$v');
    got['shop'] = sorted(shop.map((i) =>
        '${i['name']} ${n(i['quantity'])}${i['checked'] == true ? ' done' : ''}'));
    final drugs = onServer.firstWhere((l) => l['name'] == 'Drugstore',
        orElse: () => const {});
    got['drugs'] = drugs.isEmpty
        ? null
        : sorted((await all('/lists/${drugs['id']}/items?limit=200'))
            .map((i) => i['name']));
    got['expenses'] = sorted((await all('/expenses?group_id=$g&limit=100'))
        .map((e) => '${e['description']} ${e['amount']}'));
    got['payments'] =
        (await all('/finance/settlements?group_id=$g&limit=100')).length;
    got['repeating'] = sorted(
        (await all('/recurring-expenses?group_id=$g&limit=100'))
            .map((e) => e['description']));
    got['chores'] = sorted((await all('/chores?group_id=$g&limit=100'))
        .map((c) => c['name']));
    got['recipes'] = sorted(
        (await all('/recipes?group_id=$g&limit=100')).map((r) => r['title']));
    if (!_first) {
      got['cooks'] = (await all('/recipes/cooks?group_id=$g')).length;
    }
    got['meals'] = sorted((await all(
            '/meal-plans?group_id=$g&from=${_day(-1)}&to=${_day(12)}&include=entries'))
        .map((m) => '${'${m['date']}'.substring(0, 10)} ${m['kind'] ?? 'recipe'} ${m['servings']}'));
    got['notes'] = sorted((await all('/pinwall/posts?group_id=$g&limit=100'))
        .map((p) => '${p['content']}${p['pos_x'] == null ? '' : ' moved'}'));
    app.dispose();
    await db.close();

    expect(left, isEmpty, reason: 'changes that never went out');
    expect(
        net.refused.where((r) => !(_server != 'new' &&
                r.contains('/pinwall/posts sent') &&
                r.contains('"color"') ||
            _first && r.startsWith('405 POST') && r.contains('/lists/ops'))),
        isEmpty);
    if (_lose) expect(net.lost, greaterThan(3));
    expect(got, {
      'lists': ['Drugstore', 'Weekly shop'],
      'shop': sorted([
        'Käse & Crème 0.5',
        for (var i = 1; i < 12; i++) 'new $i ${i + 0.5}',
        'seed 0 3', 'seed one 9', 'seed 2 1 done', 'seed 3 1 done', 'seed 5 1',
      ]),
      'drugs': ['drug 0', 'drug 1', 'drug 2'],
      'expenses': ['equal 1001', 'exact 900', 'rent, new 2000'],
      'payments': 1,
      'repeating': ['internet'],
      'chores': ['bins', 'floors', 'windows'],
      'recipes': ['Better soup', 'Stew'],
      if (!_first) 'cooks': 1,
      'meals': [
        '${_day(1)} recipe 5',
        '${_day(3)} recipe 4',
        if (!_first) '${_day(4)} out 1',
      ],
      'notes': ['edited', 'keep moved', 'note 0', 'note 1'],
    });
  }, timeout: const Timeout(Duration(minutes: 6)));
}
