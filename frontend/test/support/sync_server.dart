import 'dart:convert';

/// One request as [SyncServer] sees it.
class SyncRequest {
  SyncRequest(this.method, this.path,
      {this.query = const {}, this.body, this.key, this.client, this.user});

  final String method;

  /// Below the API prefix, without the query.
  final String path;
  final Map<String, String> query;
  final Map<String, dynamic>? body;

  /// The Idempotency-Key.
  final String? key;

  /// The X-Mitlist-Client-Id: which app run wrote it.
  final String? client;

  /// Who asks; null is the device under test.
  final String? user;

  List<String> get segments => path.split('/').skip(1).toList();
}

class SyncReply {
  const SyncReply(this.status, [this.body, this.headers = const {}]);
  const SyncReply.ok([Object? body]) : this(200, body);
  final int status;
  final Object? body;
  final Map<String, String> headers;
}

/// What the live stream carries: ids, and from a server that [SyncServer.tells]
/// what they are about, read when the event is sent ([contents]).
typedef SyncServerEvent = ({
  String type,
  Map<String, dynamic> payload,
  int order,
  Map<String, dynamic>? Function() contents,
});

/// Answers one route family of [SyncServer]; null for a path it does not know.
abstract class SyncApi {
  late SyncServer server;
  SyncReply? handle(SyncRequest request);

  /// What an event is about as it is now, but for what [later] events of the
  /// same burst are about too; null when it only names it.
  Map<String, dynamic>? contentsOf(String type, Map<String, dynamic> payload,
          List<Map<String, dynamic>> later) =>
      null;
}

/// The API as the sync code meets it, in memory: rows with server ids and
/// versions, one answer per idempotency key as the middleware gives it
/// (backend/internal/middleware/idempotency.go), and an event per change.
class SyncServer {
  SyncServer(List<SyncApi> apis, {this.tells = false}) : _apis = apis {
    for (final api in apis) {
      api.server = this;
    }
  }

  static const groupId = '11111111-1111-4111-8111-111111111111';
  static const me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  static const sam = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

  final List<SyncApi> _apis;

  /// Whether it says what events are about and answers every list at once
  /// (contracts/live). An older one does neither.
  final bool tells;
  final List<void Function(SyncServerEvent)> listeners = [];
  final _answers = <String, ({String hash, SyncReply reply})>{};

  /// Keys that came back with another body: a change the server refuses and
  /// no retry can bring through.
  final List<String> keysWithAnotherBody = [];

  /// Paths no api answered.
  final Set<String> unknownPaths = {};

  int _ids = 0;
  String newId() {
    final n = (++_ids).toString().padLeft(12, '0');
    return '99999999-9999-4999-8999-$n';
  }

  /// Every write moves the clock a second: versions are compared in seconds.
  DateTime _clock = DateTime.utc(2026, 1, 1);
  String stamp() {
    _clock = _clock.add(const Duration(seconds: 1));
    return _clock.toIso8601String();
  }

  int _order = 0;

  /// The events of a request that is still running: sent together.
  List<({String type, Map<String, dynamic> payload})>? _burst;

  void publish(String type, Map<String, dynamic> payload) {
    final burst = _burst;
    if (burst != null) {
      burst.add((type: type, payload: payload));
    } else {
      _send([(type: type, payload: payload)]);
    }
  }

  T inOneBurst<T>(T Function() changes) {
    final burst = _burst = [];
    try {
      return changes();
    } finally {
      _burst = null;
      _send(burst);
    }
  }

  void _send(List<({String type, Map<String, dynamic> payload})> burst) {
    for (var i = 0; i < burst.length; i++) {
      final (:type, :payload) = burst[i];
      final later = [for (final e in burst.skip(i + 1)) e.payload];
      final event = (
        type: type,
        payload: payload,
        order: ++_order,
        contents: () {
          if (!tells) return null;
          for (final api in _apis) {
            final contents = api.contentsOf(type, payload, later);
            if (contents == null) continue;
            // A copy: the rows change after it is sent.
            return (jsonDecode(jsonEncode(contents)) as Map)
                .cast<String, dynamic>();
          }
          return null;
        },
      );
      for (final listener in List.of(listeners)) {
        listener(event);
      }
    }
  }

