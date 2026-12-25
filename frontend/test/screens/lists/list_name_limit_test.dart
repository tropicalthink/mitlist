import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/mitlist_app_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';

class _Service implements ListService {
  @override
  Future<void> flushListNotifications(String listId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// One list with no items, from the cache; anything else answers "nothing".
class _Repo implements ListRepository {
  @override
  Stream<List<ListItem>> watchItemsByList(String listId) =>
      Stream.value(const []);

  @override
  Future<List<ListItem>> getItemsByListOnce(String listId) async => const [];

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
        items: const <ListItem>[],
      );

  @override
  Future<ItemList?> refreshListDetail(String listId) async => null;

  @override
  Future<({DateTime? remindAt})?> queuedListReminder(String listId) async =>
      null;

  @override
  String resolveListId(String id) => id;

  @override
  Stream<({String from, String to})> get listIdChanges => const Stream.empty();

  @override
  void triggerAutoSync() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  // The server takes a list name of at most 100 characters (runes); a longer
  // rename was refused and never synced.
  testWidgets('a list name stops at 100 characters', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(
      DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true),
    );
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync.overrideWith((ref) async => _Service()),
        listRepositoryProvider.overrideWith((ref) async => _Repo()),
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
    ));
    await _settle(tester);
    final appBar = find.byType(MitlistAppBar);

    await tester
        .tap(find.descendant(of: appBar, matching: find.text('Groceries')));
    await _settle(tester);
    final field = find.descendant(of: appBar, matching: find.byType(TextField));
    await tester.enterText(field, 'n' * 150);

    expect(tester.widget<TextField>(field).controller!.text, 'n' * 100);
  });
}
