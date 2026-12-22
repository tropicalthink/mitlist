import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:sqlite3/sqlite3.dart' as s3;

import '../test/support/fake_network.dart';
import '../test/support/offline_app.dart';

String _lit(Object? v) => switch (v) {
      null => 'NULL',
      num n => '$n',
      String s => "'${s.replaceAll("'", "''")}'",
      _ => throw StateError('blob: $v'),
    };

// Writes the database this version of the app leaves on a phone that used it
// online and then offline, with changes still queued, as SQL. Run it on the
// commit a store release was built from and add the file to
// test/storage/shipped_schema_upgrade_test.dart (and point
// store_version_upgrade_test.dart at it):
//
//   FIXTURE_OUT=$PWD/test/fixtures/drift/schema_vNN_store_DATE.sql \
//     flutter test tool/dump_upgrade_fixture.dart
//
// Takes half a minute: one request waits out the real receive timeout.

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    OfflineApp.setUpPlatform();
  });

  test('dump an upgrade fixture', () async {
    final out = Platform.environment['FIXTURE_OUT']!;
    final app = OfflineApp();
    final c = ProviderContainer(overrides: app.overrides());
    final lists = await c.read(listRepositoryProvider.future);
    final money = await c.read(financeRepositoryProvider.future);
    final chores = await c.read(choreRepositoryProvider.future);
    final recipes = await c.read(recipeRepositoryProvider.future);
    final meals = await c.read(mealPlanRepositoryProvider.future);
    final board = await c.read(pinwallRepositoryProvider.future);
    final groups = await c.read(groupRepositoryProvider.future);

    // Online: what the phone has cached.
    await groups.refreshGroups();
    await lists.refreshLists(Household.groupId);
    await lists.refreshItems(Household.listId);
    await money.refreshGroup(Household.groupId);
    await chores.refreshCurrentChores(Household.groupId);
    await recipes.refreshRecipes();
    await board.refreshPosts(Household.groupId);

    CreateExpenseRequest bill(String what, int cents) => CreateExpenseRequest(
          groupId: Household.groupId,
          payerId: Household.me,
          amount: cents,
          baseAmount: cents,
          description: what,
          category: 'groceries',
          currency: 'EUR',
          date: DateTime.now().toUtc(),
          splitUserIds: const [Household.me, Household.sam],
        );

    // One the server refused, one it may have got without us hearing.
    app.net.routes['POST /expenses'] =
        (_) => const FakeReply(400, {'error': 'refused'});
    await money.createExpenseOfflineFirst(bill('Refused bill', 100));
    await money.drainOutboxOnce();
    app.net.link = const Hang(serverApplies: true);
    await lists.createListOfflineFirst(const CreateListRequest(
        groupId: Household.groupId, name: 'Unanswered list'));
    await lists.drainOutboxOnce();

    // Offline: a visit's worth of everything, still queued.
    app.net.link = const NoRoute();
    await lists.updateItemOfflineFirst(Household.listId, Household.itemId,
        const UpdateListItemRequest(checked: true));
    await lists.createItemOfflineFirst(
        Household.listId,
        const CreateListItemRequest(
            name: "Baker's bread", quantity: 2, note: 'Dark', priceCents: 350),
        addedBy: Household.me);
    final diy = await lists.createListOfflineFirst(const CreateListRequest(
        groupId: Household.groupId, name: 'Hardware store'));
    await lists.createItemOfflineFirst(
        diy.id, const CreateListItemRequest(name: 'Screws'),
        addedBy: Household.me);
    await money.createExpenseOfflineFirst(bill('Queued bill', 2500));
    await money.updateExpenseOfflineFirst(Household.expenseId,
        const UpdateExpenseRequest(description: 'Market run, edited'));
    await money.recordSettlementOfflineFirst(
        groupId: Household.groupId,
        req: const CreateSettlementRequest(
            groupId: Household.groupId,
            fromUserId: Household.me,
            toUserId: Household.sam,
            amount: 2000),
        createdBy: Household.me);
    await chores.completeOfflineFirst(Household.choreId,
        groupId: Household.groupId);
    await chores.createOfflineFirst(const CreateChoreRequest(
        groupId: Household.groupId, name: 'Water the plants'));
    final soup = await recipes.createRecipeOfflineFirst(
        const CreateRecipeRequest(title: 'Offline stew', servings: 4));
    await recipes.recordCookOfflineFirst(
        groupId: Household.groupId, recipeId: Household.recipeId, servings: 2);
    await meals.createOfflineFirst(
        CreateMealPlanRequest(
            groupId: Household.groupId,
            date: DateTime.now().toIso8601String().substring(0, 10),
            entry: RecipeMeal(soup.id)),
        recipeTitle: 'Offline stew');
    await board.createPostOfflineFirst(Household.groupId,
        content: 'Offline note', userId: Household.me);
    await board.updatePostPositionOfflineFirst(
        Household.groupId, Household.postId, 0.4, 0.6);

    final file = File('$out.sqlite');
    if (file.existsSync()) file.deleteSync();
    await app.db.customStatement("VACUUM INTO '${file.path}'");
    final db = s3.sqlite3.open(file.path);
    final sql = StringBuffer(
        '-- user_version ${db.select('PRAGMA user_version').first.values.first}\n');
    for (final o in db.select('SELECT type, name, sql FROM sqlite_master '
        "WHERE sql IS NOT NULL ORDER BY type = 'index', name")) {
      sql.writeln('${o['sql']};');
      if (o['type'] != 'table') continue;
      final name = o['name'] as String;
      final rows = db.select('SELECT * FROM "$name" ORDER BY rowid');
      for (final r in rows) {
        sql.writeln('INSERT INTO "$name" (${rows.columnNames.join(', ')}) '
            'VALUES (${r.values.map(_lit).join(', ')});');
      }
    }
    for (final op in db.select('SELECT type, sent, attempt_count, last_error, '
        'payload_json FROM outbox_ops ORDER BY created_at')) {
      // ignore: avoid_print
      print('OP ${op.values.join(' | ')}');
    }
    for (final t
        in db.select("SELECT name FROM sqlite_master WHERE type='table'")) {
      // ignore: avoid_print
      print(
          'ROWS ${t['name']} ${db.select('SELECT count(*) FROM "${t['name']}"').first.values.first}');
    }
    db.dispose();
    file.deleteSync();
    File(out).writeAsStringSync(sql.toString());
  }, timeout: const Timeout(Duration(minutes: 4)));
}
