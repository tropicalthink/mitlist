import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/repositories/outbox_error_classifier.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/recipe_service.dart';

import '../../support/fake_network.dart';
import '../../support/offline_app.dart';

// A kitchen of 60 recipes on a phone holding a recipe whose create failed
// for good: page one shows 50 from the server plus that one. Paging by what
// the screen holds (51) skipped the server's 51st recipe.

class _NoServer implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  setUp(OfflineApp.setUpPlatform);

  testWidgets('load more asks for the page after the 50 the server sent',
      (tester) async {
    final app = OfflineApp();
    final all = [
      for (var i = 1; i <= 60; i++)
        {
          'id': 'recipe-$i',
          'title': 'Recipe $i',
          'group_id': Household.groupId,
          'visibility': 'household',
          'created_at': '2026-01-01T00:00:00Z',
          // Newest first, as the server sorts them.
          'updated_at': DateTime.utc(2026, 3, 1)
              .subtract(Duration(minutes: i))
              .toIso8601String(),
        },
    ];
    final offsets = <int>[];
    app.net.routes['GET /recipes'] = (o) {
      final offset = int.parse('${o.queryParameters['offset'] ?? 0}');
      final limit = int.parse('${o.queryParameters['limit'] ?? 50}');
      offsets.add(offset);
      return FakeReply.ok(all.skip(offset).take(limit).toList());
    };

    // A recipe made on this phone that the server refused.
    final local =
        RecipeRepository(db: app.db, remote: _NoServer(), autoSync: false);
    await local.createRecipeOfflineFirst(
        const CreateRecipeRequest(title: 'Failed stew'));
    final op = (await app.db.getOutboxOpsByType('createRecipe')).single;
    await app.db
        .markOutboxPermanentFailure(op.id, threshold: kOutboxMaxAttempts);

    await app.open(tester, const RecipesScreen(), initialSync: false);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Recipe 1'), findsWidgets);

    final list = find.byWidgetPredicate((w) =>
        w is Scrollable &&
        axisDirectionToAxis(w.axisDirection) == Axis.vertical);
    for (var i = 0; i < 12; i++) {
      await tester.drag(list.first, const Offset(0, -2500));
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(offsets, contains(50));
    expect(offsets, isNot(contains(51)));
    await app.dispose(tester);
  });
}
