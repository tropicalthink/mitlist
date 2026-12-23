import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart'
    show DatabaseConnection, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/repositories/grocery_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/household_staples.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/services/scan/receipt_parser.dart';
import 'package:mitlist/services/scan/receipt_purchase_matcher.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/grocery_merge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import 'household_replay.dart' show SimBrain;

const _home = '11111111-1111-4111-8111-111111111111';
const _sam = '22222222-2222-4222-8222-222222222222';

/// What the server does with lessons, as grocery_service.go has it (held to
/// it by grocery_lesson_test.go).
class _Server {
  _Server({this.older = false});

  /// One from before lessons had ids.
  final bool older;
  int version = 0;
  bool online = true;
  final corrections = <Map<String, dynamic>>[];
  final aisles = <Map<String, dynamic>>[];
  final items = <String, Map<String, dynamic>>{};

  Dio get dio => Dio(BaseOptions(baseUrl: 'http://server'))
    ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (!online) {
        return handler.reject(DioException.connectionError(
            requestOptions: request, reason: 'offline'));
      }
      final (status, body) = _answer(request);
      final response =
          Response(requestOptions: request, statusCode: status, data: body);
      status < 400
          ? handler.resolve(response)
          : handler.reject(DioException.badResponse(
              statusCode: status, requestOptions: request, response: response));
    }));

  (int, Object?) _answer(RequestOptions r) {
    final path = r.uri.path;
    if (r.method == 'GET' && path.endsWith('/graph')) {
      final since = r.queryParameters['since_version'] as int;
      List<Map<String, dynamic>> newer(Iterable<Map<String, dynamic>> of) => [
            for (final row in of)
              if ((row['version'] as int) > since) {...row},
          ];
      return (
        200,
        {
          'max_version': version,
          'canonical_items': newer(items.values),
          'corrections': newer(corrections),
          'store_aisles': newer(aisles),
        }
      );
    }
    final now = clock.now().toIso8601String();
    if (r.method == 'PATCH' && path.endsWith('/aisles')) {
      version++;
      for (final e in (r.data as Map)['aisles'] as List) {
        aisles.add({
          ...e as Map<String, dynamic>,
          'id': 'aisle-${aisles.length}',
          'group_id': _home,
          'version': version,
          'created_at': now,
          'updated_at': now,
        });
      }
      return (200, {'version': version});
    }
    if (r.method == 'POST' && path.endsWith('/corrections')) {
      final body = r.data as Map<String, dynamic>;
      if (older && body.keys.any({'id', 'from', 'purchases'}.contains)) {
        return (400, {'error': 'unknown field'});
      }
      version++;
      if (body['canonical_item'] case final Map<String, dynamic> stub) {
        items[stub['id'] as String] = {
          ...stub,
          'group_id': _home,
          'version': version,
        };
      }
      corrections.add({
        'id': body['id'] ?? 'server-${corrections.length}',
        'group_id': _home,
        'user_id': _sam,
        'kind': body['kind'],
        'raw_text': body['raw_text'],
        'resolved_canonical_item_id': body['canonical_item_id'],
        'corrected_value': {
          'alias_text': body['raw_text'],
          if (body['from'] != null) 'from': body['from'],
        },
        'version': version,
        'created_at': now,
      });
      return (200, {'version': version});
    }
    if (r.method == 'DELETE' && !older) {
      version++;
      for (final c in corrections) {
        if (path.endsWith('/${c['id']}')) {
          c['version'] = version;
          c['corrected_value'] = {
            ...c['corrected_value'] as Map<String, dynamic>,
            'withdrawn': true,
          };
        }
      }
      return (200, {'version': version});
    }
    return (404, {'error': 'not found'});
  }
}

