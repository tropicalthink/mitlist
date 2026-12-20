import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide Split;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/utils/ripples.dart';
import 'package:mitlist/utils/thread_ledger.dart';

import '../screens/chores/support/chores_harness.dart';
import '../screens/meal_plans/meal_plan_threads_test.dart' show MealThreadsPlan;
import '../screens/money/expense_moments_test.dart'
    show Money, owing, me, jonas, groupId;

/// Plan 072 wave 3B: threads and ripples, mid-moment and settled, at 360
/// wide in en light, en dark and de light. Runs only with
/// `WAVE3B_SHOTS=<dir>`.
final _out = Platform.environment['WAVE3B_SHOTS'];

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('Noto Emoji Items', 'assets/fonts/NotoEmoji-ItemIcons.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

void main() {
  final key = GlobalKey();

  Widget wrap(Widget child) => RepaintBoundary(key: key, child: child);

  Future<void> shoot(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out!).createSync(recursive: true);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
  }

  Future<void> frames(WidgetTester tester, int n, [int ms = 100]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  for (final (lang, dark) in const [
    ('en', false),
    ('en', true),
    ('de', false)
  ]) {
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    final tag = '$lang-${dark ? 'dark' : 'light'}';
    final locale = Locale(lang);

    testWidgets('meal all in $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({});
      final plan = MealThreadsPlan();
      await plan.open(tester,
          mode: mode, locale: locale, size: null, settleNow: false, wrap: wrap);
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));
      await shoot(tester, 'meal-all-in-mid-$tag');
      await plan.settle(tester, 10);
      await shoot(tester, 'meal-all-in-settled-$tag');
      await done(tester);
    }, skip: _out == null);

    testWidgets('leftovers $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      SharedPreferences.setMockInitialValues({});
      final today = DateTime.now();
      final morning = DateTime(today.year, today.month, today.day, 9);
      await withClock(Clock.fixed(morning), () async {
        final plan = MealThreadsPlan();
        await plan.open(tester,
            ticked: 0,
            mode: mode,
            locale: locale,
            size: null,
            wrap: wrap,
            cooks: [
              RecipeCook(
                id: 'cook-1',
                groupId: '11111111-1111-1111-1111-111111111111',
                recipeId: 'soup',
                userId: 'me',
                cookedAt: morning.subtract(const Duration(hours: 14)),
                servings: 6,
              ),
            ]);
        await plan.settle(tester, 4);
        await shoot(tester, 'leftovers-settled-$tag');
      });
      await done(tester);
    }, skip: _out == null);

    testWidgets('shop rolls the balance $tag', (tester) async {
      await _loadFonts();
      phone(tester);
      final at = DateTime.now().subtract(const Duration(hours: 3));
      final now = DateTime.now();
      Split split(String id, String user) => Split(
          id: id,
          expenseId: 'e-shop',
          userId: user,
          amount: 2140,
          isSettled: false,
          createdAt: now);
      final money = Money();
      await money.pump(tester,
          summary: owing(2140),
          mode: mode,
          locale: locale,
          size: const Size(360, 800),
          settleFrames: 3,
          wrap: wrap,
          expenses: [
            Expense(
              id: 'e-shop',
              groupId: groupId,
              payerId: jonas,
              amount: 4280,
              baseAmount: 4280,
              description: lang == 'de' ? 'Einkauf' : 'Groceries',
              category: 'groceries',
              currency: 'EUR',
              date: now,
              createdAt: now,
              splits: [split('s1', me), split('s2', jonas)],
            ),
          ],
          prefs: {
            ShopThreadNote.prefKey(me, groupId): jsonEncode({
              'expense_id': 'e-shop',
              'list': lang == 'de' ? 'Einkauf' : 'Groceries',
              'at': at.toUtc().toIso8601String(),
            }),
          });
      await frames(tester, 2, 50);
      await shoot(tester, 'shop-roll-mid-$tag');
      await frames(tester, 30);
      await shoot(tester, 'shop-roll-settled-$tag');
      await done(tester);
    }, skip: _out == null);

    testWidgets('chores ripple and supplies $tag', (tester) async {
      await _loadFonts();
      phone(tester);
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
        await db.into(db.listItemsTable).insert(ListItemsTableCompanion(
              id: const drift.Value('i0'),
              listId: const drift.Value('l1'),
              name: const drift.Value('Bin bags'),
              quantity: const drift.Value(1),
              unit: const drift.Value(''),
              checked: const drift.Value(true),
              position: const drift.Value(0),
              forChoreId: const drift.Value('c1'),
              createdAt: drift.Value(at),
              updatedAt: drift.Value(at),
            ));
      });
      final bins = houseChore(
          'c1', lang == 'de' ? 'Müll rausbringen' : 'Take out the bins',
          mine: true);
      final h = ChoresHarness();
      await h.pump(tester,
          chores: [
            CurrentChore(
              chore: Chore(
                id: 'c1',
                groupId: choresGroupId,
                name: bins.chore.name,
                rotationType: 'sequential',
                frequency: 'weekly',
                isActive: true,
                supplies: const ['Bin bags'],
                createdAt: at,
                updatedAt: at,
              ),
              pendingAssignment: bins.pendingAssignment,
              dueStatus: bins.dueStatus,
              assignedToMe: true,
              nextAssigneeUserId: theoId,
            ),
            houseChore('c2', lang == 'de' ? 'Staubsaugen' : 'Hoover',
                assignee: theoId),
          ],
          userId: 'me',
          locale: locale,
          mode: mode,
          size: const Size(360, 800),
          wrap: wrap,
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            householdRipplesProvider(choresGroupId)
                .overrideWith((ref) async => [
                      Ripple(
                        id: 'r-theo',
                        kind: RippleKind.join,
                        at: DateTime.now().add(const Duration(minutes: 1)),
                        personId: theoId,
                        personName: 'Theo Laurent',
                      ),
                    ]),
          ]);
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await shoot(tester, 'chores-ripple-mid-$tag');
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await shoot(tester, 'chores-ripple-settled-$tag');
      await done(tester);
    }, skip: _out == null);
  }
}
