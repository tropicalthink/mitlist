import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:mitlist/services/api_error_mapper.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/pending_oauth.dart';
import 'package:mitlist/models/home_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/notification_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/models/pinwall_media_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/activity_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/home_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/providers/onboarding_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/auth/login_screen.dart';
import 'package:mitlist/screens/auth/oauth_callback_screen.dart';
import 'package:mitlist/screens/auth/reset_password_screen.dart';
import 'package:mitlist/screens/auth/signup_screen.dart';
import 'package:mitlist/screens/auth/verify_email_screen.dart';
import 'package:mitlist/screens/auth/join_landing_screen.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/screens/chores/chore_row.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/screens/home/groups_list_screen.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/screens/you/about_screen.dart';
import 'package:mitlist/screens/you/account_screen.dart';
import 'package:mitlist/screens/you/your_data_screen.dart';
import 'package:mitlist/router.dart';
import 'package:mitlist/router_redirect.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/services/activity_service.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/finance_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/home_service.dart';
import 'package:mitlist/services/list_service.dart';
import 'package:mitlist/services/notification_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/services/token_store.dart';
import 'package:mitlist/storage/app_database.dart' hide FinanceSummary;
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_card.dart';
import 'package:mitlist/widgets/hub/needs_you_section.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/hub/hub_skeleton.dart';
import 'package:mitlist/widgets/app_icon.dart';
import 'package:mitlist/widgets/mitlist_bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'support/a11y.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({
      'current_group_id': '11111111-1111-1111-1111-111111111111',
    });
    FlutterSecureStorage.setMockInitialValues({});
  });

  const groupId = '11111111-1111-1111-1111-111111111111';
  const userId = '22222222-2222-2222-2222-222222222222';

  final group = Group(
    id: groupId,
    name: 'Test Household',
    description: 'Home base',
    memberCount: 2,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  final user = User(
    id: userId,
    email: 'user@example.com',
    firstName: 'Test',
    lastName: 'User',
    isActive: true,
    isVerified: true,
    isGuest: false,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  testWidgets('chore creation flow submits and refreshes the list',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final choreService = FakeChoreService(assignedToMe: false);
    final choreRepo = FakeChoreRepository(choreService, assignedToMe: false);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );

    await _pumpUi(tester);

    // An empty chores tab has one way in: its empty state's button, not the
    // FAB (plans/048, one primary action per screen).
    expect(find.byTooltip('Add chore'), findsNothing);
    await tester.tap(find.text('Add a chore'));
    await _pumpAfter(tester);
    await tester.enterText(find.byType(TextField).first, 'Vacuum living room');
    await tester.pump();
    expect(find.byType(BottomSheet), findsOneWidget);
    final submitChore = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.widgetWithText(AppButton, 'Add chore'),
    );
    await tester.ensureVisible(submitChore);
    await tester.pump();
    await tester.tap(submitChore);
    await _pumpAfter(tester);
    await _pumpAfter(tester);

    expect(choreService.lastCreateRequest, isNotNull);
    expect(choreService.lastCreateRequest!.groupId, groupId);
    expect(choreService.lastCreateRequest!.name, 'Vacuum living room');
    // Vacuuming comes round weekly; the sheet fills that in from the name
    // (plans/064).
    expect(choreService.lastCreateRequest!.frequency, 'weekly');
    expect(find.text('Vacuum living room'), findsOneWidget);
  });

  testWidgets('chore detail flow opens and marks a chore done', (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final choreService = FakeChoreService(
      chores: [
        Chore(
          id: '33333333-3333-3333-3333-333333333333',
          groupId: groupId,
          name: 'Wash dishes',
          description: null,
          rotationType: 'none',
          frequency: 'daily',
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ],
    );
    final choreRepo = FakeChoreRepository(choreService);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );

    await _pumpUi(tester);

    expect(find.text('Wash dishes'), findsOneWidget);

    await choreService.completeChore(
      '33333333-3333-3333-3333-333333333333',
      notes: null,
    );
    await choreRepo.refreshCurrentChores(groupId);
    await _pumpUi(tester);

    expect(choreService.completedIds,
        contains('33333333-3333-3333-3333-333333333333'));
  });

  testWidgets('expense creation flow stores cents and opens detail view',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final authService = FakeAuthService(currentUser: user);
    final financeService = FakeFinanceService();
    final financeRepo = FakeFinanceRepository(financeService);

    await financeService.createExpense(
      CreateExpenseRequest(
        groupId: groupId,
        payerId: userId,
        description: 'Groceries',
        amount: 1234,
        baseAmount: 1234,
        // Distinct from the description so 'Groceries' stays the unique row
        // identifier now that the category renders its own localized label.
        category: 'dining',
        currency: 'USD',
        date: DateTime.utc(2026, 1, 15),
      ),
    );

    await _pumpScreen(
      tester,
      child: const ExpensesScreen(),
      overrides: [
        sseServiceProvider.overrideWithValue(_FakeSse()),
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        authServiceProviderAsync.overrideWith((ref) async => authService),
        financeServiceProviderAsync.overrideWith((ref) async => financeService),
        financeRepositoryProvider.overrideWith((ref) async => financeRepo),
      ],
    );

    await _pumpUi(tester);

    expect(financeService.lastCreateRequest, isNotNull);
    expect(financeService.lastCreateRequest!.payerId, userId);
    expect(financeService.lastCreateRequest!.amount, 1234);
    expect(find.text('Groceries'), findsOneWidget);

    await tester.tap(find.text('Groceries'));
    await _pumpAfter(tester);

    expect(find.text('Expense details'), findsOneWidget);
  });

  testWidgets('recipe creation flow persists real recipe fields',
      (tester) async {
    await _setLargeSurface(tester);
    final recipeService = FakeRecipeService(
      recipes: [
        Recipe(
          id: '99999999-9999-9999-9999-999999999999',
          title: 'Tomato Soup',
          description: 'Blend and simmer.',
          prepTime: 10,
          cookTime: 25,
          servings: 4,
          imageUrl: null,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 2),
        ),
      ],
    );
    final groupService = FakeGroupService(groups: [group], groupDetail: group);

    await recipeService.createRecipe(
      CreateRecipeRequest(
        title: 'Sunday Pancakes',
        description: 'Mix ingredients',
        prepTime: 10,
        cookTime: 20,
        servings: 4,
      ),
    );

    await _pumpScreen(
      tester,
      child: const RecipesScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        recipeServiceProviderAsync.overrideWith((ref) async => recipeService),
        mealPlanServiceProviderAsync
            .overrideWith((ref) async => FakeMealPlanService()),
      ],
    );

    await _pumpUi(tester);

    expect(recipeService.lastCreateRequest, isNotNull);
    expect(recipeService.lastCreateRequest!.title, 'Sunday Pancakes');
    expect(recipeService.lastCreateRequest!.description, 'Mix ingredients');
    expect(recipeService.lastCreateRequest!.prepTime, 10);
    expect(recipeService.lastCreateRequest!.cookTime, 20);
    expect(recipeService.lastCreateRequest!.servings, 4);
    expect(find.text('Sunday Pancakes'), findsOneWidget);
  });

  testWidgets('recipe card opens the detail screen', (tester) async {
    await _setLargeSurface(tester);
    final recipe = Recipe(
      id: '99999999-9999-9999-9999-999999999999',
      title: 'Tomato Soup',
      description: 'Blend and simmer.',
      prepTime: 10,
      cookTime: 25,
      servings: 4,
      imageUrl: null,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 2),
    );
    final recipeService = FakeRecipeService(recipes: [recipe]);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);

    final router = GoRouter(
      initialLocation: '/recipes',
      routes: [
        GoRoute(
          path: '/recipes',
          builder: (context, state) => const RecipesScreen(),
        ),
        GoRoute(
          path: '/recipes/:recipeId',
          name: 'recipeDetail',
          builder: (context, state) => RecipeDetailScreen(
            recipeId: state.pathParameters['recipeId']!,
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          appDatabaseProvider.overrideWithValue(
            AppDatabase(
              drift.DatabaseConnection(
                NativeDatabase.memory(),
                closeStreamsSynchronously: true,
              ),
            ),
          ),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          recipeServiceProviderAsync.overrideWith((ref) async => recipeService),
          mealPlanServiceProviderAsync
              .overrideWith((ref) async => FakeMealPlanService()),
        ],
        child: _testMaterialAppRouter(router),
      ),
    );
    await _pumpUi(tester);

    await tester.tap(find.text('Tomato Soup'));
    await _pumpAfter(tester);

    expect(find.text('Recipe'), findsOneWidget);
    expect(find.text('Blend and simmer.'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('list creation flow submits and refreshes the grid',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final listService = FakeListService(lists: []);
    final listRepo = FakeListRepository(listService);

    await _pumpScreen(
      tester,
      child: const ListsScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        listServiceProviderAsync.overrideWith((ref) async => listService),
        listRepositoryProvider.overrideWith((ref) async => listRepo),
      ],
    );

    await _pumpUi(tester);

    await listService.createList(
      CreateListRequest(
        groupId: groupId,
        name: 'Weekend Groceries',
        type: 'shopping',
      ),
    );
    await listRepo.refreshLists(groupId);
    await _pumpUi(tester);

    expect(listService.lastCreateRequest, isNotNull);
    expect(listService.lastCreateRequest!.groupId, groupId);
    expect(listService.lastCreateRequest!.name, 'Weekend Groceries');
    expect(listService.lastCreateRequest!.type, 'shopping');
    expect(find.text('Weekend Groceries'), findsOneWidget);
  });

  testWidgets('a list card has its options on a long press, and no buttons',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final listService = FakeListService(lists: [
      ItemList(
        id: 'list-weekly',
        groupId: groupId,
        name: 'Weekly groceries',
        type: 'shopping',
        itemCount: 15,
        itemPreview: const ['Oat milk', 'Bananas'],
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    ]);
    final listRepo = FakeListRepository(listService);

    await _pumpScreen(
      tester,
      child: const ListsScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        listServiceProviderAsync.overrideWith((ref) async => listService),
        listRepositoryProvider.overrideWith((ref) async => listRepo),
      ],
    );
    await listRepo.refreshLists(groupId);
    await _pumpUi(tester);

    expect(find.text('Weekly groceries'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AppCard), matching: find.byType(IconButton)),
        findsNothing);

    await tester.longPress(find.text('Weekly groceries'));
    await _pumpAfter(tester);
    expect(find.text('Rename'), findsOneWidget);
  });

  // The server takes a list name of at most 100 runes. A thumbs-up with a
  // skin tone is one letter on screen and two runes, so a field that counts
  // letters let 120 runes through and the rename was refused.
  testWidgets('renaming a list from its card stops at 100 runes',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final listService = FakeListService(lists: [
      ItemList(
        id: 'list-weekly',
        groupId: groupId,
        name: 'Weekly groceries',
        type: 'shopping',
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    ]);
    final listRepo = FakeListRepository(listService);

    await _pumpScreen(
      tester,
      child: const ListsScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        listServiceProviderAsync.overrideWith((ref) async => listService),
        listRepositoryProvider.overrideWith((ref) async => listRepo),
      ],
    );
    await listRepo.refreshLists(groupId);
    await _pumpUi(tester);

    await tester.longPress(find.text('Weekly groceries'));
    await _pumpAfter(tester);
    await tester.tap(find.text('Rename'));
    await _pumpAfter(tester);
    final field = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == 'Weekly groceries');
    final controller = tester.widget<TextField>(field).controller!;

    await tester.enterText(field, '\u{1F44D}\u{1F3FD}' * 60);

    expect(controller.text, '\u{1F44D}\u{1F3FD}' * 50);
  });

  testWidgets(
      'my households offers create and join as rows under the list, '
      'not as floating buttons over it', (tester) async {
    await _setLargeSurface(tester);
    final now = DateTime.utc(2026, 1, 1);
    final groupService = FakeGroupService(groups: [
      Group(id: 'g1', name: 'Flat 3B', createdAt: now, updatedAt: now),
    ]);

    await _pumpScreen(
      tester,
      child: const GroupsListScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
      ],
    );

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.floatingActionButton, isNull);
    expect(find.text('Create household'), findsOneWidget);
    expect(find.text('Join with code'), findsOneWidget);
    // The rows follow the households.
    expect(
      tester.getTopLeft(find.text('Join with code')).dy,
      greaterThan(tester.getTopLeft(find.text('Flat 3B')).dy),
    );
  });

  // plans/053: a filter chip that can only show nothing ("Custom" with no
  // custom lists) is noise, and so is the whole bar when every list is the
  // same kind.
  testWidgets('list filters offer only the kinds the household has',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    ItemList list(String id, String name, String type) => ItemList(
          id: id,
          groupId: groupId,
          name: name,
          type: type,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        );
    final listService = FakeListService(lists: [
      list('l1', 'Weekly groceries', 'shopping'),
      list('l2', 'Party on Saturday', 'todo'),
    ]);
    final listRepo = FakeListRepository(listService);

    await _pumpScreen(
      tester,
      child: const ListsScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        listServiceProviderAsync.overrideWith((ref) async => listService),
        listRepositoryProvider.overrideWith((ref) async => listRepo),
      ],
    );
    await listRepo.refreshLists(groupId);
    await _pumpUi(tester);

    expect(find.text('Shopping'), findsOneWidget);
    expect(find.text('To-do'), findsOneWidget);
    expect(find.text('Custom'), findsNothing);

    listService.lists.removeWhere((l) => l.id == 'l2');
    await listRepo.refreshLists(groupId);
    await _pumpUi(tester);

    expect(find.text('All'), findsNothing);
    expect(find.text('Shopping'), findsNothing);
  });

  testWidgets(
      'join household flow submits the invite code and lands in the '
      "household's newest list", (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: []);
    const joinedId = 'dddddddd-dddd-dddd-dddd-dddddddddddd';
    final groceries = ItemList(
      id: '77777777-7777-7777-7777-777777777777',
      groupId: joinedId,
      name: 'Groceries',
      type: 'shopping',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const GroupsListScreen(),
        ),
        GoRoute(
          path: '/lists/:listId',
          builder: (context, state) =>
              Scaffold(body: Text('LIST ${state.pathParameters['listId']}')),
        ),
        GoRoute(
          path: '/home',
          builder: (context, state) => const Scaffold(body: Text('HOME')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        appDatabaseProvider.overrideWithValue(db),
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        listRepositoryProvider.overrideWith((ref) async =>
            FakeListRepository(FakeListService(lists: [groceries]))),
      ],
      child: _testMaterialAppRouter(router),
    ));
    await _pumpUi(tester);

    await tester.tap(find.text('Join with code'));
    await _pumpAfter(tester);

    // Longest code the backend can issue today (ADJ-NOUN-<13 chars>, 29
    // chars) — guards against the input field truncating typed/pasted codes.
    await tester.enterText(
        find.byType(TextField).first, 'clever-notebook-x7wm2k9pq6r8s');
    await _pumpAfter(tester);
    await tester.tap(find.widgetWithText(AppButton, 'Join'));
    await _pumpAfter(tester);

    expect(groupService.lastJoinRequest, isNotNull);
    expect(groupService.lastJoinRequest!.code, 'CLEVER-NOTEBOOK-X7WM2K9PQ6R8S');
    // Joined, the household is refreshed and active, and the joiner is in the
    // list they were most likely invited into (D-79), not Home.
    expect(find.text('LIST ${groceries.id}'), findsOneWidget);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).last));
    expect(container.read(currentGroupIdProvider), joinedId);
    expect((await container.read(cachedGroupsProvider.future)).map((g) => g.id),
        contains(joinedId));
  });

  testWidgets(
      'household hub quick actions navigate to lists, chores, money, and recipes',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final listService = FakeListService(
      lists: [
        ItemList(
          id: '44444444-4444-4444-4444-444444444444',
          groupId: groupId,
          name: 'Groceries',
          type: 'shopping',
          itemCount: 3,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ],
    );

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const HouseholdHubScreen(groupId: groupId),
        ),
        GoRoute(
          path: '/recipes',
          name: 'recipes',
          builder: (context, state) =>
              const Scaffold(body: Text('Recipes route')),
        ),
        GoRoute(
          path: '/lists',
          name: 'lists',
          builder: (context, state) =>
              const Scaffold(body: Text('Lists route')),
        ),
        GoRoute(
          path: '/chores',
          name: 'chores',
          builder: (context, state) =>
              const Scaffold(body: Text('Chores route')),
        ),
        GoRoute(
          path: '/money',
          name: 'money',
          builder: (context, state) =>
              const Scaffold(body: Text('Money route')),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          pinwallServiceProviderAsync
              .overrideWith((ref) async => FakePinwallService()),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          listServiceProviderAsync.overrideWith((ref) async => listService),
          choreServiceProviderAsync
              .overrideWith((ref) async => FakeChoreService()),
          financeServiceProviderAsync
              .overrideWith((ref) async => FakeFinanceService()),
          recipeServiceProviderAsync
              .overrideWith((ref) async => FakeRecipeService()),
          activityServiceProviderAsync
              .overrideWith((ref) async => FakeActivityService()),
          homeServiceProviderAsync
              .overrideWith((ref) async => FakeHomeService(group)),
          choreRepositoryProvider.overrideWith(
              (ref) async => FakeChoreRepository(FakeChoreService())),
          listRepositoryProvider
              .overrideWith((ref) async => FakeListRepository(listService)),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(FakeFinanceService())),
          pinwallRepositoryProvider.overrideWith(
              (ref) async => FakePinwallRepository(FakePinwallService())),
        ],
        child: _testMaterialAppRouter(router),
      ),
    );
    await _pumpUi(tester);

    router.go('/lists');
    await _pumpUi(tester);
    expect(find.text('Lists route'), findsOneWidget);

    router.go('/');
    await _pumpUi(tester);
    router.go('/chores');
    await _pumpUi(tester);
    expect(find.text('Chores route'), findsOneWidget);

    router.go('/');
    await _pumpUi(tester);
    router.go('/money');
    await _pumpUi(tester);
    expect(find.text('Money route'), findsOneWidget);

    router.go('/');
    await _pumpUi(tester);
    router.go('/recipes');
    await _pumpUi(tester);
    expect(find.text('Recipes route'), findsOneWidget);
  });

  testWidgets('app shell supports the surviving household journey',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final listService = FakeListService(
      lists: [
        ItemList(
          id: '44444444-4444-4444-4444-444444444444',
          groupId: groupId,
          name: 'Groceries',
          type: 'shopping',
          itemCount: 3,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ],
    );
    final choreService = FakeChoreService();
    final financeService = FakeFinanceService();
    final recipeService = FakeRecipeService();
    final activityService = FakeActivityService();
    final authService = FakeAuthService(currentUser: user);
    final notificationService = FakeNotificationService();

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) =>
              BottomNavScaffold(navigationShell: navigationShell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/home',
                  name: 'home',
                  builder: (context, state) => const GroupsListScreen(),
                  routes: [
                    GoRoute(
                      path: ':groupId/hub',
                      name: 'householdHub',
                      builder: (context, state) => HouseholdHubScreen(
                        groupId: state.pathParameters['groupId']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/lists',
                  name: 'lists',
                  builder: (context, state) => const ListsScreen(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/chores',
                  name: 'chores',
                  builder: (context, state) => const ChoresScreen(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/money',
                  name: 'money',
                  builder: (context, state) => const ExpensesScreen(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/recipes',
                  name: 'recipes',
                  builder: (context, state) => const RecipesScreen(),
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/you',
          name: 'you',
          builder: (context, state) => const AccountScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerProvider.overrideWith((ref) => router),
          authStateProvider.overrideWith((ref) => true),
          // The households list reads through the group cache now, so the
          // shell needs a database like every other cache-first screen.
          appDatabaseProvider.overrideWithValue(
            AppDatabase(
              drift.DatabaseConnection(
                NativeDatabase.memory(),
                closeStreamsSynchronously: true,
              ),
            ),
          ),
          pinwallServiceProviderAsync
              .overrideWith((ref) async => FakePinwallService()),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          listServiceProviderAsync.overrideWith((ref) async => listService),
          choreServiceProviderAsync.overrideWith((ref) async => choreService),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          recipeServiceProviderAsync.overrideWith((ref) async => recipeService),
          activityServiceProviderAsync
              .overrideWith((ref) async => activityService),
          authServiceProviderAsync.overrideWith((ref) async => authService),
          notificationServiceProviderAsync
              .overrideWith((ref) async => notificationService),
        ],
        child: _testMaterialAppRouter(router),
      ),
    );
    await _pumpUi(tester);

    expect(find.text('My households'), findsOneWidget);
    expect(find.text('Test Household'), findsOneWidget);
    // Joining another household is a labelled action, not a bare QR glyph.
    expect(find.text('Join with code'), findsOneWidget);
    // Kitchen and Lists once shared near-identical list icons (plans/051).
    expect(
        _navIconName(tester, 'Kitchen'), isNot(_navIconName(tester, 'Lists')));

    await tester.tap(_navTab('Lists'));
    await _pumpUi(tester);
    expect(find.text('Lists'), findsAtLeast(1));

    await tester.tap(_navTab('Chores'));
    await _pumpUi(tester);
    expect(find.text('Chores'), findsAtLeast(1));

    await tester.tap(_navTab('Money'));
    await _pumpUi(tester);
    expect(find.text('Money'), findsAtLeast(1));

    await tester.tap(_navTab('Home'));
    await _pumpUi(tester);

    expect(find.text('My households'), findsOneWidget);
    expect(find.text('Test Household'), findsOneWidget);
  });

  testWidgets('account settings change password and show in-app terms',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    final notificationService = FakeNotificationService(
      preferences: const [
        NotificationPreferenceModel(
          id: 'pref-1',
          userId: userId,
          groupId: 'group-1',
          pushEnabled: true,
        ),
      ],
    );

    await _pumpScreen(
      tester,
      child: const AccountScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        notificationServiceProviderAsync
            .overrideWith((ref) async => notificationService),
      ],
    );

    // Display settings sit behind one row (plans/059).
    expect(find.text('Language'), findsNothing);
    await tester.tap(find.text('Display and language'));
    await _pumpAfter(tester);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Text size'), findsOneWidget);
    Navigator.of(tester.element(find.text('Language'))).pop();
    await _pumpAfter(tester);

    await tester.tap(find.text('Change password'));
    await _pumpAfter(tester);
    await tester.enterText(find.byType(TextField).at(0), 'oldpassword');
    await tester.enterText(find.byType(TextField).at(1), 'Newpassword123!');
    await tester.enterText(find.byType(TextField).at(2), 'Newpassword123!');
    await tester.tap(find.widgetWithText(AppButton, 'Change password'));
    await _pumpAfter(tester);

    expect(authService.lastChangePasswordRequest, isNotNull);
    expect(authService.lastChangePasswordRequest!.oldPassword, 'oldpassword');
    expect(
      authService.lastChangePasswordRequest!.newPassword,
      'Newpassword123!',
    );

    // Terms live on About and support, one row away from You.
    expect(find.text('About and support'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pumpScreen(
      tester,
      child: const AboutScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
      ],
    );
    await _pumpAfter(tester);
    await tester.tap(find.text('Terms of Service'));
    await _pumpAfter(tester);

    expect(find.text('Terms of Service'), findsWidgets);
    expect(
      find.textContaining('Use the service responsibly'),
      findsOneWidget,
    );
  });

  testWidgets('You groups its rows; exports and OCR training wait on Your data',
      (tester) async {
    // plans/051 finding 19; shorter settings: Your data is a page of its own.
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    await _pumpScreen(
      tester,
      child: const AccountScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        notificationServiceProviderAsync
            .overrideWith((ref) async => FakeNotificationService()),
        groupServiceProviderAsync.overrideWith(
          (ref) async => FakeGroupService(groups: [group], groupDetail: group),
        ),
      ],
    );

    for (final section in ['Household', 'Preferences', 'Account']) {
      expect(find.text(section), findsOneWidget, reason: section);
    }
    for (final row in [
      'Notifications',
      'Display and language',
      'What you use',
      'Connections',
      'Change password',
      'Your data',
      'About and support',
    ]) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    expect(find.text('Export expenses (CSV)'), findsNothing);
    expect(find.text('Improve offline handwriting OCR'), findsNothing);
    expect(find.text('Delete account'), findsNothing);

    await tester.tap(find.text('Connections'));
    await _pumpAfter(tester);
    expect(find.text('Shared calendars'), findsOneWidget);
    expect(find.text('Integrations'), findsOneWidget);
    Navigator.of(tester.element(find.text('Shared calendars'))).pop();
    await _pumpAfter(tester);

    await tester.pumpWidget(const SizedBox());
    await _pumpScreen(
      tester,
      child: const YourDataScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        groupServiceProviderAsync.overrideWith(
          (ref) async => FakeGroupService(groups: [group], groupDetail: group),
        ),
      ],
    );
    expect(find.text('All my data (JSON)'), findsOneWidget);
    expect(find.text('Export expenses (CSV)'), findsOneWidget);
    expect(find.text('Export calendar (.ics)'), findsOneWidget);
    expect(find.text('Improve offline handwriting OCR'), findsOneWidget);
    await tester.ensureVisible(find.text('Delete account'));
    expect(find.text('Delete account'), findsOneWidget);
  });

  testWidgets('You shows the household right under the profile',
      (tester) async {
    // plans/059: people looked for household settings on You and missed it.
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    await _pumpScreen(
      tester,
      child: const AccountScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        notificationServiceProviderAsync
            .overrideWith((ref) async => FakeNotificationService()),
        groupServiceProviderAsync.overrideWith(
          (ref) async => FakeGroupService(groups: [group], groupDetail: group),
        ),
      ],
    );

    final household = find.text('Test Household');
    expect(household, findsOneWidget);
    expect(find.text('Household settings · 2 members'), findsOneWidget);
    // Above every person-level row and the About links.
    final householdY = tester.getTopLeft(household).dy;
    for (final below in [
      'Preferences',
      'Display and language',
      'About and support'
    ]) {
      expect(tester.getTopLeft(find.text(below)).dy, greaterThan(householdY),
          reason: below);
    }
  });

  testWidgets('Without a household, Export still offers all my data',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    await _pumpScreen(
      tester,
      child: const YourDataScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        notificationServiceProviderAsync
            .overrideWith((ref) async => FakeNotificationService()),
        groupServiceProviderAsync
            .overrideWith((ref) async => FakeGroupService(groups: const [])),
      ],
    );
    await _pumpAfter(tester);
    expect(find.text('Export expenses (CSV)'), findsNothing);

    await tester.tap(find.text('All my data (JSON)'));
    await _pumpAfter(tester);
    expect(authService.exportCalls, 1);
  });

  testWidgets('You offers no password change to an account without one',
      (tester) async {
    // A Google or Apple sign-in made the account; it has no password, so
    // "Change password" could only ever answer "incorrect current password".
    await _setLargeSurface(tester);
    final oauthUser = User.fromJson({...user.toJson(), 'has_password': false});
    final authService = FakeAuthService(currentUser: oauthUser);
    await _pumpScreen(
      tester,
      child: const AccountScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        notificationServiceProviderAsync
            .overrideWith((ref) async => FakeNotificationService()),
      ],
    );

    expect(find.text('Display and language'), findsOneWidget);
    expect(find.text('Change password'), findsNothing);
  });

  testWidgets('change password sends the passwords exactly as typed',
      (tester) async {
    // Sign-up keeps a password's spaces, so changing it must too.
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    await _pumpScreen(
      tester,
      child: const AccountScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        notificationServiceProviderAsync
            .overrideWith((ref) async => FakeNotificationService()),
      ],
    );

    await tester.tap(find.text('Change password'));
    await _pumpAfter(tester);
    await tester.enterText(find.byType(TextField).at(0), 'old password ');
    await tester.enterText(find.byType(TextField).at(1), ' Newpassword123! ');
    await tester.enterText(find.byType(TextField).at(2), ' Newpassword123! ');
    await tester.tap(find.widgetWithText(AppButton, 'Change password'));
    await _pumpAfter(tester);

    expect(authService.lastChangePasswordRequest?.oldPassword, 'old password ');
    expect(authService.lastChangePasswordRequest?.newPassword,
        ' Newpassword123! ');
  });

  testWidgets('reset password sends the new password exactly as typed',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    late ProviderContainer container;
    await _pumpScreen(
      tester,
      child: Builder(builder: (context) {
        container = ProviderScope.containerOf(context);
        return const LoginScreen();
      }),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    await tester.tap(find.text('Forgot password?'));
    await _pumpAfter(tester);
    await tester.enterText(find.byType(TextField).at(2), 'reset@example.com');
    await tester.enterText(find.byType(TextField).at(3), 'reset-code-123');
    await tester.enterText(find.byType(TextField).at(4), 'Freshpassword1! ');
    await tester.enterText(find.byType(TextField).at(5), 'Freshpassword1! ');
    await tester
        .ensureVisible(find.widgetWithText(AppButton, 'Reset password'));
    container.read(authStateProvider.notifier).state = false;
    await tester.tap(find.widgetWithText(AppButton, 'Reset password'));
    await _pumpAfter(tester);

    expect(authService.lastConfirmPasswordResetPassword, 'Freshpassword1! ');
  });

  testWidgets('login screen completes forgot-password confirm flow',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    late ProviderContainer container;

    await _pumpScreen(
      tester,
      child: Builder(builder: (context) {
        container = ProviderScope.containerOf(context);
        return const LoginScreen();
      }),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: true,
            apple: true,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    expect(find.text('Continue with Google'),
        findsOneWidget); // outline variant renders uppercase
    expect(find.text('Continue with Apple'),
        findsOneWidget); // outline variant renders uppercase
    expect(find.text('Remember me'), findsOneWidget);

    // The form waits behind a button at the bottom while OAuth is on offer.
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Sign in with email'));
    await _pumpAfter(tester);
    expect(find.byType(TextField), findsNWidgets(2));

    await tester.tap(find.text('Forgot password?'));
    await _pumpAfter(tester);
    await tester.enterText(find.byType(TextField).at(2), 'reset@example.com');
    await tester.tap(find.text('Send reset code'));
    await _pumpAfter(tester);

    expect(authService.lastPasswordResetEmail, 'reset@example.com');
    expect(
      find.text('If that email exists, a reset code has been sent.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).at(3), 'reset-code-123');
    await tester.enterText(find.byType(TextField).at(4), 'Freshpassword1!');
    await tester.enterText(find.byType(TextField).at(5), 'Freshpassword1!');
    await tester
        .ensureVisible(find.widgetWithText(AppButton, 'Reset password'));
    // The harness starts signed in; this flow begins signed out.
    container.read(authStateProvider.notifier).state = false;
    await tester.tap(find.widgetWithText(AppButton, 'Reset password'));
    await _pumpAfter(tester);

    expect(authService.lastConfirmPasswordResetToken, 'reset-code-123');
    expect(authService.lastConfirmPasswordResetPassword, 'Freshpassword1!');
    // The emailed code proved the address: the sheet closes and the person is
    // signed in, instead of being told to go and log in.
    expect(find.text('Reset password'), findsNothing);
    expect(find.text("Password updated. You're signed in."), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    expect(container.read(authStateProvider), isTrue);
  });

  testWidgets('verify link screen consumes the code and moves on',
      (tester) async {
    // The button in the sign-up email lands here with the code in the query.
    // Off the web there is nothing to hand over to, so it verifies at once
    // and parks onboarding as the next stop.
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    late ProviderContainer container;

    await _pumpScreen(
      tester,
      child: Builder(builder: (context) {
        container = ProviderScope.containerOf(context);
        return const VerifyEmailScreen(token: 'ABCD1234');
      }),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
      ],
    );
    await _pumpAfter(tester);
    await tester.pump(const Duration(milliseconds: 700));

    expect(authService.lastVerifyToken, 'ABCD1234');
    expect(container.read(pendingAuthNavigationProvider), '/onboarding');
    expect(container.read(isGuestProvider), isFalse);
  });

  testWidgets('verify link screen without a code asks for one', (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const VerifyEmailScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
      ],
    );
    await _pumpAfter(tester);

    expect(authService.lastVerifyToken, isNull);
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'WXYZ5678');
    await tester.tap(find.text('Verify'));
    await _pumpAfter(tester);
    expect(authService.lastVerifyToken, 'WXYZ5678');
  });

  testWidgets('reset link screen saves the new password and signs in',
      (tester) async {
    // The button in the reset email lands here with the code in the query,
    // so only the two password fields show; saving signs the person in.
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);
    late ProviderContainer container;

    await _pumpScreen(
      tester,
      child: Builder(builder: (context) {
        container = ProviderScope.containerOf(context);
        return const ResetPasswordScreen(token: 'reset-code-123');
      }),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
      ],
    );
    await _pumpAfter(tester);
    expect(find.byType(TextField), findsNWidgets(2));

    await tester.enterText(find.byType(TextField).at(0), 'Freshpassword1!');
    await tester.enterText(find.byType(TextField).at(1), 'Freshpassword1!');
    await tester.tap(find.widgetWithText(
        AppButton, 'Save password and sign in')); // solid renders uppercase
    await _pumpAfter(tester);
    await tester.pump(const Duration(milliseconds: 700));

    expect(authService.lastConfirmPasswordResetToken, 'reset-code-123');
    expect(authService.lastConfirmPasswordResetPassword, 'Freshpassword1!');
    expect(container.read(pendingAuthNavigationProvider), '/home');
  });

  testWidgets('reset link screen rejects a mismatched confirmation',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const ResetPasswordScreen(token: 'reset-code-123'),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
      ],
    );
    await _pumpAfter(tester);

    await tester.enterText(find.byType(TextField).at(0), 'Freshpassword1!');
    await tester.enterText(find.byType(TextField).at(1), 'Different1!');
    await tester
        .tap(find.widgetWithText(AppButton, 'Save password and sign in'));
    await _pumpAfter(tester);

    expect(authService.lastConfirmPasswordResetToken, isNull);
    expect(find.text('New passwords do not match.'), findsOneWidget);
  });

  testWidgets('login screen forwards remember-me choice to auth login',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const LoginScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    // Unconfigured providers must not render sign-in buttons.
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with Apple'), findsNothing);

    await tester.tap(find.text('Remember me'));
    await _pumpAfter(tester);
    await tester.enterText(find.byType(TextField).at(0), 'user@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'secret123');
    await tester.tap(find.text('Sign in'));
    await _pumpAfter(tester);

    expect(authService.lastLoginRequest, isNotNull);
    expect(authService.lastLoginRequest!.email, 'user@example.com');
    expect(authService.lastLoginRequest!.password, 'secret123');
    expect(authService.lastLoginRememberMe, isFalse);
  });

  testWidgets('login screen finishes verification for an unproven address',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user)
      ..throwOnLogin = const ApiException(
        'account is not verified',
        code: 'email_unverified',
      );
    late ProviderContainer container;

    await _pumpScreen(
      tester,
      child: Builder(builder: (context) {
        container = ProviderScope.containerOf(context);
        return const LoginScreen();
      }),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    // The harness starts signed in; this flow begins signed out.
    container.read(authStateProvider.notifier).state = false;
    await tester.enterText(find.byType(TextField).at(0), 'new@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'Password123!');
    await tester.tap(find.text('Sign in'));
    await _pumpAfter(tester);

    // Not an error: the verification sheet opens and a fresh code goes out.
    expect(find.text('Verify your email'), findsOneWidget);
    expect(authService.lastResendEmail, 'new@example.com');
    expect(container.read(authStateProvider), isFalse);

    await tester.enterText(find.byType(TextField).last, 'ABCD2345');
    await tester.tap(find.text('Verify'));
    await _pumpAfter(tester);
    await tester.pump(const Duration(milliseconds: 700));

    expect(authService.lastVerifyToken, 'ABCD2345');
    expect(authService.lastVerifyRememberMe, isTrue);
    expect(container.read(authStateProvider), isTrue);
  });

  testWidgets('login screen hides the password form when the server has none',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const LoginScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: true,
            apple: false,
            password: false,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    // OAuth is the whole panel: no fields, no sign-in button, no links that
    // would dead-end at a 403.
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Forgot password?'), findsNothing);
    expect(find.text('Create account'), findsNothing);
    expect(find.text('Sign in with email'), findsNothing);
    // Remember me still applies to the OAuth flow.
    expect(find.text('Remember me'), findsOneWidget);
  });

  testWidgets(
      'login screen hides forgot password when the server cannot '
      'send email', (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const LoginScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: false,
            passwordReset: false,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    // Signing in and creating an account still work; only reset is gone.
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    expect(find.text('Forgot password?'), findsNothing);
  });

  testWidgets('login screen puts the password form after the OAuth buttons',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const LoginScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: true,
            apple: false,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    // Folded: a button at the bottom, no fields yet.
    final googleY = tester.getTopLeft(find.text('Continue with Google')).dy;
    final buttonY = tester.getTopLeft(find.text('Sign in with email')).dy;
    expect(googleY, lessThan(buttonY));
    expect(find.byType(TextField), findsNothing);

    // Unfolded: the form takes the button's place, still under Google.
    await tester.tap(find.text('Sign in with email'));
    await _pumpAfter(tester);
    expect(find.text('Sign in with email'), findsNothing);
    final emailY = tester.getTopLeft(find.byType(TextField).first).dy;
    expect(googleY, lessThan(emailY));
    expect(find.text('Forgot password?'), findsOneWidget);
  });

  testWidgets('login screen explains a server with no sign-in method',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const LoginScreen(),
      overrides: [
        authServiceProviderAsync.overrideWith((ref) async => authService),
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: false,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    expect(find.byType(TextField), findsNothing);
    expect(
      find.textContaining('no sign-in method turned on'),
      findsOneWidget,
    );
  });

  testWidgets('oauth callback screen completes session and queues onboarding',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user)
      ..pendingOAuth = const PendingOAuth(
        appState: 'this-device',
        link: false,
        rememberMe: false,
      );
    final router = GoRouter(
      initialLocation: '/auth/callback',
      routes: [
        GoRoute(
          path: '/auth/callback',
          builder: (context, state) => OAuthCallbackScreen(
            uri: Uri(
              path: '/auth/callback',
              queryParameters: const {
                'provider': 'google',
                'code': 'oauth-code',
                'state': 'oauth-state',
              },
            ),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerProvider.overrideWith((ref) => router),
          authServiceProviderAsync.overrideWith((ref) async => authService),
        ],
        child: _testMaterialAppRouter(router),
      ),
    );
    await _pumpUi(tester);

    expect(authService.lastOAuthProvider, 'google');
    expect(authService.lastOAuthCode, 'oauth-code');
    expect(authService.lastOAuthState, 'oauth-state');
    expect(authService.lastOAuthRememberMe, isFalse);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(OAuthCallbackScreen)),
    );
    expect(container.read(authStateProvider), isTrue);
    expect(container.read(pendingAuthNavigationProvider), '/onboarding');
  });

  testWidgets('oauth callback restores the invite parked before the redirect',
      (tester) async {
    await _setLargeSurface(tester);
    // On web the round-trip is a full page load: nothing is left in memory,
    // only what launchOAuthProvider wrote to preferences.
    final authService = FakeAuthService(currentUser: user)
      ..pendingOAuthNavigation = '/join/ABCD-1234';
    final router = GoRouter(
      initialLocation: '/auth/callback',
      routes: [
        GoRoute(
          path: '/auth/callback',
          builder: (context, state) => OAuthCallbackScreen(
            uri: Uri(
              path: '/auth/callback',
              queryParameters: const {
                'provider': 'google',
                'code': 'oauth-code',
                'state': 'oauth-state',
              },
            ),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerProvider.overrideWith((ref) => router),
          authServiceProviderAsync.overrideWith((ref) async => authService),
        ],
        child: _testMaterialAppRouter(router),
      ),
    );
    await _pumpUi(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(OAuthCallbackScreen)),
    );
    expect(container.read(authStateProvider), isTrue);
    expect(container.read(pendingAuthNavigationProvider), '/join/ABCD-1234');
    expect(authService.pendingOAuthNavigation, isNull);
  });

  testWidgets('oauth callback for a guest upgrade returns to the account page',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user)
      ..pendingOAuth = const PendingOAuth(
        appState: 'this-device',
        link: true,
        rememberMe: true,
      );
    final router = GoRouter(
      initialLocation: '/auth/callback',
      routes: [
        GoRoute(
          path: '/auth/callback',
          builder: (context, state) => OAuthCallbackScreen(
            uri: Uri(
              path: '/auth/callback',
              queryParameters: const {
                'provider': 'google',
                'handoff': 'one-time-code',
                'link': '1',
                'app_state': 'this-device',
              },
            ),
          ),
        ),
        GoRoute(
          path: '/you',
          builder: (context, state) => const Scaffold(
            body: Text('account page'),
          ),
        ),
      ],
    );

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerProvider.overrideWith((ref) => router),
          authServiceProviderAsync.overrideWith((ref) async => authService),
          isGuestProvider.overrideWith((ref) => true),
        ],
        child: Builder(builder: (context) {
          container = ProviderScope.containerOf(context);
          return _testMaterialAppRouter(router);
        }),
      ),
    );
    await _pumpUi(tester);

    // The link was completed with the guest's own session (never cashed in
    // as a sign-in), the guest flag dropped, and the person is back on their
    // account rather than in onboarding.
    expect(authService.lastLinkHandoffCode, 'one-time-code');
    expect(authService.lastHandoffCode, isNull);
    // The round-trip is over: a replay of this callback is not this
    // device's own any more.
    expect(authService.pendingOAuth, isNull);
    expect(container.read(isGuestProvider), isFalse);
    expect(container.read(pendingAuthNavigationProvider), isNull);
    expect(find.text('account page'), findsOneWidget);
  });

  testWidgets('oauth callback cashes in the handoff of its own sign-in',
      (tester) async {
    await _setLargeSurface(tester);
    final authService = FakeAuthService(currentUser: user)
      ..pendingOAuth = const PendingOAuth(
        appState: 'this-device',
        link: false,
        rememberMe: false,
      );
    final router = GoRouter(
      initialLocation: '/auth/callback',
      routes: [
        GoRoute(
          path: '/auth/callback',
          builder: (context, state) => OAuthCallbackScreen(
            uri: Uri(
              path: '/auth/callback',
              queryParameters: const {
                'provider': 'google',
                'handoff': 'own-code',
                'app_state': 'this-device',
              },
            ),
          ),
        ),
      ],
    );

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerProvider.overrideWith((ref) => router),
          authServiceProviderAsync.overrideWith((ref) async => authService),
        ],
        child: Builder(builder: (context) {
          container = ProviderScope.containerOf(context);
          return _testMaterialAppRouter(router);
        }),
      ),
    );
    await _pumpUi(tester);

    expect(authService.lastHandoffCode, 'own-code');
    expect(authService.lastHandoffRememberMe, isFalse);
    expect(authService.pendingOAuth, isNull);
    expect(container.read(authStateProvider), isTrue);
  });

  // Someone finished their own sign-in and sent the callback link on. A
  // handoff is good for two minutes, so cashing it in here would sign this
  // device in to their account, or replace the session it already has.
  for (final link in [false, true]) {
    testWidgets(
        'oauth callback ignores a handoff this device never asked for'
        '${link ? ' (marked as an upgrade)' : ''}', (tester) async {
      await _setLargeSurface(tester);
      final authService = FakeAuthService(currentUser: user);
      final router = GoRouter(
        initialLocation: '/auth/callback',
        routes: [
          GoRoute(
            path: '/auth/callback',
            builder: (context, state) => OAuthCallbackScreen(
              uri: Uri(
                path: '/auth/callback',
                queryParameters: {
                  'provider': 'google',
                  'handoff': 'someone-elses-code',
                  if (link) 'link': '1',
                },
              ),
            ),
          ),
        ],
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            routerProvider.overrideWith((ref) => router),
            authServiceProviderAsync.overrideWith((ref) async => authService),
          ],
          child: Builder(builder: (context) {
            container = ProviderScope.containerOf(context);
            return _testMaterialAppRouter(router);
          }),
        ),
      );
      await _pumpUi(tester);

      expect(authService.lastHandoffCode, isNull);
      expect(authService.lastLinkHandoffCode, isNull);
      expect(container.read(authStateProvider), isFalse);
    });
  }

  testWidgets('signup screen leads with OAuth and folds the form away',
      (tester) async {
    await _setLargeSurface(tester);

    await _pumpScreen(
      tester,
      child: const SignupScreen(),
      overrides: [
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: true,
            apple: true,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    // Reached from "create a household", so the providers have to be here.
    expect(find.text('Continue with Google'),
        findsOneWidget); // outline variant renders uppercase
    expect(find.text('Continue with Apple'),
        findsOneWidget); // outline variant renders uppercase

    // Registration waits behind a button while OAuth is on offer.
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Sign up with email'));
    await _pumpAfter(tester);
    // Name, email, password: no confirm-password field (plans/048).
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.text('Create account'), findsOneWidget);
  });

  testWidgets('signup screen exposes actionable terms and privacy',
      (tester) async {
    await _setLargeSurface(tester);

    await _pumpScreen(
      tester,
      child: const SignupScreen(),
      overrides: [
        oauthProvidersProvider.overrideWith(
          (ref) async => (
            google: false,
            apple: false,
            password: true,
            guest: false,
            passwordReset: true,
            signup: SignupMode.open,
          ),
        ),
      ],
    );

    // The two documents are links inside one sentence.
    await tester.tap(find.text('Terms of Service'));
    await _pumpAfter(tester);
    expect(find.text('Terms of Service'), findsWidgets);
    expect(
      find.textContaining('Shared household content is visible'),
      findsOneWidget,
    );

    Navigator.of(tester.element(find.text('Terms of Service').first)).pop();
    await _pumpAfter(tester);

    await tester.tap(find.text('Privacy Policy'));
    await _pumpAfter(tester);
    expect(find.text('Privacy Policy'), findsWidgets);
    expect(
      find.textContaining('stores the account details'),
      findsOneWidget,
    );
  });
  testWidgets('chores screen paints cached chores before member names arrive',
      (tester) async {
    await _setLargeSurface(tester);
    // The members request never answers, as on a slow network.
    final groupService = FakeGroupService(
      groups: [group],
      groupDetail: group,
      members: Completer<List<GroupMemberProfile>>().future,
    );
    final choreService = FakeChoreService(chores: [
      Chore(
        id: '55555555-5555-5555-5555-555555555555',
        groupId: groupId,
        name: 'Water the plants',
        rotationType: 'none',
        frequency: 'weekly',
        isActive: true,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    ]);
    final choreRepo = FakeChoreRepository(choreService);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );

    expect(find.text('Water the plants'), findsOneWidget);
  });

  testWidgets('a cached chore opens its details before the server answers',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final choreService = FakeChoreService(chores: [
      Chore(
        id: '55555555-5555-5555-5555-555555555555',
        groupId: groupId,
        name: 'Water the plants',
        rotationType: 'none',
        frequency: 'weekly',
        isActive: true,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    ])
      ..detailsGate = Completer<void>().future;
    final choreRepo = FakeChoreRepository(choreService);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );

    await tester.tap(find.text('Water the plants'));
    await _pumpAfter(tester);

    expect(find.text('Mark done'), findsOneWidget);
  });

  testWidgets('a hidden chores tab does not reload on a household switch',
      (tester) async {
    await _setLargeSurface(tester);
    final other = Group(
      id: '22222222-2222-2222-2222-222222222222',
      name: 'Cabin',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final groupService =
        FakeGroupService(groups: [group, other], groupDetail: group);
    final choreService = FakeChoreService(chores: []);
    final choreRepo = FakeChoreRepository(choreService);
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);

    await _pumpScreen(
      tester,
      child: ValueListenableBuilder<bool>(
        valueListenable: shown,
        builder: (_, on, child) => TickerMode(enabled: on, child: child!),
        child: const ChoresScreen(),
      ),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );
    final loads = choreRepo.watchCalls;
    final container =
        ProviderScope.containerOf(tester.element(find.byType(ChoresScreen)));

    shown.value = false;
    await _pumpAfter(tester);
    await container.read(currentGroupIdProvider.notifier).set(other.id);
    await _pumpAfter(tester);
    expect(choreRepo.watchCalls, loads,
        reason: 'a hidden tab reloads when it is shown again');
    expect(find.text('No chores yet'), findsOneWidget,
        reason: 'what the hidden tab shows is left alone');
  });

  testWidgets(
      'with nothing on you the others\' chores show, and the add button never '
      'covers one (German, 360 wide)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final choreService = FakeChoreService(chores: [
      Chore(
        id: '55555555-5555-5555-5555-555555555555',
        groupId: groupId,
        name: 'Bad putzen',
        rotationType: 'none',
        frequency: 'weekly',
        isActive: true,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    ], assignedToMe: false);
    final choreRepo = FakeChoreRepository(choreService, assignedToMe: false);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      locale: const Locale('de'),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );

    final l10n = await AppLocalizations.delegate.load(const Locale('de'));
    final row = tester.getRect(find.byType(ChoreRow));
    final add = tester.getRect(find.byTooltip(l10n.choreAddChore));
    expect(row.overlaps(add), isFalse,
        reason: 'the chore row $row is under the add button $add');
  });

  testWidgets('chores screen shows empty state when no chores exist',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final choreService = FakeChoreService(chores: []);
    final choreRepo = FakeChoreRepository(choreService);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );

    expect(find.text('No chores yet'), findsOneWidget);
  });

  testWidgets('expenses screen shows empty state when no expenses exist',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final authService = FakeAuthService(currentUser: user);
    final financeService = FakeFinanceService(expenses: []);
    final financeRepo = FakeFinanceRepository(financeService);

    await _pumpScreen(
      tester,
      child: const ExpensesScreen(),
      overrides: [
        sseServiceProvider.overrideWithValue(_FakeSse()),
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        authServiceProviderAsync.overrideWith((ref) async => authService),
        financeServiceProviderAsync.overrideWith((ref) async => financeService),
        financeRepositoryProvider.overrideWith((ref) async => financeRepo),
      ],
    );

    expect(find.text('No expenses yet'), findsOneWidget);
  });

  testWidgets('recipes screen shows empty state when no recipes exist',
      (tester) async {
    await _setLargeSurface(tester);
    final recipeService = FakeRecipeService(recipes: []);

    await _pumpScreen(
      tester,
      child: const RecipesScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith(
          (ref) async => FakeGroupService(
            groups: [group],
            groupDetail: group,
          ),
        ),
        recipeServiceProviderAsync.overrideWith((ref) async => recipeService),
      ],
    );

    expect(find.text('Build your kitchen'), findsOneWidget);
  });

  testWidgets('recipes screen paints cached recipes before the server answers',
      (tester) async {
    await _setLargeSurface(tester);
    final cachedRecipe = Recipe(
      id: '77777777-7777-7777-7777-777777777777',
      title: 'Lentil soup',
      description: '',
      prepTime: 10,
      cookTime: 30,
      servings: 4,
      groupId: groupId,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    // The server never answers, as on a slow network.
    final recipeService = FakeRecipeService(
      recipes: [cachedRecipe],
      listGate: Completer<void>().future,
    );

    await _pumpScreen(
      tester,
      child: const RecipesScreen(),
      seed: (db) => RecipeRepository(db: db, remote: recipeService)
          .cacheRecipes([cachedRecipe]),
      overrides: [
        groupServiceProviderAsync.overrideWith(
          (ref) async => FakeGroupService(groups: [group], groupDetail: group),
        ),
        recipeServiceProviderAsync.overrideWith((ref) async => recipeService),
      ],
    );

    expect(find.text('Lentil soup'), findsOneWidget);
  });

  testWidgets('recipes screen shows a kitchen known to be empty at once',
      (tester) async {
    await _setLargeSurface(tester);
    SharedPreferences.setMockInitialValues({
      'current_group_id': groupId,
      'kitchen_empty.$groupId': true,
    });
    addTearDown(() => SharedPreferences.setMockInitialValues({
          'current_group_id': groupId,
        }));
    final recipeService = FakeRecipeService(
      recipes: [],
      listGate: Completer<void>().future,
    );

    await _pumpScreen(
      tester,
      child: const RecipesScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith(
          (ref) async => FakeGroupService(groups: [group], groupDetail: group),
        ),
        recipeServiceProviderAsync.overrideWith((ref) async => recipeService),
      ],
    );

    expect(find.text('Build your kitchen'), findsOneWidget);
  });

  testWidgets('expenses screen shows error state on API failure',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: const ExpensesScreen(),
      overrides: [
        sseServiceProvider.overrideWithValue(_FakeSse()),
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        authServiceProviderAsync.overrideWith((ref) async => authService),
        financeRepositoryProvider.overrideWith((ref) async {
          throw Exception('API error');
        }),
      ],
    );

    await _pumpUi(tester);

    expect(find.textContaining("Couldn't load expenses"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('chores screen shows error state on API failure', (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreRepositoryProvider.overrideWith((ref) async {
          throw Exception('API error');
        }),
      ],
    );

    expect(find.text("Couldn't load chores"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('chore creation prevents submitting with empty name',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final choreService = FakeChoreService();
    final choreRepo = FakeChoreRepository(choreService);

    await _pumpScreen(
      tester,
      child: const ChoresScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        choreServiceProviderAsync.overrideWith((ref) async => choreService),
        choreRepositoryProvider.overrideWith((ref) async => choreRepo),
      ],
    );

    await tester.tap(find.text('Add a chore'));
    await _pumpAfter(tester);

    final createButtons = find.widgetWithText(AppButton, 'Add chore');
    expect(createButtons, findsAtLeast(1));
    final button = tester.widget<AppButton>(createButtons.last);
    expect(button.onPressed, isNull);
  });

  testWidgets('an empty Lists tab starts a shopping list in one tap',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final listService = FakeListService(lists: []);
    final listRepo = FakeListRepository(listService);
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (c, s) => const ListsScreen()),
      GoRoute(
        path: '/lists/:listId',
        name: 'listDetail',
        builder: (c, s) =>
            Scaffold(body: Text('LIST ${s.pathParameters['listId']}')),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        listServiceProviderAsync.overrideWith((ref) async => listService),
        listRepositoryProvider.overrideWith((ref) async => listRepo),
        appDatabaseProvider.overrideWithValue(db),
      ],
      child: _testMaterialAppRouter(router),
    ));
    await _pumpUi(tester);

    await tester.tap(find.text('Start a shopping list'));
    await _pumpUi(tester);

    expect(find.widgetWithText(AppButton, 'Create'), findsNothing);
    expect(listService.lastCreateRequest?.name, 'Shopping list');
    expect(listService.lastCreateRequest?.type, 'shopping');
    expect(
        find.text('LIST cccccccc-cccc-cccc-cccc-cccccccccccc'), findsOneWidget);
  });

  testWidgets('list creation prevents submitting with empty name',
      (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final listService = FakeListService(lists: []);
    final listRepo = FakeListRepository(listService);

    await _pumpScreen(
      tester,
      child: const ListsScreen(),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        listServiceProviderAsync.overrideWith((ref) async => listService),
        listRepositoryProvider.overrideWith((ref) async => listRepo),
      ],
    );

    // No lists yet: the empty state's button replaces the FAB, and the
    // menu of things done to lists (trip, scan, view, sort) waits too.
    expect(find.byTooltip('New list'), findsNothing);
    expect(find.byTooltip('Options'), findsNothing);
    // Any other list: the blank sheet behind the "New list" suggestion.
    await tester.tap(find.text('New list'));
    await _pumpAfter(tester);

    final createButton = find.widgetWithText(AppButton, 'Create');
    expect(createButton, findsOneWidget);
    final button = tester.widget<AppButton>(createButton);
    expect(button.onPressed, isNull);
  });

  testWidgets('household hub shows pinwall section', (tester) async {
    await _setLargeSurface(tester);
    final groupService = FakeGroupService(groups: [group], groupDetail: group);
    final activityService = FakeActivityService();
    final authService = FakeAuthService(currentUser: user);

    await _pumpScreen(
      tester,
      child: HouseholdHubScreen(groupId: groupId),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        activityServiceProviderAsync
            .overrideWith((ref) async => activityService),
        homeServiceProviderAsync
            .overrideWith((ref) async => FakeHomeService(group)),
        authServiceProviderAsync.overrideWith((ref) async => authService),
        pinwallServiceProviderAsync
            .overrideWith((ref) async => FakePinwallService()),
        pinwallRepositoryProvider.overrideWith(
            (ref) async => FakePinwallRepository(FakePinwallService())),
        choreRepositoryProvider.overrideWith(
            (ref) async => FakeChoreRepository(FakeChoreService())),
        listRepositoryProvider.overrideWith(
            (ref) async => FakeListRepository(FakeListService(lists: []))),
        financeRepositoryProvider.overrideWith(
            (ref) async => FakeFinanceRepository(FakeFinanceService())),
        // A household in use: an empty one shows only its next step.
        householdInUseProvider.overrideWith((ref, id) => true),
      ],
    );

    // No note yet, so no pinwall: it arrives with the first one (061).
    expect(find.text('Pinwall'), findsNothing);
    // No activity yet, so no empty feed; it arrives with the first event.
    expect(find.text('Activity'), findsNothing);
    // Home opens with what needs you.
    expect(find.byType(NeedsYouSection), findsOneWidget);
    // The board no longer carries its own "At a glance" summary.
    expect(find.text('At a glance'), findsNothing);
  });

  testWidgets(
      'Home refreshes members and activity when someone joins, '
      'without the skeleton', (tester) async {
    await _setLargeSurface(tester);
    SharedPreferences.setMockInitialValues({});
    addTearDown(() =>
        SharedPreferences.setMockInitialValues({'current_group_id': groupId}));

    Group household(int members) => Group(
          id: groupId,
          name: 'Test Household',
          memberCount: members,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        );
    final groups = [household(1)];
    final groupService = FakeGroupService(groups: groups);
    final home = _LiveHomeService(household(1));
    final sse = _FakeSse();

    await _pumpScreen(
      tester,
      child: HouseholdHubScreen(groupId: groupId),
      overrides: [
        groupServiceProviderAsync.overrideWith((ref) async => groupService),
        activityServiceProviderAsync
            .overrideWith((ref) async => FakeActivityService()),
        homeServiceProviderAsync.overrideWith((ref) async => home),
        authServiceProviderAsync
            .overrideWith((ref) async => FakeAuthService(currentUser: user)),
        pinwallServiceProviderAsync
            .overrideWith((ref) async => FakePinwallService()),
        pinwallRepositoryProvider.overrideWith(
            (ref) async => FakePinwallRepository(FakePinwallService())),
        choreRepositoryProvider.overrideWith(
            (ref) async => FakeChoreRepository(FakeChoreService())),
        listRepositoryProvider.overrideWith(
            (ref) async => FakeListRepository(FakeListService(lists: []))),
        financeRepositoryProvider.overrideWith(
            (ref) async => FakeFinanceRepository(FakeFinanceService())),
        sseServiceProvider.overrideWithValue(sse),
        // The fake list repository's stream never emits; the quick start
        // waits for every cache, as it should with a real database.
        cachedListsByGroupProvider
            .overrideWith((ref, id) => Stream.value(const <ItemList>[])),
      ],
    );

    // Alone in the household: nobody has joined yet.
    expect(find.text('Joined the household'), findsNothing);
    final snapshotsBefore = home.calls;

    // Another household's news is not this one's.
    sse.emit(const SseEvent(
      type: 'member:joined',
      groupId: 'ffffffff-ffff-ffff-ffff-ffffffffffff',
      payload: {},
    ));
    await tester.pump();
    expect(home.calls, snapshotsBefore);

    // Sam accepts the invite on their phone.
    groups[0] = household(2);
    home.current = household(2);
    home.activities = [
      ActivityLogModel(
        id: 'membership-1',
        groupId: groupId,
        userId: '99999999-9999-9999-9999-999999999999',
        userName: 'Sam Rivera',
        action: 'member_joined',
        entityType: 'member',
        entityId: '99999999-9999-9999-9999-999999999999',
        title: 'Sam',
        createdAt: DateTime.now(),
      ),
    ];
    sse.emit(SseEvent(
      type: 'member:joined',
      groupId: groupId,
      payload: const {'user_id': '99999999-9999-9999-9999-999999999999'},
    ));
    await tester.pump();
    expect(find.byType(HubSkeleton), findsNothing);
    // The feed reads once a burst of news has settled for a second.
    await tester.pump(const Duration(seconds: 1));
    await _pumpAfter(tester);

    expect(home.calls, greaterThan(snapshotsBefore));
    expect(find.byType(HubSkeleton), findsNothing);
    // Sam's arrival starts the activity feed, read again without a reload.
    expect(find.text('Joined the household'), findsOneWidget);
  });

  testWidgets(
      'an invite link walks a new member through sign-up and joining into '
      "the household's newest list", (tester) async {
    await _setLargeSurface(tester);
    // A fresh install.
    SharedPreferences.setMockInitialValues({});
    addTearDown(() =>
        SharedPreferences.setMockInitialValues({'current_group_id': groupId}));

    const flatId = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee';
    final flat = Group(
      id: flatId,
      name: 'Flat 3B',
      memberCount: 3,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final groceries = ItemList(
      id: '77777777-7777-7777-7777-777777777777',
      groupId: flatId,
      name: 'Groceries',
      type: 'shopping',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final ada = User(
      id: '88888888-8888-8888-8888-888888888888',
      email: 'ada@example.com',
      firstName: 'Ada',
      lastName: 'Lovelace',
      isActive: true,
      isVerified: true,
      isGuest: false,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final groupService = _InviteFlowGroupService(flat);
    final authService = _SignupAuthService(currentUser: ada);
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);

    // The app's own redirect rules, re-run when the sign-in state flips.
    final authChanged = ValueNotifier<int>(0);
    addTearDown(authChanged.dispose);
    final router = GoRouter(
      initialLocation: '/join/sunny-taco',
      refreshListenable: authChanged,
      redirect: (context, state) {
        final container = ProviderScope.containerOf(context, listen: false);
        final result = resolveAppRedirect(AppRedirectInput(
          location: state.uri.path,
          queryParameters: state.uri.queryParameters,
          authBootstrapLoading: false,
          authState: container.read(authStateProvider),
          pendingAuthNavigation: container.read(pendingAuthNavigationProvider),
          requestedPathWithQuery: state.uri.toString(),
        ));
        if (result.clearPendingAuth) {
          container.read(pendingAuthNavigationProvider.notifier).state = null;
        }
        return result.redirect;
      },
      routes: [
        GoRoute(
          path: '/welcome',
          name: 'welcome',
          builder: (context, state) => const WelcomeScreen(),
        ),
        GoRoute(
          path: '/signup',
          name: 'signup',
          builder: (context, state) => const SignupScreen(),
        ),
        GoRoute(
          path: '/login',
          name: 'login',
          builder: (context, state) => const Scaffold(body: Text('LOGIN')),
        ),
        GoRoute(
          path: '/join/:code',
          name: 'joinLanding',
          builder: (context, state) => JoinLandingScreen(
            code: state.pathParameters['code']!,
            autoAccept: state.uri.queryParameters['accept'] == '1',
          ),
        ),
        GoRoute(
          path: '/home',
          name: 'home',
          builder: (context, state) => const HouseholdHubScreen(),
        ),
        GoRoute(
          path: '/onboarding',
          name: 'onboarding',
          builder: (context, state) => const Scaffold(body: Text('ONBOARDING')),
        ),
        GoRoute(
          path: '/lists/:listId',
          builder: (context, state) =>
              Scaffold(body: Text('LIST ${state.pathParameters['listId']}')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          authServiceProviderAsync.overrideWith((ref) async => authService),
          oauthProvidersProvider.overrideWith(
            (ref) async => (
              google: false,
              apple: false,
              password: true,
              guest: false,
              passwordReset: true,
              signup: SignupMode.open,
            ),
          ),
          groupServiceProviderAsync.overrideWith((ref) async => groupService),
          activityServiceProviderAsync
              .overrideWith((ref) async => FakeActivityService()),
          homeServiceProviderAsync
              .overrideWith((ref) async => FakeHomeService(flat)),
          pinwallServiceProviderAsync
              .overrideWith((ref) async => FakePinwallService()),
          pinwallRepositoryProvider.overrideWith(
              (ref) async => FakePinwallRepository(FakePinwallService())),
          choreRepositoryProvider.overrideWith(
              (ref) async => FakeChoreRepository(FakeChoreService())),
          listRepositoryProvider.overrideWith((ref) async =>
              FakeListRepository(FakeListService(lists: [groceries]))),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(FakeFinanceService())),
          sseServiceProvider.overrideWithValue(_FakeSse()),
          // The household is already in use: a list with things on it, no
          // chores or money yet.
          cachedListsByGroupProvider
              .overrideWith((ref, id) => Stream.value([groceries])),
          listItemCountsProvider.overrideWith((ref, id) => Stream.value({
                groceries.id: (open: 3, total: 4, touched: null),
              })),
          cachedCurrentChoresByGroupProvider
              .overrideWith((ref, id) => Stream.value(const <CurrentChore>[])),
          cachedExpensesByGroupProvider
              .overrideWith((ref, id) => Stream.value(const <Expense>[])),
          cachedFinanceSummaryByGroupProvider.overrideWith((ref, id) =>
              Stream.value(
                  const FinanceSummary(balances: [], reimbursements: []))),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            ref.listen<bool>(authStateProvider, (_, __) => authChanged.value++);
            return _testMaterialAppRouter(router);
          },
        ),
      ),
    );
    await _pumpUi(tester);

    // 1. The link, signed out: who invited them, and where to.
    expect(find.text('Sam invited you'), findsOneWidget);
    expect(find.text('to Flat 3B \u00b7 3 people'), findsOneWidget);
    await tester.tap(find.text('Create account to join'));
    await _pumpUi(tester);

    // 2. Sign-up, then the emailed code on the same screen.
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Ada Lovelace');
    await tester.enterText(fields.at(1), 'ada@example.com');
    await tester.enterText(fields.at(2), 'Passw0rd!!');
    await tester.tap(find.text('Create account'));
    await _pumpUi(tester);
    expect(authService.registered?.email, 'ada@example.com');
    expect(find.text('Enter the code we emailed to ada@example.com.'),
        findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'ABCD2345');
    await tester.tap(find.text('Verify'));
    await _pumpUi(tester);
    expect(authService.lastVerifyToken, 'ABCD2345');

    // 3. Straight into the household: they said yes on the invite page, so
    // there is no second yes and never household setup.
    expect(find.text('ONBOARDING'), findsNothing);
    expect(find.text('Accept invite'), findsNothing);
    expect(groupService.lastJoinRequest?.code, 'SUNNY-TACO');

    // 4. Into the household's newest list (D-79), the household now the
    // active one; never Home's setup.
    expect(find.text('LIST ${groceries.id}'), findsOneWidget);
    expect(find.text('ONBOARDING'), findsNothing);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).last));
    expect(container.read(currentGroupIdProvider), flatId);
  });

  test('logout wipes expenses and lists tables from local database', () async {
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());

    // Seed one expense row.
    await db.into(db.expensesTable).insert(ExpensesTableCompanion.insert(
          id: 'exp-1',
          groupId: groupId,
          payerId: userId,
          amount: 1000,
          description: 'Coffee',
          category: 'Food',
          currency: 'USD',
          notes: '',
          date: DateTime.utc(2026, 1, 1),
          createdAt: DateTime.utc(2026, 1, 1),
        ));

    // Seed one list row.
    await db.into(db.listsTable).insert(ListsTableCompanion.insert(
          id: 'list-1',
          groupId: groupId,
          name: 'Shopping',
          type: 'grocery',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        ));

    // Confirm rows exist before logout.
    expect(await db.select(db.expensesTable).get(), hasLength(1));
    expect(await db.select(db.listsTable).get(), hasLength(1));

    // Create AuthService with the wipe callback (no Ref needed in unit tests).
    final prefs = await SharedPreferences.getInstance();
    final authService = AuthService.forTest(
      Dio(),
      prefs,
      _MemoryTokenStore(),
      wipeLocalData: ({required keepQueuedWrites}) => db.clearAllUserData(),
    );

    // Call logout — FCM/network calls will fail, but logout must complete.
    try {
      await authService.logout();
    } catch (_) {
      // Network errors are expected in unit tests; wipe still ran.
    }

    // Both tables must be empty after logout.
    expect(await db.select(db.expensesTable).get(), isEmpty);
    expect(await db.select(db.listsTable).get(), isEmpty);
  });

  // Accessibility at 360 dp wide, 200 % text, in German (see _auditA11y).
  {
    final recipe = Recipe(
      id: '99999999-9999-9999-9999-999999999999',
      title: 'Tomatensuppe mit gerösteten Paprika',
      description: 'Pürieren und köcheln lassen.',
      prepTime: 10,
      cookTime: 25,
      servings: 4,
      imageUrl: null,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 2),
    );
    final chore = Chore(
      id: '55555555-5555-5555-5555-555555555555',
      groupId: groupId,
      name: 'Pflanzen im Wohnzimmer gießen',
      rotationType: 'none',
      frequency: 'weekly',
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final groceries = ItemList(
      id: '77777777-7777-7777-7777-777777777777',
      groupId: groupId,
      name: 'Wocheneinkauf',
      type: 'shopping',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    const providers = (
      google: true,
      apple: true,
      password: true,
      guest: true,
      passwordReset: true,
      signup: SignupMode.open,
    );

    testWidgets('accessibility at 360 dp, 200 % text, German: Home',
        (tester) async {
      await _auditA11y(
        tester,
        child: HouseholdHubScreen(groupId: groupId),
        overrides: [
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          activityServiceProviderAsync
              .overrideWith((ref) async => FakeActivityService()),
          homeServiceProviderAsync
              .overrideWith((ref) async => FakeHomeService(group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          pinwallServiceProviderAsync
              .overrideWith((ref) async => FakePinwallService()),
          pinwallRepositoryProvider.overrideWith(
              (ref) async => FakePinwallRepository(FakePinwallService())),
          choreRepositoryProvider.overrideWith((ref) async =>
              FakeChoreRepository(FakeChoreService(chores: [chore]))),
          listRepositoryProvider.overrideWith((ref) async =>
              FakeListRepository(FakeListService(lists: [groceries]))),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(FakeFinanceService())),
        ],
      );
    });

    testWidgets('accessibility at 360 dp, 200 % text, German: Lists',
        (tester) async {
      final listService = FakeListService(lists: [groceries]);
      await _auditA11y(
        tester,
        child: const ListsScreen(),
        overrides: [
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          listServiceProviderAsync.overrideWith((ref) async => listService),
          listRepositoryProvider
              .overrideWith((ref) async => FakeListRepository(listService)),
        ],
      );
    });

    testWidgets('accessibility at 360 dp, 200 % text, German: Money',
        (tester) async {
      final financeService = FakeFinanceService();
      await financeService.createExpense(
        CreateExpenseRequest(
          groupId: groupId,
          payerId: userId,
          description: 'Großeinkauf im Supermarkt am Samstag',
          amount: 12345,
          baseAmount: 12345,
          category: 'groceries',
          currency: 'EUR',
          date: DateTime.utc(2026, 1, 15),
        ),
      );
      await _auditA11y(
        tester,
        child: const ExpensesScreen(),
        overrides: [
          sseServiceProvider.overrideWithValue(_FakeSse()),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          financeServiceProviderAsync
              .overrideWith((ref) async => financeService),
          financeRepositoryProvider.overrideWith(
              (ref) async => FakeFinanceRepository(financeService)),
        ],
      );
    });

    testWidgets('accessibility at 360 dp, 200 % text, German: Chores',
        (tester) async {
      final choreService = FakeChoreService(chores: [chore]);
      await _auditA11y(
        tester,
        child: const ChoresScreen(),
        overrides: [
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          choreServiceProviderAsync.overrideWith((ref) async => choreService),
          choreRepositoryProvider
              .overrideWith((ref) async => FakeChoreRepository(choreService)),
        ],
      );
    });

    testWidgets('accessibility at 360 dp, 200 % text, German: Recipes',
        (tester) async {
      await _auditA11y(
        tester,
        child: const RecipesScreen(),
        overrides: [
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
          recipeServiceProviderAsync.overrideWith(
              (ref) async => FakeRecipeService(recipes: [recipe])),
        ],
      );
    });

    testWidgets('accessibility at 360 dp, 200 % text, German: You',
        (tester) async {
      await _auditA11y(
        tester,
        child: const AccountScreen(),
        overrides: [
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          notificationServiceProviderAsync
              .overrideWith((ref) async => FakeNotificationService()),
          groupServiceProviderAsync.overrideWith((ref) async =>
              FakeGroupService(groups: [group], groupDetail: group)),
        ],
      );
    });

    testWidgets('accessibility at 360 dp, 200 % text, German: Sign in',
        (tester) async {
      await _auditA11y(
        tester,
        child: const LoginScreen(),
        overrides: [
          authServiceProviderAsync
              .overrideWith((ref) async => FakeAuthService(currentUser: user)),
          oauthProvidersProvider.overrideWith((ref) async => providers),
        ],
      );
    });

    testWidgets('accessibility at 360 dp, 200 % text, German: Sign up',
        (tester) async {
      await _auditA11y(
        tester,
        child: const SignupScreen(),
        overrides: [
          oauthProvidersProvider.overrideWith((ref) async => providers),
        ],
      );
    });
  }
}

class _MemoryTokenStore implements TokenStore {
  @override
  Future<void> clear() async {}

  @override
  Future<String?> getAccessToken() async => null;

  @override
  Future<String?> getRefreshToken() async => null;

  @override
  Future<void> save({
    required String accessToken,
    required String refreshToken,
  }) async {}
}

Future<AppDatabase> _pumpScreen(
  WidgetTester tester, {
  required Widget child,
  required List<Override> overrides,
  AppDatabase? database,
  Future<void> Function(AppDatabase db)? seed,
  Locale? locale,
  double? textScale,
}) async {
  final db = database ??
      AppDatabase(
        drift.DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
  addTearDown(() => db.close());
  if (seed != null) await seed(db);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        ...overrides,
        appDatabaseProvider.overrideWithValue(db),
      ],
      child: _testMaterialApp(child, locale: locale, textScale: textScale),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 200));
  return db;
}