/// One phone of the household, with everything that reads or teaches.
class _Phone {
  _Phone(this.server, SimBrain brain)
      : db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
            closeStreamsSynchronously: true)) {
    db.attachReference(brain.reference);
    prior = HouseholdPriorService(db, clock: () => clock.now());
    resolver = CanonicalResolverService(db,
        embedder: brain.embedder, useEnsemble: true, prior: prior);
    linker = CanonicalLinkService(resolver);
    suggestions =
        GrocerySuggestionService(db, embedder: brain.embedder, prior: prior);
    learning = LearningService(db);
    restock = RestockService(db, prior: prior, learning: learning);
    grocery = GroceryRepository(db: db, dio: server.dio);
    lists = ListRepository(
        db: db,
        remote: FakeListService(),
        autoSync: false,
        groceryRepo: grocery);
  }

  final _Server server;
  final AppDatabase db;
  late final HouseholdPriorService prior;
  late final CanonicalResolverService resolver;
  late final CanonicalLinkService linker;
  late final GrocerySuggestionService suggestions;
  late final LearningService learning;
  late final RestockService restock;
  late final GroceryRepository grocery;
  late final ListRepository lists;

  Future<void> open() => db.upsertListsRows([
        ListsTableCompanion.insert(
          id: 'list',
          groupId: _home,
          name: 'Groceries',
          type: 'shopping',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ]);

  Future<void> sync() async {
    await lists.drainOutboxOnce();
    await grocery.pullDelta(_home);
  }

  /// What the add line, a scan and a recipe link [word] to.
  Future<String?> means(String word) =>
      linker.resolveHighConfidence(word, _home);

  Future<Lesson?> teach(String word, String item) => learning.wordMeans(
      groupId: _home, userId: _sam, word: word, canonicalItemId: item);

  Future<ListItem> write(String name, {String? item}) =>
      lists.createItemOfflineFirst(
          'list', CreateListItemRequest(name: name, canonicalItemId: item));

  /// The line that says [name], under whatever id the server gave it.
  Future<ListItem> line(String name) async =>
      (await lists.getItemsByListOnce('list'))
          .lastWhere((row) => row.name.toLowerCase() == name);

  Future<void> tick(String id, {bool on = true}) => lists
      .updateItemOfflineFirst('list', id, UpdateListItemRequest(checked: on));

  Future<List<PurchaseHistoryTableData>> bought() =>
      db.select(db.purchaseHistoryTable).get();
}

