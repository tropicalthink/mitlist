import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/household_live_provider.dart';
import 'package:mitlist/providers/list_provider.dart'
    show sseServiceProvider, syncSchedulerProvider;
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/sse_service.dart';

// The tab bar's badges and Home read chores and money from the device, also
// while neither tab was ever opened; the roster follows joins and new names.

const _group = '0b6ccf6d-3f0e-4e0e-9a39-0d6f5b9c2a11';

class _Sse extends SseService {
  final _events = StreamController<SseEvent>.broadcast(sync: true);
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _events.stream;
  void say(String type, [Map<String, dynamic> payload = const {}]) =>
      _events.add(SseEvent(type: type, groupId: _group, payload: payload));
  @override
  void dispose() => _events.close();
}

class _Money implements FinanceRepository {
  final calls = <String>[];
  @override
  Future<int> refreshGroup(String groupId,
      {int limit = 50, int offset = 0}) async {
    calls.add('balances');
    return 0;
  }

  @override
  Future<List<Settlement>> loadSettlements(String groupId) async {
    calls.add('payments');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Chores implements ChoreRepository {
  String? attached;
  @override
  void attachSse(SseService sseService, String groupId) => attached = groupId;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Groups implements GroupService {
  String name = 'Clever Penguin';
  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async =>
      [GroupMemberProfile(userId: 'mara', displayName: name, role: 'member')];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Sse sse;
  late _Money money;
  late _Chores chores;
  late _Groups groups;
  late ProviderContainer container;

  setUp(() {
    sse = _Sse();
    money = _Money();
    chores = _Chores();
    groups = _Groups();
    container = ProviderContainer(overrides: [
      sseServiceProvider.overrideWithValue(sse),
      financeRepositoryProvider.overrideWith((ref) async => money),
      choreRepositoryProvider.overrideWith((ref) async => chores),
      groupServiceProviderAsync.overrideWith((ref) async => groups),
      currentUserIdProvider.overrideWith((ref) async => 'me'),
    ]);
  });
  tearDown(() => container.dispose());

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 400));

  test('money and chores follow housemates with their tabs closed', () async {
    container.listen(householdLiveProvider(_group), (_, __) {});
    await settle();
    expect(chores.attached, _group);

    sse.say('expense:created');
    sse.say('settlement:updated');
    await settle();
    // Once for the burst, and the balances before the payments: the other
    // way round, a debt just paid would be suggested again.
    expect(money.calls, ['balances', 'payments']);

    // An open Money screen reads its own changes.
    container.read(liveMoneyScreensProvider).add(_group);
    sse.say('expense:created');
    await settle();
    expect(money.calls, hasLength(2));
  });

  test('changes go out at once only while a housemate is there', () async {
    final scheduler = container.read(syncSchedulerProvider);
    await container.read(currentUserIdProvider.future);
    final sub = container.listen(householdLiveProvider(_group), (_, __) {});
    await settle();
    sse.say('presence:state', {
      'user_ids': ['me']
    });
    await settle();
    expect(scheduler.isLive, isFalse);

    sse.say('presence:state', {
      'user_ids': ['me', 'jonas']
    });
    await settle();
    expect(scheduler.isLive, isTrue);

    sse.say('presence:state', {
      'user_ids': ['me']
    });
    await settle();
    expect(scheduler.isLive, isFalse);

    sse.say('presence:state', {
      'user_ids': ['me', 'jonas']
    });
    await settle();
    sub.close();
    await settle();
    expect(scheduler.isLive, isFalse, reason: 'signed out or moved on');
  });

  test('a new name reaches everything that names people', () async {
    container.listen(boardMembersProvider(_group), (_, __) {});
    String? shown() => container
        .read(boardMembersProvider(_group))
        .valueOrNull
        ?.single
        .displayName;
    await settle();
    expect(shown(), 'Clever Penguin');

    groups.name = 'Mara Klein';
    sse.say('member:updated', {'user_id': 'mara'});
    // What was read before stays up while the new one is on its way.
    expect(shown(), isNotNull);
    await settle();
    expect(shown(), 'Mara Klein');
  });
}
