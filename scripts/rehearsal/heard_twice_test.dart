// The app of one version hears the same live news twice, from a real server:
// a stream that opens without a cursor starts with the household's last 15
// seconds, which an app that connects again without one (1.0.5 always, a later
// one when it is opened again) has already read. scripts/rehearsal/server/apps.sh
// copies this into the checkout of each version, so it only uses what they all
// have, 1.0.5 too.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/connectivity_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart' show FakeTokenStore;

const _base = String.fromEnvironment('API_BASE_URL');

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

int _key = 0;
final _run = DateTime.now().microsecondsSinceEpoch;

Future<dynamic> _ask(String method, String path,
    {Object? body, String? token}) async {
  final client = HttpClient();
  try {
    final r = await client.openUrl(method, Uri.parse('$_base/api/v1$path'));
    r.headers.contentType = ContentType.json;
    r.headers.set('Idempotency-Key', 'heard-$_run-${_key++}');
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

/// Sam, whose household it is, and Alex, whose phone this is.
Future<Map<String, dynamic>> _household() async {
  Future<dynamic> guest(String name) =>
      _ask('POST', '/auth/guest', body: {'first_name': name});
  final sam = await guest('Sam'), alex = await guest('Alex');
  final t = sam['access_token'] as String;
  Future<dynamic> post(String path, Object body) =>
      _ask('POST', path, body: body, token: t);
  final g =
      (await post('/groups', {'name': 'Rehearsal', 'currency': 'EUR'}))['id'];
  final invite = await _ask('POST', '/groups/$g/members', body: {}, token: t);
  await _ask('POST', '/groups/join',
      body: {'code': invite['code']}, token: alex['access_token'] as String);
  Future<String> me(String token) async {
    final a = await _ask('GET', '/auth/me', token: token);
    return (a['id'] ?? a['user']['id']) as String;
  }

  final a = await me(t), b = await me(alex['access_token'] as String);
  final list = (await post(
      '/lists', {'group_id': g, 'name': 'Shop', 'type': 'shopping'}))['id'];
  final items = [
    for (var i = 0; i < 4; i++)
      (await post(
          '/lists/$list/items', {'name': 'seed $i', 'quantity': 1}))['id'],
  ];
  final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  final bins = (await post('/chores', {
    'group_id': g,
    'name': 'bins',
    'rotation_type': 'round-robin',
    'frequency': 'weekly',
    'period_interval': 1,
    'assignment_type': 'round-robin',
    'assignment_config': [a, b],
    'start_date': '${today}T00:00:00Z',
    'is_active': true,
  }))['id'];
  final drop =
      (await post('/pinwall/posts', {'group_id': g, 'content': 'drop'}))['id'];
  return {
    'access': t,
    'alex': alex['access_token'],
    'alexRefresh': alex['refresh_token'],
    'g': g,
    'b': b,
    'list': list,
    'items': items,
    'bins': bins,
    'drop': drop,
  };
}

void main() {
  // Alex's app. Everything it does with an event is read again or take a row
  // away by its id, so a second telling must leave the phone as it was, and
  // must not tell Alex that they moved out when they live there.
  test('news heard a second time changes nothing', () async {
    HttpOverrides.global = null;
    final s = await _household();
    final g = s['g'] as String, list = s['list'] as String;
    final items = (s['items'] as List).cast<String>();
    final sam = s['access'] as String, alex = s['alex'] as String;
    final tokens = FakeTokenStore();
    await tokens.save(
        accessToken: alex, refreshToken: s['alexRefresh'] as String);
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));

    Future<List<Map<String, dynamic>>> all(String path) async {
      final answer = await _ask('GET', path, token: alex);
      final rows = answer is List
          ? answer
          : (answer as Map).values.firstWhere((v) => v is List) as List;
      return rows.cast<Map<String, dynamic>>();
    }

    // Opens the app on this phone, until it has heard what [until] waits for;
    // answers the events it heard and what the phone then shows.
    Future<(List<SseEvent>, Map<String, Object?>)> open(
        Future<void> Function() meanwhile, String until) async {
      final reach = ConnectivityService(
          connectivity: _Wifi(), reachabilityProbe: () async => true);
      final app = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        connectivityServiceProvider.overrideWithValue(reach),
        dioProvider.overrideWith((ref) => createApiClient(ref, tokens)),
      ]);
      void later() {}
      final lists = ListRepository(
          db: db,
          remote: await app.read(listServiceProviderAsync.future),
          onLocalWrite: later);
      final chores = ChoreRepository(
          db: db,
          remote: await app.read(choreServiceProviderAsync.future),
          onLocalWrite: later);
      final board = PinwallRepository(
          db: db,
          remote: await app.read(pinwallServiceProviderAsync.future),
          onLocalWrite: later);
      final live = SseService(tokens);
      final heard = <SseEvent>[];
      final sub = live.events.listen(heard.add);
      Future<void> has(String type) async {
        for (var i = 0; !heard.any((e) => e.type == type); i++) {
          if (i > 200) {
            fail('no $type, only ${heard.map((e) => e.type).toList()}');
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }

      await lists.refreshLists(g);
      await lists.refreshItems(list);
      await chores.refreshCurrentChores(g);
      await board.refreshPosts(g);
      lists.attachSse(live, g);
      chores.attachSse(live, g);
      board.attachSse(live, g);
      await has('presence:state');
      await meanwhile();
      await has(until);
      // The reads those events ask for.
      await Future<void>.delayed(const Duration(seconds: 3));
      final shown = <String, Object?>{
        'items': [
          for (final i in await db.getItemsByListOnce(list))
            '${i.name} ${i.checked}'
        ]..sort(),
        'notes': [for (final p in await board.getPostsOnce(g)) p.content]
          ..sort(),
        'chores': [
          for (final row in await db.select(db.currentChoresCaches).get())
            (jsonDecode(row.choresJson) as List).length
        ],
        'queued': (await db.select(db.outboxOps).get()).length,
      };
      await sub.cancel();
      live.dispose();
      app.dispose();
      return (heard, shown);
    }

    Future<dynamic> bySam(String method, String path, [Object? body]) =>
        _ask(method, path, body: body, token: sam);
    final (first, shown) = await open(() async {
      await bySam(
          'POST', '/lists/$list/items', {'name': 'Milk', 'quantity': 1});
      await bySam('PATCH', '/lists/$list/items/${items[0]}', {'checked': true});
      await bySam('DELETE', '/lists/$list/items/${items[1]}');
      await bySam('POST', '/pinwall/posts', {'group_id': g, 'content': 'new'});
      await bySam('DELETE', '/pinwall/posts/${s['drop']}?group_id=$g');
      await bySam('POST', '/chores/${s['bins']}/complete', <String, Object?>{});
    }, 'chore:completed');
    final before = {for (final e in first) e.type};
    expect(
        before,
        containsAll([
          'list:item_created',
          'list:item_deleted',
          'pinwall:post_deleted'
        ]));

    // Taken out of the household by mistake, and put back.
    await bySam('DELETE', '/groups/$g/members/${s['b']}');
    await bySam('POST', '/groups/$g/members/${s['b']}/restore');
    final (second, again) = await open(() async {}, 'chore:completed');
    expect(
        {for (final e in second) e.type},
        containsAll(before
            .where((t) => t.startsWith('list:') || t.startsWith('pinwall:'))),
        reason: 'the app was not told again');
    expect(
        second.where((e) =>
            (e.type == 'member:removed' || e.type == 'member:left') &&
            e.payload['user_id'] == s['b']),
        isEmpty,
        reason: 'they live there');
    print('heard ${second.length} events again');
    for (final now in [shown, again]) {
      expect(now['queued'], 0);
      expect(
          now['items'],
          [
            for (final i in await all('/lists/$list/items?limit=200'))
              '${i['name']} ${i['checked']}'
          ]..sort());
      expect(
          now['notes'],
          [
            for (final p in await all('/pinwall/posts?group_id=$g&limit=100'))
              p['content']
          ]..sort());
    }
    expect(again['chores'], shown['chores'], reason: 'a turn more, or less');
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