/// Every place that teaches the household a word, and every place that reads
/// what it learned, on two phones and a server.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SimBrain brain;
  setUpAll(() => brain = SimBrain.open());
  tearDownAll(() => brain.close());

  final open = <_Phone>[];
  tearDown(() async {
    for (final phone in open) {
      await phone.db.close();
    }
    open.clear();
  });
  Future<_Phone> phone(_Server server) async {
    final p = _Phone(server, brain);
    open.add(p);
    await p.open();
    return p;
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  // A word no catalog has, and two things it could be.
  const word = 'schnurpsel';

  group('a word corrected in one place', () {
    late _Server server;
    late _Phone mine, theirs;
    late String oats, milk;
    setUp(() async {
      server = _Server();
      mine = await phone(server);
      theirs = await phone(server);
      oats = (await mine.means('oat milk'))!;
      milk = (await mine.means('milk'))!;
      expect(oats, isNot(milk));
      expect(await mine.means(word), isNull);
    });

    test('is linked, suggested and read from a recipe that way at once',
        () async {
      await mine.teach(word, oats);
      expect(await mine.means(word), oats);
      expect(await mine.means(word.toUpperCase()), oats);
      expect(await (await mine.linker.batchLinker(_home))(word), oats);
      final offers = await mine.suggestions.suggest(word, _home,
          suggestionContext: GrocerySuggestionContext.shoppingList);
      expect(offers.first.canonicalItemId, oats);
    });

    test('leads the add line in the frame of its last letter', () async {
      await mine.teach('butter', oats);
      final household = await mine.suggestions.repertoire(_home);
      final engine = HouseholdSuggestionEngine()
        ..beginQuery('butter')
        ..setEveryday(everydayGroceries('butter', lang: 'en'))
        ..setHousehold(household.matching('butter'));
      expect(engine.suggestions.first.canonicalItemId, oats);
      expect(engine.suggestions.map((s) => s.name), contains('Butter'));
    });

    test('holds for a thing the catalog is known not to have', () async {
      expect(await mine.means('Rosinen'), isNull);
      await mine.teach('Rosinen', oats);
      expect(await mine.means('Rosinen'), oats);
    });

    test('is read from a receipt that way', () async {
      final line = await mine.write('Oat milk', item: oats);
      await mine.tick(line.id);
      await mine.teach(word, oats);
      final matched = await ReceiptPurchaseMatcher(mine.db, mine.linker).match(
        ReceiptReading(items: [
          ReceiptItem(name: word, amountCents: 199),
        ]),
        _home,
      );
      expect(matched.map((p) => p.canonicalItemId), [oats]);
    });

    test('holds for the whole household, sent when the phone is online again',
        () async {
      server.online = false;
      await mine.teach(word, oats);
      await mine.sync();
      expect(server.corrections, isEmpty);
      server.online = true;
      await mine.db
          .update(mine.db.outboxOps)
          .write(const OutboxOpsCompanion(lastAttemptAt: Value(null)));
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means(word), oats);
    });

    test('beats the catalog and every earlier correction', () async {
      await mine.teach('milk', oats);
      expect(await mine.means('milk'), oats);
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means('milk'), oats);

      await theirs.teach('milk', milk);
      expect(await theirs.means('milk'), milk);
      await theirs.sync();
      await mine.sync();
      expect(await mine.means('milk'), milk);
    });

    test('moves the open lines and the past purchases of the word', () async {
      final before = await mine.write(word, item: milk);
      await mine.tick(before.id);
      await mine.write(word, item: milk);
      await mine.teach(word, oats);
      expect((await mine.line(word)).canonicalItemId, oats);
      expect((await mine.bought()).single.canonicalItemId, oats);
    });

    test('undone before it was sent, was never learned', () async {
      await mine.write(word, item: milk);
      final lesson = await mine.teach(word, oats);
      await mine.learning.takeBack(lesson!);
      expect(await mine.means(word), isNot(oats));
      expect((await mine.line(word)).canonicalItemId, milk);
      expect(await mine.db.select(mine.db.correctionsTable).get(), isEmpty);
      await mine.sync();
      expect(server.corrections, isEmpty);
    });

    test('undone after it was sent, is forgotten everywhere', () async {
      await theirs.write(word, item: milk);
      final lesson = await mine.teach(word, oats);
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means(word), oats);
      expect((await theirs.line(word)).canonicalItemId, oats);

      await mine.learning.takeBack(lesson!);
      expect(await mine.means(word), isNull);
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means(word), isNull);
      expect((await theirs.line(word)).canonicalItemId, isNot(oats));

      await mine.learning.again(lesson);
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means(word), oats, reason: 'redone');
    });

    test('taken back, leaves the correction before it standing', () async {
      await mine.teach(word, milk);
      final second = await mine.teach(word, oats);
      expect(await mine.means(word), oats);
      await mine.learning.takeBack(second!);
      expect(await mine.means(word), milk);
    });

    test('refused, it is not linked to that again until taught', () async {
      await mine.teach(word, oats);
      await mine.learning.wordIsNot(
          groupId: _home, userId: _sam, word: word, canonicalItemId: oats);
      expect(await mine.means(word), isNull);
      expect(
          (await mine.suggestions.suggest(word, _home,
                  suggestionContext: GrocerySuggestionContext.shoppingList))
              .map((s) => s.canonicalItemId),
          isNot(contains(oats)));
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means(word), isNull);
      await theirs.teach(word, oats);
      expect(await theirs.means(word), oats);
    });

    test('an older server still hears it, and that it was undone', () async {
      server = _Server(older: true);
      mine = await phone(server);
      theirs = await phone(server);
      final lesson = await mine.teach(word, oats);
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means(word), oats);
      await mine.learning.takeBack(lesson!);
      await mine.sync();
      await theirs.sync();
      expect(await theirs.means(word), isNull);
    });
  });

  test('a thing moved to another aisle is there for the household', () async {
    final server = _Server();
    final mine = await phone(server), theirs = await phone(server);
    final milk = (await mine.means('milk'))!;
    await mine.learning.aisles(groupId: _home, entries: [
      AisleFeedbackEntry(
          id: 'a1',
          canonicalItemId: milk,
          storeId: 'lidl',
          aisle: 'Chilled',
          sortOrder: 3),
    ]);
    Future<String?> aisleOn(_Phone p) async => (await p.db.getStoreAisle(
            groupId: _home, storeId: 'lidl', canonicalItemId: milk))
        ?.aisle;
    expect(await aisleOn(mine), 'Chilled');
    await mine.sync();
    await theirs.sync();
    expect(await aisleOn(theirs), 'Chilled');
  });

  test('a pantry staple bought after all is one for the household', () async {
    final server = _Server();
    final mine = await phone(server), theirs = await phone(server);
    const StapleLine salt = (name: 'Salt', canonicalItemId: null);
    const StapleLine oil = (name: 'Oil', canonicalItemId: null);
    await HouseholdStaples(mine.learning).update(_home, bought: [oil, salt]);
    await HouseholdStaples(mine.learning).update(_home, leftOff: [oil]);
    await mine.sync();
    await theirs.sync();
    expect(await HouseholdStaples(theirs.learning).read(_home),
        {stapleLessonKey('Salt', null)});
  });

  group('what was bought', () {
    /// Milk every week until a week and a half ago.
    Future<(_Phone, _Phone, String)> weeklyMilk(DateTime today) async {
      final server = _Server();
      final mine = await phone(server), theirs = await phone(server);
      final milk = (await mine.means('milk'))!;
      for (final p in [mine, theirs]) {
        await p.db.upsertPurchaseHistory([
          for (var week = 0; week < 12; week++)
            PurchaseHistoryTableCompanion.insert(
              id: 'milk-$week',
              groupId: _home,
              canonicalItemId: Value(milk),
              purchasedAt: today.subtract(Duration(days: 10 + week * 7)),
            ),
        ]);
      }
      return (mine, theirs, milk);
    }

    final today = DateTime(2026, 12, 23, 9);
    Future<T> at<T>(DateTime when, Future<T> Function() body) =>
        withClock(Clock.fixed(when), body);
    Future<Iterable<String>> low(_Phone p) async =>
        (await p.restock.due(groupId: _home)).map((s) => s.canonicalItemId);

    test('is offered, and waved away it is quiet for the household', () async {
      final (mine, theirs, milk) = await weeklyMilk(today);
      expect(await at(today, () => low(mine)), [milk]);
      expect(await at(today, () => low(theirs)), [milk]);
      await at(today, () async {
        await mine.learning
            .notNow(groupId: _home, userId: _sam, canonicalItemId: milk);
        expect(await low(mine), isEmpty);
        await mine.sync();
        await theirs.sync();
        expect(await low(theirs), isEmpty);
      });
    });

    test('counts once when a line is ticked again after a sync', () async {
      final server = _Server();
      final mine = await phone(server);
      final milk = (await mine.means('milk'))!;
      final line = await mine.write('Milk', item: milk);
      await mine.tick(line.id);
      final bought = (await mine.bought()).single;
      // The purchase comes back from the server, which knows no line.
      await mine.grocery.applyDeltaForTesting(_home, {
        'max_version': 1,
        'purchase_history': [
          {
            'id': bought.id,
            'canonical_item_id': milk,
            'quantity': 1,
            'unit': '',
            'version': 1,
            'purchased_at': bought.purchasedAt.toIso8601String(),
          },
        ],
      });
      await mine.tick(line.id, on: false);
      await mine.tick(line.id);
      expect(await mine.bought(), hasLength(1));
    });
  });
}
