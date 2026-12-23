// A thing made here and edited twice around its create's answer: the first
// edit fails on the way and waits, and the second must not overtake it (it
// would be undone when the first is sent again).

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

final _day = DateTime.utc(2026);

/// Answers a create once [gate] opens; edits fail while [offline].
class _Server implements ChoreService, RecipeService {
  final asked = Completer<void>();
  final gate = Completer<void>();
  bool offline = true;
  final edits = <Object?>[];

  Future<void> _edit(Object? value) async {
    edits.add(value);
    if (offline) {
      throw DioException(
        requestOptions: RequestOptions(path: '/'),
        type: DioExceptionType.connectionError,
      );
    }
  }

  @override
  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    asked.complete();
    await gate.future;
    return Chore(
        id: 'server',
        groupId: req.groupId,
        rotationType: 'none',
        frequency: 'daily',
        isActive: true,
        name: req.name,
        createdAt: _day,
        updatedAt: _day);
  }

  @override
  Future<Chore> updateChoreBody(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    await _edit(body['name']);
    return Chore(
        id: id,
        groupId: 'g',
        rotationType: 'none',
        frequency: 'daily',
        isActive: true,
        name: body['name'] as String,
        createdAt: _day,
        updatedAt: _day);
  }

  Recipe _recipe(Object? title) => Recipe.fromJson({
        'id': 'server',
        'title': title,
        'created_at': _day.toIso8601String(),
        'updated_at': _day.toIso8601String(),
      });

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    asked.complete();
    await gate.future;
    return _recipe(body['title']);
  }

  @override
  Future<Recipe> updateRecipeRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    await _edit(body['title']);
    return _recipe(body['title']);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late AppDatabase db;
  late _Server server;
  setUp(() {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    server = _Server();
  });
  tearDown(() => db.close());

  /// The first edit is made while the create is out, the second after it.
  Future<void> run({
    required Future<void> Function() drain,
    required Future<void> Function(String name) edit,
  }) async {
    final out = drain();
    await server.asked.future;
    await edit('first');
    server.gate.complete();
    await out;
    // Sent if the pass had not reached it: no answer comes.
    await drain();
    expect(server.edits, isNotEmpty);
    expect(server.edits, everyElement('first'));
    server.offline = false;
    await edit('second');
    await drain();
    expect(server.edits, isNot(contains('second')),
        reason: 'the first edit is still to be sent again');
  }

  test('a chore', () async {
    final repo = ChoreRepository(db: db, remote: server, onLocalWrite: () {});
    final made = (await repo.createOfflineFirst(
            const CreateChoreRequest(groupId: 'g', name: 'Dishes')))
        .chore;
    await run(
      drain: repo.drainOutboxOnce,
      edit: (name) =>
          repo.updateOfflineFirst(made, UpdateChoreRequest(name: name)),
    );
  });

  test('a chore read while its create is answered is there', () async {
    final repo = ChoreRepository(db: db, remote: server, onLocalWrite: () {});
    final made = (await repo.createOfflineFirst(
            const CreateChoreRequest(groupId: 'g', name: 'Dishes')))
        .chore;
    final out = repo.drainOutboxOnce();
    await server.asked.future;
    server.gate.complete();
    var done = false;
    unawaited(out.whenComplete(() => done = true));
    final reads = <Future<CurrentChore?>>[];
    while (!done) {
      reads.add(repo.getCachedChore('g', made.id));
      await Future<void>.delayed(Duration.zero);
    }
    expect(await Future.wait(reads), everyElement(isNotNull));
  });

  test('a recipe', () async {
    final repo = RecipeRepository(db: db, remote: server, onLocalWrite: () {});
    final made = await repo
        .createRecipeOfflineFirst(const CreateRecipeRequest(title: 'Soup'));
    await run(
      drain: repo.drainOutboxOnce,
      edit: (name) =>
          repo.updateRecipeOfflineFirst(made, UpdateRecipeRequest(title: name)),
    );
  });
}
