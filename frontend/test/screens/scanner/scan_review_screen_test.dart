import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/scanner/scan_review_screen.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const groupId = '11111111-1111-1111-1111-111111111111';

  late AppDatabase db;
  late _FakeListService listService;
  late _FakeListRepository listRepository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    listService = _FakeListService(groupId: groupId);
    listRepository = _FakeListRepository(listService);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('adds scanned items directly to the target list', (tester) async {
    await _setLargeSurface(tester);
    await _pumpReview(
      tester,
      db: db,
      listService: listService,
      listRepository: listRepository,
      scanResult: const GroceryScanResult(
        items: [
          GroceryPrediction(
            id: 'p1',
            rawText: 'mlk',
            displayName: 'Milk',
            canonicalItemId: 'milk',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
        ],
      ),
      targetListId: 'list-existing',
      targetListName: 'Groceries',
    );

    await tester.tap(find.text('Add 1 item to Groceries'));
    await tester.pump();

    expect(listRepository.createItemCalls, hasLength(1));
    final call = listRepository.createItemCalls.single;
    expect(call.listId, 'list-existing');
    expect(call.request.name, 'Milk');
    expect(call.request.canonicalItemId, 'milk');
  });

  testWidgets('scanned items land on the list in the order they were read',
      (tester) async {
    await _setLargeSurface(tester);
    await _pumpReview(
      tester,
      db: db,
      listService: listService,
      listRepository: listRepository,
      scanResult: const GroceryScanResult(
        items: [
          GroceryPrediction(
            id: 'p1',
            rawText: 'mlk',
            displayName: 'Milk',
            canonicalItemId: 'milk',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
          GroceryPrediction(
            id: 'p2',
            rawText: 'egz',
            displayName: 'Eggs',
            canonicalItemId: 'eggs',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
          GroceryPrediction(
            id: 'p3',
            rawText: 'bred',
            displayName: 'Bread',
            canonicalItemId: 'bread',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
        ],
      ),
      targetListId: 'list-existing',
      targetListName: 'Groceries',
    );

    await tester.tap(find.text('Add 3 items to Groceries'));
    await tester.pump();
    await tester.pump();

    final byPosition = [...listRepository.stored]
      ..sort((a, b) => a.position.compareTo(b.position));
    expect(byPosition.map((item) => item.position), [0, 1, 2]);
    expect(byPosition.map((item) => item.name), ['Milk', 'Eggs', 'Bread']);
  });

  // Scanning into a list created every line again: "Milk" already open
  // became a second Milk, a ticked "Eggs" a new Eggs line, and a word read
  // twice in one photo two lines.
  testWidgets('scanned items already on the list are not added again',
      (tester) async {
    await _setLargeSurface(tester);
    final now = DateTime.utc(2026, 1, 1);
    listRepository.stored.addAll([
      ListItem(
        id: 'milk-row',
        listId: 'list-existing',
        name: 'Milk',
        quantity: 1,
        unit: '',
        checked: false,
        position: 0,
        createdAt: now,
        updatedAt: now,
      ),
      ListItem(
        id: 'eggs-row',
        listId: 'list-existing',
        name: 'Eggs',
        quantity: 1,
        unit: '',
        checked: true,
        position: 1,
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    GroceryPrediction read(String id, String name, {double quantity = 1}) =>
        GroceryPrediction(
          id: id,
          rawText: name,
          displayName: name,
          quantity: quantity,
          confidenceLevel: ConfidenceLevel.autoAccept,
          confidenceScore: 1,
        );
    await _pumpReview(
      tester,
      db: db,
      listService: listService,
      listRepository: listRepository,
      scanResult: GroceryScanResult(
        items: [
          read('p1', 'Milk'),
          read('p2', 'eggs'),
          read('p3', 'Bread'),
          read('p4', 'Bread'),
          read('p5', 'Butter', quantity: 2),
        ],
      ),
      targetListId: 'list-existing',
      targetListName: 'Groceries',
    );

    // One is open there already, one is on the paper twice.
    expect(find.text('Already on the list'), findsOneWidget);
    expect(find.text('Stands there twice, added once'), findsOneWidget);
    await tester.tap(find.text('Add 3 items to Groceries'));
    await tester.pump();
    await tester.pump();

    expect(
        listRepository.createItemCalls.map((c) => c.request.name), ['Bread']);
    expect(listRepository.updates, [('eggs-row', false)]);
    expect(listRepository.amountAdds, [('Butter', 2.0)]);
  });

  testWidgets('a line this device had not read yet is not added twice',
      (tester) async {
    await _setLargeSurface(tester);
    final now = DateTime.utc(2026, 1, 1);
    listRepository.stored.add(ListItem(
      id: 'milk-row',
      listId: 'list-existing',
      name: 'Milk',
      quantity: 1,
      unit: '',
      checked: false,
      position: 0,
      createdAt: now,
      updatedAt: now,
    ));
    listRepository.notHere.add('milk-row');
    await _pumpReview(
      tester,
      db: db,
      listService: listService,
      listRepository: listRepository,
      scanResult: const GroceryScanResult(
        items: [
          GroceryPrediction(
            id: 'p1',
            rawText: 'Milk',
            displayName: 'Milk',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
          GroceryPrediction(
            id: 'p2',
            rawText: 'Bread',
            displayName: 'Bread',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
        ],
      ),
      targetListId: 'list-existing',
      targetListName: 'Groceries',
    );

    await tester.tap(find.text('Add 1 item to Groceries'));
    await tester.pump();
    await tester.pump();

    expect(
        listRepository.createItemCalls.map((c) => c.request.name), ['Bread']);
  });

  // A scan whose lines were all open on the list already closed the review
  // and said nothing, as if the scan had been lost.
  for (final (open, message) in [
    (['Milk'], 'Milk is already on the list'),
    (['Milk', 'Bread'], 'All 2 items are already on the list'),
  ]) {
    testWidgets('a scan of lines all open on the list says "$message"',
        (tester) async {
      await _setLargeSurface(tester);
      final now = DateTime.utc(2026, 1, 1);
      listRepository.stored.addAll([
        for (final (i, name) in open.indexed)
          ListItem(
            id: 'row-$i',
            listId: 'list-existing',
            name: name,
            quantity: 1,
            unit: '',
            checked: false,
            position: i,
            createdAt: now,
            updatedAt: now,
          ),
      ]);
      await _pumpReview(
        tester,
        db: db,
        listService: listService,
        listRepository: listRepository,
        scanResult: GroceryScanResult(
          items: [
            for (final (i, name) in open.indexed)
              GroceryPrediction(
                id: 'p$i',
                rawText: name.toLowerCase(),
                displayName: name,
                confidenceLevel: ConfidenceLevel.autoAccept,
                confidenceScore: 1,
              ),
          ],
        ),
        targetListId: 'list-existing',
        targetListName: 'Groceries',
      );

      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(listRepository.createItemCalls, isEmpty);
      expect(find.text(message), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('New list creates a list before adding scanned items',
      (tester) async {
    await _setLargeSurface(tester);
    await _pumpReview(
      tester,
      db: db,
      listService: listService,
      listRepository: listRepository,
      scanResult: const GroceryScanResult(
        items: [
          GroceryPrediction(
            id: 'p1',
            rawText: 'egz',
            displayName: 'Eggs',
            canonicalItemId: 'eggs',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
        ],
      ),
    );

    await tester.tap(find.text('Add 1 item to a list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New list…'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'Weekend shop');
    await tester.tap(find.text('Create list'));
    await tester.pump();

    expect(listService.createdLists, hasLength(1));
    expect(listService.createdLists.single.name, 'Weekend shop');
    expect(listRepository.createItemCalls, hasLength(1));
    final call = listRepository.createItemCalls.single;
    expect(call.listId, 'list-created-1');
    expect(call.request.name, 'Eggs');
    expect(call.request.canonicalItemId, 'eggs');
  });

  testWidgets('a line it could not read offers its readings and goes nowhere',
      (tester) async {
    await _setLargeSurface(tester);
    await _pumpReview(
      tester,
      db: db,
      listService: listService,
      listRepository: listRepository,
      scanResult: const GroceryScanResult(
        items: [
          GroceryPrediction(
            id: 'p1',
            rawText: 'olive oil',
            displayName: 'Onion',
            canonicalItemId: 'onion',
            confidenceLevel: ConfidenceLevel.ask,
            confidenceScore: 0.2,
          ),
          GroceryPrediction(
            id: 'p2',
            rawText: 'Milk',
            displayName: 'Milk',
            confidenceLevel: ConfidenceLevel.autoAccept,
            confidenceScore: 1,
          ),
        ],
      ),
      targetListId: 'list-existing',
      targetListName: 'Groceries',
    );

    // As read, then the guess; neither is taken unasked.
    expect(tester.getTopLeft(find.text('olive oil')).dx,
        lessThan(tester.getTopLeft(find.text('Onion')).dx));
    expect(find.text('1 open line stays off'), findsOneWidget);
    expect(find.text('Add 1 item to Groceries'), findsOneWidget);

    // One tap says what it is; the same tap takes it back.
    await tester.tap(find.text('Onion'));
    await tester.pumpAndSettle();
    expect(find.text('Add 2 items to Groceries'), findsOneWidget);
    expect(find.text('1 open line stays off'), findsNothing);
    await tester.tap(find.text('Onion'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 item to Groceries'));
    await tester.pumpAndSettle();
    expect(listRepository.createItemCalls.map((c) => c.request.name), ['Milk']);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('alternative chip applies canonical item before adding to list',
      (tester) async {
    await _setLargeSurface(tester);
    await _pumpReview(
      tester,
      db: db,
      listService: listService,
      listRepository: listRepository,
      scanResult: const GroceryScanResult(
        items: [
          GroceryPrediction(
            id: 'p1',
            rawText: 'ot milk',
            displayName: 'Milk',
            canonicalItemId: 'milk',
            confidenceLevel: ConfidenceLevel.review,
            confidenceScore: 0.7,
            alternatives: [
              ResolveAlternative(
                canonicalItemId: 'oat-milk',
                displayName: 'Oat Milk',
              ),
            ],
          ),
        ],
      ),
      targetListId: 'list-existing',
      targetListName: 'Groceries',
    );

    await tester.tap(find.text('Milk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oat Milk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 item to Groceries'));
    await tester.pump();

    expect(listRepository.createItemCalls, hasLength(1));
    final call = listRepository.createItemCalls.single;
    expect(call.listId, 'list-existing');
    expect(call.request.name, 'Oat Milk');
    expect(call.request.canonicalItemId, 'oat-milk');
  });

  group('a line the reader is unsure of', () {
    GroceryPrediction line(String name, ConfidenceLevel level) =>
        GroceryPrediction(
          id: name,
          rawText: name,
          displayName: name,
          confidenceLevel: level,
          confidenceScore: level == ConfidenceLevel.autoAccept ? 1 : 0.5,
        );

    Future<void> open(WidgetTester tester) async {
      await _setLargeSurface(tester);
      await _pumpReview(
        tester,
        db: db,
        listService: listService,
        listRepository: listRepository,
        scanResult: GroceryScanResult(items: [
          line('Milk', ConfidenceLevel.autoAccept),
          line('Chalot', ConfidenceLevel.review),
          line('Bread', ConfidenceLevel.autoAccept),
        ]),
        targetListId: 'list-existing',
        targetListName: 'Groceries',
      );
    }

    List<String?> added() =>
        [for (final call in listRepository.createItemCalls) call.request.name];

    testWidgets('stands on top and is added as read, in the paper\'s order',
        (tester) async {
      await open(tester);
      expect(find.text('Not sure about these'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Chalot')).dy,
          lessThan(tester.getTopLeft(find.text('Milk')).dy));

      await tester.tap(find.text('Add 3 items to Groceries'));
      await tester.pumpAndSettle();
      expect(added(), ['Milk', 'Chalot', 'Bread']);
      expect(find.byType(ScanReviewScreen), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('the add button says all of it in German at 200 %',
        (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpReview(
        tester,
        db: db,
        listService: listService,
        listRepository: listRepository,
        scanResult: GroceryScanResult(items: [
          line('Zwiebeln', ConfidenceLevel.autoAccept),
          line('Brot', ConfidenceLevel.autoAccept),
        ]),
        targetListId: 'list-existing',
        targetListName: 'Wocheneinkauf',
        locale: const Locale('de'),
        theme: MitlistTheme.light,
      );
      final words = tester.renderObject<RenderParagraph>(
          find.text('2 Einträge zu Wocheneinkauf hinzufügen'));
      expect(words.didExceedMaxLines, isFalse);
    });

    for (final (name, theme) in [
      ('light', MitlistTheme.light),
      ('dark', MitlistTheme.dark),
    ]) {
      testWidgets('fits a narrow phone in German, $name', (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _pumpReview(
          tester,
          db: db,
          listService: listService,
          listRepository: listRepository,
          scanResult: GroceryScanResult(items: [
            line('Schwarzwaldmilch vom Bauernhof', ConfidenceLevel.review),
            line('Zwiebeln', ConfidenceLevel.ask),
            line('Brot', ConfidenceLevel.autoAccept),
          ]),
          targetListId: 'list-existing',
          targetListName: 'Wocheneinkauf fürs Wochenende',
          locale: const Locale('de'),
          theme: theme,
        );
        expect(find.text('Nicht sicher gelesen'), findsOneWidget);
        await tester.tap(find.byTooltip('Brot entfernen'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Zurück'));
        await tester.pumpAndSettle();
        expect(find.text('Weglassen'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('leaving asks only once something was put right here',
        (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Remove Chalot'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('2 lines are not on the list yet'), findsOneWidget);
      await tester.tap(find.text('Leave out'));
      await tester.pumpAndSettle();
      expect(added(), isEmpty);
      expect(find.byType(ScanReviewScreen), findsNothing);
    });

    testWidgets('leaving a scan nobody touched asks nothing', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not on the list yet'), findsNothing);
    });

    testWidgets('left out, it stays in its place and comes back with one tap',
        (tester) async {
      await open(tester);
      final before = tester.getTopLeft(find.text('Chalot'));
      await tester.tap(find.byTooltip('Remove Chalot'));
      await tester.pumpAndSettle();
      expect(find.text('Add 2 items to Groceries'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Chalot')), before);
      await tester.tap(find.byTooltip('Put Chalot back'));
      await tester.pumpAndSettle();
      expect(find.text('Add 3 items to Groceries'), findsOneWidget);
    });
  });

  group('the review teaches when it is added, not before', () {
    const guess = GroceryPrediction(
      id: 'p1',
      rawText: 'topfn',
      itemName: 'topfn',
      displayName: 'Topping',
      canonicalItemId: 'topping',
      confidenceLevel: ConfidenceLevel.review,
      confidenceScore: 0.7,
    );
    const sure = GroceryPrediction(
      id: 'p2',
      rawText: 'Milk',
      itemName: 'Milk',
      displayName: 'Milk',
      canonicalItemId: 'milk',
      confidenceLevel: ConfidenceLevel.autoAccept,
      confidenceScore: 1,
    );

    Future<void> open(WidgetTester tester) async {
      await _setLargeSurface(tester);
      await _pumpReview(
        tester,
        db: db,
        listService: listService,
        listRepository: listRepository,
        scanResult: const GroceryScanResult(items: [guess, sure]),
        targetListId: 'list-existing',
        targetListName: 'Groceries',
      );
    }

    Future<List<(String, String, String?)>> lessons() async => [
          for (final row in await db.select(db.correctionsTable).get())
            (row.kind, row.rawText, row.resolvedCanonicalItemId),
        ];

    testWidgets('another name typed links and teaches that thing',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Topping'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Quark');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await lessons(), isEmpty);

      await tester.tap(find.text('Add 2 items to Groceries'));
      await tester.pump();
      await tester.pump();
      expect(await lessons(), [('alias', 'topfn', 'quark')]);
      expect(listRepository.createItemCalls.first.request.canonicalItemId,
          'quark');
      await tester.pump(const Duration(seconds: 10));
    });

    // "Poulet" read where the paper says "pommes": poulet still means chicken.
    testWidgets('a word that names something itself is not taught as another',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Milk'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Quark');
      await tester.tap(find.text('Add 2 items to Groceries'));
      await tester.pump();
      await tester.pump();
      expect(listRepository.createItemCalls.last.request.name, 'Quark');
      expect(await lessons(), isEmpty);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a guess taken out is refused, a sure line is not',
        (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Remove Topping'));
      await tester.pumpAndSettle();
      expect(await lessons(), isEmpty);
      await tester.tap(find.text('Add 1 item to Groceries'));
      await tester.pump();
      await tester.pump();
      expect(await lessons(), [('reject', 'topfn', 'topping')]);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a line read right and left out is still what it says',
        (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Remove Milk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 1 item to Groceries'));
      await tester.pump();
      await tester.pump();
      expect(await lessons(), isEmpty);
      await tester.pump(const Duration(seconds: 10));
    });
  });
}

Future<void> _pumpReview(
  WidgetTester tester, {
  required AppDatabase db,
  required _FakeListService listService,
  required _FakeListRepository listRepository,
  required GroceryScanResult scanResult,
  String? targetListId,
  String? targetListName,
  Locale? locale,
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        listServiceProviderAsync.overrideWith((ref) async => listService),
        listRepositoryProvider.overrideWith((ref) async => listRepository),
        canonicalLinkServiceProvider.overrideWithValue(
            const _Links({'Quark': 'quark', 'Milk': 'milk'})),
      ],
      child: MaterialApp(
        locale: locale,
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Opened over another page, as the app does, so it can be left.
        initialRoute: '/scan',
        routes: {
          '/': (_) => const SizedBox.shrink(),
          '/scan': (_) => ScanReviewScreen(
                scanResult: scanResult,
                groupId: '11111111-1111-1111-1111-111111111111',
                userId: '22222222-2222-2222-2222-222222222222',
                targetListId: targetListId,
                targetListName: targetListName,
              ),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _setLargeSurface(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class _CreateItemCall {
  const _CreateItemCall(this.listId, this.request);
  final String listId;
  final CreateListItemRequest request;
}

class _FakeListRepository implements ListRepository {
  _FakeListRepository(this._service);

  final _FakeListService _service;
  final List<_CreateItemCall> createItemCalls = [];

  /// The rows the creates wrote, as the local database would hold them.
  final List<ListItem> stored = [];

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async =>
      _service.lists;

  @override
  Future<int> refreshLists(String groupId,
      {int limit = 200, int offset = 0}) async {
    return _service.lists.length;
  }

  /// Stands in for the offline-first create with the fake server's, so the
  /// test still sees which list the items were filed into.
  @override
  Future<ItemList> createListOfflineFirst(CreateListRequest req) =>
      _service.createList(req);

  @override
  Future<ListItem> createItemOfflineFirst(
    String listId,
    CreateListItemRequest req, {
    bool deferImmediateSync = false,
    String? addedBy,
  }) async {
    createItemCalls.add(_CreateItemCall(listId, req));
    // Like the real repository: the new row goes one past the rows already
    // stored, read before the row is written.
    final position = stored.where((item) => item.listId == listId).length;
    await Future<void>.value();
    final now = DateTime.utc(2026, 1, 1);
    final item = ListItem(
      id: 'item-${createItemCalls.length}',
      listId: listId,
      name: req.name,
      quantity: req.quantity,
      unit: req.unit,
      canonicalItemId: req.canonicalItemId,
      checked: false,
      position: position,
      createdAt: now,
      updatedAt: now,
    );
    stored.add(item);
    return item;
  }

  /// The ticks the review changed, as (item id, checked).
  final List<(String, bool?)> updates = [];

  /// The amounts the review topped up or added, as (name, amount).
  final List<(String, double)> amountAdds = [];

  @override
  Future<List<ListItem>> getItemsByListOnce(String listId) async => [
        for (final item in stored)
          if (item.listId == listId && !notHere.contains(item.id)) item,
      ];

  /// Lines the server has and this device does not, until they are read.
  final Set<String> notHere = {};

  @override
  Future<List<ListItem>> getItemsToMergeWith(String listId) {
    notHere.clear();
    return getItemsByListOnce(listId);
  }

  @override
  Future<ListItem> updateItemOfflineFirst(
    String listId,
    String itemId,
    UpdateListItemRequest req,
  ) async {
    updates.add((itemId, req.checked));
    final i = stored.indexWhere((item) => item.id == itemId);
    final old = stored[i];
    final updated = ListItem(
      id: old.id,
      listId: old.listId,
      name: old.name,
      quantity: old.quantity,
      unit: old.unit,
      checked: req.checked ?? old.checked,
      position: req.position ?? old.position,
      createdAt: old.createdAt,
      updatedAt: old.updatedAt,
    );
    stored[i] = updated;
    return updated;
  }

  @override
  Future<ListItem> addItemAmountOfflineFirst(
    String listId, {
    required String name,
    required double amount,
    String unit = '',
    String note = '',
    String? canonicalItemId,
    bool deferImmediateSync = false,
    String? addedBy,
    String? forMealPlanId,
    String? forChoreId,
  }) async {
    amountAdds.add((name, amount));
    final now = DateTime.utc(2026, 1, 1);
    final item = ListItem(
      id: 'amount-${amountAdds.length}',
      listId: listId,
      name: name,
      quantity: amount,
      unit: unit,
      checked: false,
      position: stored.where((item) => item.listId == listId).length,
      createdAt: now,
      updatedAt: now,
    );
    stored.add(item);
    return item;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _FakeListRepository',
      );
}

class _FakeListService implements ListService {
  _FakeListService({required this.groupId}) {
    final now = DateTime.utc(2026, 1, 1);
    lists.add(ItemList(
      id: 'list-existing',
      groupId: groupId,
      name: 'Groceries',
      type: 'shopping',
      itemCount: 0,
      createdAt: now,
      updatedAt: now,
    ));
  }

  final String groupId;
  final List<ItemList> lists = [];
  final List<CreateListRequest> createdLists = [];

  @override
  Future<List<ItemList>> listLists(String groupId,
      {int limit = 50, int offset = 0}) async {
    return lists.skip(offset).take(limit).toList();
  }

  @override
  Future<ItemList> createList(CreateListRequest req,
      {String? idempotencyKey}) async {
    createdLists.add(req);
    final now = DateTime.utc(2026, 1, 1);
    final list = ItemList(
      id: 'list-created-${createdLists.length}',
      groupId: req.groupId,
      name: req.name,
      type: req.type,
      itemCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    lists.add(list);
    return list;
  }

  @override
  Future<List<ShoppingLocation>> listShoppingLocations(String groupId) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on _FakeListService',
      );
}

class _Links implements CanonicalLinkService {
  const _Links(this.known);
  final Map<String, String> known;

  @override
  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    ResolutionContext? context,
  }) async =>
      known[itemName];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