  SyncReply handle(SyncRequest request) {
    final key = request.key;
    if (key == null || request.method == 'GET') return _run(request);
    final hash =
        jsonEncode([request.method, request.path, request.query, request.body]);
    final first = _answers[key];
    if (first != null) {
      if (first.hash == hash) return first.reply;
      keysWithAnotherBody.add('$key: ${first.hash} then $hash');
      return const SyncReply(409, {
        'error': 'idempotency key was already used for a different request',
      });
    }
    final reply = _run(request);
    // A refusal is worked out afresh when it is asked again, as the real one
    // does (backend/internal/middleware/idempotency.go).
    if (reply.status < 400) {
      // A copy: the rows change after the answer is kept.
      _answers[key] = (
        hash: hash,
        reply: SyncReply(
            reply.status, jsonDecode(jsonEncode(reply.body)), reply.headers),
      );
    }
    return reply;
  }

  SyncReply _run(SyncRequest request) {
    for (final api in _apis) {
      final reply = api.handle(request);
      if (reply != null) return reply;
    }
    unknownPaths.add('${request.method} ${request.path}');
    return const SyncReply(404, {'error': 'no route'});
  }
}

const notFoundReply = SyncReply(404, {'error': 'not found'});

/// /lists as backend/internal/services/list_service.go answers it.
class ListsApi extends SyncApi {
  final Map<String, Map<String, dynamic>> lists = {};
  final Map<String, Map<String, dynamic>> items = {};
  final Set<String> _deletedItems = {};
  final Set<String> _archived = {};

  /// Every item create the server applied, by name.
  final Map<String, int> creates = {};

  Iterable<Map<String, dynamic>> get openLists =>
      lists.values.where((l) => !_archived.contains(l['id']));

  List<Map<String, dynamic>> itemsOf(String listId) => [
        for (final item in items.values)
          if (item['list_id'] == listId && !_deletedItems.contains(item['id']))
            item,
      ]..sort((a, b) {
          final byPosition =
              (a['position'] as int).compareTo(b['position'] as int);
          return byPosition != 0
              ? byPosition
              : (a['id'] as String).compareTo(b['id'] as String);
        });

  /// The row as the server sends it: with what stands for all of it.
  Map<String, dynamic> _itemJson(Map<String, dynamic> item) =>
      server.tells ? {...item, 'tag': _tagOf(item)} : item;

  static int _tagOf(Map<String, dynamic> item) {
    var tag = 17;
    for (final unit in jsonEncode(item).codeUnits) {
      tag = (tag * 31 + unit) % 4503599627370496;
    }
    return tag;
  }

  @override
  Map<String, dynamic>? contentsOf(String type, Map<String, dynamic> payload,
      List<Map<String, dynamic>> later) {
    if (!type.startsWith('list:')) return null;
    Set<String> about(Map<String, dynamic> payload) => {
          if (payload['item_id'] case final String id) id,
          ...?(payload['item_ids'] as String?)?.split(','),
        };
    final listId = payload['list_id'] as String;
    switch (type) {
      case 'list:deleted':
        return const {};
      case 'list:created' || 'list:updated' || 'list:archived':
        final list = lists[listId];
        return {
          if (list != null)
            'lists': [
              {
                ..._listJson(list),
                if (_archived.contains(listId))
                  'archived_at': list['updated_at'],
              }
            ],
        };
    }
    final ids = about(payload);
    if (ids.isEmpty) return null;
    ids.removeAll({for (final payload in later) ...about(payload)});
    return {
      'items': [
        for (final id in ids)
          if (!_deletedItems.contains(id)) _itemJson(items[id]!)
      ],
      'gone': [
        for (final id in ids)
          if (_deletedItems.contains(id))
            {'id': id, 'updated_at': items[id]!['updated_at']}
      ],
    };
  }

