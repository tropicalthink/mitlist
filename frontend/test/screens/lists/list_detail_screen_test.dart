import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart'
    show ApplyInterceptor, DatabaseConnection, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart'
    show FontLoader, LogicalKeyboardKey, MethodChannel, SystemChannels;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/widgets/item_icon.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/section_models.dart';
import 'package:mitlist/providers/presence_provider.dart'
    show onlineMemberIdsProvider;
import 'package:mitlist/providers/section_provider.dart';
import 'package:dio/dio.dart'
    show Dio, DioException, DioExceptionType, RequestOptions, Response;
import 'package:mitlist/services/section_service.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/sync_scheduler.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/web/stored_writes.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/moments/ink_makers.dart';
import 'package:mitlist/moments/pieces/closing_line.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/moments/pieces/settle_move.dart';
import 'package:mitlist/widgets/list/list_composer_bar.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/list/list_household_lines.dart';
import 'package:mitlist/widgets/list/list_line_motion.dart';
import 'package:mitlist/widgets/list/list_suggestion_line.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/a11y.dart';
import '../../support/fakes.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';

class _Service implements ListService {
  _Service({this.products = const [], this.follow});

  /// The household's own products, the add line's quickest source.
  final List<Product> products;

  /// The reader's "Notify me" for the list, as the server answers an open.
  ListFollow? follow;
  final List<bool> notifySet = [];

  @override
  Future<void> flushListNotifications(String listId) async {}

  @override
  Future<List<Product>> listProducts(String groupId, {String? search}) async =>
      products;

  @override
  Future<ListFollow?> listOpened(String listId) async => follow;

