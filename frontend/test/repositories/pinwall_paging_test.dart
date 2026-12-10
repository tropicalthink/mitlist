import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/storage/app_database.dart';

const _groupId = 'group-1';

/// A board of [count] notes served in pages; [ignoresOffset] is an old
/// server that always answers with the first page.
class _PagedPinwallService implements PinwallService {
  _PagedPinwallService(int count, {this.ignoresOffset = false})
      : posts = [for (var i = 0; i < count; i++) _post(i)];

  final List<PinwallPost> posts;
  final bool ignoresOffset;
  int calls = 0;

  @override
  Future<List<PinwallPost>> listPosts(String groupId,
      {int limit = 50, int offset = 0}) async {
    calls++;
    final start = ignoresOffset ? 0 : offset;
    if (start >= posts.length) return [];
    return posts.sublist(start, (start + limit).clamp(0, posts.length));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

PinwallPost _post(int i) => PinwallPost.fromJson({
      'id': 'p$i',
      'group_id': _groupId,
      'user_id': 'housemate',
      'content': 'note $i',
      'created_at': DateTime.utc(2026, 1, 1)
          .subtract(Duration(minutes: i))
          .toIso8601String(),
    });

Map<String, dynamic> _entry(String id, DateTime createdAt) => {
      'id': id,
      'group_id': _groupId,
      'content': id,
      'created_at': createdAt.toIso8601String(),
    };

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
  });

  tearDown(() => db.close());

  test('a refresh reads the whole board, not just the newest page', () async {
    final remote = _PagedPinwallService(PinwallRepository.pageSize + 120);
    final repo = PinwallRepository(db: db, remote: remote);

    await repo.refreshPosts(_groupId);

    final cached = await repo.getPostsOnce(_groupId);
    expect(cached, hasLength(PinwallRepository.pageSize + 120));
    expect(cached.last.id, 'p${PinwallRepository.pageSize + 119}');
    expect(remote.calls, 2);
  });

  test('a server that ignores offset is read once, not forever', () async {
    final remote = _PagedPinwallService(PinwallRepository.pageSize + 10,
        ignoresOffset: true);
    final repo = PinwallRepository(db: db, remote: remote);

    await repo.refreshPosts(_groupId);

    expect(await repo.getPostsOnce(_groupId),
        hasLength(PinwallRepository.pageSize));
    expect(remote.calls, 2);
  });

  group('mergeNewestPosts', () {
    final t = DateTime.utc(2026, 3, 1);
    final cached = [
      _entry('new-deleted', t),
      _entry('kept-newest', t.subtract(const Duration(hours: 1))),
      _entry('old', t.subtract(const Duration(days: 30))),
    ];
    final newest = [
      _entry('fresh', t.add(const Duration(hours: 1))),
      _entry('kept-newest', t.subtract(const Duration(hours: 1))),
    ];

    test('keeps the older notes Home leaves out', () {
      final merged =
          PinwallRepository.mergeNewestPosts(cached, newest, complete: false);
      expect(
          [for (final e in merged) e['id']], ['fresh', 'kept-newest', 'old']);
    });

    test('Home with the whole board replaces the cache', () {
      final merged =
          PinwallRepository.mergeNewestPosts(cached, newest, complete: true);
      expect([for (final e in merged) e['id']], ['fresh', 'kept-newest']);
    });
  });
}