  SyncReply _sync(SyncRequest request) {
    final held = {
      for (final sum in (request.query['held'] ?? '').split(','))
        if (sum.isNotEmpty) int.parse(sum, radix: 36)
    };
    return SyncReply.ok({
      'lists': [
        for (final list in openLists)
          {
            ..._listJson(list),
            if (itemsOf(list['id'] as String).map(_itemJson).toList()
                case final its
                when its.isEmpty ||
                    !held.contains(its.fold<int>(
                        0,
                        (sum, i) =>
                            (sum + (i['tag'] as int)) % 4503599627370496)))
              'items': its,
          }
      ],
    });
  }

  List<Map<String, dynamic>> get liveItems =>
      [for (final id in lists.keys) ...itemsOf(id)];

  void _item(String type, Map<String, dynamic> item, SyncRequest request) =>
      server.publish(type, {
        'item_id': item['id'],
        'list_id': item['list_id'],
        if (request.client != null) 'client_id': request.client,
      });

  void _list(String type, String listId, SyncRequest request,
          [Iterable<String> itemIds = const []]) =>
      server.publish(type, {
        'list_id': listId,
        if (server.tells && itemIds.isNotEmpty) 'item_ids': itemIds.join(','),
        if (request.client != null) 'client_id': request.client,
      });

  Map<String, dynamic> _listJson(Map<String, dynamic> list) => {
        ...list,
        if (server.tells) 'item_count': itemsOf(list['id'] as String).length,
        'item_preview': [
          for (final i in itemsOf(list['id'] as String).take(4)) i['name']
        ],
      };

  @override
  SyncReply? handle(SyncRequest request) {
    final at = request.segments;
    final body = request.body ?? const {};
    if (at.first == 'shopping' && at.last == 'trip') {
      // Dio repeats the list ids; the harness joins them with commas.
      final ids = (request.query['list_id'] ?? '').split(',');
      return SyncReply.ok({
        'lists': [
          for (final id in ids)
            if (lists.containsKey(id)) {'list_id': id, 'items': itemsOf(id)}
        ],
      });
    }
    if (at.first == 'groups' && at.last == 'purchases') {
      return const SyncReply.ok({});
    }
    if (at.first != 'lists') return null;
    if (at.length == 1) {
      if (request.method == 'GET') {
        final offset = int.parse(request.query['offset'] ?? '0');
        final limit = int.parse(request.query['limit'] ?? '50');
        return SyncReply.ok(
            [for (final l in openLists.skip(offset).take(limit)) _listJson(l)]);
      }
      final now = server.stamp();
      final list = <String, dynamic>{
        'id': server.newId(),
        'group_id': body['group_id'],
        'name': body['name'],
        'type': body['type'] ?? 'shopping',
        'created_at': now,
        'updated_at': now,
      };
      lists[list['id'] as String] = list;
      _list('list:created', list['id'] as String, request);
      return SyncReply(201, _listJson(list));
    }
    if (at[1] == 'sync' && server.tells) return _sync(request);
    if (at[1] == 'ops') return server.inOneBurst(() => _ops(request, body));
    final listId = at[1];
    final list = lists[listId];
    if (list == null) return notFoundReply;
    return _onList(list, request, at, body);
  }

  SyncReply _ops(SyncRequest request, Map<String, dynamic> body) {
    final results = <Map<String, dynamic>>[];
    for (final op in (body['ops'] as List).cast<Map<String, dynamic>>()) {
      final reply = server.handle(SyncRequest(
        op['method'] as String,
        op['path'] as String,
        body: (op['body'] as Map?)?.cast<String, dynamic>(),
        key: op['idempotency_key'] as String?,
        client: request.client,
        user: request.user,
      ));
      results.add({'status': reply.status, 'body': reply.body});
      if (reply.status >= 500) break;
    }
    return SyncReply.ok({'results': results});
  }

