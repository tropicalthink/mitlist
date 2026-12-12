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

const _listId = 'list-1';

/// A v1.0.5 server: its list edit sets the type to whatever the body says,
/// so a body without one erases it.
class _OldServer implements HttpClientAdapter {
  final List<Map<String, dynamic>> edits = [];
  String type = 'shopping';

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path.replaceFirst('/api/v1', '');
    if (options.method != 'PATCH' || path != '/lists/$_listId') {
      return _json(404, {'error': 'not_found'});
    }
    final body = (options.data as Map).cast<String, dynamic>();
    edits.add(body);
    type = body['type'] as String? ?? '';
    return _json(200, {
      'id': _listId,
      'group_id': 'group-1',
      'name': body['name'],
      'type': type,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    });
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

/// Renaming a list on a v1.0.5 server erased its type: the app sent only the
/// name. Every rename now carries the type the list has.
void main() {
  for (final type in ['shopping', 'todo', '']) {
    test('renaming a list keeps its type "$type" on an older server', () async {
      final server = _OldServer()..type = type;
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
      await db.upsertListsRows([
        ListsTableCompanion(
          id: const Value(_listId),
          groupId: const Value('group-1'),
          name: const Value('Groceries'),
          type: Value(type),
          createdAt: Value(DateTime.utc(2026)),
          updatedAt: Value(DateTime.utc(2026)),
        ),
      ]);
      final repo = ListRepository(db: db, remote: remote, autoSync: false);

      await repo.updateListOfflineFirst(
          _listId, const UpdateListRequest(name: 'Weekly shop'));
      await repo.drainOutboxOnce();

      expect(server.edits, [
        {'name': 'Weekly shop', if (type.isNotEmpty) 'type': type},
      ]);
      expect(server.type, type);
    });
  }
}
