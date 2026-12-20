import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/l10n/app_localizations_de.dart';
import 'package:mitlist/l10n/app_localizations_en.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/moments/pieces/rolling_figure.dart';
import 'package:mitlist/moments/ripple_line.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/providers/thread_meals_provider.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/ripples.dart';
import 'package:mitlist/utils/thread_ledger.dart';

import '../screens/chores/support/chores_harness.dart';

/// Plan 072, threads and ripples: the ledgers, the meal mark on a list
/// line, the balance rolling from a thread's start, a household change told
/// once per feature, and the chores' supplies and rota lines.

List<String> _haptics(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') calls.add('${call.arguments}');
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));
  return calls;
}

Ripple _joined(String person, String name) => Ripple(
      id: 'r-$person',
      kind: RippleKind.join,
      at: DateTime.now().add(const Duration(minutes: 1)),
      personId: person,
      personName: name,
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('de');
  });

  group('ledgers', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a thread end is told once, and the ledger stays small', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(ThreadLedger.toldOf(prefs, 'me', ['meal_in:a']), isEmpty);
      await ThreadLedger.markTold(prefs, 'me', ['meal_in:a']);
      expect(ThreadLedger.toldOf(prefs, 'me', ['meal_in:a', 'meal_in:b']),
          {'meal_in:a'});
      expect(ThreadLedger.toldOf(prefs, 'sam', ['meal_in:a']), isEmpty,
          reason: 'per person');
      await ThreadLedger.markTold(
          prefs, 'me', [for (var i = 0; i < 300; i++) 'k$i']);
      expect(prefs.getStringList(ThreadLedger.prefKey('me')),
          hasLength(ThreadLedger.keep));
    });

    test('a shop note waits a week, then is history', () async {
      final prefs = await SharedPreferences.getInstance();
      final at = DateTime(2026, 12, 15, 18);
      await ShopThreadNote.save(prefs,
          userId: 'me',
          groupId: 'g',
          note: ShopThreadNote(expenseId: 'e1', listName: 'Groceries', at: at));
      final read = ShopThreadNote.read(prefs,
          userId: 'me', groupId: 'g', now: at.add(const Duration(days: 2)));
      expect(read?.expenseId, 'e1');
      expect(read?.listName, 'Groceries');
      expect(
          ShopThreadNote.read(prefs,
              userId: 'me', groupId: 'g', now: at.add(const Duration(days: 8))),
          isNull);
      expect(
          ShopThreadNote.read(prefs, userId: 'me', groupId: 'other', now: at),
          isNull);
      await ShopThreadNote.clear(prefs, 'me', 'g');
      expect(ShopThreadNote.read(prefs, userId: 'me', groupId: 'g', now: at),
          isNull);
    });
  });

  group('the meal mark on a list line', () {
    final now = DateTime(2026, 12, 21, 10); // a Monday
    ThreadMeal meal(int days) => ThreadMeal(
          id: 'm',
          date: DateTime(2026, 12, 21).add(Duration(days: days)),
          slot: 'dinner',
          title: 'Curry',
        );
    final en = AppLocalizationsEn();

    test('names the day for the coming week, today as today', () {
      expect(mealLineMark(meal(3), en, locale: 'en', now: now),
          'for Thursday’s Curry');
      expect(mealLineMark(meal(0), en, locale: 'en', now: now),
          'for today’s Curry');
    });

    test('says nothing for a meal gone by or far ahead', () {
      expect(mealLineMark(meal(-1), en, locale: 'en', now: now), isNull);
      expect(mealLineMark(meal(7), en, locale: 'en', now: now), isNull);
    });

    test('reads naturally in German', () {
      final de = AppLocalizationsDe();
      expect(mealLineMark(meal(3), de, locale: 'de', now: now),
          contains('Donnerstag'));
    });
  });

  group('a figure rolls from a thread\'s start', () {
    Widget figure(String text, {String? from, bool reduce = false}) =>
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Center(
              child: RollingFigure(
                  text: text, from: from, style: const TextStyle(fontSize: 32)),
            ),
          ),
        );

    testWidgets('the first frame rolls from \'from\', then rests',
        (tester) async {
      await tester.pumpWidget(figure('€10.00', from: '€0.00'));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
          find.descendant(
              of: find.byType(RollingFigure),
              matching: find.byType(CustomPaint)),
          findsWidgets,
          reason: 'rolling');
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('€10.00'), findsWidgets);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    });

    testWidgets('without a start it shows the figure at once', (tester) async {
      await tester.pumpWidget(figure('€10.00'));
      await tester.pump();
      expect(
          find.descendant(
              of: find.byType(RollingFigure),
              matching: find.byType(CustomPaint)),
          findsNothing);
    });
  });

  group('a ripple is told once per feature', () {
    late List<Ripple> ripples;

    Future<AppLocalizations> pump(
      WidgetTester tester, {
      required RippleFeature feature,
      ThemeMode mode = ThemeMode.light,
      bool reduce = false,
      RippleWords? Function(Ripple)? wordsFor,
    }) async {
      late AppLocalizations l10n;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith((ref) async => 'me'),
          householdRipplesProvider('g').overrideWith((ref) async => ripples),
        ],
        child: MaterialApp(
          theme: MitlistTheme.light,
          darkTheme: MitlistTheme.dark,
          themeMode: mode,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(builder: (context) {
            l10n = AppLocalizations.of(context)!;
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
              child: Scaffold(
                body: RippleLine(
                  groupId: 'g',
                  feature: feature,
                  ready: true,
                  wordsFor: wordsFor ??
                      (r) => RippleWords(l10n.momentRippleRotaNow('Mira')),
                ),
              ),
            );
          }),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return l10n;
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ripples = [_joined('mira', 'Mira Kos')];
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      final tag = mode == ThemeMode.dark ? 'dark' : 'light';
      testWidgets('told on the first visit, not the next ($tag)',
          (tester) async {
        final haptics = _haptics(tester);
        final l10n =
            await pump(tester, feature: RippleFeature.chores, mode: mode);
        final words = l10n.momentRippleRotaNow('Mira');
        expect(find.text(words), findsOneWidget);
        expect(haptics, isEmpty, reason: 'D-84: nobody\'s hand made it here');
        expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);

        await tester.pumpWidget(const SizedBox());
        await pump(tester, feature: RippleFeature.chores, mode: mode);
        expect(find.text(words), findsNothing);

        // Money has not told it yet.
        await tester.pumpWidget(const SizedBox());
        await pump(tester, feature: RippleFeature.money, mode: mode);
        expect(find.text(words), findsOneWidget);
      });
    }

    testWidgets('reduced motion: the line is there at once', (tester) async {
      final l10n =
          await pump(tester, feature: RippleFeature.chores, reduce: true);
      expect(find.text(l10n.momentRippleRotaNow('Mira')), findsOneWidget);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    });

    testWidgets('a feature it does not change never tells it', (tester) async {
      final l10n = await pump(tester, feature: RippleFeature.kitchen);
      expect(find.text(l10n.momentRippleRotaNow('Mira')), findsNothing);
    });

    testWidgets('dropped words are never told; waiting words wait',
        (tester) async {
      await pump(tester,
          feature: RippleFeature.chores, wordsFor: (_) => RippleWords.drop);
      expect(find.byType(RippleLine), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      final key = RippleLedger.prefKey('me', 'g');
      expect(prefs.getString(key), contains('r-mira'));

      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const SizedBox());
      await pump(tester, feature: RippleFeature.chores, wordsFor: (_) => null);
      final again = await SharedPreferences.getInstance();
      expect(again.getString(key) ?? '', isNot(contains('r-mira')));
    });
  });

  group('chores', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
              const EventChannel(
                  'dev.fluttercommunity.plus/connectivity_status'),
              MockStreamHandler.inline(onListen: (arguments, events) {}));
    });
    CurrentChore withSupplies() {
      final base = houseChore('c1', 'Take out the bins', mine: true);
      final c = base.chore;
      return CurrentChore(
        chore: Chore(
          id: c.id,
          groupId: c.groupId,
          name: c.name,
          rotationType: c.rotationType,
          frequency: c.frequency,
          isActive: true,
          supplies: const ['Bin bags', 'Soap'],
          createdAt: c.createdAt,
          updatedAt: c.updatedAt,
        ),
        pendingAssignment: base.pendingAssignment,
        dueStatus: base.dueStatus,
        assignedToMe: true,
        nextAssigneeUserId: base.nextAssigneeUserId,
      );
    }

    Future<AppDatabase> supplyLines(WidgetTester tester,
        {required int ticked}) async {
      final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      final at = DateTime.utc(2026);
      await tester.runAsync(() async {
        await db.upsertListsRows([
          ListsTableCompanion(
            id: const drift.Value('l1'),
            groupId: const drift.Value(choresGroupId),
            name: const drift.Value('Groceries'),
            type: const drift.Value('shopping'),
            createdAt: drift.Value(at),
            updatedAt: drift.Value(at),
          ),
        ]);
        await db.batch((b) {
          for (var i = 0; i < 2; i++) {
            b.insert(
                db.listItemsTable,
                ListItemsTableCompanion(
                  id: drift.Value('i$i'),
                  listId: const drift.Value('l1'),
                  name: drift.Value(['Bin bags', 'Soap'][i]),
                  quantity: const drift.Value(1),
                  unit: const drift.Value(''),
                  checked: drift.Value(i < ticked),
                  position: drift.Value(i),
                  forChoreId: const drift.Value('c1'),
                  createdAt: drift.Value(at),
                  updatedAt: drift.Value(at),
                ));
          }
        });
      });
      return db;
    }

    Override memoryDb() {
      final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      return appDatabaseProvider.overrideWithValue(db);
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('a chore whose supply lines are all ticked says so',
        (tester) async {
      final db = await supplyLines(tester, ticked: 2);
      final h = ChoresHarness();
      await h.pump(tester,
          chores: [withSupplies()],
          overrides: [appDatabaseProvider.overrideWithValue(db)]);
      await settle(tester);
      expect(find.textContaining(h.l10n.momentSuppliesIn), findsOneWidget);
    });

    testWidgets('one still open: the count as before', (tester) async {
      final db = await supplyLines(tester, ticked: 1);
      final h = ChoresHarness();
      await h.pump(tester,
          chores: [withSupplies()],
          overrides: [appDatabaseProvider.overrideWithValue(db)]);
      await settle(tester);
      expect(find.textContaining(h.l10n.momentSuppliesIn), findsNothing);
      expect(find.textContaining(h.l10n.choreSupplyPlural(2)), findsOneWidget);
    });

    testWidgets('someone new is on the rota from their first turn\'s day',
        (tester) async {
      final h = ChoresHarness();
      final chore = houseChore('c2', 'Hoover', assignee: theoId);
      await h.pump(tester,
          chores: [chore],
          userId: 'me',
          overrides: [
            memoryDb(),
            householdRipplesProvider(choresGroupId)
                .overrideWith((ref) async => [_joined(theoId, 'Theo Laurent')]),
          ]);
      await settle(tester);
      final day =
          DateFormat.EEEE('en').format(chore.pendingAssignment!.dueDate!);
      expect(
          find.text(h.l10n.momentRippleRotaFrom('Theo', day)), findsOneWidget);
    });

    testWidgets('German at 360 wide: the rota line fits', (tester) async {
      final h = ChoresHarness();
      final chore = houseChore('c2', 'Staubsaugen', assignee: theoId);
      await h.pump(tester,
          chores: [chore],
          userId: 'me',
          locale: const Locale('de'),
          size: const Size(360, 800),
          overrides: [
            memoryDb(),
            householdRipplesProvider(choresGroupId)
                .overrideWith((ref) async => [_joined(theoId, 'Theo Laurent')]),
          ]);
      await settle(tester);
      final day =
          DateFormat.EEEE('de').format(chore.pendingAssignment!.dueDate!);
      expect(
          find.text(h.l10n.momentRippleRotaFrom('Theo', day)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
