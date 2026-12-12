import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';

import '../support/fake_network.dart';
import '../support/offline_app.dart';

// plans/058: an edit made offline meets a housemate's edit of the same item
// when the phone comes back. Different fields merge on their own; only the
// same field changed two ways asks the person (the conflict sheet).

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(OfflineApp.setUpPlatform);

  late OfflineApp app;
  late ProviderContainer container;
  late ListRepository repo;

  setUp(() async {
    app = OfflineApp();
    container = ProviderContainer(overrides: app.overrides());
    repo = await container.read(listRepositoryProvider.future);
    await repo.refreshListDetail(Household.listId);
    app.net.link = const NoRoute();
  });

  tearDown(() async {
    container.dispose();
    await app.db.close();
  });

  Future<Map<String, dynamic>> comeBackOnline() async {
    app.net.link = const Healthy();
    await repo.drainOutboxOnce();
    return app.server.items[Household.itemId]!;
  }

  Future<ListItem> onPhone() async =>
      (await repo.getItemsByListOnce(Household.listId))
          .singleWhere((i) => i.id == Household.itemId);

  Future<int> openConflicts() async =>
      (await app.db.watchConflicts().first).length;

  test('I tick offline, a housemate renames: both stay, nobody is asked',
      () async {
    await repo.updateItemOfflineFirst(Household.listId, Household.itemId,
        const UpdateListItemRequest(checked: true));
    app.server.housemateEdits(Household.itemId, {'name': 'Barista oat milk'});

    final server = await comeBackOnline();

    expect(server['checked'], isTrue);
    expect(server['name'], 'Barista oat milk');
    expect(await openConflicts(), 0);
    final phone = await onPhone();
    expect(phone.checked, isTrue);
    expect(phone.name, 'Barista oat milk');
    // Only the field I changed went out.
    expect(app.server.patches.last.keys.toSet(), {'checked'});
  });

  // The server drops a renamed item's old grocery link (6cabd8b9); merging my
  // tick into the housemate's rename must not bring it back.
  test('I tick offline, a housemate renames: the old grocery link goes',
      () async {
    await repo.setCanonicalItemIdLocal(
        Household.listId, Household.itemId, 'oat-milk');
    await repo.updateItemOfflineFirst(Household.listId, Household.itemId,
        const UpdateListItemRequest(checked: true));
    app.server.housemateEdits(
        Household.itemId, {'name': 'Soy milk', 'canonical_item_id': null});

    await comeBackOnline();

    final phone = await onPhone();
    expect((phone.name, phone.checked, phone.canonicalItemId),
        ('Soy milk', true, null));
  });

  test('a housemate ticked it too: the same answer is no conflict', () async {
    await repo.updateItemOfflineFirst(Household.listId, Household.itemId,
        const UpdateListItemRequest(checked: true));
    app.server.housemateEdits(Household.itemId, {'checked': true});

    final server = await comeBackOnline();

    expect(server['checked'], isTrue);
    expect(await openConflicts(), 0);
  });

  test('two edits in a row offline merge with a housemate note', () async {
    await repo.updateItemOfflineFirst(Household.listId, Household.itemId,
        const UpdateListItemRequest(checked: true));
    await repo.updateItemOfflineFirst(Household.listId, Household.itemId,
        const UpdateListItemRequest(quantity: 2));
    app.server.housemateEdits(Household.itemId, {'note': 'the blue one'});

    final server = await comeBackOnline();

    expect(server['checked'], isTrue);
    expect(server['quantity'], 2);
    expect(server['note'], 'the blue one');
    expect(await openConflicts(), 0);
    final phone = await onPhone();
    expect(
        (phone.checked, phone.quantity, phone.note), (true, 2, 'the blue one'));
  });

  test('both renamed it: that one is asked, and nothing is overwritten',
      () async {
    await repo.updateItemOfflineFirst(Household.listId, Household.itemId,
        const UpdateListItemRequest(name: 'Soy milk'));
    app.server.housemateEdits(Household.itemId, {'name': 'Barista oat milk'});

    final server = await comeBackOnline();

    expect(server['name'], 'Barista oat milk');
    expect(await openConflicts(), 1);
  });
}
