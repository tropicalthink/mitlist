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

/// A v1.0.5 server holding a list its own rename left untyped (""): it never
/// types it back, and its edit sets the type to whatever the body says.
class _OldServer implements HttpClientAdapter {
  _OldServer(this.items);

  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> edits = [];
  String type = '';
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

Map<String, dynamic> _item(String id, String name,
        {String? canonicalItemId, int? priceCents}) =>
    {
      'id': id,
      'list_id': _listId,
      'name': name,
      if (canonicalItemId != null) 'canonical_item_id': canonicalItemId,
      if (priceCents != null) 'price_cents': priceCents,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };

Future<(ListRepository, _OldServer)> _repoOn(
    List<Map<String, dynamic>> items) async {
  final server = _OldServer(items);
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

/// A list a v1.0.5 server's rename left untyped stayed untyped for good
/// there: only a newer server types it, and the app read "" as no kind, so
/// it was offered nowhere a shopping list is. The app now tells its kind
/// from its items, as the newer server does, keeps it over the server's ""
/// and sends it with the next rename, which puts it back on the server.
void main() {
  test('an untyped list with a grocery is a shopping list again', () async {
    final (repo, server) = await _repoOn([
      _item('i1', 'Milk',
          canonicalItemId: '22222222-2222-4222-8222-222222222222'),
      _item('i2', 'Something'),
    ]);

    await repo.refreshLists(_groupId);
    await repo.refreshItems(_listId);
    expect(await _cachedType(repo), 'shopping');

    // The server still says "": the kind stays.
    await repo.refreshLists(_groupId);
    expect(await _cachedType(repo), 'shopping');

    await repo.updateListOfflineFirst(
        _listId, const UpdateListRequest(name: 'Weekly shop'));
    await repo.drainOutboxOnce();
    expect(server.edits, [
      {'name': 'Weekly shop', 'type': 'shopping'},
    ]);
    expect(server.type, 'shopping');
  });

  test('an untyped list with a price is a shopping list again', () async {
    final (repo, _) =
        await _repoOn([_item('i1', 'Batteries', priceCents: 499)]);

    await repo.refreshLists(_groupId);
    await repo.refreshItems(_listId);
    expect(await _cachedType(repo), 'shopping');
  });

  test('an untyped list of plain to-dos is a to-do list', () async {
    final (repo, server) =
        await _repoOn([_item('i1', 'Call the plumber'), _item('i2', 'Bins')]);

    await repo.refreshLists(_groupId);
    await repo.refreshItems(_listId);
    expect(await _cachedType(repo), 'todo');

    await repo.refreshLists(_groupId);
    expect(await _cachedType(repo), 'todo');

    await repo.updateListOfflineFirst(
        _listId, const UpdateListRequest(name: 'Chores'));
    await repo.drainOutboxOnce();
    expect(server.edits.single['type'], 'todo');
  });
}
