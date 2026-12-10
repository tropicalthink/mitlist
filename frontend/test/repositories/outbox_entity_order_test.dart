import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/repositories/outbox_drainer.dart';
import 'package:mitlist/storage/app_database.dart';

DioException _serverError() {
  final options = RequestOptions(path: '/lists/l/items/x');
  return DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: 503),
    type: DioExceptionType.badResponse,
  );
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
  });

  tearDown(() => db.close());

  test(
      'a change waiting to be retried is not overtaken by a later change of '
      'the same item', () async {
    await db.enqueueOutbox(
        id: 'tick',
        type: 'updateItem',
        payload: {'checked': true},
        entityType: 'listItem',
        entityId: 'x');
    await db.enqueueOutbox(
        id: 'untick',
        type: 'updateItem',
        payload: {'checked': false},
        entityType: 'listItem',
        entityId: 'x');
    await db.enqueueOutbox(
        id: 'other',
        type: 'updateItem',
        payload: {'checked': true},
        entityType: 'listItem',
        entityId: 'y');

    final sent = <String>[];
    var failNext = true;
    Future<void> drain() => OutboxDrainer(db).drain(
          types: const ['updateItem'],
          handlers: {
            'updateItem': (op, payload) async {
              if (failNext) {
                failNext = false;
                throw _serverError();
              }
              sent.add(op.id);
              await db.deleteOutboxOp(op.id);
            },
          },
        );

    await drain(); // the tick fails and backs off
    await drain(); // a drain right after, inside the tick's backoff

    expect(sent, ['other'], reason: 'the untick waits for the tick it follows');
    final queued = await db.select(db.outboxOps).get();
    expect(queued.map((op) => op.id), ['tick', 'untick']);
  });
}