  SyncReply? _onList(Map<String, dynamic> list, SyncRequest request,
      List<String> at, Map<String, dynamic> body) {
    final listId = at[1];
    if (at.length == 2) {
      switch (request.method) {
        case 'GET':
          return SyncReply.ok(_listJson(list));
        case 'PATCH':
          list['name'] = body['name'] ?? list['name'];
          list['type'] = body['type'] ?? '';
          list['updated_at'] = server.stamp();
          _list('list:updated', listId, request);
          return SyncReply.ok(_listJson(list));
        case 'DELETE':
          lists.remove(listId);
          _list('list:deleted', listId, request);
          return const SyncReply(204);
      }
    }
    switch (at[2]) {
      case 'archive':
        _archived.add(listId);
        _list('list:archived', listId, request);
        return const SyncReply(204);
      case 'reminder':
        list['remind_at'] = body['remind_at'];
        return SyncReply.ok(_listJson(list));
      case 'reorder':
        final live = {for (final i in itemsOf(listId)) i['id']: i};
        var position = 0;
        for (final id in (body['item_ids'] as List)) {
          // No new version: a move is no edit of the item.
          if (live[id] case final row?) row['position'] = position++;
        }
        _list('list:items_reordered', listId, request, live.keys.cast());
        return const SyncReply(204);
    }
    if (at[2] != 'items') return null;
    if (at.length == 3) {
      if (request.method == 'GET') {
        final offset = int.parse(request.query['offset'] ?? '0');
        final limit = int.parse(request.query['limit'] ?? '50');
        return SyncReply.ok(
            itemsOf(listId).skip(offset).take(limit).map(_itemJson).toList());
      }
      return SyncReply(201, _itemJson(_create(listId, body, request)));
    }
    if (at[3] == 'clear') {
      final gone = [
        for (final i in itemsOf(listId))
          if (body['only_checked'] != true || i['checked'] == true)
            i['id'] as String
      ];
      for (final id in gone) {
        _take(id);
      }
      if (gone.isNotEmpty) {
        _list('list:items_cleared', listId, request, gone);
      }
      return SyncReply.ok({'deleted': gone.length, 'deleted_ids': gone});
    }
    if (at[3] == 'add') {
      String words(Object? s) => ((s as String?) ?? '')
          .trim()
          .split(RegExp(r'\s+'))
          .join(' ')
          .toLowerCase();
      for (final item in itemsOf(listId)) {
        if (item['checked'] == true ||
            words(item['name']) != words(body['name']) ||
            words(item['unit']) != words(body['unit'])) {
          continue;
        }
        item['quantity'] = (item['quantity'] as num) + (body['amount'] as num);
        if (item['note'] == '') item['note'] = body['note'] ?? '';
        item['updated_at'] = server.stamp();
        _item('list:item_updated', item, request);
        return SyncReply.ok(_itemJson(item));
      }
      return SyncReply.ok(_itemJson(
          _create(listId, {...body, 'quantity': body['amount']}, request)));
    }
    final item = items[at[3]];
    if (item == null || item['list_id'] != listId) return notFoundReply;
    final id = item['id'] as String;
    if (at.length == 5 && at[4] == 'restore') {
      if (_deletedItems.remove(id)) {
        item['updated_at'] = server.stamp();
        _item('list:item_created', item, request);
      }
      return SyncReply.ok(_itemJson(item));
    }
    if (_deletedItems.contains(id)) return notFoundReply;
    switch (request.method) {
      case 'DELETE':
        _take(id);
        _item('list:item_deleted', item, request);
        return const SyncReply(204);
      case 'PATCH':
        final based = body['expected_updated_at'] as String?;
        int seconds(String t) =>
            DateTime.parse(t).toUtc().millisecondsSinceEpoch ~/ 1000;
        if (based != null &&
            seconds(item['updated_at'] as String) > seconds(based)) {
          return SyncReply(409, {
            'error': 'conflict',
            'current': {..._itemJson(item)}
          });
        }
        for (final e in body.entries) {
          if (e.key != 'expected_updated_at') item[e.key] = e.value;
        }
        item['updated_at'] = server.stamp();
        _item('list:item_updated', item, request);
        return SyncReply.ok(_itemJson(item));
    }
    return null;
  }

