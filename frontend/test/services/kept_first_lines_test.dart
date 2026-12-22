// Lines typed on the cold start and kept over a kill reach the first list
// once each at the next launch (placeKeptFirstLines).

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/services/first_home.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a line typed twice, or already on the list, is there once', () async {
    SharedPreferences.setMockInitialValues({
      ColdStartLines.key: ['Milk', 'Bread', 'milk', 'Eggs'],
      ColdStartLines.ownerKey: 'guest',
    });
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final repo =
        ListRepository(db: db, remote: FakeListService(), autoSync: false);
    final list = await repo.createListOfflineFirst(
        const CreateListRequest(groupId: 'home', name: 'Groceries'));
    // Written before the kill, its record not yet taken off.
    await repo.createItemOfflineFirst(
        list.id, const CreateListItemRequest(name: 'Bread'));
    final container = ProviderContainer(overrides: [
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: 'home',
              name: 'Home',
              createdAt: DateTime.utc(2026, 12),
              updatedAt: DateTime.utc(2026, 12),
            ),
          ]),
      listRepositoryProvider.overrideWith((ref) async => repo),
    ]);
    addTearDown(container.dispose);

    await placeKeptFirstLines(container.read, 'guest');

    expect(
        [for (final item in await repo.getItemsByListOnce(list.id)) item.name],
        unorderedEquals(['Bread', 'Milk', 'Eggs']));
    expect(await ColdStartLines.read(), isEmpty);
  });
}
