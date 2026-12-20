import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/providers/activity_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/list_provider.dart' show sseServiceProvider;
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/services/activity_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/utils/ripples.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Feed implements ActivityService {
  final events = <ActivityLogModel>[];
  final includes = <String>[];

  @override
  Future<List<ActivityLogModel>> listHouseholdNews(String groupId,
      {required String include, int limit = 50}) async {
    includes.add(include);
    return List.of(events.reversed);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Sse extends SseService {
  final _events = StreamController<SseEvent>.broadcast();

  @override
  Future<void> connect(String groupId) async {}

  @override
  Stream<SseEvent> get events => _events.stream;

  void emit(SseEvent event) => _events.add(event);

  @override
  void dispose() => _events.close();
}

ActivityLogModel _joined(String id, String who, DateTime at) =>
    ActivityLogModel(
      id: id,
      groupId: 'g1',
      userId: who,
      userName: who,
      action: 'member_joined',
      entityType: 'member',
      entityId: id,
      createdAt: at,
    );

void main() {
  late _Feed feed;
  late _Sse sse;
  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    feed = _Feed();
    sse = _Sse();
    container = ProviderContainer(overrides: [
      activityServiceProviderAsync.overrideWith((ref) async => feed),
      sseServiceProvider.overrideWithValue(sse),
      currentUserIdProvider.overrideWith((ref) async => 'me'),
    ]);
  });

  tearDown(() => container.dispose());

  Future<List<Ripple>> unseen(RippleFeature feature) async {
    await container.read(householdRipplesProvider('g1').future);
    await container.read(rippleLedgerProvider('g1').future);
    return container
        .read(unseenRipplesProvider((groupId: 'g1', feature: feature)))
        .requireValue;
  }

  test('starts its ledger now: the household\'s history is not told', () async {
    feed.events.add(_joined(
        'old', 'sam', DateTime.now().subtract(const Duration(days: 2))));
    expect(await unseen(RippleFeature.chores), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('ripple_seen:me:g1'), isNotNull);
    expect(feed.includes.single, rippleFeedInclude);
  });

  test('a housemate joining is told once in each feature it changes', () async {
    await unseen(RippleFeature.chores);
    feed.events.add(
        _joined('new', 'alex', DateTime.now().add(const Duration(seconds: 1))));
    sse.emit(const SseEvent(type: 'member:joined', groupId: 'g1', payload: {}));
    await Future<void>.delayed(Duration.zero);

    final chores = await unseen(RippleFeature.chores);
    expect(chores.single.personId, 'alex');
    expect(await unseen(RippleFeature.home), isEmpty,
        reason: 'joining changes Lists, Chores, Money and Calendar');

    await container
        .read(rippleLedgerProvider('g1').notifier)
        .markSeen(RippleFeature.chores, chores);
    expect(await unseen(RippleFeature.chores), isEmpty);
    expect((await unseen(RippleFeature.money)).single.id, 'new');

    // Kept across runs.
    final again = ProviderContainer(overrides: [
      activityServiceProviderAsync.overrideWith((ref) async => feed),
      sseServiceProvider.overrideWithValue(sse),
      currentUserIdProvider.overrideWith((ref) async => 'me'),
    ]);
    addTearDown(again.dispose);
    await again.read(householdRipplesProvider('g1').future);
    await again.read(rippleLedgerProvider('g1').future);
    expect(
        again
            .read(unseenRipplesProvider(
                (groupId: 'g1', feature: RippleFeature.chores)))
            .requireValue,
        isEmpty);
  });

  test('a feed that cannot be read tells nothing', () async {
    container = ProviderContainer(overrides: [
      activityServiceProviderAsync
          .overrideWith((ref) async => throw Exception('offline')),
      sseServiceProvider.overrideWithValue(sse),
      currentUserIdProvider.overrideWith((ref) async => 'me'),
    ]);
    expect(
        await container.read(householdRipplesProvider('g1').future), isEmpty);
  });
}