  void _take(String itemId) {
    _deletedItems.add(itemId);
    if (server.tells) items[itemId]!['updated_at'] = server.stamp();
  }

  Map<String, dynamic> _create(
      String listId, Map<String, dynamic> body, SyncRequest request) {
    final now = server.stamp();
    var last = -1;
    for (final i in itemsOf(listId)) {
      if ((i['position'] as int) > last) last = i['position'] as int;
    }
    final item = <String, dynamic>{
      'id': server.newId(),
      'list_id': listId,
      'name': body['name'],
      'quantity': body['quantity'] ?? 1,
      'unit': body['unit'] ?? '',
      'note': body['note'] ?? '',
      if (body['price_cents'] != null) 'price_cents': body['price_cents'],
      if (body['canonical_item_id'] != null)
        'canonical_item_id': body['canonical_item_id'],
      'checked': false,
      'position': last + 1,
      'added_by': request.user ?? SyncServer.me,
      'created_at': now,
      'updated_at': now,
    };
    items[item['id'] as String] = item;
    creates.update(item['name'] as String, (n) => n + 1, ifAbsent: () => 1);
    _item('list:item_created', item, request);
    return item;
  }
}

/// A plain collection under [base] (/expenses, /meal-plans …): rows made,
/// changed and deleted by id. [seen] shapes a row as its list sends it.
class RowsApi extends SyncApi {
  RowsApi(this.base, {this.listPath, this.seen, this.also});

  final String base;

  /// Where the rows are read, when that is not [base].
  final String? listPath;
  final Object? Function(Map<String, dynamic> row)? seen;

  /// Other GETs of the feature, by path.
  final Map<String, Object?>? also;

  final Map<String, Map<String, dynamic>> rows = {};

  /// Every row ever made, deleted ones too.
  int created = 0;

  @override
  SyncReply? handle(SyncRequest request) {
    final path = request.path;
    final body = request.body ?? const <String, dynamic>{};
    if (request.method == 'GET') {
      if (also?.containsKey(path) ?? false) return SyncReply.ok(also![path]);
      if (path.startsWith('$base/') && listPath != path) {
        final row = rows[path.substring(base.length + 1)];
        return row == null ? notFoundReply : SyncReply.ok(row);
      }
      if (path != (listPath ?? base)) return null;
      final offset = int.parse(request.query['offset'] ?? '0');
      final limit = int.parse(request.query['limit'] ?? '50');
      return SyncReply.ok([
        for (final row
            in rows.values.toList().reversed.skip(offset).take(limit))
          seen == null ? row : seen!(row),
      ]);
    }
    if (path == base) {
      final now = server.stamp();
      final row = <String, dynamic>{
        'user_id': request.user ?? SyncServer.me,
        ...body,
        'id': server.newId(),
        'created_at': now,
        'updated_at': now,
      };
      rows[row['id'] as String] = row;
      created++;
      server.publish('$base:changed', const {});
      return SyncReply(201, row);
    }
    if (!path.startsWith('$base/')) return null;
    final id = path.substring(base.length + 1).split('/').first;
    final row = rows[id];
    if (row == null) return notFoundReply;
    if (request.method == 'DELETE') {
      rows.remove(id);
      server.publish('$base:changed', const {});
      return const SyncReply(204);
    }
    final based = body['expected_updated_at'] as String?;
    if (based != null &&
        DateTime.parse(row['updated_at'] as String)
            .isAfter(DateTime.parse(based).add(const Duration(seconds: 1)))) {
      return SyncReply(409, {
        'error': 'conflict',
        'current': {...row},
      });
    }
    for (final e in body.entries) {
      if (e.key != 'expected_updated_at') row[e.key] = e.value;
    }
    row['updated_at'] = server.stamp();
    server.publish('$base:changed', const {});
    return SyncReply.ok(row);
  }
}