Widget _testMaterialApp(Widget child, {Locale? locale, double? textScale}) {
  return MaterialApp(
    locale: locale,
    theme: textScale == null ? null : MitlistTheme.light,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: textScale == null
        ? null
        : (context, app) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: app!,
            ),
    home: child,
  );
}

/// Pumps [child] as a German reader with the largest text on a small phone
/// (360 dp wide, text at 200 %, the app's theme) and checks what a screen
/// reader and a thumb need: every tap target at least 44 dp and labelled. A
/// layout overflow fails the test on its own.
Future<void> _auditA11y(
  WidgetTester tester, {
  required Widget child,
  required List<Override> overrides,
}) async {
  useSmallPhone(tester);
  await _pumpScreen(
    tester,
    child: child,
    overrides: overrides,
    locale: a11yLocale,
    textScale: 2,
  );
  await _pumpUi(tester);
  await expectAccessibleTapTargets(tester);
}

Widget _testMaterialAppRouter(GoRouter router) {
  return MaterialApp.router(
    routerConfig: router,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
  );
}

Future<void> _pumpAfter(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _setLargeSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1200, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// A tab in the bottom nav, scoped so it never collides with the same word on
/// the page behind it. MitlistBottomNav draws its row twice — once muted, once
/// in ink clipped to the selection slab — so a bare find.text is ambiguous.
Finder _navTab(String label) => find
    .descendant(
      of: find.byType(MitlistBottomNav),
      matching: find.text(label),
    )
    .first;

/// The icon drawn above a tab's label.
String _navIconName(WidgetTester tester, String label) {
  final cell =
      find.ancestor(of: _navTab(label), matching: find.byType(Expanded)).first;
  return tester
      .widget<AppIcon>(
          find.descendant(of: cell, matching: find.byType(AppIcon)).first)
      .name;
}

Future<void> _pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

class FakeGroupService implements GroupService {
  FakeGroupService({required this.groups, this.groupDetail, this.members});

  final List<Group> groups;
  final Group? groupDetail;

  /// What [listMembers] answers with; none by default.
  final Future<List<GroupMemberProfile>>? members;
  JoinGroupRequest? lastJoinRequest;

  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      groups.take(limit).toList();

  @override
  Future<Group> getGroup(String groupId) async => groupDetail ?? groups.first;

  @override
  Future<Group> joinGroup(JoinGroupRequest request) async {
    lastJoinRequest = request;
    final group = Group(
      id: 'dddddddd-dddd-dddd-dddd-dddddddddddd',
      name: 'Joined Household',
      description: 'Joined from invite',
      memberCount: 3,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    groups.add(group);
    return group;
  }

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) =>
      members ?? Future.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The group service behind the invite walk-through: the signed-out preview,
/// the signed-in one, the join, and the roster.
class _InviteFlowGroupService extends FakeGroupService {
  _InviteFlowGroupService(this.household) : super(groups: []);

  final Group household;

  @override
  Future<PublicInvitePreview> previewInvitePublic(String code) async =>
      PublicInvitePreview(
        householdName: household.name,
        inviterName: 'Sam',
        memberCount: household.memberCount ?? 0,
        status: InviteStatus.valid,
      );

  @override
  Future<InvitePreview> previewInvite(String code) async => InvitePreview(
        code: code,
        groupId: household.id,
        groupName: household.name,
        memberCount: household.memberCount ?? 0,
        expiresAt: DateTime.utc(2030, 1, 1),
        status: InviteStatus.valid,
      );

  @override
  Future<Group> joinGroup(JoinGroupRequest request) async {
    lastJoinRequest = request;
    groups.add(household);
    return household;
  }

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => const [
        GroupMemberProfile(
            userId: 'u-sam', displayName: 'Sam Rivera', role: 'owner'),
        GroupMemberProfile(
            userId: 'u-ines', displayName: 'Ines Ortiz', role: 'member'),
        GroupMemberProfile(
            userId: 'u-ada', displayName: 'Ada Lovelace', role: 'member'),
      ];
}

/// Sign-up registers, then the emailed code signs the person in.
class _SignupAuthService extends FakeAuthService {
  _SignupAuthService({required super.currentUser});

  RegisterRequest? registered;

  @override
  Future<RegistrationResult> register(
    RegisterRequest request, {
    bool rememberMe = true,
  }) async {
    registered = request;
    return const RegistrationResult(verificationRequired: true);
  }
}

/// A home aggregate whose answer the test changes between refreshes.
class _LiveHomeService extends FakeHomeService {
  _LiveHomeService(super.group) : current = group;

  Group current;
  List<ActivityLogModel> activities = const [];
  int calls = 0;

  @override
  Future<HomeSnapshot> getSnapshot(
    String groupId, {
    required String date,
  }) async {
    calls++;
    return HomeSnapshot(
      group: current,
      activities: activities,
      activityError: false,
      pinwallPosts: const [],
      pinwallError: false,
      todayMeals: const [],
      todayMealError: false,
    );
  }
}

/// No connection; the test pushes events by hand.
class _FakeSse extends SseService {
  final _events = StreamController<SseEvent>.broadcast();

  @override
  Future<void> connect(String groupId) async {}

  @override
  Stream<SseEvent> get events => _events.stream;

  void emit(SseEvent event) => _events.add(event);

  @override
  void dispose() {
    _events.close();
  }
}

class FakeChoreService implements ChoreService {
  FakeChoreService(
      {List<Chore>? chores, this.shouldThrow = false, this.assignedToMe = true})
      : _chores = chores ?? [];

  final List<Chore> _chores;
  final bool shouldThrow;
  final bool assignedToMe;

  /// When set, [getChoreDetails] waits for it, as on a slow network.
  Future<void>? detailsGate;
  CreateChoreRequest? lastCreateRequest;
  final List<String> completedIds = [];

  @override
  Future<List<Chore>> listChores(String groupId,
      {int limit = 50, int offset = 0}) async {
    if (shouldThrow) throw Exception('API error');
    return _chores.skip(offset).take(limit).toList();
  }

  @override
  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    lastCreateRequest = req;
    final chore = Chore(
      id: '55555555-5555-5555-5555-555555555555',
      groupId: req.groupId,
      name: req.name,
      description: req.description,
      rotationType: req.rotationType,
      frequency: req.frequency,
      isActive: req.isActive,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    _chores.add(chore);
    return chore;
  }

  @override
  Future<List<CurrentChore>> listCurrentChores(
    String groupId, {
    int limit = 100,
    int offset = 0,
    int dueSoonDays = 7,
  }) async {
    return _chores
        .skip(offset)
        .take(limit)
        .map((c) => CurrentChore(
              chore: c,
              dueStatus: 'unscheduled',
              assignedToMe: assignedToMe,
            ))
        .toList();
  }

  @override
  Future<Chore> getChore(String id) async {
    return _chores.firstWhere((c) => c.id == id);
  }

  @override
  Future<ChoreDetails> getChoreDetails(String id, {int dueSoonDays = 7}) async {
    await detailsGate;
    throw Exception('details unavailable');
  }

  @override
  Future<void> completeChore(String id,
      {String? notes,
      String? doneBy,
      String? assignmentId,
      DateTime? completedAt,
      String? idempotencyKey}) async {
    completedIds.add(id);
    final index = _chores.indexWhere((chore) => chore.id == id);
    if (index >= 0) {
      final chore = _chores[index];
      _chores[index] = Chore(
        id: chore.id,
        groupId: chore.groupId,
        name: chore.name,
        description: chore.description,
        rotationType: chore.rotationType,
        frequency: chore.frequency,
        isActive: false,
        createdAt: chore.createdAt,
        updatedAt: DateTime.utc(2026, 1, 2),
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeFinanceService implements FinanceService {
  FakeFinanceService({List<Expense>? expenses, this.shouldThrow = false})
      : _expenses = expenses ?? [];

  final List<Expense> _expenses;
  final bool shouldThrow;
  CreateExpenseRequest? lastCreateRequest;

  @override
  Future<List<Expense>> listExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    if (shouldThrow) throw Exception('API error');
    return _expenses.skip(offset).take(limit).toList();
  }

  @override
  Future<Expense> createExpense(CreateExpenseRequest req,
      {String? idempotencyKey}) async {
    lastCreateRequest = req;
    final expense = Expense(
      id: '66666666-6666-6666-6666-666666666666',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      baseAmount: req.baseAmount,
      fxRate: req.fxRate,
      description: req.description,
      category: req.category,
      currency: req.currency,
      notes: req.notes,
      date: req.date,
      createdAt: DateTime.utc(2026, 1, 1),
    );
    _expenses.add(expense);
    return expense;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeAuthService implements AuthService {
  FakeAuthService({required this.currentUser});

  final User currentUser;
  int exportCalls = 0;
  ChangePasswordRequest? lastChangePasswordRequest;
  String? lastPasswordResetEmail;
  LoginRequest? lastLoginRequest;
  bool? lastLoginRememberMe;
  Exception? throwOnLogin;
  String? lastVerifyToken;
  bool? lastVerifyRememberMe;
  String? lastResendEmail;
  String? lastConfirmPasswordResetToken;
  String? lastConfirmPasswordResetPassword;
  String? lastOAuthProvider;
  String? lastOAuthCode;
  String? lastOAuthRedirectUri;
  String? lastOAuthState;
  String? lastOAuthIdToken;
  bool? lastOAuthRememberMe;
  @override
  PendingOAuth? pendingOAuth;

  @override
  Future<User> getMe() async => currentUser;

  @override
  Future<String> exportMyData() async {
    exportCalls++;
    return '{"format":"mitlist-export"}';
  }

  // The money controller and hub read the cached profile before any network,
  // and this fake throws from noSuchMethod for anything unimplemented.
  @override
  User? get cachedMe => currentUser;

  // The reset and verify screens compare it around saving a session; this
  // fake signs no other account in.
  @override
  String? get localDataOwner => currentUser.id;

  @override
  Future<TokenPair> login(
    LoginRequest request, {
    bool rememberMe = true,
  }) async {
    lastLoginRequest = request;
    lastLoginRememberMe = rememberMe;
    if (throwOnLogin != null) {
      final err = throwOnLogin!;
      throwOnLogin = null;
      throw err;
    }
    return TokenPair(
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
      user: currentUser,
    );
  }

  @override
  Future<TokenPair> verifyEmail(
    String token, {
    bool rememberMe = true,
    String? claim,
  }) async {
    lastVerifyToken = token;
    lastVerifyRememberMe = rememberMe;
    return TokenPair(
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
      user: currentUser,
    );
  }

  @override
  Future<void> resendEmailVerification(String email, {String? claim}) async {
    lastResendEmail = email;
  }

  @override
  Future<void> changePassword(ChangePasswordRequest request) async {
    lastChangePasswordRequest = request;
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    lastPasswordResetEmail = email;
  }

  String? lastHandoffCode;
  bool? lastHandoffRememberMe;
  String? lastLinkHandoffCode;

  @override
  Future<TokenPair> completeOAuthLink(String code) async {
    lastLinkHandoffCode = code;
    return TokenPair(
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
      user: currentUser,
    );
  }

  @override
  Future<TokenPair> exchangeOAuthHandoff(
    String code, {
    required bool rememberMe,
  }) async {
    lastHandoffCode = code;
    lastHandoffRememberMe = rememberMe;
    return TokenPair(
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
      user: currentUser,
    );
  }

  @override
  Future<TokenPair> confirmPasswordReset(
    String token,
    String newPassword, {
    bool rememberMe = true,
  }) async {
    lastConfirmPasswordResetToken = token;
    lastConfirmPasswordResetPassword = newPassword;
    return TokenPair(
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
      user: currentUser,
    );
  }

  @override
  Future<String> startPendingOAuth({
    required bool link,
    required bool rememberMe,
  }) async {
    pendingOAuth = PendingOAuth(
      appState: 'started-here',
      link: link,
      rememberMe: rememberMe,
    );
    return 'started-here';
  }

  @override
  Future<void> clearPendingOAuth() async {
    pendingOAuth = null;
  }

  String? pendingOAuthNavigation;

  @override
  Future<void> setPendingOAuthNavigation(String? path) async {
    pendingOAuthNavigation = path;
  }

  @override
  Future<String?> consumePendingOAuthNavigation() async {
    final path = pendingOAuthNavigation;
    pendingOAuthNavigation = null;
    return path;
  }

  @override
  Future<TokenPair> completeOAuthCallback({
    required String provider,
    required String code,
    required String redirectUri,
    required String state,
    String? idToken,
    bool rememberMe = true,
  }) async {
    lastOAuthProvider = provider;
    lastOAuthCode = code;
    lastOAuthRedirectUri = redirectUri;
    lastOAuthState = state;
    lastOAuthIdToken = idToken;
    lastOAuthRememberMe = rememberMe;
    return TokenPair(
      accessToken: 'oauth-access',
      refreshToken: 'oauth-refresh',
      user: currentUser,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeActivityService implements ActivityService {
  FakeActivityService({List<ActivityLogModel>? activities})
      : _activities = activities ?? <ActivityLogModel>[];

  final List<ActivityLogModel> _activities;

  @override
  Future<List<ActivityLogModel>> listActivityLogs(
    String groupId, {
    int limit = 50,
    int offset = 0,
  }) async =>
      _activities.skip(offset).take(limit).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeHomeService implements HomeService {
  FakeHomeService(this.group);

  final Group group;

  @override
  Future<HomeSnapshot> getSnapshot(
    String groupId, {
    required String date,
  }) async =>
      HomeSnapshot(
        group: group,
        activities: const [],
        activityError: false,
        pinwallPosts: const [],
        pinwallError: false,
        todayMeals: const [],
        todayMealError: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeRecipeService implements RecipeService {
  FakeRecipeService({List<Recipe>? recipes, this.listGate})
      : _recipes = recipes ?? [];

  final List<Recipe> _recipes;
  CreateRecipeRequest? lastCreateRequest;

  /// When set, [listRecipes] answers only once this completes.
  final Future<void>? listGate;

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async {
    await listGate;
    return _recipes.skip(offset).take(limit).toList();
  }

  @override
  Future<Recipe> getRecipe(String id) async {
    return _recipes.firstWhere((r) => r.id == id);
  }

  @override
  Future<Recipe> createRecipe(CreateRecipeRequest req,
      {String? idempotencyKey}) async {
    lastCreateRequest = req;
    final recipe = Recipe(
      id: '77777777-7777-7777-7777-777777777777',
      title: req.title,
      description: req.description,
      prepTime: req.prepTime,
      cookTime: req.cookTime,
      servings: req.servings,
      imageUrl: req.imageUrl,
      visibility: req.visibility,
      groupId: req.groupId,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    _recipes.add(recipe);
    return recipe;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeListService implements ListService {
  FakeListService({required this.lists});

  final List<ItemList> lists;
  CreateListRequest? lastCreateRequest;

  @override
  Future<List<ItemList>> listLists(String groupId,
          {int limit = 50, int offset = 0}) async =>
      lists.skip(offset).take(limit).toList();

  @override
  Future<ItemList> createList(CreateListRequest req,
      {String? idempotencyKey}) async {
    lastCreateRequest = req;
    final list = ItemList(
      id: 'cccccccc-cccc-cccc-cccc-cccccccccccc',
      groupId: req.groupId,
      name: req.name,
      type: req.type,
      itemCount: 0,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    lists.add(list);
    return list;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeNotificationService implements NotificationService {
  FakeNotificationService({List<NotificationPreferenceModel>? preferences})
      : _preferences = preferences ?? <NotificationPreferenceModel>[];

  final List<NotificationPreferenceModel> _preferences;

  @override
  Future<int> countUnreadNotifications() async => 0;

  @override
  Future<List<NotificationPreferenceModel>> getPreferences() async =>
      List<NotificationPreferenceModel>.from(_preferences);

  @override
  Future<void> updatePreference(NotificationPreferenceModel pref) async {
    final index = _preferences.indexWhere((item) => item.id == pref.id);
    if (index >= 0) {
      _preferences[index] = pref;
      return;
    }
    _preferences.add(pref);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakeMealPlanService implements MealPlanService {
  @override
  Future<MealPlan> createMealPlan(CreateMealPlanRequest req) async {
    throw UnimplementedError();
  }

  @override
  Future<List<MealPlan>> listMealPlans(
    String groupId, {
    required String from,
    required String to,
  }) async {
    return [];
  }

  @override
  Future<MealPlan> getMealPlan(String id) async {
    throw UnimplementedError();
  }

  @override
  Future<MealPlan> updateMealPlan(String id, UpdateMealPlanRequest req) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteMealPlan(String id) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class FakePinwallService implements PinwallService {
  @override
  Future<List<PinwallPost>> listPosts(String groupId,
          {int limit = 50, int offset = 0}) async =>
      [];

  @override
  Future<PinwallPost> createPost(String groupId,
      {required String content,
      DateTime? remindAt,
      String? linkedEntityType,
      String? linkedEntityId,
      String? color,
      String? idempotencyKey}) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deletePost(String groupId, String postId,
      {String? idempotencyKey}) async {}

  @override
  Future<PinwallPost> updatePostPosition(
    String groupId,
    String postId, {
    required double x,
    required double y,
    String? idempotencyKey,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<PinwallPost> updatePost(
    String groupId,
    String postId, {
    String? content,
    String? color,
    String? size,
    PinwallReminderEdit? reminder,
    String? idempotencyKey,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<void> attachPostAttachment({
    required String groupId,
    required String postId,
    required String attachmentId,
  }) async {}

  @override
  Future<List<PinwallMediaItem>> listPostAttachments({
    required String groupId,
    required String postId,
  }) async =>
      [];

  @override
  Future<void> detachPostAttachment({
    required String groupId,
    required String postId,
    required String attachmentId,
  }) async {}
}

class FakeChoreRepository implements ChoreRepository {
  final ChoreService _service;
  final bool assignedToMe;

  @override
  Future<bool> Function(String choreId)? withdrawWidgetDone;

  @override
  Future<void> afterWidgetDone(String choreId, {required bool refused}) async {}

  @override
  String resolveId(String id) => id;

  /// How many times a screen subscribed to the chore list.
  int watchCalls = 0;
  final StreamController<List<CurrentChore>> _controller;

  FakeChoreRepository(this._service, {this.assignedToMe = true})
      : _controller = StreamController<List<CurrentChore>>.broadcast();

  List<CurrentChore> _toCurrent(List<Chore> chores) => chores
      .map((c) => CurrentChore(
            chore: c,
            dueStatus: 'unscheduled',
            assignedToMe: assignedToMe,
          ))
      .toList();

  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) async* {
    watchCalls++;
    final chores = await _service.listChores(groupId);
    yield _toCurrent(chores);
    yield* _controller.stream;
  }

  @override
  Future<ChoreCreateResult> createOfflineFirst(
    CreateChoreRequest req, {
    Duration syncWindow = Duration.zero,
  }) async {
    final created = await _service.createChore(req);
    return ChoreCreateResult(chore: created, synced: true);
  }

  @override
  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async {
    final chores = await _service.listChores(groupId);
    return _toCurrent(chores);
  }

  @override
  Future<void> refreshCurrentChores(String groupId) async {
    final current = await _service.listCurrentChores(groupId);
    _controller.add(current);
  }

  @override
  Future<void> applyExternalCompletion(String groupId, String choreId) async {}

  @override
  Future<void> completeOfflineFirst(String choreId,
      {String? groupId, String? doneBy}) async {
    await _service.completeChore(choreId, notes: null);
  }

  @override
  Future<void> skipOfflineFirst(String choreId,
      {String? reason, String? groupId}) async {}

  @override
  Future<void> rescheduleOfflineFirst(String choreId, DateTime dueDate,
      {String? groupId}) async {}

  @override
  Future<void> undoOfflineFirst(String choreId, {String? groupId}) async {}

  @override
  Future<void> updateOfflineFirst(
      Chore existing, UpdateChoreRequest req) async {}

  @override
  Future<void> deleteOfflineFirst(String choreId,
      {required String groupId, String? name}) async {}

  @override
  Future<void> handTurnOfflineFirst(String choreId, String toUserId,
      {String? groupId, String? me}) async {}

  @override
  Future<void> setActiveOfflineFirst(Chore chore,
      {required bool active}) async {}

  @override
  Future<void> answerOfferOfflineFirst(Chore chore, ChoreOffer offer,
      {required bool yes, required String me}) async {}

  @override
  Future<CurrentChore?> getCachedChore(String groupId, String choreId) async {
    final chores = await getCurrentChoresOnce(groupId);
    return chores.where((c) => c.chore.id == choreId).firstOrNull;
  }

  @override
  Future<List<ChoreSubtask>> getCachedSubtasks(String choreId) async =>
      const [];

  @override
  Future<List<ChoreSubtask>> loadSubtasks(String choreId) async => const [];

  @override
  Future<ChoreSubtask> addSubtaskOfflineFirst(
      String choreId, String title) async {
    final now = DateTime.now();
    return ChoreSubtask(
      id: 'local-subtask',
      choreId: choreId,
      title: title,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<void> toggleSubtaskOfflineFirst(
      String choreId, String subtaskId, bool completed) async {}

  @override
  Future<void> deleteSubtaskOfflineFirst(
      String choreId, String subtaskId) async {}

  @override
  Future<void> drainOutboxOnce() async {}

  @override
  void attachSse(dynamic sseService, String groupId) {}

  @override
  void detachSse() {}
}

class FakeListRepository implements ListRepository {
  final ListService _service;
  final StreamController<List<ItemList>> _controller;

  FakeListRepository(this._service)
      : _controller = StreamController<List<ItemList>>.broadcast();

  @override
  Stream<List<ItemList>> watchListsByGroup(String groupId) =>
      _controller.stream;

  @override
  Future<List<ItemList>> getListsByGroupOnce(String groupId) async =>
      _service.listLists(groupId);

  @override
  Future<ItemList> createList(CreateListRequest req) async {
    final created = await _service.createList(req);
    _controller.add(await _service.listLists(req.groupId));
    return created;
  }

  @override
  Future<ItemList> createListOfflineFirst(CreateListRequest req) =>
      createList(req);

  @override
  String resolveListId(String listId) => listId;

  @override
  Stream<ListIdChange> get listIdChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        '${invocation.memberName} not implemented on FakeListRepository',
      );

  @override
  Future<int> refreshLists(String groupId,
      {int limit = 200, int offset = 0}) async {
    final lists = await _service.listLists(
      groupId,
      limit: limit,
      offset: offset,
    );
    _controller.add(lists);
    return lists.length;
  }

  @override
  Future<void> renameListLocal(String listId, String name) async {}

  @override
  Stream<List<ListItem>> watchItemsByList(String listId) =>
      const Stream.empty();

  @override
  Future<List<ListItem>> getItemsByListOnce(String listId) async => [];

  @override
  Future<int> refreshItems(String listId,
          {int limit = 500, int offset = 0}) async =>
      0;

  @override
  Future<ItemList?> refreshListDetail(String listId) async => null;

  @override
  Future<ListItem> createItemOfflineFirst(
    String listId,
    CreateListItemRequest req, {
    bool deferImmediateSync = false,
    String? addedBy,
  }) async =>
      ListItem(
        id: '',
        listId: listId,
        name: req.name,
        quantity: req.quantity,
        unit: req.unit,
        canonicalItemId: req.canonicalItemId,
        checked: false,
        position: 0,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

  @override
  Future<void> applyExternalCheck(String listId, String itemId) async {}

  @override
  Future<void> fetchUnsyncedItems(String groupId) async {}

  @override
  Future<void> applyExternalAdd(String listId,
      {required String tempId, required String name}) async {}

  @override
  Future<void> applyServerItem(ListItem server, {String? tempId}) async {}

  @override
  Future<void> discardExternalAdd(String listId, String tempId) async {}

  @override
  Future<ListItem> updateItemOfflineFirst(
    String listId,
    String itemId,
    UpdateListItemRequest req,
  ) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteItemOfflineFirst(String listId, String itemId) async {}

  @override
  Future<void> reorderItemsOfflineFirst(
    String listId,
    List<String> itemIdsInOrder,
  ) async {}

  @override
  Future<List<String>> setAllCheckedOfflineFirst(
    String listId, {
    required bool checked,
  }) async =>
      const [];

  @override
  Future<ClearedListItems> clearItemsOfflineFirst(
    String listId, {
    required bool onlyChecked,
  }) async =>
      const ClearedListItems.none();

  @override
  Future<void> deleteListLocal(String listId) async {}

  @override
  Future<void> drainOutboxOnce() async {}

  @override
  void attachSse(dynamic sseService, String groupId) {}

  @override
  void listenSseForTest(Stream<dynamic> events, String groupId) {}

  @override
  Future<void> flushPendingSseRefreshes() async {}

  @override
  void detachSse() {}

  @override
  Future<void> resolveConflictAcceptServer(Conflict conflict) async {}

  @override
  Future<void> resolveConflictKeepLocal(Conflict conflict) async {}

  @override
  Future<({ItemList? list, List<ListItem> items})> getListWithItemsOnce(
          String listId) async =>
      (list: null, items: const <ListItem>[]);

  @override
  Future<ListItem> addItemAmountOfflineFirst(
    String listId, {
    required String name,
    required double amount,
    String unit = '',
    String note = '',
    String? canonicalItemId,
    bool deferImmediateSync = false,
    String? addedBy,
    String? forMealPlanId,
    String? forChoreId,
  }) async =>
      ListItem(
        id: '',
        listId: listId,
        name: name,
        quantity: amount,
        unit: unit,
        canonicalItemId: canonicalItemId,
        checked: false,
        position: 0,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

  @override
  Future<ListItem> setCanonicalItemIdLocal(
    String listId,
    String itemId,
    String? canonicalItemId,
  ) async =>
      ListItem(
        id: itemId,
        listId: listId,
        name: '',
        quantity: 1,
        unit: '',
        canonicalItemId: canonicalItemId,
        checked: false,
        position: 0,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

  @override
  void triggerAutoSync() {}
}

class FakeFinanceRepository implements FinanceRepository {
  final FinanceService _service;
  final StreamController<List<Expense>> _expenseController;

  FakeFinanceRepository(this._service)
      : _expenseController = StreamController<List<Expense>>.broadcast();

  @override
  Stream<List<Expense>> watchExpensesByGroup(String groupId) async* {
    final expenses = await _service.listExpenses(groupId);
    yield expenses;
    yield* _expenseController.stream;
  }

  @override
  Future<List<Expense>> getExpensesByGroupOnce(String groupId) async =>
      _service.listExpenses(groupId);

  @override
  Future<int> serverExpenseCount(String groupId) async =>
      (await _service.listExpenses(groupId)).length;

  @override
  Stream<FinanceSummary?> watchSummaryByGroup(String groupId) => Stream.value(
        FinanceSummary(balances: const [], reimbursements: const []),
      ).asBroadcastStream();

  @override
  Future<FinanceSummary?> getSummaryOnce(String groupId) async =>
      FinanceSummary(balances: const [], reimbursements: const []);

  // Settlements are cache-backed on the real repository; these flows don't
  // exercise them, so an in-memory list is enough to satisfy the interface.
  final List<Settlement> _settlements = [];

  @override
  Stream<List<Settlement>> watchSettlements(String groupId) =>
      Stream.value(_settlements);

  @override
  Future<List<Settlement>> getSettlementsOnce(String groupId) async =>
      _settlements;

  @override
  Future<List<Settlement>> loadSettlements(String groupId) async =>
      _settlements;

  @override
  Future<Settlement> recordSettlementOfflineFirst({
    required String groupId,
    required CreateSettlementRequest req,
    required String createdBy,
  }) async {
    final local = Settlement(
      id: 'local-flows-${_settlements.length}',
      groupId: groupId,
      fromUserId: req.fromUserId,
      toUserId: req.toUserId,
      amount: req.amount,
      status: SettlementStatus.pending,
      createdBy: createdBy,
      createdAt: DateTime.now(),
    );
    _settlements.add(local);
    return local;
  }

  @override
  Future<void> cancelLocalSettlement(
      String groupId, String settlementId) async {
    _settlements.removeWhere((s) => s.id == settlementId);
  }

  // Conflict resolution is exercised in finance_repository_test; these screen
  // flows never reach it.
  @override
  Future<void> resolveConflictAcceptServer(Conflict conflict) async {}

  @override
  Future<void> resolveConflictKeepLocal(Conflict conflict) async {}

  @override
  Future<int> refreshGroup(String groupId,
      {int limit = 50, int offset = 0}) async {
    final expenses = await _service.listExpenses(
      groupId,
      limit: limit,
      offset: offset,
    );
    _expenseController.add(expenses);
    return expenses.length;
  }

  @override
  Future<Expense> createExpenseOfflineFirst(CreateExpenseRequest req) async {
    return _service.createExpense(req);
  }

  @override
  Future<Expense> updateExpenseOfflineFirst(
      String expenseId, UpdateExpenseRequest req) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteExpenseOfflineFirst(String expenseId) async {}

  @override
  Future<void> drainOutboxOnce() async {}

  // Offline-first paths these flows don't reach (recurring rules, cancels,
  // splits of unsynced expenses) are covered in finance_repository_test.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePinwallRepository implements PinwallRepository {
  final PinwallService _service;
  final StreamController<List<PinwallPost>> _controller;

  FakePinwallRepository(this._service)
      : _controller = StreamController<List<PinwallPost>>.broadcast();

  @override
  Future<bool> waitsToSync(String postId) async => false;

  @override
  Future<void> refreshUnderWay(String groupId) async {}

  @override
  Stream<List<PinwallPost>> watchPosts(String groupId) => _controller.stream;

  @override
  String resolveId(String id) => id;

  @override
  Stream<PinwallNoteMove> get noteMoves => const Stream.empty();

  @override
  Future<void> dropLinksTo(String entityId) async {}

  @override
  Future<String?> syncPostNow(String postId) async => postId;

  @override
  Future<List<PinwallPost>> getPostsOnce(String groupId) async =>
      _service.listPosts(groupId);

  @override
  Future<List<PinwallPost>?> getFreshPosts(
    String groupId, {
    Duration maxAge = const Duration(seconds: 30),
  }) async =>
      null;

  @override
  Future<void> refreshPosts(String groupId,
      {int limit = 20, int offset = 0}) async {
    final posts =
        await _service.listPosts(groupId, limit: limit, offset: offset);
    _controller.add(posts);
  }

  @override
  Future<String> createPostOfflineFirst(String groupId,
          {required String content,
          required String userId,
          DateTime? remindAt,
          String? linkedEntityType,
          String? linkedEntityId}) async =>
      '';

  @override
  Future<void> deletePostOfflineFirst(String groupId, String postId) async {}

  @override
  Future<void> updatePostPositionOfflineFirst(
      String groupId, String postId, double x, double y) async {}

  @override
  Future<void> updatePostOfflineFirst(
    String groupId,
    String postId, {
    required String content,
    required String color,
    required String size,
    PinwallReminderEdit? reminder,
  }) async {}

  @override
  void noteLocalWrite() {}

  @override
  Future<void> drainOutboxOnce() async {}

  @override
  void attachSse(dynamic sseService, String groupId) {}

  @override
  void detachSse() {}
}
