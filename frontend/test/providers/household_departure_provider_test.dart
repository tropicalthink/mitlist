import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/household_departure_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/outbox_coordinator.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_db.dart';

const _flat = '11111111-1111-1111-1111-111111111111';
const _office = '22222222-2222-2222-2222-222222222222';
const _me = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _housemate = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

Group _group(String id) => Group(
      id: id,
      name: id == _flat ? 'Flat' : 'Office',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

/// The server's household list: what this person is a member of now.
class _Households implements GroupService {
  final Set<String> ids = {_flat, _office};

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [for (final id in ids) _group(id)];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
      '${invocation.memberName} not implemented on _Households');
}

class _FakeSse extends SseService {
  final _events = StreamController<SseEvent>.broadcast();

  @override
  Future<void> connect(String groupId) async {}

  @override
  Stream<SseEvent> get events => _events.stream;

  void emit(String type,
          {String groupId = _flat, Map<String, dynamic>? payload}) =>
      _events
          .add(SseEvent(type: type, groupId: groupId, payload: payload ?? {}));

  @override
  void dispose() => _events.close();
}

/// The app signed in as [_me] on the Flat, with the Office as its other
/// household, listening to the live stream as it does after sign-in.
Future<(ProviderContainer, _FakeSse, _Households)> _app() async {
  SharedPreferences.setMockInitialValues({'current_group_id': _flat});
  final db = memoryDb();
  addTearDown(db.close);
  final households = _Households();
  final sse = _FakeSse();
  final container = ProviderContainer(overrides: [
    sseServiceProvider.overrideWithValue(sse),
    groupServiceProviderAsync.overrideWith((ref) async => households),
    groupRepositoryProvider.overrideWith(
        (ref) async => GroupRepository(db: db, groups: households)),
    currentUserIdProvider.overrideWith((ref) async => _me),
    authStateProvider.overrideWith((ref) => true),
  ]);
  addTearDown(container.dispose);
  await container.read(currentGroupIdProvider.notifier).ensureLoaded();
  await container.read(cachedGroupsProvider.future);
  container.read(householdDepartureProvider);
  return (container, sse, households);
}

/// Lets the listener finish its refresh, then reads where the app is.
Future<String?> _settled(ProviderContainer container) async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return container.read(currentGroupIdProvider);
}

/// Writes down when it was asked to send everything.
class _Outbox implements OutboxCoordinator {
  _Outbox(this.said);
  final List<String> said;

  @override
  Future<void> sendEverythingQueued(
      {Duration limit = const Duration(seconds: 8)}) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    said.add('sent what was queued');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A server one can leave a household on.
class _Leavable extends _Households {
  _Leavable(this.said);
  final List<String> said;

  @override
  Future<void> removeMember(String groupId, String userId) async {
    said.add('left');
    ids.remove(groupId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Once they have left, the server refuses whatever this phone had not
  // sent: the lines of the visit just ended, a receipt's ticks.
  test('leaving sends what this device has queued first', () async {
    SharedPreferences.setMockInitialValues({'current_group_id': _flat});
    final db = memoryDb();
    addTearDown(db.close);
    final said = <String>[];
    final households = _Leavable(said);
    final container = ProviderContainer(overrides: [
      sseServiceProvider.overrideWithValue(_FakeSse()),
      groupServiceProviderAsync.overrideWith((ref) async => households),
      groupRepositoryProvider.overrideWith(
          (ref) async => GroupRepository(db: db, groups: households)),
      currentUserIdProvider.overrideWith((ref) async => _me),
      authStateProvider.overrideWith((ref) => true),
      outboxCoordinatorProvider.overrideWith((ref) async => _Outbox(said)),
    ]);
    addTearDown(container.dispose);
    await container.read(currentGroupIdProvider.notifier).ensureLoaded();
    await container.read(cachedGroupsProvider.future);
    await container.read(outboxCoordinatorProvider.future);

    await container.read(leaveHouseholdProvider)(_flat, _me);

    expect(said, ['sent what was queued', 'left']);
    expect(container.read(currentGroupIdProvider), _office);
  });

  test('a deleted household moves the app to the other one', () async {
    final (container, sse, households) = await _app();

    households.ids.remove(_flat);
    sse.emit('group:deleted', payload: {'group_id': _flat});

    expect(await _settled(container), _office);
    expect((await container.read(cachedGroupsProvider.future)).map((g) => g.id),
        [_office]);
    // The person is told why the household changed under them.
    expect(container.read(householdGoneNoticeProvider), 'Flat');
  });

  test('being removed from the only household leaves the app on none',
      () async {
    final (container, sse, households) = await _app();
    households.ids.remove(_office);
    await container.read(refreshCachedGroupsProvider)();

    households.ids.remove(_flat);
    sse.emit('member:removed', payload: {'user_id': _me});

    expect(await _settled(container), isNull);
  });

  test('leaving on another device moves this one off the household', () async {
    final (container, sse, households) = await _app();

    households.ids.remove(_flat);
    sse.emit('member:left', payload: {'user_id': _me});

    expect(await _settled(container), _office);
  });

  // Leaving or deleting on this device: the settings sheet moves the app
  // and says "You left Flat"; the stream's echo must not say it again.
  test('leaving on this device is left to the sheet', () async {
    final (container, sse, households) = await _app();
    container.read(householdsEndingHereProvider).add(_flat);

    households.ids.remove(_flat);
    sse.emit('member:left', payload: {'user_id': _me});

    expect(await _settled(container), _flat);
    expect(container.read(householdGoneNoticeProvider), isNull);
  });

  test('a stream refused for not being a member moves the app off it',
      () async {
    final (container, sse, households) = await _app();

    households.ids.remove(_flat);
    sse.emit(SseEvent.notAMemberType);

    expect(await _settled(container), _office);
  });

  test('a housemate leaving, or another household ending, changes nothing',
      () async {
    final (container, sse, _) = await _app();

    sse.emit('member:removed', payload: {'user_id': _housemate});
    sse.emit('member:left', payload: {'user_id': _housemate});
    sse.emit('group:deleted', groupId: _office, payload: {'group_id': _office});

    expect(await _settled(container), _flat);
    expect(container.read(householdGoneNoticeProvider), isNull);
  });

  // A push from a household this person has left must not move the app
  // there (every screen would then fall back to some other household).
  test('a push names a household: only one of yours switches', () async {
    final (container, _, _) = await _app();
    final switchTo = container.read(switchToOwnHouseholdProvider);

    await switchTo('33333333-3333-3333-3333-333333333333');
    expect(container.read(currentGroupIdProvider), _flat);

    await switchTo(_office);
    expect(container.read(currentGroupIdProvider), _office);
  });
}
