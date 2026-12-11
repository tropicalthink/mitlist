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
import 'package:mitlist/storage/app_database.dart';

const _groupId = '11111111-1111-4111-8111-111111111111';
const _listId = 'list-1';

/// A v1.0.5 server: its edit sets the type to whatever the body says (none
/// erases it, which is how a rename left lists untyped), it never types a
/// list back, and its item reads carry no canonical_item_id (e3b6b8b1 came
/// later).
class _OldServer implements HttpClientAdapter {
  _OldServer(this.items, {this.type = ''});

  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> edits = [];
  String type;
  String name = 'Weekly';

  Map<String, dynamic> get _list => {
        'id': _listId,
        'group_id': _groupId,
        'name': name,
        'type': type,
        'item_count': items.length,
        'item_preview': [for (final item in items) item['name']],
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      };

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path.replaceFirst('/api/v1', '');
    if (options.method == 'GET' && path == '/lists') return _json([_list]);
    if (options.method == 'GET' && path == '/lists/$_listId/items') {
      return _json(items);
    }
    if (options.method == 'PATCH' && path == '/lists/$_listId') {
      final body = (options.data as Map).cast<String, dynamic>();
      edits.add(body);
      name = body['name'] as String? ?? name;
      type = body['type'] as String? ?? '';
      return _json(_list);
    }
    return ResponseBody.fromString(jsonEncode({'error': 'not_found'}), 404,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        });
  }

  ResponseBody _json(Object body) => ResponseBody.fromString(
        jsonEncode(body),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _item(String id, String name) => {
      'id': id,
      'list_id': _listId,
      'name': name,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };

Future<(ListRepository, _OldServer)> _repoOn(List<Map<String, dynamic>> items,
    {String type = ''}) async {
  final server = _OldServer(items, type: type);
  final db = AppDatabase(DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
    ..httpClientAdapter = server;
  final container =
      ProviderContainer(overrides: [dioProvider.overrideWithValue(dio)]);
  addTearDown(container.dispose);
  final remote = await container.read(listServiceProviderAsync.future);
  return (ListRepository(db: db, remote: remote, autoSync: false), server);
}

Future<String> _cachedType(ListRepository repo) async =>
    (await repo.getListsByGroupOnce(_groupId)).single.type;

/// A list a v1.0.5 server's rename left untyped. The app must not guess its
/// kind (D-51): a guess sent with the next rename is stored for everyone, and
/// from a v1.0.5 server's items, which carry no grocery link, a shopping list
/// of plain groceries looked like a to-do list. It stays untyped until the
/// server types it (db.BackfillUntypedLists) or a person picks a kind.
void main() {
  test('an untyped shopping list is not guessed a to-do list', () async {
    final (repo, server) =
        await _repoOn([_item('i1', 'Milk'), _item('i2', 'Eggs')]);

    await repo.refreshLists(_groupId);
    await repo.refreshItems(_listId);
    await repo.refreshLists(_groupId);
    expect(await _cachedType(repo), isNot('todo'));

    await repo.updateListOfflineFirst(
        _listId, const UpdateListRequest(name: 'Weekly shop'));
    await repo.drainOutboxOnce();
    expect(server.edits, [
      {'name': 'Weekly shop'},
    ]);
    expect(server.type, '');
  });

  test('a rename keeps the kind the server gave', () async {
    final (repo, server) =
        await _repoOn([_item('i1', 'Milk')], type: 'shopping');

    await repo.refreshLists(_groupId);
    await repo.refreshItems(_listId);
    await repo.updateListOfflineFirst(
        _listId, const UpdateListRequest(name: 'Weekly shop'));
    await repo.drainOutboxOnce();

    expect(server.edits, [
      {'name': 'Weekly shop', 'type': 'shopping'},
    ]);
    expect(server.type, 'shopping');
  });
}
