// Runtime perf harness (plans/050, 055 last pass): what one interaction on
// the list detail costs in widget rebuilds and Drift statements. Prints its
// numbers; run with `flutter test test/perf/list_detail_perf_test.dart`.

import 'dart:math' as math;

import 'package:drift/drift.dart'
    show ApplyInterceptor, DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/widgets/screenful_first.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import 'perf_probe.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';

class _Remote extends FakeListService {
  @override
  Future<void> flushListNotifications(String listId) async {}
}

/// [mixed]: with notes, amounts and names of two lines among them.
Future<void> _seed(AppDatabase db, int count, {bool mixed = false}) async {
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const Value(_lid),
      groupId: const Value(_gid),
      name: const Value('Groceries'),
      type: const Value('shopping'),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ),
  ]);
  await db.upsertListItemsRows([
    for (var i = 0; i < count; i++)
      ListItemsTableCompanion(
        id: Value('item-$i'),
        listId: const Value(_lid),
        name: Value(!mixed || i % 7 != 3
            ? 'Item $i'
            : 'Item $i, the big ones from the shop round the corner'),
        quantity: Value(mixed && i % 5 == 0 ? 1.5 : 1.0),
        unit: Value(mixed && i % 5 == 0 ? 'kg' : ''),
        note: Value(mixed && i % 11 == 0 ? 'not the green ones' : ''),
        checked: const Value(false),
        position: Value(i),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
  ]);
}

Widget _page(AppDatabase db, _Remote remote, ListRepository repo) =>
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync.overrideWith((ref) async => remote),
        listRepositoryProvider.overrideWith((ref) async => repo),
        cachedGroupsProvider.overrideWith((ref) async => const []),
        runningLowProvider
            .overrideWith((ref, id) async => const <RestockSuggestion>[]),
      ],
      child: MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home:
            const ListDetailScreen(listId: _lid, initialListName: 'Groceries'),
      ),
    );

