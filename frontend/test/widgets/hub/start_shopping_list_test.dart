import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/widgets/hub/hub_create_actions.dart';

class _Repo implements ListRepository {
  final made = <CreateListRequest>[];

  @override
  Future<ItemList> createListOfflineFirst(CreateListRequest req) async {
    made.add(req);
    return ItemList(
      id: 'dddddddd-dddd-dddd-dddd-dddddddddddd',
      groupId: req.groupId,
      name: req.name,
      type: req.type,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets(
      'a first shopping list takes one tap: named as the button said, '
      'a shopping list, opened to type into', (tester) async {
    final repo = _Repo();
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (c, s) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => startShoppingList(context, ref, groupId: 'g1'),
              child: const Text('GO'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/lists/:listId',
        name: 'listDetail',
        builder: (c, s) =>
            Scaffold(body: Text('LIST ${s.pathParameters['listId']}')),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [listRepositoryProvider.overrideWith((ref) async => repo)],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.tap(find.text('GO'));
    await tester.pumpAndSettle();

    expect(repo.made.single.groupId, 'g1');
    expect(repo.made.single.name, 'Einkaufsliste');
    expect(repo.made.single.type, 'shopping');
    expect(
        find.text('LIST dddddddd-dddd-dddd-dddd-dddddddddddd'), findsOneWidget);
  });
}
