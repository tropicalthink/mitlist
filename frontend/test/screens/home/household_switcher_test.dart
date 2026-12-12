import 'dart:async';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/home_models.dart';
import 'package:mitlist/providers/activity_provider.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/home_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/notification_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/finance_repository.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/services/activity_service.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/home_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/app_icon.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Someone in two households switches from Home's title.

const _flat = '11111111-1111-1111-1111-111111111111';
const _parents = '33333333-3333-3333-3333-333333333333';

final _t0 = DateTime.utc(2026, 1, 1);

Group _group(String id, String name) => Group(
      id: id,
      name: name,
      memberCount: 3,
      createdAt: _t0,
      updatedAt: _t0,
    );

final _groups = [_group(_flat, 'Flat 4B'), _group(_parents, 'Mum and Dad')];

final _me = User(
  id: 'me',
  email: 'jo@example.com',
  firstName: 'Jo',
  lastName: 'Novak',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: _t0,
  updatedAt: _t0,
);

class _Sse extends SseService {
  final _events = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _events.stream;
  @override
  void dispose() => _events.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Auth implements AuthService {
  @override
  User? get cachedMe => _me;
  @override
  Future<User> getMe() async => _me;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

class _Home implements HomeService {
  @override
  Future<HomeSnapshot> getSnapshot(String groupId,
          {required String date}) async =>
      HomeSnapshot(
        group: _groups.firstWhere((g) => g.id == groupId),
        activities: const <ActivityLogModel>[],
        activityError: false,
        pinwallPosts: const [],
        pinwallError: true,
        todayMeals: const [],
        todayMealError: true,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Groups implements GroupService {
  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      _groups;
  @override
  Future<Group> getGroup(String id) async =>
      _groups.firstWhere((g) => g.id == id);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Activity implements ActivityService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Recipes implements RecipeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

class _Lists implements ListRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

class _Finance implements FinanceRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

class _Pinwall implements PinwallRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value(null);
}

void main() {
  late ProviderContainer container;

  // Home's title: the household's name with a chevron opens the sheet.
  Finder title() => find
      .byWidgetPredicate((w) => w is AppIcon && w.name == 'chevronDown')
      .first;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> pumpHome(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'current_group_id': _flat});
    FlutterSecureStorage.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sseServiceProvider.overrideWithValue(_Sse()),
        cachedGroupsProvider.overrideWith((ref) async => _groups),
        groupServiceProviderAsync.overrideWith((ref) async => _Groups()),
        authServiceProviderAsync.overrideWith((ref) async => _Auth()),
        activityServiceProviderAsync.overrideWith((ref) async => _Activity()),
        homeServiceProviderAsync.overrideWith((ref) async => _Home()),
        recipeRepositoryProvider.overrideWith((ref) async => _Recipes()),
        listRepositoryProvider.overrideWith((ref) async => _Lists()),
        financeRepositoryProvider.overrideWith((ref) async => _Finance()),
        pinwallRepositoryProvider.overrideWith((ref) async => _Pinwall()),
        unreadNotificationCountProvider.overrideWith((ref) async => 0),
        boardMembersProvider
            .overrideWith((ref, id) async => const <GroupMemberProfile>[]),
        cachedListsByGroupProvider
            .overrideWith((ref, id) => Stream.value(const [])),
        listItemCountsProvider
            .overrideWith((ref, id) => Stream.value(const {})),
        cachedCurrentChoresByGroupProvider
            .overrideWith((ref, id) => Stream.value(const [])),
        cachedExpensesByGroupProvider
            .overrideWith((ref, id) => Stream.value(const [])),
        cachedFinanceSummaryByGroupProvider
            .overrideWith((ref, id) => Stream.value(null)),
        cachedSettlementsByGroupProvider
            .overrideWith((ref, id) => Stream.value(const [])),
        pinwallPostsByGroupProvider
            .overrideWith((ref, id) => Stream.value(const [])),
        todayMealPlansProvider.overrideWith((ref, id) async => const []),
        weekMealPlansSummaryProvider.overrideWith((ref, id) async => const []),
      ],
      child: Builder(builder: (context) {
        return MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const HouseholdHubScreen();
          }),
        );
      }),
    ));
    await settle(tester);
  }

  testWidgets(
      'the title opens the households at once, without waiting on '
      'the phone', (tester) async {
    await pumpHome(tester);

    await tester.tap(title());
    await settle(tester);

    expect(find.text('Households'), findsOneWidget);
    expect(find.text('Mum and Dad'), findsOneWidget);
  });

  testWidgets('the households sheet draws no heavy borders', (tester) async {
    await pumpHome(tester);
    await tester.tap(title());
    await settle(tester);

    final sheet = find.ancestor(
        of: find.text('Mum and Dad'), matching: find.byType(BottomSheet));
    final heavy = tester
        .widgetList<Container>(
            find.descendant(of: sheet, matching: find.byType(Container)))
        .where((c) {
      final d = c.decoration;
      if (c.constraints?.maxHeight == 2) return true; // a 2px rule
      if (d is! BoxDecoration || d.border is! Border) return false;
      return (d.border! as Border).top.width > 1;
    });
    expect(heavy, isEmpty);
  });

  testWidgets('choosing the other household switches Home with one tick',
      (tester) async {
    final haptics = <String>[];
    await pumpHome(tester);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add(call.arguments as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(title());
    await settle(tester);
    haptics.clear();
    await tester.tap(find.text('Mum and Dad'));
    await settle(tester);

    expect(container.read(currentGroupIdProvider), _parents);
    // The title names the household Home now shows.
    expect(find.text('Mum and Dad'), findsOneWidget);
    expect(find.text('Flat 4B'), findsNothing);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
  });
}
