import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/sheets/chore_creation_sheet.dart';
import 'package:mitlist/utils/chore_day.dart';
import 'package:mitlist/widgets/member_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_db.dart';

class _CapturingSuggestions extends GrocerySuggestionService {
  _CapturingSuggestions(super.db) : super(prior: HouseholdPriorService(db));

  GrocerySuggestionContext? context;

  @override
  Future<List<GrocerySuggestion>> suggest(
    String query,
    String groupId, {
    required GrocerySuggestionContext suggestionContext,
    List<String> listContextIds = const [],
    String? lang,
    int limit = 8,
  }) async {
    context = suggestionContext;
    return const [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const groupId = '11111111-1111-1111-1111-111111111111';
  final group = Group(
    id: groupId,
    name: 'Test Household',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  testWidgets('a big household picks who does it with a search',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final groceryDb = memoryDb();
    addTearDown(groceryDb.close);
    final chores = _FakeChoreService();
    const names = ['Ines', 'Jonas', 'Kaito', 'Lea', 'Mira', 'Nils'];
    String idOf(int i) =>
        '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}';
    final hall = [
      for (var i = 0; i < 30; i++)
        GroupMemberProfile(
          userId: idOf(i),
          displayName: '${names[i % names.length]} ${i ~/ names.length + 1}',
          role: 'member',
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync
              .overrideWith((ref) async => _FakeGroupService(hall)),
          choreServiceProviderAsync.overrideWith((ref) async => chores),
          choreRepositoryProvider
              .overrideWith((ref) async => _FakeChoreRepository(chores)),
          grocerySeedProvider.overrideWith((ref) async {}),
          grocerySuggestionServiceProvider.overrideWithValue(
            _CapturingSuggestions(groceryDb),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: ChoreCreationSheet()),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(MemberSearchField), findsOneWidget);
    expect(find.text('Show all 30'), findsOneWidget);
    expect(find.text('Lea 4'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Bins');
    await tester.enterText(find.byType(MemberSearchField), 'lea');
    await tester.pump();
    await tester.tap(find.text('Lea 4'));
    await tester.pump();
    // Cleared, the picked person stays in view.
    await tester.enterText(find.byType(MemberSearchField), '');
    await tester.pump();
    expect(find.text('Lea 4'), findsOneWidget);

    await tester.ensureVisible(find.text('Add chore'));
    await tester.pump();
    await tester.tap(find.text('Add chore'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Lea 4 is the 22nd person (index 21).
    expect(chores.lastCreate?.assignmentConfig, [idOf(21)]);
  });

  testWidgets('adds grocery-aware supplies to the create request',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final groceryDb = memoryDb();
    addTearDown(groceryDb.close);
    final suggestions = _CapturingSuggestions(groceryDb);
    final chores = _FakeChoreService();
    final choreRepo = _FakeChoreRepository(chores);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync.overrideWith(
            (ref) async => _FakeGroupService(),
          ),
          choreServiceProviderAsync.overrideWith((ref) async => chores),
          // The sheet creates through the repository now (offline-first), so
          // that is where the request is captured. The repository→service leg
          // is covered by chore_repository_offline_test.
          choreRepositoryProvider.overrideWith((ref) async => choreRepo),
          grocerySeedProvider.overrideWith((ref) async {}),
          grocerySuggestionServiceProvider.overrideWithValue(
            suggestions,
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: ChoreCreationSheet()),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.enterText(find.byType(TextField).first, 'Clean kitchen');
    await tester.tap(find.text('More options'));
    await tester.pump(const Duration(milliseconds: 250));
    // Name, supply, notes.
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    await tester.enterText(fields.at(1), 'Dish soap');
    await tester.ensureVisible(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(find.text('Dish soap'), findsOneWidget);
    expect(suggestions.context, GrocerySuggestionContext.choreSupply);

    await tester.ensureVisible(find.text('Add chore'));
    await tester.pump();
    await tester.tap(find.text('Add chore'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(chores.lastCreate?.supplies, ['Dish soap']);
    expect(choreRepo.lastSyncWindow, Duration.zero,
        reason: 'the sheet closes on the local write, without waiting for '
            'the server');
  });

  // 064: the sheet fills in what a chore's name tells.
  {
    final zoned = Group(
      id: groupId,
      name: 'Test Household',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      choreZones: const ['Kitchen', 'Bathroom'],
    );

    Future<_FakeChoreService> pumpSheet(
      WidgetTester tester, {
      List<GroupMemberProfile> members = const [],
    }) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final groceryDb = memoryDb();
      addTearDown(groceryDb.close);
      final chores = _FakeChoreService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedGroupsProvider.overrideWith((ref) async => [zoned]),
            groupServiceProviderAsync.overrideWith(
              (ref) async => _FakeGroupService(members),
            ),
            choreServiceProviderAsync.overrideWith((ref) async => chores),
            choreRepositoryProvider
                .overrideWith((ref) async => _FakeChoreRepository(chores)),
            grocerySeedProvider.overrideWith((ref) async {}),
            grocerySuggestionServiceProvider
                .overrideWithValue(_CapturingSuggestions(groceryDb)),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(child: ChoreCreationSheet()),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return chores;
    }

    // The folds open with a size animation; let it finish before tapping.
    Future<void> settleSheet(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Add chore'));
      await tester.pump();
      await tester.tap(find.text('Add chore'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('a known chore is saved with its rhythm and zone, no taps',
        (tester) async {
      final chores = await pumpSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'Clean the oven');
      await tester.pump();

      expect(find.textContaining('From the name: '), findsOneWidget);
      expect(find.textContaining('Kitchen'), findsWidgets);

      await save(tester);
      expect(chores.lastCreate?.frequency, 'monthly');
      expect(chores.lastCreate?.periodInterval, 1);
      expect(chores.lastCreate?.category, 'Kitchen');
      expect(chores.lastCreate?.supplies, isEmpty,
          reason: 'supplies are offered, never added unasked');
    });

    testWidgets('a name it does not know comes back every week, with no zone',
        (tester) async {
      final chores = await pumpSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'Clean the oven');
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'Call the landlord');
      await tester.pump();

      expect(find.textContaining('From the name: '), findsNothing);
      await save(tester);
      expect(chores.lastCreate?.frequency, 'weekly');
      expect(chores.lastCreate?.periodConfig, hasLength(1));
      expect(chores.lastCreate?.category, isNull);
    });

    testWidgets('a rhythm the person picked is kept when the name changes',
        (tester) async {
      final chores = await pumpSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'Clean the oven');
      await settleSheet(tester);
      await tester.ensureVisible(find.text('Weekly'));
      await tester.pump();
      await tester.tap(find.text('Weekly'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
          find.byType(TextField).first, 'Clean the oven and hob');
      await tester.pump();

      await save(tester);
      expect(chores.lastCreate?.frequency, 'weekly');
      expect(chores.lastCreate?.category, 'Kitchen');
    });

    testWidgets('the chore\'s usual supplies are one tap to add',
        (tester) async {
      final chores = await pumpSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'Clean the oven');
      await tester.pump();
      await tester.tap(find.text('More options'));
      await settleSheet(tester);

      await tester.ensureVisible(find.text('Oven cleaner'));
      await tester.tap(find.text('Oven cleaner'));
      await tester.pump();

      await save(tester);
      expect(chores.lastCreate?.supplies, ['Oven cleaner']);
    });

    // 064 part 2: effort counts in the split, so it is guessed too.
    const housemates = [
      GroupMemberProfile(
          userId: 'u-aylin', displayName: 'Aylin', role: 'member'),
      GroupMemberProfile(userId: 'u-theo', displayName: 'Theo', role: 'member'),
    ];

    testWidgets('a big job is saved as one, and the person can say otherwise',
        (tester) async {
      final chores = await pumpSheet(tester, members: housemates);
      await tester.enterText(find.byType(TextField).first, 'Clean the oven');
      await settleSheet(tester);

      await save(tester);
      expect(chores.lastCreate?.effort, 3);
    });

    testWidgets('the effort the person picks wins over the guess',
        (tester) async {
      final chores = await pumpSheet(tester, members: housemates);
      await tester.enterText(find.byType(TextField).first, 'Clean the oven');
      await settleSheet(tester);
      await tester.tap(find.text('More options'));
      await settleSheet(tester);
      await tester.ensureVisible(find.text('Quick'));
      await tester.pump();
      await tester.tap(find.text('Quick'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
          find.byType(TextField).first, 'Clean the oven and hob');
      await tester.pump();

      await save(tester);
      expect(chores.lastCreate?.effort, 1);
    });

    testWidgets('alone, effort is not asked, and an unknown chore is medium',
        (tester) async {
      final chores = await pumpSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'Call the landlord');
      await tester.pump();
      await tester.tap(find.text('More options'));
      await settleSheet(tester);
      expect(find.text('Effort'), findsNothing);

      await save(tester);
      expect(chores.lastCreate?.effort, 2);
    });
  }

  // Emptying the note is sent as cleared: a missing field means "keep" to
  // the server, so the old note came back on the next sync.
  testWidgets('emptying the note tells the server to clear it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final groceryDb = memoryDb();
    addTearDown(groceryDb.close);
    final chores = _FakeChoreService();
    final existing = Chore(
      id: '33333333-3333-3333-3333-333333333333',
      groupId: groupId,
      name: 'Water plants',
      description: 'Balcony too',
      rotationType: 'none',
      frequency: 'weekly',
      periodInterval: 2,
      periodConfig: const ['tuesday'],
      trackDateOnly: true,
      rollover: true,
      assignmentType: 'round-robin',
      isActive: true,
      supplies: const ['Watering can'],
      category: 'Plants',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync.overrideWith(
            (ref) async => _FakeGroupService(),
          ),
          choreServiceProviderAsync.overrideWith((ref) async => chores),
          choreRepositoryProvider
              .overrideWith((ref) async => _FakeChoreRepository(chores)),
          grocerySeedProvider.overrideWith((ref) async {}),
          grocerySuggestionServiceProvider.overrideWithValue(
            _CapturingSuggestions(groceryDb),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChoreCreationSheet(existingChore: existing),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Prefilled from the existing chore, and the CTA reads as a save.
    expect(find.text('Water plants'), findsOneWidget);
    expect(find.text('Balcony too'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Balcony too'), '');
    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(chores.lastUpdate?.description, '');
  });

  testWidgets('editing sends the full chore back through updateChore',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final groceryDb = memoryDb();
    addTearDown(groceryDb.close);
    final chores = _FakeChoreService();
    final existing = Chore(
      id: '33333333-3333-3333-3333-333333333333',
      groupId: groupId,
      name: 'Water plants',
      description: 'Balcony too',
      rotationType: 'none',
      frequency: 'weekly',
      periodInterval: 2,
      periodConfig: const ['tuesday'],
      trackDateOnly: true,
      rollover: true,
      assignmentType: 'round-robin',
      isActive: true,
      supplies: const ['Watering can'],
      category: 'Plants',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync.overrideWith(
            (ref) async => _FakeGroupService(),
          ),
          choreServiceProviderAsync.overrideWith((ref) async => chores),
          choreRepositoryProvider
              .overrideWith((ref) async => _FakeChoreRepository(chores)),
          grocerySeedProvider.overrideWith((ref) async {}),
          grocerySuggestionServiceProvider.overrideWithValue(
            _CapturingSuggestions(groceryDb),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChoreCreationSheet(existingChore: existing),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Prefilled from the existing chore, and the CTA reads as a save.
    expect(find.text('Water plants'), findsOneWidget);
    expect(find.text('Balcony too'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Water all plants');
    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(chores.lastUpdateId, existing.id);
    final req = chores.lastUpdate;
    expect(req?.name, 'Water all plants');
    // The backend PATCH replaces rather than merges, so untouched fields must
    // round-trip unchanged.
    expect(req?.description, 'Balcony too');
    expect(req?.rotationType, 'none');
    expect(req?.frequency, 'weekly');
    expect(req?.periodInterval, 2);
    expect(req?.periodConfig, ['tuesday']);
    expect(req?.trackDateOnly, true);
    expect(req?.rollover, true);
    expect(req?.assignmentType, 'round-robin');
    expect(req?.assignmentConfig, isEmpty);
    expect(req?.supplies, ['Watering can']);
    expect(req?.category, 'Plants');
  });

  // "Every day" reads as one phrase in each language: the word for "every"
  // agrees with the unit ("Jeden Tag", "Jedes Jahr", "Toutes les semaines").
  Future<void> pumpRepeating(
    WidgetTester tester, {
    required String locale,
    required String frequency,
    required int interval,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final groceryDb = memoryDb();
    addTearDown(groceryDb.close);
    final chores = _FakeChoreService();
    final existing = Chore(
      id: '44444444-4444-4444-4444-444444444444',
      groupId: groupId,
      name: 'Water plants',
      rotationType: 'none',
      frequency: frequency,
      periodInterval: interval,
      assignmentType: 'round-robin',
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync.overrideWith(
            (ref) async => _FakeGroupService(),
          ),
          choreServiceProviderAsync.overrideWith((ref) async => chores),
          choreRepositoryProvider
              .overrideWith((ref) async => _FakeChoreRepository(chores)),
          grocerySeedProvider.overrideWith((ref) async {}),
          grocerySuggestionServiceProvider.overrideWithValue(
            _CapturingSuggestions(groceryDb),
          ),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChoreCreationSheet(existingChore: existing),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // The chip that opens the number, and the number typed over.
  Future<void> every(WidgetTester tester, String chip, String n) async {
    await tester.tap(find.text(chip));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).at(1), n);
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('one of anything reads "Jeden Tag", "Jedes Jahr" in German',
      (tester) async {
    await pumpRepeating(tester, locale: 'de', frequency: 'daily', interval: 1);
    await every(tester, 'Anderer Rhythmus', '1');
    expect(find.text('Jeden Tag'), findsOneWidget);
    expect(find.text('Jedes Jahr'), findsOneWidget);
    expect(find.text('Jede Tag'), findsNothing);
  });

  testWidgets('and "Toutes les 3 semaines", "Tous les jours" in French',
      (tester) async {
    await pumpRepeating(tester, locale: 'fr', frequency: 'weekly', interval: 5);
    // Not one of the usual ones: the chip itself says what it is.
    await every(tester, 'Toutes les 5 semaines', '3');
    expect(find.text('Toutes les 3 semaines'), findsOneWidget);
    expect(find.text('Tous les 3 semaines'), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), '1');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tous les jours'), findsOneWidget);
  });

  // The plan: which day, how often.
  {
    Chore chore(
      String id, {
      List<String> days = const [],
      String frequency = 'weekly',
      bool suppliesKnown = true,
    }) =>
        Chore(
          id: id,
          groupId: groupId,
          name: 'Something nobody listed',
          rotationType: 'none',
          frequency: frequency,
          periodConfig: days,
          assignmentType: 'round-robin',
          isActive: true,
          suppliesKnown: suppliesKnown,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 1),
        );

    Future<_FakeChoreService> pumpPlan(WidgetTester tester,
        {Chore? editing, List<Chore> others = const []}) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final chores = _FakeChoreService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedGroupsProvider.overrideWith((ref) async => [group]),
            groupServiceProviderAsync
                .overrideWith((ref) async => _FakeGroupService()),
            choreServiceProviderAsync.overrideWith((ref) async => chores),
            choreRepositoryProvider.overrideWith(
                (ref) async => _FakeChoreRepository(chores)..others = others),
            grocerySeedProvider.overrideWith((ref) async {}),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ChoreCreationSheet(existingChore: editing),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return chores;
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('a new one goes on the day with the least on it',
        (tester) async {
      final chores = await pumpPlan(tester, others: [
        for (final day in choreWeekdays)
          if (day != 'friday') chore(day, days: [day]),
      ]);
      await tester.enterText(find.byType(TextField).first, 'Tidy the shed');
      await tester.pump();
      await tap(tester, 'Add chore');
      expect(chores.lastCreate?.periodConfig, ['friday']);
      expect(chores.lastCreate?.assignmentType, 'round-robin');
    });

    testWidgets('one tap moves its day, the next ones add', (tester) async {
      final chores =
          await pumpPlan(tester, editing: chore('c', days: ['monday']));
      await tap(tester, 'Thu');
      await tap(tester, 'Save');
      expect(chores.lastUpdate?.periodConfig, ['thursday']);
    });

    testWidgets('two days a week are two taps', (tester) async {
      final chores =
          await pumpPlan(tester, editing: chore('c', days: ['monday']));
      await tap(tester, 'Thu');
      await tap(tester, 'Mon');
      await tap(tester, 'Save');
      expect(chores.lastUpdate?.periodConfig, ['monday', 'thursday']);
    });

    testWidgets('a weekly chore without a day is not put on one by an edit',
        (tester) async {
      final chores = await pumpPlan(tester, editing: chore('c'));
      await tap(tester, 'Save');
      expect(chores.lastUpdate?.periodConfig, isEmpty);
    });

    testWidgets('supplies the server did not send are not cleared',
        (tester) async {
      final chores =
          await pumpPlan(tester, editing: chore('c', suppliesKnown: false));
      await tap(tester, 'Save');
      expect(chores.lastUpdate?.supplies, isNull);
    });

    testWidgets('every three weeks is two taps', (tester) async {
      final chores = await pumpPlan(tester);
      await tester.enterText(find.byType(TextField).first, 'Tidy the shed');
      await tap(tester, 'Another rhythm');
      await tap(tester, 'Add chore');
      expect(chores.lastCreate?.frequency, 'weekly');
      expect(chores.lastCreate?.periodInterval, 3);
    });
  }
}

class _FakeGroupService implements GroupService {
  _FakeGroupService([this.members = const []]);

  final List<GroupMemberProfile> members;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => members;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Captures the create request the sheet builds, delegating to the fake
/// service so the assertion below still reads it from one place.
class _FakeChoreRepository implements ChoreRepository {
  _FakeChoreRepository(this._chores);

  final _FakeChoreService _chores;
  Duration? lastSyncWindow;
  List<Chore> others = const [];

  @override
  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async => [
        for (final c in others)
          CurrentChore(chore: c, dueStatus: 'later', assignedToMe: false),
      ];

  @override
  Future<ChoreCreateResult> createOfflineFirst(
    CreateChoreRequest req, {
    Duration syncWindow = Duration.zero,
  }) async {
    lastSyncWindow = syncWindow;
    return ChoreCreateResult(
      chore: await _chores.createChore(req),
      synced: true,
    );
  }

  /// Edits are saved through the repository (offline-first) too; forward to
  /// the fake service so the edit test reads the request from one place.
  @override
  Future<void> updateOfflineFirst(
      Chore existing, UpdateChoreRequest req) async {
    await _chores.updateChore(existing.id, req);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeChoreService implements ChoreService {
  CreateChoreRequest? lastCreate;
  String? lastUpdateId;
  UpdateChoreRequest? lastUpdate;

  @override
  Future<Chore> updateChore(String id, UpdateChoreRequest req) async {
    lastUpdateId = id;
    lastUpdate = req;
    return Chore(
      id: id,
      groupId: 'unused',
      name: req.name ?? '',
      rotationType: req.rotationType ?? 'none',
      frequency: req.frequency ?? 'daily',
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<Chore> createChore(CreateChoreRequest req,
      {String? idempotencyKey}) async {
    lastCreate = req;
    return Chore(
      id: '22222222-2222-2222-2222-222222222222',
      groupId: req.groupId,
      name: req.name,
      rotationType: req.rotationType,
      frequency: req.frequency,
      isActive: true,
      supplies: req.supplies,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
