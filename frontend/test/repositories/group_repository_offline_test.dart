import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/storage/app_database.dart';

AppDatabase _memoryDb() => AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

Group _group(String id, String name,
        {String currency = 'EUR', String? timeZone = 'Europe/Berlin'}) =>
    Group(
      id: id,
      name: name,
      currency: currency,
      timeZone: timeZone,
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

DioException _offline() => DioException(
      requestOptions: RequestOptions(path: '/groups'),
      type: DioExceptionType.connectionError,
    );

class _GroupService implements GroupService {
  List<Group> groups = [];
  Object? updateError;
  final updates = <(String, UpdateGroupRequest)>[];

  /// Every update the app sent, refused ones included.
  final asked = <UpdateGroupRequest>[];
  int listCalls = 0;

  /// When set, [listGroups] answers only once this completes.
  Future<void>? listGate;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async {
    listCalls++;
    await listGate;
    return List.of(groups);
  }

  @override
  Future<Group> updateGroup(String groupId, UpdateGroupRequest request) async {
    asked.add(request);
    final error = updateError;
    if (error != null) Error.throwWithStackTrace(error, StackTrace.current);
    if (request.name != null && request.name!.trim().isEmpty) {
      throw DioException(
        requestOptions: RequestOptions(path: '/groups/$groupId'),
        response: Response(
          requestOptions: RequestOptions(path: '/groups/$groupId'),
          statusCode: 400,
        ),
        type: DioExceptionType.badResponse,
      );
    }
    updates.add((groupId, request));
    final current = groups.firstWhere((g) => g.id == groupId);
    final updated = Group(
      id: current.id,
      name: request.name ?? current.name,
      description: request.description ?? current.description,
      currency: request.currency ?? current.currency,
      timeZone: request.timeZone ?? current.timeZone,
      memberCount: current.memberCount,
      createdAt: current.createdAt,
      updatedAt: current.updatedAt,
    );
    groups = [
      for (final g in groups)
        if (g.id == groupId) updated else g,
    ];
    return updated;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late AppDatabase db;
  late _GroupService service;
  late bool offline;
  late int localWrites;
  late GroupRepository repo;

  setUp(() async {
    db = _memoryDb();
    service = _GroupService()..groups = [_group('g1', 'Home')];
    offline = false;
    localWrites = 0;
    repo = GroupRepository(
      db: db,
      groups: service,
      onLocalWrite: () => localWrites++,
      isKnownOffline: () => offline,
    );
    await repo.refreshGroups();
    await db.upsertHubGroup(
      groupId: 'g1',
      groupJson: jsonEncode(_group('g1', 'Home').toJson()),
    );
  });

  tearDown(() => db.close());

  Future<Group> hubGroup() async => Group.fromJson(
      (jsonDecode((await db.getHubGroupOnce('g1'))!.groupJson) as Map)
          .cast<String, dynamic>());

  test('reads and the initial sync at a cold start share one request',
      () async {
    final gate = Completer<void>();
    service
      ..listGate = gate.future
      ..listCalls = 0;

    await repo.loadGroups(); // answers from the cache, refreshes behind it
    await repo.loadGroups(); // a second screen reading the households
    final sync = repo.refreshGroups(joinRunning: true);
    gate.complete();
    await sync;

    expect(service.listCalls, 1);
  });

  test('a refresh after a membership change never reuses a running one',
      () async {
    final gate = Completer<void>();
    service
      ..listGate = gate.future
      ..listCalls = 0;
    await repo.loadGroups();

    service.groups = [...service.groups, _group('g2', 'Cabin')];
    final after = repo.refreshGroups();
    gate.complete();

    expect((await after).map((g) => g.id), contains('g2'));
    expect(service.listCalls, 2);
  });

  test('offline, a rename is applied to every cached copy and queued',
      () async {
    offline = true;

    final result = await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat'));

    expect(result.queued, isTrue);
    expect(result.group?.name, 'Flat');
    expect(service.updates, isEmpty);
    expect((await repo.getGroupsOnce()).single.name, 'Flat');
    expect((await hubGroup()).name, 'Flat');
    expect(localWrites, 1);
    expect(await db.getOutboxOpsByType(GroupRepository.updateGroupOp),
        hasLength(1));
  });

  test('a request that cannot reach the server is queued too', () async {
    service.updateError = ApiException('offline', cause: _offline());

    final result = await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat'));

    expect(result.queued, isTrue);
    expect((await repo.getGroupsOnce()).single.name, 'Flat');
  });

  test(
      'a rename whose answer was lost is not sent again over the rename '
      'that came after it', () async {
    // The first rename reaches nobody we hear from: it is queued.
    service.updateError = _offline();
    await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat'));
    service.updateError = null;

    // The network is fine again and the person renames once more.
    final second = await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Our flat'));
    expect(second.group?.name, 'Our flat');
    await repo.drainOutboxOnce();

    expect(service.groups.single.name, 'Our flat');
    expect((await repo.getGroupsOnce()).single.name, 'Our flat');
    expect(await db.getOutboxOpsByType(GroupRepository.updateGroupOp), isEmpty);
    // Another detail does not wait for anything.
    service.updateError = _offline();
    await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat 2'));
    service.updateError = null;
    final zones = await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(choreZones: ['Kitchen']));
    expect(zones.queued, isFalse);
  });

  test('a server refusal is rethrown and nothing is queued', () async {
    service.updateError = ApiException('forbidden',
        cause: DioException(
          requestOptions: RequestOptions(path: '/groups/g1'),
          response: Response(
            requestOptions: RequestOptions(path: '/groups/g1'),
            statusCode: 403,
          ),
          type: DioExceptionType.badResponse,
        ));

    await expectLater(
      repo.updateGroupOfflineFirst(
          'g1', const UpdateGroupRequest(name: 'Flat')),
      throwsA(isA<ApiException>()),
    );
    expect(await db.outboxCount(), 0);
    expect((await repo.getGroupsOnce()).single.name, 'Home');
  });

  test(
      'a currency change that cannot reach the server is refused, never queued',
      () async {
    offline = true;
    service.updateError = ApiException('offline', cause: _offline());

    await expectLater(
      repo.updateGroupOfflineFirst(
          'g1', const UpdateGroupRequest(currency: 'GBP')),
      throwsA(isA<ApiException>()),
    );
    expect(await db.outboxCount(), 0);
    expect((await repo.getGroupsOnce()).single.currency, 'EUR');
    expect((await hubGroup()).currency, 'EUR');
  });

  test('queued edits coalesce, and a refresh keeps them on top', () async {
    offline = true;
    await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat'));
    await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(description: 'Ours'));

    final ops = await db.getOutboxOpsByType(GroupRepository.updateGroupOp);
    expect(ops, hasLength(1));
    expect(jsonDecode(ops.single.payloadJson)['patch'],
        {'name': 'Flat', 'description': 'Ours'});

    // The server still has the old details.
    await repo.refreshGroups();
    final cached = (await repo.getGroupsOnce()).single;
    expect(cached.name, 'Flat');
    expect(cached.description, 'Ours');
    expect(
        (await GroupRepository.withPendingEdits(db, _group('g1', 'Home'))).name,
        'Flat');
  });

  test('an edit the server refused does not ride along with the next one',
      () async {
    await repo.queueGroupUpdate('g1', const UpdateGroupRequest(name: ''));
    await repo.drainOutboxOnce();
    expect(service.updates, isEmpty);

    await repo.queueGroupUpdate(
        'g1', const UpdateGroupRequest(description: 'Ours'));
    await repo.drainOutboxOnce();

    expect(service.updates.single.$2.name, isNull);
    expect(service.updates.single.$2.description, 'Ours');
  });

  test(
      'a refused rename replaced by a newer one is neither shown nor sent '
      'again', () async {
    await repo.queueGroupUpdate('g1', const UpdateGroupRequest(name: ''));
    await repo.drainOutboxOnce();
    await repo.queueGroupUpdate('g1', const UpdateGroupRequest(name: 'Flat'));
    await repo.drainOutboxOnce();

    expect((await repo.getGroupsOnce()).single.name, 'Flat');
    expect((await hubGroup()).name, 'Flat');
    expect(
        (await GroupRepository.withPendingEdits(db, _group('g1', 'Flat'))).name,
        'Flat');

    // Retry in the sync sheet.
    await db.resetFailedOutboxOps();
    await repo.drainOutboxOnce();

    expect(service.asked.map((r) => r.name), ['', 'Flat']);
  });

  test('chore zone edits are not folded into admin-only detail edits',
      () async {
    offline = true;
    await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat'));
    await repo.queueGroupUpdate(
        'g1', const UpdateGroupRequest(choreZones: ['Kitchen']));

    expect(await db.getOutboxOpsByType(GroupRepository.updateGroupOp),
        hasLength(2));
    expect((await repo.getGroupsOnce()).single.choreZones, ['Kitchen']);
  });

  test('an edit of a household that was deleted meanwhile is dropped',
      () async {
    offline = true;
    await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat'));

    service.updateError = ApiException('not found',
        cause: DioException(
          requestOptions: RequestOptions(path: '/groups/g1'),
          response: Response(
              requestOptions: RequestOptions(path: '/groups/g1'),
              statusCode: 404),
          type: DioExceptionType.badResponse,
        ));
    await repo.drainOutboxOnce();

    expect(await db.outboxCount(), 0);
  });

  test('the drain sends the queued patch and caches the answer', () async {
    offline = true;
    await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat', description: 'Ours'));

    await repo.drainOutboxOnce();

    expect(service.updates.single.$2.name, 'Flat');
    expect(service.updates.single.$2.description, 'Ours');
    expect(service.updates.single.$2.currency, isNull);
    expect(await db.outboxCount(), 0);
    expect((await repo.getGroupsOnce()).single.name, 'Flat');
    expect((await hubGroup()).name, 'Flat');
  });

  test('offline, a time zone change is queued and the drain sends it',
      () async {
    offline = true;

    final result = await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(timeZone: 'Asia/Tokyo'));

    expect(result.queued, isTrue);
    expect(result.group?.timeZone, 'Asia/Tokyo');
    expect((await repo.getGroupsOnce()).single.timeZone, 'Asia/Tokyo');
    expect((await hubGroup()).timeZone, 'Asia/Tokyo');

    await repo.drainOutboxOnce();

    expect(service.updates.single.$2.timeZone, 'Asia/Tokyo');
    expect(service.groups.single.timeZone, 'Asia/Tokyo');
    expect(await db.outboxCount(), 0);
  });

  test('an offline rename keeps the household time zone', () async {
    offline = true;

    final result = await repo.updateGroupOfflineFirst(
        'g1', const UpdateGroupRequest(name: 'Flat'));

    expect(result.group?.timeZone, 'Europe/Berlin');
    expect((await repo.getGroupsOnce()).single.timeZone, 'Europe/Berlin');
    expect((await hubGroup()).timeZone, 'Europe/Berlin');
  });
}
