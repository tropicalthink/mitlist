import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/repositories/grocery_repository.dart';
import 'package:mitlist/services/api_client.dart';
import 'package:mitlist/services/response_cache_interceptor.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fake_network.dart';

// A self-host is updated while a phone still has the older server's answer
// about what it can do. What was planned or linked meanwhile is given up, or
// goes out without its link for good, only when the server itself says no.

class _NoGrocery implements GroceryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  late AppDatabase db;
  late FakeNetwork network;
  late ProviderContainer container;
  var offers = <String, dynamic>{};

  /// The app, opened: only what the device saved is left of the run before.
  Future<void> open() async {
    final dio = Dio(BaseOptions(
        baseUrl: 'http://server.test/api/v1',
        receiveTimeout: const Duration(milliseconds: 200),
        connectTimeout: const Duration(milliseconds: 200)))
      ..httpClientAdapter = network;
    dio.interceptors.add(
        ResponseCacheInterceptor(store: () => DriftResponseCacheStore(db)));
    container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      dioProvider.overrideWithValue(dio),
      groceryRepositoryProvider.overrideWith((ref) async => _NoGrocery()),
    ]);
  }

  setUp(() async {
    offers = {'password': true};
    db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    network = FakeNetwork(routes: {
      'GET /oauth/providers': (_) => FakeReply.ok(offers),
      'POST /meal-plans': (r) => FakeReply(201, {
            ...(r.data as Map).cast<String, dynamic>(),
            'id': '11111111-1111-4111-8111-111111111111',
            'created_at': '2026-12-20T00:00:00Z',
            'updated_at': '2026-12-20T00:00:00Z',
          }),
    });
    await open();
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<List<OutboxOp>> queued() => db.getOutboxOpsByType('createMealPlan');

  test('a dinner eaten out waits for a server that cannot be asked', () async {
    // The older server's answer is saved, and the app closed.
    final lists = await container.read(listRepositoryProvider.future);
    expect(await lists.itemLinksLookup!(), isFalse);
    await pumpEventQueue();
    container.dispose();

    offers = {'meal_plan_entries': true};
    await open();
    network.link = const NoRoute();
    final meals = await container.read(mealPlanRepositoryProvider.future);
    await meals.createOfflineFirst(CreateMealPlanRequest(
        groupId: 'g1',
        date: '2026-12-20',
        entry: const EatingOut(),
        servings: 2));
    await meals.drainOutboxOnce();
    expect((await queued()).single.lastError, isNot(contains('unsupported')),
        reason: 'nobody said the server cannot save it');

    network.link = const Healthy();
    await db.customUpdate('UPDATE outbox_ops SET last_attempt_at = NULL');
    await meals.drainOutboxOnce();
    expect(await queued(), isEmpty);
    expect(
        network.served.map((r) => r.path), contains(endsWith('/meal-plans')));
  });

  test('a link is refused only by the server itself, and then for the run',
      () async {
    var lists = await container.read(listRepositoryProvider.future);
    expect(await lists.itemLinksLookup!(), isFalse);
    offers = {'item_links': true, 'receipt_ink': true};
    expect(await lists.itemLinksLookup!(), isFalse,
        reason: 'the server said no: it is not asked at every sync');
    await pumpEventQueue();
    container.dispose();

    await open();
    network.link = const NoRoute();
    lists = await container.read(listRepositoryProvider.future);
    await expectLater(lists.itemLinksLookup!(), throwsA(isA<DioException>()));
    await expectLater(lists.receiptInkLookup!(), throwsA(isA<DioException>()));

    network.link = const Healthy();
    expect(await lists.itemLinksLookup!(), isTrue);
    expect(await lists.receiptInkLookup!(), isTrue);
  });

  // A phone that was started without a connection is back: the queue asks
  // about links and then receipts before it sends anything, and a list that
  // is read at that moment asks about receipts alone. The one must not take
  // the answer away the other is waiting for: nothing on that phone would go
  // out until the app is started again.
  test('a list being read does not leave the queue waiting for good', () async {
    offers = {'item_links': true, 'receipt_ink': true};
    network.link = const NoRoute();
    final lists = await container.read(listRepositoryProvider.future);
    await expectLater(lists.itemLinksLookup!(), throwsA(isA<DioException>()));

    network.link = const Healthy();
    Future<void> queue() async {
      expect(await lists.itemLinksLookup!(), isTrue);
      expect(await lists.receiptInkLookup!(), isTrue);
    }

    await Future.wait([queue(), lists.receiptInkLookup!()])
        .timeout(const Duration(seconds: 5));
  });
}
