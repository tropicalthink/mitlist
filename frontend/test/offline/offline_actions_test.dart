import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/screens/shopping/shopping_trip_screen.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';

import '../support/fake_network.dart';
import '../support/offline_app.dart';

// plans/058: what the list actions do on the networks a supermarket has.
// Each must show at once, say nothing alarming, and reach the server once
// the link is back.

typedef _Condition = ({String name, FakeLink link, bool online});

const List<_Condition> _conditions = [
  (name: 'offline', link: NoRoute(), online: false),
  (name: 'hang', link: Hang(), online: true),
];

/// Pumps until [done] holds, returning the (fake) time it took.
Future<Duration?> _timeUntil(WidgetTester tester, Future<bool> Function() done,
    {Duration max = const Duration(seconds: 10)}) async {
  var elapsed = Duration.zero;
  while (elapsed <= max) {
    if (await done()) return elapsed;
    await tester.pump(const Duration(milliseconds: 100));
    elapsed += const Duration(milliseconds: 100);
  }
  return null;
}

/// The words of the list line named [name] (not a suggestion that says the
/// same).
Finder _line(String name) => find.descendant(
    of: find.byWidgetPredicate((w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('item-line-name-')),
    matching: find.text(name));

/// Pumps fake time until [future] completes: the network it waits on runs on
/// the same fake clock.
Future<void> _finish(WidgetTester tester, Future<void> future) async {
  var done = false;
  unawaited(future.whenComplete(() => done = true));
  for (var i = 0; i < 600 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The outbox waits 5 s of wall-clock time between tries of an op; the test
/// runs on a fake clock, so it lets that wait pass.
Future<void> _backoffPassed(AppDatabase db) => db
    .update(db.outboxOps)
    .write(const OutboxOpsCompanion(lastAttemptAt: Value(null)));

String _ms(Duration? t) => t == null ? 'never' : '${t.inMilliseconds}ms';

void main() {
  setUp(OfflineApp.setUpPlatform);

  for (final condition in _conditions) {
    testWidgets('list detail, ${condition.name}: every action shows at once',
        (tester) async {
      final app = OfflineApp();
      const screen = ListDetailScreen(
          listId: Household.listId, initialListName: Household.listName);
      await app.seed(tester, screen);
      app.net.link = condition.link;
      app.connectivity.setOnline(condition.online);
      await app.open(tester, screen);
      expect(await timeUntilFound(tester, find.text(Household.itemName)),
          isNotNull);

      await tester.tap(find.byType(AnimatedCheckToggle).first);
      final tick = await timeUntilFound(tester,
          find.byWidgetPredicate((w) => w is AnimatedCheckToggle && w.value));

      final addLine = find.byKey(const ValueKey('list-add-line'));
      await tester.tap(addLine);
      await tester.enterText(addLine, 'Bread');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      final add = await timeUntilFound(tester, _line('Bread'));
      await tester.pump(const Duration(milliseconds: 300));
      // Once, not again beside the row it was saved as.
      final addedLines = _line('Bread').evaluate().length;

      await tester.tap(_line('Bread'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
          find.byWidgetPredicate((w) =>
              w is TextField &&
              (w.key is ValueKey<String>) &&
              (w.key! as ValueKey<String>).value.startsWith('item-line-edit-')),
          'Rye bread');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      final edit = await timeUntilFound(tester, _line('Rye bread'));

      await tester.tap(_line('Rye bread'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('list-edit-delete')));
      final delete = await _timeUntil(
          tester, () async => _line('Rye bread').evaluate().isEmpty);

      final errors = OfflineApp.showsError(tester);
      final banner = OfflineApp.bannerText(tester);
      final queued = await app.db.outboxCount();

      // Back online: whatever was queued reaches the server.
      app.net.link = const Healthy();
      app.connectivity.setOnline(true);
      final repo = await app.container!.read(listRepositoryProvider.future);
      await _backoffPassed(app.db);
      await _finish(tester, repo.drainOutboxOnce());
      final server = app.server.items.values.toList();

      // ignore: avoid_print
      print('ACTION|List detail|${condition.name}|tick=${_ms(tick)}'
          '|add=${_ms(add)} x$addedLines|edit=${_ms(edit)}|delete=${_ms(delete)}'
          '|error=$errors|banner=$banner|queued=$queued'
          '|server=${server.map((i) => '${i['name']}:${i['checked']}').toList()}');
      expect(tick, lessThanOrEqualTo(const Duration(milliseconds: 500)));
      expect(add, lessThanOrEqualTo(const Duration(milliseconds: 500)));
      expect(addedLines, 1);
      expect(edit, lessThanOrEqualTo(const Duration(milliseconds: 500)));
      expect(delete, lessThanOrEqualTo(const Duration(milliseconds: 500)));
      expect(errors, isFalse);
      expect(server.map((i) => (i['name'], i['checked'])),
          [(Household.itemName, true)]);
      await app.dispose(tester);
    });

    testWidgets('shopping trip, ${condition.name}: a tick shows and is kept',
        (tester) async {
      final app = OfflineApp();
      const screen = ShoppingTripScreen();
      await app.seed(tester, screen);
      app.net.link = condition.link;
      app.connectivity.setOnline(condition.online);
      await app.open(tester, screen);
      expect(await timeUntilFound(tester, find.text(Household.itemName)),
          isNotNull);

      await tester.tap(find.text(Household.itemName));
      final tick = await _timeUntil(
          tester,
          () async => (await app.db.getItemsByListOnce(Household.listId))
              .any((r) => r.name == Household.itemName && r.checked));
      final errors = OfflineApp.showsError(tester);

      // The link comes back flaky: half the requests drop. Draining on until
      // the queue is empty loses nothing.
      app.net.link = Flaky(dropRate: 0.5);
      app.connectivity.setOnline(true);
      final repo = await app.container!.read(listRepositoryProvider.future);
      var drains = 0;
      while (await app.db.outboxCount() > 0 && drains < 20) {
        drains++;
        await _backoffPassed(app.db);
        await _finish(tester, repo.drainOutboxOnce());
      }
      // ignore: avoid_print
      print('ACTION|Shopping trip|${condition.name}|tick=${_ms(tick)}'
          '|error=$errors|drains=$drains'
          '|server=${app.server.items[Household.itemId]!['checked']}');
      expect(tick, lessThanOrEqualTo(const Duration(milliseconds: 500)));
      expect(errors, isFalse);
      expect(app.server.items[Household.itemId]!['checked'], isTrue);
      await app.dispose(tester);
    });
  }
}