  @override
  Future<ListFollow> setListNotify(String listId, bool notify) async {
    notifySet.add(notify);
    return follow = ListFollow(notify: notify, bigHousehold: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Serves a fixed list from the cache and records the edits made to it.
/// Anything else the screen asks of the repository answers "nothing".
class _Repo implements ListRepository {
  _Repo(this.items, {this.remindAt});

  final List<ListItem> items;
  final DateTime? remindAt;
  final List<UpdateListItemRequest> updates = [];

  @override
  Stream<List<ListItem>> watchItemsByList(String listId) => Stream.value(items);

  @override
  Future<List<ListItem>> getItemsByListOnce(String listId) async => items;

  @override
  Future<({ItemList? list, List<ListItem> items})> getListWithItemsOnce(
          String listId) async =>
      (
        list: ItemList(
          id: _lid,
          groupId: _gid,
          name: 'Groceries',
          type: 'shopping',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
        items: items,
      );

  @override
  Future<ItemList?> refreshListDetail(String listId) async => null;

  /// A reminder set here and not sent yet.
  @override
  Future<({DateTime? remindAt})?> queuedListReminder(String listId) async =>
      remindAt == null ? null : (remindAt: remindAt);

  @override
  String resolveListId(String id) => id;

  @override
  Stream<({String from, String to})> get listIdChanges => const Stream.empty();

  /// Says a housemate deleted a list.
  final deletedElsewhere = StreamController<String>.broadcast();

  @override
  Stream<String> get listsDeletedElsewhere => deletedElsewhere.stream;

  @override
  void triggerAutoSync() {}

  @override
  Future<ListItem> updateItemOfflineFirst(
    String listId,
    String itemId,
    UpdateListItemRequest req,
  ) async {
    updates.add(req);
    return items.firstWhere((i) => i.id == itemId);
  }

  final List<String> deleted = [];
  final List<String> created = [];

  @override
  Future<void> deleteItemOfflineFirst(String listId, String itemId) async {
    deleted.add(itemId);
  }

  @override
  Future<ListItem> createItemOfflineFirst(
    String listId,
    CreateListItemRequest req, {
    bool deferImmediateSync = false,
    String? addedBy,
  }) async {
    created.add(req.name);
    return _item('new-${created.length}', req.name, items.length);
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
    created.add(name);
    return _item('new-${created.length}', name, items.length, quantity: amount);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

ListItem _item(
  String id,
  String name,
  int position, {
  double quantity = 1,
  String unit = '',
  String note = '',
  int? priceCents,
}) =>
    ListItem(
      id: id,
      listId: _lid,
      name: name,
      quantity: quantity,
      unit: unit,
      note: note,
      checked: false,
      position: position,
      priceCents: priceCents,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

/// The word list's answer, when a test says when it comes.
class _Words extends GrocerySuggestionService {
  _Words(super.db, {this.gate, this.delay = Duration.zero})
      : super(prior: HouseholdPriorService(db));

  /// Typed answers wait for this, like a catalog query still running.
  final Future<void>? gate;

  /// How long a typed answer takes, as on a phone.
  final Duration delay;

  @override
  Future<List<GrocerySuggestion>> suggest(
    String query,
    String groupId, {
    required GrocerySuggestionContext suggestionContext,
    List<String> listContextIds = const [],
    String? lang,
    int limit = 8,
  }) async {
    if (query.trim().isEmpty) return const [];
    if (gate != null) await gate;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return const [
      GrocerySuggestion(
          canonicalItemId: 'milk', name: 'Milk', category: 'Dairy', unit: 'l'),
      GrocerySuggestion(
          canonicalItemId: 'mint', name: 'Mint', category: 'Produce', unit: ''),
    ];
  }
}

class _Sections extends SectionService {
  _Sections() : super(Dio());

  final placed = <String?>[];

  @override
  Future<void> placeList(String listId, String? sectionId) async =>
      placed.add(sectionId);
}

Future<_Repo> _open(
  WidgetTester tester,
  List<ListItem> items, {
  List<RestockSuggestion> runningLow = const [],
  Size size = const Size(390, 844),
  bool largeTextGerman = false,
  _Repo? repository,
  _Service? service,
  Future<void>? wordsGate,
  Duration wordsDelay = Duration.zero,
  DateTime? remindAt,
  List<Override> extra = const [],
  List<Group> groups = const [],
  String listId = _lid,
}) async {
  SharedPreferences.setMockInitialValues({});
  if (largeTextGerman) {
    useSmallPhone(tester);
  } else {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }
  final db = AppDatabase(
    DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true),
  );
  addTearDown(db.close);
  final repo = repository ?? _Repo(items, remindAt: remindAt);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      listServiceProviderAsync
          .overrideWith((ref) async => service ?? _Service()),
      listRepositoryProvider.overrideWith((ref) async => repo),
      cachedGroupsProvider.overrideWith((ref) async => groups),
      runningLowProvider.overrideWith((ref, id) async => runningLow),
      grocerySuggestionServiceProvider
          .overrideWithValue(_Words(db, gate: wordsGate, delay: wordsDelay)),
      ...extra,
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
      locale: largeTextGerman ? a11yLocale : null,
      builder: largeTextGerman ? largeText : null,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: ListDetailScreen(listId: listId, initialListName: 'Groceries'),
    ),
  ));
  await _settle(tester);
  // The fake repository has no server to refresh from; its "couldn't load"
  // note would sit over the edit controls at the bottom of the screen.
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .removeCurrentSnackBar(reason: SnackBarClosedReason.remove);
  await _settle(tester);
  return repo;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Pumps until [work], which waits on timers, is done.
Future<void> _until(WidgetTester tester, Future<void> work) async {
  var done = false;
  unawaited(work.whenComplete(() => done = true));
  for (var i = 0; i < 200 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(done, isTrue);
}

/// Taps an item's words to edit them in place.
Future<void> _startEditing(WidgetTester tester, String name) async {
  await tester.tap(find.text(name));
  await _settle(tester);
}

/// Somewhere on the screen that is neither the line nor its controls.
Future<void> _tapOutside(WidgetTester tester) async {
  await tester.tapAt(const Offset(200, 560));
  await _settle(tester);
}

Finder _key(String key) => find.byKey(ValueKey(key));

/// The bundled fonts, so a title is as wide as a phone draws it (the test
/// font gives every glyph a square box, which no German word fits beside a
/// count).
Future<void> _loadFonts() async {
  for (final (family, path) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
  ]) {
    final loader = FontLoader(family)
      ..addFont(File(path)
          .readAsBytes()
          .then((bytes) => ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  // A big household (plans/067, D-59): a list's digests reach only the people
  // who follow it, so the list says whether the reader does and lets them
  // change it.
  testWidgets(
      'a housemate deletes the list while it is open: the page says so and '
      'takes no more lines', (tester) async {
    final repo = await _open(tester, [_item('i1', 'Milk', 0)]);
    expect(find.text('Milk'), findsOneWidget);

    repo.deletedElsewhere.add('another-list');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Milk'), findsOneWidget);

    repo.deletedElsewhere.add(_lid);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('This list is gone'), findsOneWidget);
    expect(find.text('Milk'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
      'an address from before a list reached the server, opened on another '
      'phone: gone, not a nameless list that keeps nothing', (tester) async {
    await _open(tester, const [],
        repository: _UnknownListRepo(), listId: 'local-made-elsewhere');
    expect(find.text('This list is gone'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final refuses in [404, 403]) {
    testWidgets(
        'a list the server answers $refuses for is gone, though a copy of it '
        'is on the phone', (tester) async {
      final request = RequestOptions(path: '/lists/$_lid');
      await _open(tester, const [],
          repository: _SlowRefreshRepo(
              [_item('i1', 'Milk', 0)],
              Future.error(DioException(
                requestOptions: request,
                type: DioExceptionType.badResponse,
                response:
                    Response(requestOptions: request, statusCode: refuses),
              ))
                ..ignore()));
      expect(find.text('This list is gone'), findsOneWidget);
      expect(find.text('Milk'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('in a big household the list menu offers Notify me',
      (tester) async {
    final service =
        _Service(follow: const ListFollow(notify: true, bigHousehold: true));
    await _open(tester, [_item('a', 'Milk', 0)], service: service);

    await tester.tap(find.byTooltip('List options'));
    await _settle(tester);
    final item = tester.widget<CheckedPopupMenuItem<String>>(
        find.byType(CheckedPopupMenuItem<String>));
    expect(item.checked, isTrue);
    await tester.tap(find.byType(CheckedPopupMenuItem<String>));
    await _settle(tester);

    expect(service.notifySet, [false]);
    expect(find.text('No more notifications from Groceries'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a small household has no Notify me: everyone hears',
      (tester) async {
    await _open(tester, [_item('a', 'Milk', 0)],
        service: _Service(
            follow: const ListFollow(notify: true, bigHousehold: false)));

    await tester.tap(find.byTooltip('List options'));
    await _settle(tester);

    expect(find.text('Notify me'), findsNothing);
    expect(find.text('Check all'), findsOneWidget);
  });

  testWidgets(
      'Share this list is always in the menu, so "Just me" never hides it',
      (tester) async {
    await _open(tester, [_item('a', 'Milk', 0)]);
    await tester.tap(find.byTooltip('List options'));
    await _settle(tester);
    expect(find.text('Share this list'), findsOneWidget);
  });

  testWidgets('a list of a big household goes into a kitchen from the menu',
      (tester) async {
    final sections = _Sections();
    await _open(tester, const [], groups: [
      Group(
        id: _gid,
        name: 'Hall',
        description: '',
        memberCount: 40,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ], extra: [
      householdSectionsProvider.overrideWith((ref, _) async => const [
            HouseholdSection(
                id: 's2', name: 'Kitchen 2', memberIds: [], listIds: []),
          ]),
      sectionServiceProvider.overrideWith((ref) async => sections),
    ]);
    await tester.tap(find.byTooltip('List options'));
    await _settle(tester);
    await tester.tap(find.text('Section'));
    await _settle(tester);
    expect(find.text('The whole household'), findsOneWidget);
    await tester.tap(find.text('Kitchen 2'));
    await _settle(tester);
    expect(sections.placed, ['s2']);
  });

  testWidgets('a household without sections has no section in the menu',
      (tester) async {
    await _open(tester, const []);
    await tester.tap(find.byTooltip('List options'));
    await _settle(tester);
    expect(find.text('Section'), findsNothing);
  });

  testWidgets('360 dp, 200 % text, German: fits, targets 44 dp, labelled',
      (tester) async {
    await _open(
      tester,
      [_item('a', 'Vollkornbrot vom Bäcker', 0), _item('b', 'Bananen', 1)],
      largeTextGerman: true,
    );
    await expectAccessibleTapTargets(tester);
  });

  // The reminder is a bell on the title line (it was a banner with its own
  // clear button); the bell reschedules and the menu clears it.
  testWidgets('a list with a reminder: its bell is 44 dp', (tester) async {
    await _open(
      tester,
      [_item('a', 'Vollkornbrot vom Bäcker', 0)],
      largeTextGerman: true,
      remindAt: DateTime.now().add(const Duration(days: 1)),
    );
    expect(_key('list-reminder'), findsOneWidget);
    await expectAccessibleTapTargets(tester);
  });

  testWidgets('tapping the words edits them in place; return saves',
      (tester) async {
    final repo = await _open(tester, [
      _item('a', 'Milk', 0),
      _item('b', 'Bananas', 1),
    ]);

    await tester.tap(find.text('Bananas'));
    await _settle(tester);
    final field = find.byKey(const ValueKey('item-line-edit-b'));
    expect(field, findsOneWidget);

    await tester.enterText(field, 'Plantains');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    expect(repo.updates.single.name, 'Plantains');
    expect(field, findsNothing);
    // Return moves on to the add line, like the next line of a checklist.
    final addLine = tester.widget<TextField>(
      find.byKey(const ValueKey('list-add-line')),
    );
    expect(addLine.focusNode!.hasFocus, isTrue);
  });

  testWidgets('emptying a line removes the item', (tester) async {
    final repo = await _open(tester, [
      _item('a', 'Milk', 0),
      _item('b', 'Bananas', 1),
    ]);

    await tester.tap(find.text('Bananas'));
    await _settle(tester);
    await tester.enterText(find.byKey(const ValueKey('item-line-edit-b')), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    expect(repo.deleted, ['b']);
    expect(repo.updates, isEmpty);
  });

  testWidgets('the add line adds on return and stays open for the next',
      (tester) async {
    final repo = await _open(tester, [_item('a', 'Milk', 0)]);

    final addLine = find.byKey(const ValueKey('list-add-line'));
    await tester.tap(addLine);
    await tester.enterText(addLine, 'Eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    expect(repo.created, ['Eggs']);
    final field = tester.widget<TextField>(addLine);
    expect(field.controller!.text, isEmpty);
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets(
      'the add line sits above the items and stays there on a long list',
      (tester) async {
    final repo = await _open(tester, [
      for (var i = 0; i < 40; i++) _item('i$i', 'Item $i', i),
    ]);

    final addLine = find.byKey(const ValueKey('list-add-line'));
    final top = tester.getTopLeft(addLine).dy;
    expect(top, lessThan(tester.getTopLeft(find.text('Item 0')).dy));
    expect(tester.getBottomLeft(addLine).dy, lessThan(844));

    // Scrolling the items leaves it where it is.
    await tester.drag(find.text('Item 5'), const Offset(0, -600));
    await _settle(tester);
    expect(find.text('Item 0'), findsNothing);
    expect(tester.getTopLeft(addLine).dy, top);

    await tester.tap(addLine);
    await tester.enterText(addLine, 'Eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(repo.created, ['Eggs']);
  });

  testWidgets('tapping the name edits it and does not tick it', (tester) async {
    final repo = await _open(tester, [_item('a', 'Milk', 0)]);

    await _startEditing(tester, 'Milk');

    expect(_key('item-line-edit-a'), findsOneWidget);
    expect(_key('list-edit-accessory'), findsOneWidget);
    expect(repo.updates, isEmpty);
    // The "tune" button and its sheet are gone: the details are right here.
    expect(_key('item-line-details-a'), findsNothing);
  });

  testWidgets('the checkbox ticks and does not start an edit', (tester) async {
    final repo = await _open(tester, [_item('a', 'Milk', 0)]);

    await tester.tap(find.byType(InkCheck));
    await _settle(tester);

    expect(repo.updates.single.checked, isTrue);
    expect(_key('item-line-edit-a'), findsNothing);
    expect(_key('list-edit-accessory'), findsNothing);
  });

  testWidgets('the caret lands where the name was tapped', (tester) async {
    await _open(tester, [_item('a', 'Watermelon', 0)]);

    final name = find.text('Watermelon');
    await tester.tapAt(tester.getTopLeft(name) + const Offset(1, 8));
    await _settle(tester);
    final field = tester.widget<TextField>(_key('item-line-edit-a'));
    expect(field.controller!.selection.baseOffset, 0);
    await _tapOutside(tester);

    await tester.tapAt(tester.getCenter(name));
    await _settle(tester);
    final offset = tester
        .widget<TextField>(_key('item-line-edit-a'))
        .controller!
        .selection
        .baseOffset;
    expect(offset, inInclusiveRange(3, 7));
  });

  testWidgets(
      'amount, unit, price and note set in one edit are saved in one write, '
      'and moving between them does not save early', (tester) async {
    final repo = await _open(tester, [
      _item('a', 'Milk', 0),
      _item('b', 'Bananas', 1),
    ]);

    await _startEditing(tester, 'Bananas');

    // Price: the chip opens a numeric field in the row.
    await tester.tap(_key('list-edit-price'));
    await _settle(tester);
    // It starts at the edge the chips start at, not in the middle.
    expect(tester.getTopLeft(_key('list-edit-price-field')).dx, lessThan(80));
    await tester.enterText(_key('list-edit-price-field'), '3,5');
    await tester.tap(_key('list-edit-back'));
    await _settle(tester);
    expect(repo.updates, isEmpty);
    expect(find.text('\$3.50'), findsOneWidget);

    // Note: a second field opens under the name, inside the line.
    await tester.ensureVisible(_key('list-edit-note'));
    await tester.tap(_key('list-edit-note'));
    await _settle(tester);
    await tester.enterText(_key('item-line-note-b'), 'ripe ones');
    await _settle(tester);
    expect(repo.updates, isEmpty);

    // Unit: one tap on a common unit.
    await tester.ensureVisible(_key('list-edit-unit'));
    await tester.tap(_key('list-edit-unit'));
    await _settle(tester);
    await tester.tap(_key('list-edit-unit-option-kg'));
    await _settle(tester);

    // Amount: + twice.
    await tester.ensureVisible(_key('list-edit-more'));
    await tester.tap(_key('list-edit-more'));
    await tester.tap(_key('list-edit-more'));
    await _settle(tester);

    expect(repo.updates, isEmpty);
    expect(_key('item-line-edit-b'), findsOneWidget);

    await _tapOutside(tester);

    expect(_key('item-line-edit-b'), findsNothing);
    final update = repo.updates.single;
    expect(update.quantity, 3);
    expect(update.unit, 'kg');
    expect(update.priceCents, 350);
    expect(update.note, 'ripe ones');
    expect(update.name, isNull);
  });

  testWidgets('scrolling the list while editing does not end the edit',
      (tester) async {
    final repo = await _open(tester, [
      for (var i = 0; i < 30; i++) _item('i$i', 'Item $i', i),
    ]);

    await _startEditing(tester, 'Item 1');
    await tester.tap(_key('list-edit-more'));
    await tester.dragFrom(const Offset(200, 500), const Offset(0, -200));
    await _settle(tester);

    // The line may have scrolled off screen; it is kept, still editing.
    expect(
      find.byKey(const ValueKey('item-line-edit-i1'), skipOffstage: false),
      findsOneWidget,
    );
    expect(_key('list-edit-accessory'), findsOneWidget);
    expect(repo.updates, isEmpty);
  });

  testWidgets('return in the note field saves the edit', (tester) async {
    final repo = await _open(tester, [_item('a', 'Milk', 0, note: 'oat')]);

    await _startEditing(tester, 'Milk');
    // An item with a note opens with its note field showing.
    expect(_key('item-line-note-a'), findsOneWidget);
    await tester.enterText(_key('item-line-note-a'), 'oat, not cow');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    expect(repo.updates.single.note, 'oat, not cow');
    expect(repo.updates.single.name, isNull);
  });

  testWidgets('an untouched edit writes nothing; minus stops at one',
      (tester) async {
    final repo = await _open(tester, [_item('a', 'Milk', 0)]);

    await _startEditing(tester, 'Milk');
    final less = tester.widget<IconButton>(
      find.descendant(
        of: _key('list-edit-less'),
        matching: find.byType(IconButton),
      ),
    );
    expect(less.onPressed, isNull);
    await _tapOutside(tester);

    expect(_key('item-line-edit-a'), findsNothing);
    expect(repo.updates, isEmpty);
  });

  testWidgets('clearing the price removes it', (tester) async {
    final repo =
        await _open(tester, [_item('a', 'Coffee', 0, priceCents: 899)]);

    await _startEditing(tester, 'Coffee');
    expect(find.text('\$8.99'), findsOneWidget);
    await tester.tap(_key('list-edit-price'));
    await _settle(tester);
    await tester.tap(_key('list-edit-price-clear'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    expect(repo.updates.single.priceCents, 0);
    expect(_key('item-line-edit-a'), findsNothing);
  });

  testWidgets('an amount typed into the name is read like the add line',
      (tester) async {
    final repo = await _open(tester, [_item('a', 'Flour', 0)]);

    await _startEditing(tester, 'Flour');
    await tester.enterText(_key('item-line-edit-a'), '2 kg flour');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    final update = repo.updates.single;
    expect(update.name, 'flour');
    expect(update.quantity, 2);
    expect(update.unit, 'kg');
  });

  testWidgets('the back button saves the edit', (tester) async {
    final repo = await _open(tester, [_item('a', 'Milk', 0)]);

    await _startEditing(tester, 'Milk');
    await tester.tap(_key('list-edit-more'));
    await _settle(tester);
    await tester.binding.handlePopRoute();
    await _settle(tester);

    expect(repo.updates.single.quantity, 2);
    expect(_key('item-line-edit-a'), findsNothing);
  });

  testWidgets('ticking another item saves the edit first', (tester) async {
    final repo = await _open(tester, [
      _item('a', 'Milk', 0),
      _item('b', 'Bananas', 1),
    ]);

    await _startEditing(tester, 'Bananas');
    await tester.tap(_key('list-edit-more'));
    await tester.tap(find.byType(InkCheck).first);
    await _settle(tester);

    expect(repo.updates.map((u) => u.quantity), contains(2));
    expect(repo.updates.where((u) => u.checked == true), hasLength(1));
    expect(_key('item-line-edit-b'), findsNothing);
  });

  testWidgets(
      'on a 320dp screen at twice the text size the controls wrap, '
      'nothing overflows, and delete is in view', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = await _open(
      tester,
      [
        _item('a', 'Milk', 0),
        _item('b', 'Bananas', 1, unit: 'kg', note: 'ripe', priceCents: 350),
      ],
      size: const Size(320, 640),
    );

    await _startEditing(tester, 'Bananas');
    expect(tester.takeException(), isNull);
    expect(_key('list-edit-accessory'), findsOneWidget);

    expect(
        tester.getRect(_key('list-edit-delete')).right, lessThanOrEqualTo(320));
    await tester.tap(_key('list-edit-delete'));
    await _settle(tester);

    expect(repo.deleted, ['b']);
    expect(repo.updates, isEmpty);
  });

  testWidgets(
      'typing swaps "you might also need" for matches under the add line',
      (tester) async {
    final repo = await _open(
      tester,
      [_item('a', 'Bananas', 0)],
      runningLow: const [
        RestockSuggestion(
          canonicalItemId: 'coffee',
          name: 'Coffee',
          intervalDays: 14,
          daysSince: 15,
          reason: RestockReason.due,
        ),
      ],
    );
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    // At rest: the household's usual buys wait folded at the end of the
    // list, one quiet row; opening it shows them.
    expect(find.text(l10n.runningLowCount(1)), findsOneWidget);
    expect(find.text('Coffee'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('running-low-toggle')));
    await _settle(tester);
    expect(find.text('Coffee'), findsOneWidget);

    final bananas = tester.getTopLeft(find.text('Bananas'));
    final addLine = find.byKey(const ValueKey('list-add-line'));
    await tester.tap(addLine);
    await tester.enterText(addLine, 'mi');
    await _settle(tester);

    // Typing: matches appear as lines right under the words, over the list…
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Mint'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Milk')).dy,
      greaterThan(tester.getTopLeft(addLine).dy),
    );
    // …whose own lines have not moved.
    expect(tester.getTopLeft(find.text('Bananas')), bananas);
    // …and the usual buys step aside.
    expect(find.text('Coffee'), findsNothing);

    await tester.tap(find.text('Mint'));
    await _settle(tester);
    expect(repo.created, ['Mint']);
    expect(find.text('Milk'), findsNothing);
  });

  group('line editing with undo', () {
    testWidgets(
        'amount, unit, price and note set in one edit are one undo step: '
        'undo restores all four', (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);

      await _startEditing(tester, 'Bananas');
      await tester.tap(_key('list-edit-price'));
      await _settle(tester);
      await tester.enterText(_key('list-edit-price-field'), '3,5');
      await tester.tap(_key('list-edit-back'));
      await _settle(tester);
      await tester.ensureVisible(_key('list-edit-note'));
      await tester.tap(_key('list-edit-note'));
      await _settle(tester);
      await tester.enterText(_key('item-line-note-b'), 'ripe ones');
      await _settle(tester);
      await tester.ensureVisible(_key('list-edit-unit'));
      await tester.tap(_key('list-edit-unit'));
      await _settle(tester);
      await tester.tap(_key('list-edit-unit-option-kg'));
      await _settle(tester);
      await tester.ensureVisible(_key('list-edit-more'));
      await tester.tap(_key('list-edit-more'));
      await tester.tap(_key('list-edit-more'));
      await _settle(tester);
      await _tapOutside(tester);

      var b = (await _stored(repo, 'b'))!;
      expect((b.quantity, b.unit, b.priceCents), (3, 'kg', 350));
      expect((await _lastPatch(db, 'b'))['note'], 'ripe ones');
      expect(_arrow(tester, 'list-undo').onPressed, isNotNull);
      expect(_key('list-redo'), findsNothing);

      await tester.tap(_key('list-undo'));
      await _settle(tester);
      b = (await _stored(repo, 'b'))!;
      expect((b.quantity, b.unit, b.priceCents ?? 0), (1, '', 0));
      expect((await _lastPatch(db, 'b'))['note'], '');
      // One step: nothing older is left to undo.
      expect(_arrow(tester, 'list-undo').onPressed, isNull);
    });

    testWidgets(
        'undo while a line is edited (keyboard up) commits it and undoes '
        'that edit, then the change before it; the keyboard goes',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);
      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);
      expect((await _stored(repo, 'a'))!.checked, isTrue);

      // The add line had the keyboard before the edit took it.
      await tester.tap(find.byKey(const ValueKey('list-add-line')));
      await _settle(tester);
      _keyboardUp(tester);
      await _startEditing(tester, 'Bananas');
      await tester.tap(_key('list-edit-more'));
      await _settle(tester);
      expect(_key('list-edit-accessory'), findsOneWidget);

      await tester.tap(_key('list-undo'));
      await _settle(tester);

      expect((await _stored(repo, 'b'))!.quantity, 1);
      expect((await _stored(repo, 'a'))!.checked, isTrue,
          reason: 'the edit is undone, not the tick before it');
      expect(_key('item-line-edit-b'), findsNothing);
      expect(_key('list-edit-accessory'), findsNothing);
      expect(_addLineFocused(tester), isFalse);
      expect(tester.testTextInput.hasAnyClients, isFalse);
      expect(_arrow(tester, 'list-undo').onPressed, isNotNull);

      await tester.tap(_key('list-undo'));
      await _settle(tester);
      expect((await _stored(repo, 'a'))!.checked, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'with keys only: Enter edits a line, Escape saves it and stays on it, '
        'Alt+arrow moves it, Delete removes it, Ctrl+Z puts it back',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
        _row('c', 'Coffee', 2),
      ]);
      Future<void> press(LogicalKeyboardKey key,
          {LogicalKeyboardKey? held}) async {
        if (held != null) await tester.sendKeyDownEvent(held);
        await tester.sendKeyEvent(key);
        if (held != null) await tester.sendKeyUpEvent(held);
        await _settle(tester);
      }

      await focusOn(tester, find.text('Bananas'));
      await press(LogicalKeyboardKey.enter);
      expect(_key('item-line-edit-b'), findsOneWidget);
      await tester.enterText(_key('item-line-edit-b'), 'Plantains');
      await press(LogicalKeyboardKey.escape);
      expect(_key('item-line-edit-b'), findsNothing);
      expect((await _stored(repo, 'b'))!.name, 'Plantains');

      // Still on the line: the next key works on it.
      await press(LogicalKeyboardKey.arrowUp, held: LogicalKeyboardKey.altLeft);
      expect(
        tester.getTopLeft(find.text('Plantains')).dy,
        lessThan(tester.getTopLeft(find.text('Milk')).dy),
      );
      await press(LogicalKeyboardKey.delete);
      expect(await _stored(repo, 'b'), isNull);
      await press(LogicalKeyboardKey.keyZ,
          held: LogicalKeyboardKey.controlLeft);
      expect((await _stored(repo, 'b'))?.name, 'Plantains');
      expect(tester.takeException(), isNull);
    });

    testWidgets('delete from the edit controls, then undo, puts the row back',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
        _row('c', 'Coffee', 2),
      ]);

      await _startEditing(tester, 'Bananas');
      await tester.tap(_key('list-edit-delete'));
      await _settle(tester);
      expect(await _stored(repo, 'b'), isNull);
      expect(find.text('Bananas'), findsNothing);
      expect(_key('list-edit-accessory'), findsNothing);
      expect(tester.testTextInput.hasAnyClients, isFalse);

      await tester.tap(_key('list-undo'));
      await _settle(tester);
      expect((await _stored(repo, 'b'))!.position, 1);
      final ys = [
        for (final name in ['Milk', 'Bananas', 'Coffee'])
          tester.getTopLeft(find.text(name)).dy,
      ];
      expect(ys[0] < ys[1] && ys[1] < ys[2], isTrue, reason: 'back in place');
      expect(_arrow(tester, 'list-undo').onPressed, isNull);
    });

    testWidgets('emptying a line deletes it, and undo brings it back',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1, quantity: 2, unit: 'kg'),
      ]);

      await _startEditing(tester, 'Bananas');
      await tester.enterText(_key('item-line-edit-b'), '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect(await _stored(repo, 'b'), isNull);

      await tester.tap(_key('list-undo'));
      await _settle(tester);
      final b = (await _stored(repo, 'b'))!;
      expect((b.name, b.quantity, b.unit), ('Bananas', 2, 'kg'));
      expect(find.text('Bananas'), findsOneWidget);
      expect(_arrow(tester, 'list-undo').onPressed, isNull);
    });

    testWidgets(
        'the undo arrow stays reachable while the keyboard and the edit '
        'controls are up; an untouched edit is no step', (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);
      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);
      await tester.tap(_key('list-undo'));
      await _settle(tester);
      expect((await _stored(repo, 'a'))!.checked, isFalse);

      _keyboardUp(tester);
      await _startEditing(tester, 'Bananas');
      expect(_key('list-edit-accessory'), findsOneWidget);
      final undo = tester.getRect(_key('list-undo'));
      final accessory = tester.getRect(_key('list-edit-accessory'));
      expect(undo.top, greaterThanOrEqualTo(0));
      expect(undo.right, lessThanOrEqualTo(390));
      expect(undo.bottom, lessThan(accessory.top));
      // Nothing was changed in the edit: committing it records no step.
      expect(_arrow(tester, 'list-undo').onPressed, isNull);
      await _tapOutside(tester);
      expect(_key('item-line-edit-b'), findsNothing);
      expect(_arrow(tester, 'list-undo').onPressed, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('on its side with the keyboard up, the line being edited shows',
      (tester) async {
    await _open(
      tester,
      [_item('a', 'Milk', 0), _item('b', 'Bananas', 1)],
      size: const Size(800, 360),
    );
    await _startEditing(tester, 'Bananas');
    tester.view.viewInsets = const FakeViewPadding(bottom: 200 * 3);
    await _settle(tester);

    expect(tester.takeException(), isNull);
    final line = _key('item-line-edit-b').hitTestable();
    expect(line, findsOneWidget);
    expect(tester.getRect(line).bottom, lessThanOrEqualTo(160));
    expect(_key('list-edit-accessory'), findsNothing);

    // The keyboard put away: the details are back, the edit is still open.
    tester.view.viewInsets = FakeViewPadding.zero;
    await _settle(tester);
    expect(_key('list-edit-accessory'), findsOneWidget);
    expect(_key('item-line-edit-b'), findsOneWidget);
  });

  testWidgets('on a 360dp phone every control is in view without scrolling',
      (tester) async {
    await _open(
      tester,
      [
        _item('b', 'Bananas', 0, unit: 'kg', note: 'ripe ones', priceCents: 350)
      ],
      size: const Size(360, 780),
    );

    await _startEditing(tester, 'Bananas');
    expect(tester.takeException(), isNull);
    for (final key in [
      'list-edit-less',
      'list-edit-quantity',
      'list-edit-more',
      'list-edit-unit',
      'list-edit-price',
      'list-edit-note',
      'list-edit-delete',
    ]) {
      final rect = tester.getRect(_key(key));
      expect(rect.left, greaterThanOrEqualTo(0), reason: key);
      expect(rect.right, lessThanOrEqualTo(360), reason: key);
      expect(rect.bottom, lessThanOrEqualTo(780), reason: key);
      expect(rect.height, greaterThanOrEqualTo(44), reason: key);
    }
    expect(find.text('kg'), findsOneWidget);
    expect(find.text('\$3.50'), findsOneWidget);
    expect(_key('list-edit-accessory-scroll'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('header and menu', () {
    testWidgets(
        'progress sits on the title line; no search, rename, uncheck all, '
        'or cost summary without prices', (tester) async {
      await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);
      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);

      final progress = find.byKey(const ValueKey('list-progress'));
      expect(tester.widget<Text>(progress).data, '1 of 2');
      expect(
        (tester.getCenter(progress).dy -
                tester.getCenter(find.text('Groceries')).dy)
            .abs(),
        lessThan(4),
        reason: 'on the title line, not a bar of its own',
      );
      expect(find.byTooltip('Search items'), findsNothing);
      expect(find.byKey(const ValueKey('list-reminder')), findsNothing);

      await tester.tap(find.byTooltip('List options'));
      await _settle(tester);
      for (final gone in ['Rename', 'Uncheck all', 'Cost summary']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      expect(find.text('Check all'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
    });
  });

  group('motion', () {
    List<ListItemsTableCompanion> longList(String last) => [
          for (var i = 0; i < 29; i++) _row('r$i', 'Line $i', i),
          _row('s', last, 29),
        ];

    ListLineMotion motionOf(WidgetTester tester, String itemId) =>
        tester.widget<ListLineMotion>(find.byWidgetPredicate(
            (w) => w is ListLineMotion && w.itemId == itemId));

    bool onScreen(WidgetTester tester, String text) {
      final rect = tester.getRect(find.text(text));
      final addLine =
          tester.getRect(find.byKey(const ValueKey('list-add-line')));
      return rect.top >= addLine.bottom && rect.bottom <= 844;
    }

    testWidgets(
        'tapping an "on the list" match scrolls to that line and washes it '
        'for a moment, instead of a toast', (tester) async {
      await _openReal(tester, longList('Saffron'), type: 'shopping');
      expect(find.text('Saffron'), findsNothing, reason: 'below the fold');

      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'saff');
      await _settle(tester);
      await tester
          .tap(find.byKey(const ValueKey('suggestion-saffron_threads')));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Saffron'), findsOneWidget);
      expect(onScreen(tester, 'Saffron'), isTrue);
      expect(motionOf(tester, 's').flash.value, motionOf(tester, 's').itemId);
      expect(find.byType(SnackBar), findsNothing);

      await _settle(tester);
      expect(motionOf(tester, 's').flash.value, isNull,
          reason: 'only a moment');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a new line grows open where it lands, and the list brings it into '
        'view when that is below the fold', (tester) async {
      await _openReal(tester, longList('Saffron'));
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'Lemons');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      expect(_growth(tester, 'Lemons'), lessThan(1));

      await _settle(tester);
      expect(_growth(tester, 'Lemons'), 1);
      expect(onScreen(tester, 'Lemons'), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a ticked line folds away and grows open in Checked off',
        (tester) async {
      await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
        _row('c', 'Coffee', 2, checked: true),
      ]);
      await tester.tap(find.byType(InkCheck).first);

      var sawGrowing = false;
      for (var i = 0; i < 180 && !sawGrowing; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final t = _growth(tester, 'Milk');
        if (t != null) sawGrowing = t > 0 && t < 1;
      }
      expect(sawGrowing, isTrue);
      await _settle(tester);
      expect(
        tester.getTopLeft(find.text('Milk')).dy,
        greaterThan(tester.getTopLeft(find.text('Bananas')).dy),
      );
    });

    // Shopping fast, the next tap comes about when the line above would fold
    // away: it ticked the line after the one the finger went for.
    group('lines never move under a finger:', () {
      Iterable<String> ticked(WidgetTester tester) => tester
          .widgetList<ListItemLine>(find.byType(ListItemLine))
          .where((line) => line.item.checked)
          .map((line) => line.item.name);

      Future<List<Offset>> open(WidgetTester tester) async {
        await _openReal(tester, [
          for (final (i, name) in ['Milk', 'Bread', 'Apples', 'Eggs'].indexed)
            _row('r$i', name, i),
        ]);
        return [
          for (var i = 0; i < 4; i++)
            tester.getCenter(find.byType(InkCheck).at(i)),
        ];
      }

      Future<void> frames(WidgetTester tester, int ms) async {
        for (var i = 0; i < ms ~/ 16; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      for (final between in [400, 560, 700, 1000]) {
        testWidgets('a tick every $between ms ticks what was aimed at',
            (tester) async {
          final boxes = await open(tester);
          for (final box in boxes.take(3)) {
            await tester.tapAt(box);
            await frames(tester, between);
          }
          expect(ticked(tester), unorderedEquals(['Milk', 'Bread', 'Apples']));
          // Left alone, they fold away together.
          await _settle(tester);
          expect(
            tester.getTopLeft(find.text('Eggs')).dy,
            lessThan(tester.getTopLeft(find.text('Milk')).dy),
          );
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('a tap as the fold begins goes to the line that was there',
          (tester) async {
        final boxes = await open(tester);
        await tester.tapAt(boxes[0]);
        final eggs = tester.getTopLeft(find.text('Eggs')).dy;
        var waited = 0;
        while (tester.getTopLeft(find.text('Eggs')).dy == eggs) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(waited += 16, lessThan(4000), reason: 'it never folds');
        }
        await frames(tester, 160); // decided before it moved, landing now
        await tester.tapAt(boxes[1]);
        await tester.pump();
        expect(ticked(tester), unorderedEquals(['Milk', 'Bread']));

        // Once it has been still for a moment, a tap is where it lands.
        await _settle(tester);
        await tester.tapAt(boxes[0]);
        await tester.pump();
        expect(ticked(tester), containsAll(['Milk', 'Bread', 'Apples']));
        await _settle(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('nothing folds while a finger rests on the list',
          (tester) async {
        final boxes = await open(tester);
        await tester.tapAt(boxes[0]);
        final finger = await tester.startGesture(boxes[2]);
        final eggs = tester.getTopLeft(find.text('Eggs')).dy;
        await frames(tester, 300);
        await finger.moveBy(const Offset(0, 3));
        await frames(tester, 2400);
        expect(tester.getTopLeft(find.text('Eggs')).dy, eggs);
        await finger.cancel();
        await _settle(tester);
        await _settle(tester);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets(
        'with reduced motion a ticked line moves at once, without growing',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);
      await tester.tap(find.byType(InkCheck).first);
      await tester.pump();
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('Milk')).dy,
        greaterThan(tester.getTopLeft(find.text('Bananas')).dy),
      );
      expect(_growth(tester, 'Milk') ?? 1, 1);
    });

    testWidgets('the last tick ends on the closing line and Clear checked',
        (tester) async {
      await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('c', 'Coffee', 1, checked: true),
      ]);
      expect(find.byType(ClosingLine), findsNothing);
      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);
      // Plan 072: the moment's words while the day's words allow (the
      // plain "All done" only past them).
      expect(find.byType(ClosingLine), findsOneWidget);
      expect(find.text('Both done.'), findsOneWidget);
      expect(find.widgetWithText(AppButton, 'Clear checked'), findsOneWidget);
    });
  });

  group('undo toasts', () {
    testWidgets('a swiped-away line says so, and its Undo puts it back',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);

      await tester.drag(find.text('Milk'), const Offset(-600, 0));
      await _settle(tester);
      expect(await _stored(repo, 'a'), isNull);
      expect(find.text('Milk removed'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await _settle(tester);
      expect((await _stored(repo, 'a'))!.position, 0);
      expect(find.text('Milk'), findsOneWidget);
    });

    testWidgets(
        'a tick into a folded Checked off section offers Undo; a newer '
        'change makes that Undo do nothing', (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
        _row('c', 'Coffee', 2, checked: true),
      ]);
      // Fold the Checked off section.
      await tester.tap(find.textContaining('Checked off'));
      await _settle(tester);

      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);
      expect((await _stored(repo, 'a'))!.checked, isTrue);
      expect(find.text('Milk checked off'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await _settle(tester);
      expect((await _stored(repo, 'a'))!.checked, isFalse);
    });
  });

  group('undo arrow', () {
    testWidgets('appear with the first change and step through it',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);
      expect(find.byKey(const ValueKey('list-undo')), findsNothing,
          reason: 'hidden until the visit changes something');

      await _menu(tester, 'Check all');
      expect(_arrow(tester, 'list-undo').onPressed, isNotNull);
      // No redo arrow taking the title's room.
      expect(find.byKey(const ValueKey('list-redo')), findsNothing);
      expect(_arrow(tester, 'list-undo').tooltip, 'Undo');
      expect(tester.getSize(find.byKey(const ValueKey('list-undo'))).width,
          greaterThanOrEqualTo(44));
      expect(await _checked(repo), {'a': true, 'b': true});

      await tester.tap(find.byKey(const ValueKey('list-undo')));
      await _settle(tester);
      expect(await _checked(repo), {'a': false, 'b': false});
      expect(_arrow(tester, 'list-undo').onPressed, isNull);
      expect(find.byKey(const ValueKey('list-redo')), findsNothing);
    });

    testWidgets('undoing a clear confirms how many rows came back',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [
        _row('a', 'Milk', 0),
        _row('b', 'Bananas', 1),
      ]);

      await _menu(tester, 'Clear list');
      await tester.tap(find.widgetWithText(AppButton, 'Clear list').last);
      await _settle(tester);
      expect(await repo.getItemsByListOnce(_lid), isEmpty);

      await tester.tap(find.byKey(const ValueKey('list-undo')));
      await _settle(tester);
      expect((await repo.getItemsByListOnce(_lid)).map((i) => i.id).toSet(),
          {'a', 'b'});
      expect(find.text('Restored 2 items'), findsOneWidget);
    });

    testWidgets('a change a housemate overrode is not undone, and says so',
        (tester) async {
      final (:repo, :db) = await _openReal(tester, [_row('a', 'Milk', 0)]);

      await _menu(tester, 'Check all');
      // A household member unticks it again before the undo.
      await db.upsertListItemsRows([_row('a', 'Milk', 0)]);
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('list-undo')));
      await _settle(tester);
      expect(find.text("Someone else changed this, so it wasn't undone"),
          findsOneWidget);
      expect(_arrow(tester, 'list-undo').onPressed, isNull);
    });

    testWidgets('fit a 320dp app bar beside a long list name', (tester) async {
      await _openReal(
        tester,
        [_row('a', 'Milk', 0)],
        width: 320,
        listName: 'The very long name of our weekly big shopping list',
      );
      await _menu(tester, 'Check all');

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('list-undo')), findsOneWidget);
      final undoBox = tester.getRect(find.byKey(const ValueKey('list-undo')));
      expect(undoBox.right, lessThanOrEqualTo(320));
    });

    // The website's German and Dutch screens at 360 cut both the name and
    // the count once the undo arrow showed ("Boodschap…", "2 vo…").
    bool cut(WidgetTester tester, Finder text) => tester
        .renderObject<RenderParagraph>(find
            .descendant(
                of: text, matching: find.byType(RichText), matchRoot: true)
            .first)
        .didExceedMaxLines;
    for (final (locale, name, count) in [
      (const Locale('de'), 'Wocheneinkauf', '3 von 11'),
      (const Locale('nl'), 'Boodschappen', '3 van 11'),
    ]) {
      testWidgets(
          'at 360 in ${locale.languageCode}, the name and the count stay whole '
          'beside the undo arrow', (tester) async {
        await _openReal(
          tester,
          [
            for (var i = 0; i < 11; i++)
              _row('i$i', 'Item $i', i, checked: i < 2),
          ],
          width: 360,
          listName: name,
          locale: locale,
        );
        await tester.tap(find.byType(InkCheck).first);
        await _settle(tester);

        expect(find.byKey(const ValueKey('list-undo')), findsOneWidget);
        final title =
            find.descendant(of: find.byType(AppBar), matching: find.text(name));
        expect(cut(tester, title), isFalse, reason: name);
        final progress = find.byKey(const ValueKey('list-progress'));
        expect(tester.widget<Text>(progress).data, count);
        expect(cut(tester, progress), isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'at 360 in ${locale.languageCode} with 200 % text, the name has '
          'the title line before the count', (tester) async {
        await _openReal(
          tester,
          [
            for (var i = 0; i < 11; i++)
              _row('i$i', 'Item $i', i, checked: i < 2),
          ],
          width: 360,
          listName: name,
          locale: locale,
          textScale: 2,
        );
        await tester.tap(find.byType(InkCheck).first);
        await _settle(tester);

        expect(tester.takeException(), isNull);
        final progress = find.byKey(const ValueKey('list-progress'));
        // Never a cut count, and never a count that cuts the name.
        if (progress.evaluate().isNotEmpty) {
          expect(cut(tester, progress), isFalse);
          final title = find.descendant(
              of: find.byType(AppBar), matching: find.text(name));
          expect(cut(tester, title), isFalse);
        }
      });
    }
  });

  group('outbox hold', () {
    testWidgets(
        'the list holds the outbox while it is the location; a sheet over '
        'it keeps the hold, leaving releases it', (tester) async {
      final scheduler = SyncScheduler();
      final router = await _openRouted(tester, scheduler);
      expect(scheduler.isHeld, isFalse, reason: 'not on the list yet');

      router.go('/lists/$_lid');
      await _settle(tester);
      expect(scheduler.isHeld, isTrue);

      // A sheet or dialog is pushed without changing the location.
      final context = tester.element(find.byType(ListDetailScreen));
      unawaited(showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 100),
      ));
      await _settle(tester);
      expect(scheduler.isHeld, isTrue);
      Navigator.of(context).pop();
      await _settle(tester);

      router.go('/home');
      await _settle(tester);
      expect(scheduler.isHeld, isFalse);
      expect(find.byType(ListDetailScreen), findsNothing);
    });

    testWidgets(
        'with a housemate in the household the list does not hold: its '
        'writes go out within moments, and the hold returns when they leave',
        (tester) async {
      final scheduler = SyncScheduler();
      final online = StreamController<Set<String>>.broadcast();
      addTearDown(online.close);
      await _openReal(tester, [_row('a', 'Milk', 0)],
          scheduler: scheduler,
          extra: [
            onlineMemberIdsProvider.overrideWith((ref, id) => online.stream),
          ]);
      expect(scheduler.isHeld, isTrue, reason: 'alone on the list');

      online.add({'alex'});
      await _settle(tester);
      expect(scheduler.isHeld, isFalse);
      expect(scheduler.isLive, isTrue);

      online.add(const {});
      await _settle(tester);
      expect(scheduler.isHeld, isTrue);
      expect(scheduler.isLive, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(scheduler.isHeld, isFalse);
      expect(scheduler.isLive, isFalse);
    });

    testWidgets('a list screen disposed without a pop still releases',
        (tester) async {
      final scheduler = SyncScheduler();
      var released = 0;
      scheduler.addHoldListener((held) {
        if (!held) released++;
      });
      await _openReal(tester, [_row('a', 'Milk', 0)], scheduler: scheduler);
      expect(scheduler.isHeld, isTrue,
          reason: 'with no router, mounted means visible');

      // The whole tree goes (the app is torn down, a parent rebuilds without
      // the screen): no route pop ever happens.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(scheduler.isHeld, isFalse);
      expect(released, 1);
    });

    testWidgets(
        'an edit of a new line survives its create syncing (the flush on '
        'app pause) and saves under the server id', (tester) async {
      final (:repo, :db) = await _openReal(tester, [_row('a', 'Milk', 0)]);
      final added = await repo.createItemOfflineFirst(
          _lid, const CreateListItemRequest(name: 'Eggs'));
      await _settle(tester);

      await _startEditing(tester, 'Eggs');
      await tester.enterText(_key('item-line-edit-${added.id}'), 'Eggs large');
      await _settle(tester);

      // The app is paused mid-edit: everything queued goes out.
      await repo.drainOutboxOnce();
      await _settle(tester);
      const serverId = 'server-item-1';
      expect(await _stored(repo, added.id), isNull);
      expect(await _stored(repo, serverId), isNotNull);

      final field =
          tester.widget<TextField>(_key('item-line-edit-${added.id}'));
      expect(field.controller!.text, 'Eggs large',
          reason: 'still editing, nothing typed was lost');
      expect(_key('list-edit-accessory'), findsOneWidget);

      await _tapOutside(tester);
      expect((await _stored(repo, serverId))!.name, 'Eggs large');
      expect((await _lastPatch(db, serverId))['name'], 'Eggs large');
    });
  });

  // The controls were made anew for the new id: the price field went from
  // under the fingers and the rest was typed into the name ("Milk2.50").
  testWidgets('a price being typed stays in its field as the new line syncs',
      (tester) async {
    final (:repo, db: _) = await _openReal(tester, [_row('a', 'Milk', 0)]);
    await repo.createItemOfflineFirst(
        _lid, const CreateListItemRequest(name: 'Eggs'));
    await _settle(tester);
    await _startEditing(tester, 'Eggs');
    final name = tester.state(find.descendant(
        of: find.byType(ListItemLine), matching: find.byType(EditableText)));
    await tester.tap(_key('list-edit-price'));
    await _settle(tester);
    await tester.enterText(_key('list-edit-price-field'), '2');
    final price = tester.state(find.descendant(
        of: _key('list-edit-price-field'),
        matching: find.byType(EditableText)));

    await repo.drainOutboxOnce();
    await _settle(tester);
    expect(await _stored(repo, 'server-item-1'), isNotNull);

    final after = find.descendant(
        of: _key('list-edit-price-field'), matching: find.byType(EditableText));
    expect(tester.state(after), same(price));
    expect(tester.widget<EditableText>(after).focusNode.hasFocus, isTrue);
    expect(
        tester.state(find.descendant(
            of: find.byType(ListItemLine),
            matching: find.byType(EditableText))),
        same(name));
    await tester.enterText(_key('list-edit-price-field'), '2.50');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    final saved = (await _stored(repo, 'server-item-1'))!;
    expect((saved.name, saved.priceCents), ('Eggs', 250));
  });

  // A browser shows a write before it answers it (StoredWrites): the line is
  // on the screen under its new id before anyone has been told of that id.
  group('an edit while the browser is slow to store', () {
    late _Storage storage;
    setUp(() {
      storage = _Storage();
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    });

    Future<void> typePrice(WidgetTester tester, String price) async {
      await tester.tap(_key('list-edit-price'));
      await _settle(tester);
      await tester.enterText(_key('list-edit-price-field'), price);
    }

    Future<ListItem> eggs(ListRepository repo, [String listId = _lid]) async =>
        (await repo.getItemsByListOnce(listId))
            .singleWhere((i) => i.name == 'Eggs');

    final commits = <String, Future<void> Function(WidgetTester)>{
      'Enter': (tester) =>
          tester.testTextInput.receiveAction(TextInputAction.done),
      'a tap elsewhere': (tester) => tester.tapAt(const Offset(200, 560)),
      'the add line': (tester) =>
          tester.tap(find.byKey(const ValueKey('list-add-line'))),
      'the field losing the focus': (tester) async =>
          FocusManager.instance.primaryFocus?.unfocus(),
    };
    for (final MapEntry(key: how, value: commit) in commits.entries) {
      for (final wait in const [0, 100]) {
        testWidgets('is saved by $how $wait ms after the new line has synced',
            (tester) async {
          final (:repo, db: _) =
              await _openReal(tester, [_row('a', 'Milk', 0)], storage: storage);
          await repo.createItemOfflineFirst(
              _lid, const CreateListItemRequest(name: 'Eggs'));
          await _settle(tester);
          await _startEditing(tester, 'Eggs');
          await typePrice(tester, '2.50');

          storage.takes = const Duration(milliseconds: 400);
          final sent = repo.drainOutboxOnce();
          await tester.pump(Duration(milliseconds: wait));
          await commit(tester);
          await _settle(tester);
          await _until(tester, sent);
          await _settle(tester);

          expect((await eggs(repo)).priceCents, 250);
          expect(_key('list-edit-accessory'), findsNothing);
        });
      }
    }

    testWidgets('stays open as a line added a moment ago is stored',
        (tester) async {
      final (:repo, db: _) =
          await _openReal(tester, [_row('a', 'Milk', 0)], storage: storage);
      storage.takes = const Duration(milliseconds: 400);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'Eggs');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      // Once it has grown in, and before it is stored.
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.tap(find.text('Eggs'));
      await tester.pump(const Duration(milliseconds: 10));
      await tester.tap(_key('list-edit-price'));
      await tester.pump(const Duration(milliseconds: 10));
      await tester.enterText(_key('list-edit-price-field'), '2.50');
      await _settle(tester);
      expect(_key('list-edit-accessory'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect((await eggs(repo)).priceCents, 250);
    });

    testWidgets('is saved when the line is not on the device yet',
        (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Milk', 0)], storage: storage);
      // A browser unpacking the catalog keeps the database to itself.
      final busy = Completer<void>();
      final unpacking = db.transaction(() => busy.future);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'Eggs');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      await _startEditing(tester, 'Eggs');
      await typePrice(tester, '2.50');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      busy.complete();
      await _until(tester, unpacking);
      await _settle(tester);
      expect((await eggs(repo)).priceCents, 250);
    });

    testWidgets('stays open as the list itself syncs', (tester) async {
      const local = '${ListRepository.localListIdPrefix}1';
      final (:repo, :db) =
          await _openReal(tester, [], storage: storage, listId: local);
      await db.enqueueOutbox(
        id: 'op',
        type: 'createList',
        payload: {
          'tempId': local,
          'groupId': _gid,
          'name': 'Groceries',
          'type': 'todo',
        },
        idempotencyKey: 'k',
        entityType: 'list',
        entityId: local,
      );
      await repo.createItemOfflineFirst(
          local, const CreateListItemRequest(name: 'Eggs'));
      await _settle(tester);
      await _startEditing(tester, 'Eggs');
      await typePrice(tester, '2.50');

      storage.takes = const Duration(milliseconds: 400);
      final sent = repo.drainOutboxOnce();
      // Everything else written meanwhile shows the rows as they are now.
      final others = <Future<void>>[];
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 90));
        others.add(db.upsertListItemsRows([_row('b', 'Bread $i', 1)]));
      }
      await _until(tester, Future.wait([sent, ...others]));
      await _settle(tester);
      expect(repo.resolveListId(local), isNot(local));
      expect(_key('list-edit-accessory'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect((await eggs(repo, repo.resolveListId(local))).priceCents, 250);
    });

    testWidgets('stays open when a housemate adds a line as the new one syncs',
        (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Milk', 0)], storage: storage);
      await repo.createItemOfflineFirst(
          _lid, const CreateListItemRequest(name: 'Eggs'));
      await _settle(tester);
      await _startEditing(tester, 'Eggs');
      await typePrice(tester, '2.50');

      storage.takes = const Duration(milliseconds: 400);
      final sent = repo.drainOutboxOnce();
      final others = <Future<void>>[];
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 90));
        others.add(db.upsertListItemsRows([_row('b', 'Bread $i', 1)]));
      }
      await _until(tester, Future.wait([sent, ...others]));
      await _settle(tester);
      expect(_key('list-edit-accessory'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect((await eggs(repo)).priceCents, 250);
    });
  });

  group('a refetch in the middle of an edit', () {
    late _Storage storage;
    late _ListServer server;
    setUp(() {
      storage = _Storage();
      server = _ListServer();
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    });

    /// Eggs with 2.50 typed as its price; [synced] when the server has it.
    Future<ListRepository> editing(WidgetTester tester,
        {required bool synced}) async {
      final (:repo, db: _) =
          await _openReal(tester, [], storage: storage, server: server);
      await repo.createItemOfflineFirst(
          _lid, const CreateListItemRequest(name: 'Eggs'));
      if (synced) await repo.drainOutboxOnce();
      await _settle(tester);
      await _startEditing(tester, 'Eggs');
      await tester.tap(_key('list-edit-price'));
      await _settle(tester);
      await tester.enterText(_key('list-edit-price-field'), '2.50');
      storage.takes = const Duration(milliseconds: 400);
      return repo;
    }

    /// The price is still being typed; Enter saves it. The line then.
    Future<ListItem> save(WidgetTester tester, ListRepository repo) async {
      final field = find.descendant(
          of: _key('list-edit-price-field'),
          matching: find.byType(EditableText));
      expect(field, findsOneWidget, reason: 'the edit closed');
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      expect(tester.widget<EditableText>(field).controller.text, '2.50');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      storage.takes = Duration.zero;
      await _until(tester, repo.drainOutboxOnce());
      await _settle(tester);
      await _until(tester, repo.refreshItems(_lid));
      return (await repo.getItemsByListOnce(_lid)).single;
    }

    testWidgets('that brings nothing new', (tester) async {
      final repo = await editing(tester, synced: true);
      await _until(tester, repo.refreshItems(_lid));
      await _settle(tester);
      expect((await save(tester, repo)).priceCents, 250);
    });

    testWidgets('that brings a new amount keeps both', (tester) async {
      final repo = await editing(tester, synced: true);
      server.change('Eggs', const UpdateListItemRequest(quantity: 6));
      await _until(tester, repo.refreshItems(_lid));
      await _settle(tester);
      final eggs = await save(tester, repo);
      expect((eggs.quantity, eggs.priceCents), (6, 250));
    });

    testWidgets('that brings a new name keeps both', (tester) async {
      final repo = await editing(tester, synced: true);
      server.change('Eggs', const UpdateListItemRequest(name: 'Ten eggs'));
      await _until(tester, repo.refreshItems(_lid));
      await _settle(tester);
      final eggs = await save(tester, repo);
      expect((eggs.name, eggs.priceCents), ('Ten eggs', 250));
    });

    testWidgets('that brings a tick keeps both', (tester) async {
      final repo = await editing(tester, synced: true);
      server.change('Eggs', const UpdateListItemRequest(checked: true));
      await _until(tester, repo.refreshItems(_lid));
      await _settle(tester);
      final eggs = await save(tester, repo);
      expect((eggs.checked, eggs.priceCents), (true, 250));
    });

    testWidgets('of a line the server does not have yet', (tester) async {
      final repo = await editing(tester, synced: false);
      await _until(tester, repo.refreshItems(_lid));
      await _settle(tester);
      expect((await save(tester, repo)).priceCents, 250);
    });

    testWidgets('asked for before the line was sent, answered after',
        (tester) async {
      final repo = await editing(tester, synced: false);
      final gate = server.readGate = Completer<void>();
      final read = repo.refreshItems(_lid);
      await _until(tester, repo.drainOutboxOnce());
      server.readGate = null;
      gate.complete();
      await _until(tester, read);
      await _settle(tester);
      expect((await save(tester, repo)).priceCents, 250);
    });
  });

  // Its id changes while the toast is up.
  testWidgets("a tick's Undo still works once its new line has synced",
      (tester) async {
    final (:repo, db: _) =
        await _openReal(tester, [_row('a', 'Milk', 0, checked: true)]);
    await repo.createItemOfflineFirst(
        _lid, const CreateListItemRequest(name: 'Eggs'));
    await _settle(tester);
    await tester.tap(find.textContaining('Checked off'));
    await _settle(tester);
    await tester.tap(find.byType(InkCheck).first);
    await tester.pump(const Duration(milliseconds: 300));
    await repo.sendQueuedOpsNow((op) => op.type == 'createItem');
    await tester.pump(const Duration(milliseconds: 300));
    expect(await _stored(repo, 'server-item-1'), isNotNull);
    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect((await _stored(repo, 'server-item-1'))!.checked, isFalse);
  });

  testWidgets('leaving by the address (the browser\'s back) saves the edit',
      (tester) async {
    final router = await _openRouted(tester, SyncScheduler());
    router.go('/lists/$_lid');
    await _settle(tester);
    final db =
        ProviderScope.containerOf(tester.element(find.byType(ListDetailScreen)))
            .read(appDatabaseProvider);
    await _startEditing(tester, 'Milk');
    await tester.enterText(_key('item-line-edit-a'), 'Oat milk');
    router.go('/home');
    await _settle(tester);
    expect(find.byType(ListDetailScreen), findsNothing);
    final rows = await db.select(db.listItemsTable).get();
    expect(rows.map((r) => r.name), ['Oat milk']);
  });

  group('several items at once', () {
    testWidgets('a pasted list adds one item per line', (tester) async {
      final repo = await _open(tester, [_item('a', 'Bread', 0)]);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, '- Milk\n- Eggs\n- 2 kg flour');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);

      expect(repo.created, ['Milk', 'Eggs', 'flour']);
      // Plan 072: the three lines grow in where they land; no toast
      // repeats what is on screen.
      expect(find.text('3 items added to list'), findsNothing);
      expect(tester.widget<TextField>(addLine).controller!.text, isEmpty);
    });

    testWidgets('a dictated list is split at its commas and "and"',
        (tester) async {
      final repo = await _open(tester, [_item('a', 'Bread', 0)]);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'Milk, eggs and butter');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);

      expect(repo.created, ['Milk', 'eggs', 'butter']);
    });

    testWidgets('one name with "and" stays one item', (tester) async {
      final repo = await _open(tester, [_item('a', 'Bread', 0)]);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'Mac and cheese');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);

      expect(repo.created, ['Mac and cheese']);
    });
  });

  group('start shopping', () {
    testWidgets('a shopping list with things to buy offers the trip',
        (tester) async {
      await _open(tester, [_item('a', 'Bread', 0)]);

      expect(find.text('Start shopping'), findsOneWidget);
    });

    // One solid button on a screen: while "Share this list" asks, the trip's
    // is an outline.
    testWidgets('it steps back while the share line asks', (tester) async {
      await _openReal(tester, [_row('a', 'Bread', 0), _row('b', 'Milk', 1)],
          type: 'shopping');
      AppButtonVariant variant() => tester
          .widget<AppButton>(find.byKey(const ValueKey('list-start-shopping')))
          .variant;
      expect(variant(), AppButtonVariant.solid);

      tester
          .widget<ListHouseholdLines>(
              find.byType(ListHouseholdLines, skipOffstage: false))
          .onAsk!(HouseholdAsk.share);
      await tester.pump();
      expect(variant(), AppButtonVariant.outline);

      tester
          .widget<ListHouseholdLines>(
              find.byType(ListHouseholdLines, skipOffstage: false))
          .onAsk!(null);
      await tester.pump();
      expect(variant(), AppButtonVariant.solid);
    });

    testWidgets('it steps aside while the person writes', (tester) async {
      await _open(tester, [_item('a', 'Bread', 0)]);
      await tester.tap(find.byKey(const ValueKey('list-add-line')));
      await _settle(tester);

      expect(find.text('Start shopping'), findsNothing);
    });

    testWidgets('a to-do list has no trip', (tester) async {
      await _openReal(tester, [_row('a', 'Call the landlord', 0)],
          type: 'todo');

      expect(find.text('Start shopping'), findsNothing);
    });
  });

  testWidgets('a line a housemate adds while the list is open grows in',
      (tester) async {
    final (:repo, :db) =
        await _openReal(tester, [_row('a', 'Bread', 0)], type: 'shopping');
    await db.into(db.listItemsTable).insert(
        _row('h', 'Lemons', 1).copyWith(addedBy: const Value('housemate')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    expect(_growth(tester, 'Lemons'), lessThan(1));
    await _settle(tester);
    expect(_growth(tester, 'Lemons'), 1);
  });

  group('item pictures', () {
    testWidgets('each shopping line shows what the item is', (tester) async {
      await _open(tester, [_item('a', 'Milk', 0), _item('b', 'Bread', 1)]);

      expect(find.byKey(ItemIcon.keyFor('🥛')), findsOneWidget);
      expect(find.byKey(ItemIcon.keyFor('🍞')), findsOneWidget);
    });

    testWidgets('a typed suggestion shows its picture before it is added',
        (tester) async {
      await _open(tester, [_item('a', 'Bread', 0)]);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);

      expect(
        find.descendant(
          of: find.widgetWithText(ListSuggestionLine, 'Milk'),
          matching: find.byKey(ItemIcon.keyFor('🥛')),
        ),
        findsOneWidget,
      );
      // The catalog's category key ("Dairy") is not a label for people.
      expect(find.text('Dairy'), findsNothing);
    });

    testWidgets('a to-do list stays words only', (tester) async {
      await _openReal(tester, [_row('a', 'Milk', 0)], type: 'todo');

      expect(find.text('Milk'), findsOneWidget);
      expect(find.byKey(ItemIcon.keyFor('🥛')), findsNothing);
    });
  });

  group('picking a typed suggestion', () {
    testWidgets('a suggestion not on the list adds it', (tester) async {
      final repo = await _open(tester, [_item('a', 'Bread', 0)]);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);
      expect(_key('suggestion-mint'), findsOneWidget);

      await tester.tap(_key('suggestion-mint'));
      await _settle(tester);

      expect(repo.created, ['Mint']);
      expect(find.text('Mint'), findsOneWidget, reason: 'the new line');
      expect(tester.widget<TextField>(addLine).controller!.text, isEmpty);
    });

    testWidgets('a checked-off suggestion comes back unchecked',
        (tester) async {
      final milk = _item('m', 'Milk', 1);
      final repo = await _open(tester, [
        _item('a', 'Bread', 0),
        ListItem(
          id: milk.id,
          listId: milk.listId,
          name: milk.name,
          quantity: 1,
          unit: '',
          checked: true,
          position: 1,
          createdAt: milk.createdAt,
          updatedAt: milk.updatedAt,
        ),
      ]);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mil');
      await _settle(tester);

      await tester.tap(_key('suggestion-milk'));
      await _settle(tester);

      expect(repo.updates.map((u) => u.checked), contains(false));
    });

    testWidgets('through the real repository, the pick is stored',
        (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Bread', 0)], type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);
      expect(_key('suggestion-mint'), findsOneWidget);

      await tester.tap(_key('suggestion-mint'));
      await _settle(tester);

      final names = (await repo.getItemsByListOnce(_lid)).map((i) => i.name);
      expect(names, contains('Mint'));
      expect(find.text('Mint'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a click (web, desktop) on a suggestion adds it',
        (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Bread', 0)], type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine, kind: PointerDeviceKind.mouse);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);

      await tester.tap(_key('suggestion-mint'), kind: PointerDeviceKind.mouse);
      await _settle(tester);

      final names = (await repo.getItemsByListOnce(_lid)).map((i) => i.name);
      expect(names, contains('Mint'));
    });

    testWidgets('the list stays where it is while suggestions come and go',
        (tester) async {
      await _openReal(
          tester, [for (var i = 0; i < 8; i++) _row('r$i', 'Thing $i', i)],
          type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await _settle(tester);
      final before = tester.getTopLeft(find.text('Thing 7'));
      for (final typed in ['m', 'mi', 'xyzzy']) {
        await tester.enterText(addLine, typed);
        await tester.pump();
        expect(tester.getTopLeft(find.text('Thing 7')), before, reason: typed);
      }
    });

    testWidgets('Down and Return take a suggestion without a pointer',
        (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Bread', 0)], type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, '3 lemo');
      await _settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);

      final lemons = (await repo.getItemsByListOnce(_lid))
          .singleWhere((i) => i.name == 'Lemons');
      expect(lemons.quantity, 3);
      expect(tester.widget<TextField>(addLine).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(addLine).controller!.text, isEmpty);
    });

    testWidgets('another word for a line on the list is that line',
        (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Tomatoes', 0)], type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      for (final typed in ['tomato', '- tomatoes', '2 tomato']) {
        await tester.enterText(addLine, typed);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _settle(tester);
      }
      final items = await repo.getItemsByListOnce(_lid);
      expect(items.map((i) => (i.name, i.quantity)), [('Tomatoes', 3.0)]);
    });

    testWidgets('a pasted recipe line keeps what to do with it as its note',
        (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Bread', 0)], type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, '200 g butter, softened');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      final butter = (await repo.getItemsByListOnce(_lid))
          .singleWhere((i) => i.name == 'butter');
      expect(
          (butter.quantity, butter.unit, butter.note), (200, 'g', 'softened'));
    });

    testWidgets(
        'a pick still adds when the field loses focus as the finger lands '
        '(web build, Chrome on Android)', (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Bread', 0)], type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);

      final finger =
          await tester.startGesture(tester.getCenter(_key('suggestion-mint')));
      // What the web engine does on touch: the text field is blurred on
      // pointer down, before the tap completes.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await finger.up();
      await _settle(tester);

      final names = (await repo.getItemsByListOnce(_lid)).map((i) => i.name);
      expect(names, contains('Mint'));
      expect(find.byKey(const ValueKey('suggestion-mint')), findsNothing,
          reason: 'the line was taken, the field cleared');
    });

    testWidgets('with the keyboard up, the pick is stored', (tester) async {
      final (:repo, :db) =
          await _openReal(tester, [_row('a', 'Bread', 0)], type: 'shopping');
      _keyboardUp(tester);
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);

      await tester.tap(_key('suggestion-mint'));
      await _settle(tester);

      final names = (await repo.getItemsByListOnce(_lid)).map((i) => i.name);
      expect(names, contains('Mint'));
    });

    // On a phone the catalog answers a few frames after the household's own
    // products, and the list's load can finish while the add line is open.
    // Either can land between the finger going down and coming up.
    testWidgets('a catalog answer arriving under the finger keeps the pick',
        (tester) async {
      final catalog = Completer<void>();
      final repo = await _open(
        tester,
        [_item('a', 'Bread', 0)],
        service: _Service(products: [
          Product(
            id: 'p1',
            groupId: _gid,
            name: 'Mint',
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        ]),
        wordsGate: catalog.future,
      );
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);
      final mint = find.widgetWithText(ListSuggestionLine, 'Mint');
      expect(mint, findsOneWidget);

      final finger = await tester.startGesture(tester.getCenter(mint));
      catalog.complete();
      await tester.pump();
      await tester.pump();
      await finger.up();
      await _settle(tester);

      expect(repo.created, ['Mint']);
    });

    testWidgets('the list finishing its load under the finger keeps the pick',
        (tester) async {
      final loaded = Completer<void>();
      final repo = _SlowRefreshRepo([_item('a', 'Bread', 0)], loaded.future);
      await _open(
        tester,
        repo.items,
        repository: repo,
        wordsDelay: const Duration(milliseconds: 40),
      );
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'mi');
      await _settle(tester);
      final mint = find.widgetWithText(ListSuggestionLine, 'Mint');
      expect(mint, findsOneWidget);

      final finger = await tester.startGesture(tester.getCenter(mint));
      loaded.complete();
      await tester.pump();
      await tester.pump();
      await finger.up();
      await _settle(tester);

      expect(repo.created, ['Mint']);
    });
  });

  group('ink (plan 072)', () {
    List<String> haptics(WidgetTester tester) {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          calls.add('${call.arguments}');
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      // The native patterns: none here, so the plain haptics stand in.
      const native = MethodChannel('me.mitlist/haptics');
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(native, (call) async => false);
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(native, null));
      return calls;
    }

    testWidgets('a tick is drawn with one haptic, as the pen lifts',
        (tester) async {
      await _openReal(tester, [
        _row('a', 'Apples', 0),
        _row('b', 'Bread', 1),
      ]);
      final calls = haptics(tester);
      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);
      expect(calls, hasLength(1), reason: 'one moment, one haptic: $calls');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ticking the last open line closes the list with an ink line and '
        'its words', (tester) async {
      await _openReal(tester, [
        _row('a', 'Apples', 0, checked: true),
        _row('b', 'Bread', 1),
      ]);
      expect(find.text('Both done.'), findsNothing);
      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);
      await _settle(tester);
      expect(find.text('Both done.'), findsOneWidget);
      expect(find.byType(ClosingLine), findsOneWidget);
    });

    testWidgets('a list opened already finished says it plainly, no words',
        (tester) async {
      await _openReal(tester, [
        _row('a', 'Apples', 0, checked: true),
      ]);
      expect(find.text('That was the last one.'), findsNothing);
      expect(find.byType(ClosingLine), findsOneWidget);
    });

    testWidgets("a housemate's tick arriving never buzzes (D-84)",
        (tester) async {
      final opened = await _openReal(tester, [
        _row('a', 'Apples', 0),
        _row('b', 'Bread', 1),
      ]);
      final calls = haptics(tester);
      InkMakers.instance.note('a', 'someone-else');
      await opened.db.upsertListItemsRows([
        _row('a', 'Apples', 0, checked: true),
      ]);
      await _settle(tester);
      await _settle(tester);
      expect(calls, isEmpty);
      expect(tester.takeException(), isNull);
      InkMakers.instance.clear();
    });

    testWidgets('deleting the last open line does not finish the list',
        (tester) async {
      final opened = await _openReal(tester, [
        _row('a', 'Apples', 0, checked: true),
        _row('b', 'Bread', 1),
      ]);
      final calls = haptics(tester);
      await opened.repo.deleteItemOfflineFirst(_lid, 'b');
      await _settle(tester);
      await _settle(tester);
      expect(find.text('Bread'), findsNothing);
      expect(find.text('That was the last one.'), findsNothing);
      expect(calls, isEmpty);
    });

    testWidgets(
        'a housemate ticking the last line: no buzz, and no "between you"',
        (tester) async {
      InkMakers.instance.clear();
      addTearDown(InkMakers.instance.clear);
      final opened = await _openReal(tester, [
        _row('a', 'Apples', 0, checked: true),
        _row('b', 'Bread', 1),
      ]);
      final calls = haptics(tester);
      InkMakers.instance
        ..note('a', 'sam')
        ..note('b', 'alex');
      await opened.db.upsertListItemsRows([
        _row('b', 'Bread', 1, checked: true),
      ]);
      await _settle(tester);
      await _settle(tester);
      expect(find.text('Both done.'), findsOneWidget);
      expect(calls, isEmpty);
    });

    testWidgets('a line unticked here and ticked by a housemate is theirs',
        (tester) async {
      InkMakers.instance.clear();
      addTearDown(InkMakers.instance.clear);
      final opened = await _openReal(tester, [_row('a', 'Apples', 0)]);
      await tester.tap(find.byType(InkCheck).first);
      await _settle(tester);
      await _settle(tester);
      await opened.repo
          .setItemsCheckedOfflineFirst(_lid, ['a'], checked: false);
      await _settle(tester);
      final calls = haptics(tester);
      InkMakers.instance.note('a', 'sam');
      await opened.db.upsertListItemsRows([
        _row('a', 'Apples', 0, checked: true),
      ]);
      await _settle(tester);
      await _settle(tester);
      expect(calls, isEmpty);
    });

    testWidgets('the add line shows the picture of what is being typed',
        (tester) async {
      await _openReal(tester, [_row('a', 'Apples', 0)], type: 'shopping');
      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'Bananas');
      await tester.pump();
      expect(
          find.descendant(
              of: find.byType(ListAddLine), matching: find.byType(ItemIcon)),
          findsOneWidget);
      await tester.enterText(addLine, '');
      await tester.pump();
      expect(
          find.descendant(
              of: find.byType(ListAddLine), matching: find.byType(ItemIcon)),
          findsNothing);
    });
  });
}

/// A list whose server refresh answers only when the test says so.
class _SlowRefreshRepo extends _Repo {
  _SlowRefreshRepo(super.items, this.refreshed);

  final Future<void> refreshed;

  @override
  Future<ItemList?> refreshListDetail(String listId) async {
    await refreshed;
    return null;
  }
}

/// A device that has never had the list.
class _UnknownListRepo extends _Repo {
  _UnknownListRepo() : super(const []);

  @override
  Future<({ItemList? list, List<ListItem> items})> getListWithItemsOnce(
          String listId) async =>
      (list: null, items: const <ListItem>[]);
}

class _NoLinks implements CanonicalLinkService {
  @override
  Future<String?> resolveHighConfidence(
    String itemName,
    String groupId, {
    List<String> listContext = const [],
    Object? context,
  }) async =>
      null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

ListItemsTableCompanion _row(
  String id,
  String name,
  int position, {
  bool checked = false,
  double quantity = 1,
  String unit = '',
  int? priceCents,
}) =>
    ListItemsTableCompanion(
      id: Value(id),
      listId: const Value(_lid),
      name: Value(name),
      quantity: Value(quantity),
      unit: Value(unit),
      priceCents: Value(priceCents),
      checked: Value(checked),
      position: Value(position),
      createdAt: Value(DateTime.utc(2026, 1, 1)),
      updatedAt: Value(DateTime.utc(2026, 1, 1)),
    );

/// A browser's storage: what is written shows at once, and the write is
/// answered after [takes].
class _Storage {
  Duration takes = Duration.zero;

  Future<void> call() async {
    if (takes > Duration.zero) await Future<void>.delayed(takes);
  }
}

/// Keeps the lines it is sent, as the server does.
class _ListServer extends FakeListService {
  final Map<String, ListItem> _lines = {};

  /// While set, a read of the list waits for it with what it held when asked.
  Completer<void>? readGate;

  @override
  Future<List<ListItem>> listItems(String listId,
      {int limit = 50, int offset = 0}) async {
    final lines = _lines.values.skip(offset).take(limit).toList();
    await readGate?.future;
    return lines;
  }

  /// A housemate's change.
  void change(String name, UpdateListItemRequest req) {
    final line = _lines.values.singleWhere((i) => i.name == name);
    _lines[line.id] = req.applyTo(line, at: DateTime.utc(2026, 1, 2));
  }

  @override
  Future<ListItem> createItem(String listId, CreateListItemRequest req,
      {String? idempotencyKey}) async {
    final line =
        await super.createItem(listId, req, idempotencyKey: idempotencyKey);
    return _lines[line.id] = line;
  }

  @override
  Future<ListItem> updateItem(
      String listId, String itemId, UpdateListItemRequest req,
      {String? idempotencyKey}) async {
    final answer = await super
        .updateItem(listId, itemId, req, idempotencyKey: idempotencyKey);
    final line = _lines[itemId];
    if (line == null) return answer;
    return _lines[itemId] = req.applyTo(line, at: line.updatedAt);
  }

  @override
  Future<ItemList> createList(CreateListRequest req,
          {String? idempotencyKey}) async =>
      ItemList(
        id: 'server-list',
        groupId: req.groupId,
        name: req.name,
        type: req.type,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
}

/// Opens the screen over a real repository and an in-memory database, so
/// undo and redo run through the same offline-first paths as in the app.
Future<({ListRepository repo, AppDatabase db})> _openReal(
  WidgetTester tester,
  List<ListItemsTableCompanion> rows, {
  double width = 390,
  String listName = 'Groceries',
  String type = 'todo',
  SyncScheduler? scheduler,
  Locale? locale,
  double textScale = 1,
  List<Override> extra = const [],
  _Storage? storage,
  _ListServer? server,
  String listId = _lid,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final db = AppDatabase(
    DatabaseConnection(
        storage == null
            ? NativeDatabase.memory()
            : NativeDatabase.memory().interceptWith(StoredWrites(storage.call)),
        closeStreamsSynchronously: true),
  );
  // A slow storage answers by timers, which nothing moves after the test.
  if (storage == null) addTearDown(db.close);
  await db.upsertListsRows([
    ListsTableCompanion(
      id: Value(listId),
      groupId: const Value(_gid),
      name: Value(listName),
      type: Value(type),
      createdAt: Value(DateTime.utc(2026, 1, 1)),
      updatedAt: Value(DateTime.utc(2026, 1, 1)),
    ),
  ]);
  await db.upsertListItemsRows(rows);
  final repo =
      ListRepository(db: db, remote: server ?? _ListServer(), autoSync: false);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      listServiceProviderAsync.overrideWith((ref) async => _Service()),
      listRepositoryProvider.overrideWith((ref) async => repo),
      cachedGroupsProvider.overrideWith((ref) async => const []),
      runningLowProvider.overrideWith((ref, id) async => const []),
      grocerySuggestionServiceProvider.overrideWithValue(_Words(db)),
      canonicalLinkServiceProvider.overrideWithValue(_NoLinks()),
      if (scheduler != null) syncSchedulerProvider.overrideWithValue(scheduler),
      ...extra,
    ],
    child: MaterialApp(
      theme: MitlistTheme.light,
      locale: locale,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: ListDetailScreen(listId: listId, initialListName: listName),
    ),
  ));
  await _settle(tester);
  // As in [_open]: no server to refresh from, so its note would cover the
  // edit controls.
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .removeCurrentSnackBar(reason: SnackBarClosedReason.remove);
  await _settle(tester);
  return (repo: repo, db: db);
}

Future<void> _menu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('List options'));
  await _settle(tester);
  await tester.tap(find.text(item).last);
  await _settle(tester);
}

IconButton _arrow(WidgetTester tester, String key) =>
    tester.widget<IconButton>(find.byKey(ValueKey(key)));

Future<ListItem?> _stored(ListRepository repo, String id) async =>
    (await repo.getItemsByListOnce(_lid)).where((i) => i.id == id).firstOrNull;

/// The patch of the newest queued edit of [itemId].
Future<Map<String, dynamic>> _lastPatch(AppDatabase db, String itemId) async {
  final ops = [
    for (final op in await db.getOutboxOpsByType('updateItem'))
      if ((jsonDecode(op.payloadJson) as Map)['itemId'] == itemId)
        jsonDecode(op.payloadJson) as Map<String, dynamic>,
  ];
  return Map<String, dynamic>.from(ops.last['patch'] as Map);
}

/// The keyboard is up: the body ends above it, as on a phone.
void _keyboardUp(WidgetTester tester) {
  tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
}

bool _addLineFocused(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const ValueKey('list-add-line')))
    .focusNode!
    .hasFocus;

Future<Map<String, bool>> _checked(ListRepository repo) async => {
      for (final item in await repo.getItemsByListOnce(_lid))
        item.id: item.checked,
    };

/// The list screen under a GoRouter at `/home` (lists at `/lists/:id`), over
/// a real repository, holding through [scheduler].
Future<GoRouter> _openRouted(
  WidgetTester tester,
  SyncScheduler scheduler,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final db = AppDatabase(
    DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true),
  );
  addTearDown(db.close);
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const Value(_lid),
      groupId: const Value(_gid),
      name: const Value('Groceries'),
      type: const Value('todo'),
      createdAt: Value(DateTime.utc(2026, 1, 1)),
      updatedAt: Value(DateTime.utc(2026, 1, 1)),
    ),
  ]);
  await db.upsertListItemsRows([_row('a', 'Milk', 0)]);
  final repo =
      ListRepository(db: db, remote: FakeListService(), autoSync: false);
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) => const Scaffold(body: Text('Home')),
      ),
      GoRoute(
        path: '/lists/:listId',
        builder: (context, state) =>
            ListDetailScreen(listId: state.pathParameters['listId']!),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      listServiceProviderAsync.overrideWith((ref) async => _Service()),
      listRepositoryProvider.overrideWith((ref) async => repo),
      cachedGroupsProvider.overrideWith((ref) async => const []),
      runningLowProvider.overrideWith((ref, id) async => const []),
      grocerySuggestionServiceProvider.overrideWithValue(_Words(db)),
      canonicalLinkServiceProvider.overrideWithValue(_NoLinks()),
      syncSchedulerProvider.overrideWithValue(scheduler),
    ],
    child: MaterialApp.router(
      theme: MitlistTheme.light,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  ));
  await _settle(tester);
  return router;
}

/// How far the line showing [text] has grown open where it landed (plan
/// 072's [SettleMove]): null when it is not settling in at all, 1 once open.
double? _growth(WidgetTester tester, String text) {
  final settle =
      find.ancestor(of: find.text(text), matching: find.byType(SettleMove));
  if (settle.evaluate().isEmpty) return null;
  final room = find.descendant(
    of: settle.first,
    matching:
        find.byWidgetPredicate((w) => w is Align && w.heightFactor != null),
  );
  if (room.evaluate().isEmpty) return 1;
  return tester.widget<Align>(room.first).heightFactor;
}