Future<void> _frames(WidgetTester tester, {int n = 60}) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('list detail: rebuilds and statements per interaction',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final queries = QueryCounter();
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory().interceptWith(queries),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await _seed(db, 40);
    final remote = _Remote();
    final repo = ListRepository(db: db, remote: remote, autoSync: false);

    await tester.pumpWidget(_page(db, remote, repo));
    await _frames(tester, n: 120);
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar(reason: SnackBarClosedReason.remove);
    await _frames(tester);

    final builds = BuildCounter();
    Future<void> measure(String name, Future<void> Function() act,
        {int frames = 90}) async {
      queries.reset();
      builds.start();
      await act();
      await _frames(tester, n: frames);
      builds.stop();
      // ignore: avoid_print
      print('PERF list-detail $name: screen=${builds.of('ListDetailScreen')} '
          'lines=${builds.of('ListItemLine')} builds=${builds.total} '
          'sql=${queries.statements.length} (select=${queries.selects})\n'
          '  top: ${builds.top()}\n${queries.top()}');
    }

    await measure('idle 1.5s', () async {});
    await measure('tick one', () async {
      await tester.tap(find.byType(InkCheck).at(3));
    });
    final addLine = find.byKey(const ValueKey('list-add-line'));
    await tester.tap(addLine);
    await _frames(tester, n: 10);
    await measure('type one letter', () async {
      await tester.enterText(addLine, 'E');
    });
    await measure('type a second letter', () async {
      await tester.enterText(addLine, 'Eg');
    });
    await measure('add', () async {
      await tester.enterText(addLine, 'Eggs');
      await tester.testTextInput.receiveAction(TextInputAction.done);
    });
    await measure('undo', () async {
      await tester.tap(find.byKey(const ValueKey('list-undo')));
    });
    await measure('unrelated outbox write', () async {
      await db.into(db.outboxOps).insert(OutboxOpsCompanion.insert(
          id: 'x1',
          type: 'createExpense',
          payloadJson: '{}',
          createdAt: DateTime.utc(2026)));
    });
    // A queued write for something else changes nothing on these lines.
    expect(builds.of('ListItemLine'), 0);
    // ignore: avoid_print
    print(
        'PERF list-detail scans:\n${(await explainScans(db.executor, queries)).join('\n')}');
  });

  // An add goes to the end of the list, and the list jumps there. It used to
  // build every line on the way, a millisecond each: half a second for 500.
  testWidgets('an add on a 500-line list builds the lines it lands among',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await _seed(db, 500);
    final remote = _Remote();
    final repo = ListRepository(db: db, remote: remote, autoSync: false);

    await tester.pumpWidget(_page(db, remote, repo));
    await _frames(tester, n: 120);
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar(reason: SnackBarClosedReason.remove);
    await _frames(tester);
    expect(find.text('Item 0'), findsOneWidget);
    expect(find.text('Item 499'), findsNothing);

    final addLine = find.byKey(const ValueKey('list-add-line'));
    await tester.tap(addLine);
    await _frames(tester, n: 10);
    final builds = BuildCounter()..start();
    await tester.enterText(addLine, 'Eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    var most = 0;
    for (var i = 0; i < 90; i++) {
      final before = builds.of('ListItemLine');
      await tester.pump(const Duration(milliseconds: 16));
      most = math.max(most, builds.of('ListItemLine') - before);
    }
    builds.stop();
    // ignore: avoid_print
    print('PERF list-detail add far: lines=${builds.of('ListItemLine')} '
        'at most $most in a frame, '
        'builds=${builds.total}\n  top: ${builds.top()}');

    // The new line is on the screen, among its neighbours, and nothing
    // stands in for a line any more.
    expect(find.text('Eggs').hitTestable(), findsOneWidget);
    expect(find.text('Item 499').hitTestable(), findsOneWidget);
    expect(builds.of('ListItemLine'), lessThan(30),
        reason: 'the lines on the way were built');
    // One screenful in a frame, and the rows beyond its edges in the next:
    // they come together when a frame is all there is between.
    expect(most, lessThan(18));
    expect(builds.total, lessThan(3500));

    // The other way: adding what the first lines already hold jumps up to
    // that line, past the 470 between.
    builds.start();
    await tester.enterText(addLine, 'Item 3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester, n: 90);
    builds.stop();
    // ignore: avoid_print
    print('PERF list-detail jump up: lines=${builds.of('ListItemLine')} '
        'builds=${builds.total}\n  top: ${builds.top()}');
    expect(find.text('Item 3').hitTestable(), findsOneWidget);
    expect(find.text('Item 499'), findsNothing);
    expect(builds.of('ListItemLine'), lessThan(35),
        reason: 'the lines on the way were built');

    // Scrolled on from there, every line is a real one, in its order.
    await tester.drag(find.text('Item 3'), const Offset(0, 400));
    await _frames(tester, n: 30);
    expect(find.text('Item 0').hitTestable(), findsOneWidget);
    await tester.fling(find.text('Item 3'), const Offset(0, -3000), 6000);
    await _frames(tester, n: 200);
    expect(find.textContaining('Item ').hitTestable(), findsWidgets);
  });

  // The jump builds none of the lines it passes and says how high they are
  // instead (ListLineRuler). The scrollbar must stand where it stands for
  // somebody who scrolled there past every one of them.
  testWidgets('after a far jump the list stands where scrolling would have it',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await _seed(db, 500, mixed: true);
    final remote = _Remote();
    final repo = ListRepository(db: db, remote: remote, autoSync: false);

    Future<ScrollPosition> open() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_page(db, remote, repo));
      await _frames(tester, n: 120);
      return tester
          .state<ScrollableState>(find.descendant(
              of: find.byType(ScreenfulFirst),
              matching: find.byType(Scrollable)))
          .position;
    }

    /// Where the line [name] lies in all that scrolls.
    double placeOf(String name) {
      final box = tester.renderObject(find.text(name));
      return RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    }

    final addLine = find.byKey(const ValueKey('list-add-line'));
    final jumped = await open();
    await tester.tap(addLine);
    await _frames(tester, n: 10);
    await tester.enterText(addLine, 'Eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester, n: 90);
    final eggs = placeOf('Eggs');
    // All there is to scroll through, whatever part of the page shows it.
    final all = jumped.maxScrollExtent + jumped.viewportDimension;

    // The same list, scrolled there: every line on the way is laid out.
    final scrolled = await open();
    for (var last = -1.0; scrolled.pixels > last;) {
      last = scrolled.pixels;
      scrolled.jumpTo((last + 300).clamp(0, scrolled.maxScrollExtent));
      await tester.pump();
    }
    expect(eggs, moreOrLessEquals(placeOf('Eggs'), epsilon: .5));
    expect(
        all,
        moreOrLessEquals(scrolled.maxScrollExtent + scrolled.viewportDimension,
            epsilon: .5));

    // And back up from the jump, line by line: the top is where the list ends
    // up without a correction on the way.
    final again = await open();
    await tester.enterText(addLine, 'Eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester, n: 90);
    while (again.pixels > 0) {
      final next = (again.pixels - 300).clamp(0.0, double.infinity);
      again.jumpTo(next);
      await tester.pump();
      expect(again.pixels, moreOrLessEquals(next, epsilon: .5));
    }
    expect(find.text('Item 0').hitTestable(), findsOneWidget);
  });
}
