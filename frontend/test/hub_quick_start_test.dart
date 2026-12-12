import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/onboarding_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/hub/onboarding_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

const groupId = '11111111-1111-1111-1111-111111111111';

Group _household({int? members = 1}) => Group(
      id: groupId,
      name: 'Flat 4B',
      isPersonal: false,
      memberCount: members,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

final _list = ItemList(
  id: '22222222-2222-2222-2222-222222222222',
  groupId: groupId,
  name: 'Groceries',
  type: 'shopping',
  createdAt: DateTime.utc(2026, 1, 2),
  updatedAt: DateTime.utc(2026, 1, 2),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(
    WidgetTester tester, {
    Group? household,
    List<ItemList> lists = const [],
    List<CurrentChore> chores = const [],
    List<Expense> expenses = const [],
    Map<String, Object> prefs = const {},
    bool reduceMotion = false,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider
              .overrideWith((ref) async => [household ?? _household()]),
          cachedListsByGroupProvider
              .overrideWith((ref, id) => Stream.value(lists)),
          cachedCurrentChoresByGroupProvider
              .overrideWith((ref, id) => Stream.value(chores)),
          cachedExpensesByGroupProvider
              .overrideWith((ref, id) => Stream.value(expenses)),
          cachedFinanceSummaryByGroupProvider
              .overrideWith((ref, id) => Stream.value(null)),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: HubQuickStart(groupId: groupId),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // The next step is the card's one button; the other open steps sit under
  // it as small ghost buttons (which, unlike solid ones, keep their case).
  Finder next(String step) => find.bySemanticsLabel('Next step: $step');
  Finder later(String step) => find.text(step);

  // The other open steps wait behind a fold under the next one.
  Future<void> openOtherWays(WidgetTester tester) async {
    await tester.tap(find.text('Other ways to start'));
    await tester.pumpAndSettle();
  }

  // A signed-in person whose saved choice of areas is [areas].
  Map<String, Object> usesOnly(List<String> areas) => {
        'user_data': '{"id":"me-1"}',
        'app_areas:me-1': areas,
      };

  group('HubQuickStart', () {
    // Home's one solid button: the next step until the house is in use, then
    // Quick add (which arrives with the first list, chore or expense).
    AppButtonVariant nextVariant(WidgetTester tester) => tester
        .widget<AppButton>(
            find.byKey(const ValueKey('quick-start-next-invite')))
        .variant;

    testWidgets('before Quick add is on Home, the next step is the solid one',
        (tester) async {
      await pump(tester);
      expect(nextVariant(tester), AppButtonVariant.solid);
    });

    testWidgets('once the house is in use, Quick add keeps the solid button',
        (tester) async {
      await pump(tester, lists: [_list]);
      expect(nextVariant(tester), AppButtonVariant.outline);
    });

    testWidgets(
        'a new household shows one next step, invite first, '
        'and the rest behind a fold', (tester) async {
      await pump(tester);

      expect(find.text('Get the house going'), findsOneWidget);
      // No score to keep: no "1 of 6 done", and "Household created" is not
      // shown as a row.
      expect(find.textContaining(' of 6'), findsNothing);
      expect(find.text('Household created'), findsNothing);
      expect(next('Invite someone'), findsOneWidget);
      expect(find.text('Invite someone'), findsOneWidget);
      for (final step in [
        'Start a shopping list',
        'Add a chore',
        'Track an expense'
      ]) {
        expect(later(step), findsNothing);
      }

      await openOtherWays(tester);
      for (final step in [
        'Start a shopping list',
        'Add a chore',
        'Track an expense'
      ]) {
        expect(later(step), findsOneWidget);
      }
      // Its own invite step asks, so no second invite card alongside it.
      expect(find.text('You\'re the only one here'), findsNothing);
    });

    testWidgets('with reduced motion the other ways open and close at once',
        (tester) async {
      await pump(tester, reduceMotion: true);

      await tester.tap(find.text('Other ways to start'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(later('Start a shopping list'), findsOneWidget);

      await tester.tap(find.text('Other ways to start'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(later('Start a shopping list'), findsNothing);
    });

    testWidgets('steps tick as real things appear', (tester) async {
      await pump(tester, household: _household(members: 2), lists: [_list]);

      // A second member ticks the invite; the list ticks its step.
      expect(next('Add a chore'), findsOneWidget);
      await openOtherWays(tester);
      expect(later('Track an expense'), findsOneWidget);
      expect(later('Start a shopping list'), findsNothing);
      expect(later('Invite someone'), findsNothing);
    });

    testWidgets(
        'an older server without member_count: the roster ticks the '
        'invite step', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedGroupsProvider
                .overrideWith((ref) async => [_household(members: null)]),
            boardMembersProvider.overrideWith((ref, id) async => [
                  for (final n in ['Mira', 'Jonas', 'Aylin'])
                    GroupMemberProfile(
                        userId: n, displayName: n, role: 'member'),
                  GroupMemberProfile(
                    userId: 'gone',
                    displayName: 'Gone',
                    role: 'member',
                    leftAt: DateTime.utc(2026, 2, 1),
                  ),
                ]),
            cachedListsByGroupProvider
                .overrideWith((ref, id) => Stream.value([_list])),
            cachedCurrentChoresByGroupProvider
                .overrideWith((ref, id) => Stream.value([_currentChore()])),
            cachedExpensesByGroupProvider
                .overrideWith((ref, id) => Stream.value([_expense()])),
            cachedFinanceSummaryByGroupProvider
                .overrideWith((ref, id) => Stream.value(null)),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: HubQuickStart(groupId: groupId),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Three people live here: every step is done and nothing asks to
      // invite anyone.
      expect(find.text('Get the house going'), findsNothing);
      expect(find.textContaining('Invite'), findsNothing);
      expect(find.text('You\'re the only one here'), findsNothing);
    });

    testWidgets('asking someone to join ticks the invite step', (tester) async {
      await pump(
        tester,
        prefs: {'hub_quick_start_invited:$groupId': true},
      );

      expect(next('Start a shopping list'), findsOneWidget);
      await openOtherWays(tester);
      expect(later('Invite someone'), findsNothing);
    });

    testWidgets('the first-run intent moves its step to the first open place',
        (tester) async {
      await pump(
        tester,
        prefs: {'hub_quick_start_intent:$groupId': 'money'},
      );

      expect(next('Track an expense'), findsOneWidget);
      await openOtherWays(tester);
      expect(later('Invite someone'), findsOneWidget);
    });

    testWidgets('only offers the parts of the app this person uses',
        (tester) async {
      await pump(tester, prefs: usesOnly(['lists']));

      // Household + invite + list: chores and money are left out.
      expect(next('Invite someone'), findsOneWidget);
      await openOtherWays(tester);
      expect(later('Start a shopping list'), findsOneWidget);
      expect(later('Add a chore'), findsNothing);
      expect(later('Track an expense'), findsNothing);
    });

    testWidgets('folds into a bar for this household and opens again',
        (tester) async {
      await pump(tester);

      await tester.tap(find.byTooltip('Fold quick start'));
      await tester.pumpAndSettle();

      // Five setup steps, and "Choose what you use" until that is answered.
      expect(find.text('Quick start · 1 of 6'), findsOneWidget);
      expect(next('Invite someone'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('hub_quick_start_collapsed:$groupId'), isTrue);

      await tester.tap(find.text('Quick start · 1 of 6'));
      await tester.pumpAndSettle();

      expect(next('Invite someone'), findsOneWidget);
      expect(prefs.getBool('hub_quick_start_collapsed:$groupId'), isFalse);
    });

    testWidgets('a household folded elsewhere does not fold this one',
        (tester) async {
      await pump(
        tester,
        prefs: {'hub_quick_start_collapsed:another-household': true},
      );

      expect(next('Invite someone'), findsOneWidget);
    });

    // D-53: "What will you use mitlist for?" left the first run for a quiet
    // step here; it never comes back once answered or once the card retires.
    testWidgets('choosing what you use is a quiet step that opens the sheet',
        (tester) async {
      await pump(tester, prefs: {'user_data': '{"id":"me-1"}'});
      expect(next('Choose what you use'), findsNothing);
      await openOtherWays(tester);
      expect(later('Choose what you use'), findsOneWidget);

      await tester.ensureVisible(later('Choose what you use'));
      await tester.tap(later('Choose what you use'));
      await tester.pumpAndSettle();
      expect(find.text('What you use'), findsOneWidget);
      expect(find.byKey(const ValueKey('app-area-money')), findsOneWidget);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('hub_quick_start_did_areas:$groupId'), isTrue);
    });

    testWidgets('someone who already chose what they use is not asked',
        (tester) async {
      await pump(tester, prefs: usesOnly(['lists', 'money']));
      await openOtherWays(tester);
      expect(later('Choose what you use'), findsNothing);
    });

    testWidgets('retires once every step is done', (tester) async {
      await pump(
        tester,
        household: _household(members: 2),
        lists: [_list],
        chores: [_currentChore()],
        expenses: [_expense()],
      );

      expect(find.text('Get the house going'), findsNothing);
      expect(find.textContaining('Quick start'), findsNothing);
    });

    testWidgets('renders nothing until the local caches have answered',
        (tester) async {
      final pending = StreamController<List<ItemList>>();
      addTearDown(pending.close);
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedGroupsProvider.overrideWith((ref) async => [_household()]),
            cachedListsByGroupProvider
                .overrideWith((ref, id) => pending.stream),
            cachedCurrentChoresByGroupProvider.overrideWith(
                (ref, id) => Stream.value(const <CurrentChore>[])),
            cachedExpensesByGroupProvider
                .overrideWith((ref, id) => Stream.value(const <Expense>[])),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: HubQuickStart(groupId: groupId)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Get the house going'), findsNothing);
    });
  });

  group('HubQuickStart for someone who joined', () {
    const joined = {'hub_quick_start_joined:$groupId': true};

    testWidgets(
        'a household in use gives the joiner four steps of their own, '
        'folded until they open them', (tester) async {
      await pump(
        tester,
        household: _household(members: 3),
        lists: [_list],
        prefs: joined,
      );

      // Needs you already points at what is going on: the steps start as
      // one quiet line, with no second solid button beside Quick add.
      expect(find.text('Quick start · 1 of 4'), findsOneWidget);
      expect(next('Tick something off a list'), findsNothing);

      await tester.tap(find.text('Quick start · 1 of 4'));
      await tester.pumpAndSettle();
      expect(find.text('Get the house going'), findsOneWidget);
      expect(next('Tick something off a list'), findsOneWidget);
      await openOtherWays(tester);
      expect(later('Take or complete a chore'), findsOneWidget);
      expect(later('Check your balance'), findsOneWidget);
      // None of the creator's setup steps.
      expect(next('Invite someone'), findsNothing);
      expect(later('Invite someone'), findsNothing);
      expect(later('Start a shopping list'), findsNothing);
    });

    testWidgets('the markers set elsewhere tick the steps', (tester) async {
      await pump(
        tester,
        household: _household(members: 3),
        chores: [_currentChore()],
        prefs: {...joined, 'hub_quick_start_collapsed:$groupId': true},
      );
      expect(find.text('Quick start · 1 of 4'), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(HubQuickStart)),
      );
      // What ticking an item (list detail) and completing a chore (Chores
      // tab, Needs you) record, followed by the invalidation they do.
      await markHubQuickStartStep(groupId, HubQuickStartStep.tick);
      await markHubQuickStartStep(groupId, HubQuickStartStep.chore);
      container.invalidate(hubQuickStartPrefsProvider(groupId));
      await tester.pumpAndSettle();

      expect(find.text('Quick start · 3 of 4'), findsOneWidget);

      // Opening Money is the last one; the card then retires.
      await markHubQuickStartStep(groupId, HubQuickStartStep.balance);
      container.invalidate(hubQuickStartPrefsProvider(groupId));
      await tester.pumpAndSettle();

      expect(find.text('Get the house going'), findsNothing);
      expect(find.textContaining('Quick start'), findsNothing);
    });

    testWidgets('joining a household that is still empty gives the setup steps',
        (tester) async {
      await pump(
        tester,
        household: _household(members: 2),
        prefs: joined,
      );

      expect(next('Tick something off a list'), findsNothing);
      expect(next('Start a shopping list'), findsOneWidget);
      // Two members already, so the invite step is done.
      await openOtherWays(tester);
      expect(later('Invite someone'), findsNothing);
    });

    testWidgets('another household\'s join does not change this one',
        (tester) async {
      await pump(
        tester,
        household: _household(members: 3),
        lists: [_list],
        prefs: {'hub_quick_start_joined:another-household': true},
      );

      // The creator's steps: the list exists, so a chore is next.
      expect(next('Tick something off a list'), findsNothing);
      expect(next('Add a chore'), findsOneWidget);
    });
  });

  group('HubSoloInviteCard', () {
    testWidgets(
        'takes over once the checklist is done '
        'and the household still has one member', (tester) async {
      await pump(
        tester,
        lists: [_list],
        chores: [_currentChore()],
        expenses: [_expense()],
        prefs: {'hub_quick_start_invited:$groupId': true},
      );

      // The checklist is finished, the house is still empty.
      expect(find.text('Get the house going'), findsNothing);
      expect(find.text('You\'re the only one here'), findsOneWidget);
      expect(find.text('Share invite link'), findsOneWidget);
      expect(find.text('Show code'), findsOneWidget);
      // Quick add is on Home by now: it keeps the one solid button.
      expect(
          find.byWidgetPredicate(
              (w) => w is AppButton && w.variant == AppButtonVariant.solid),
          findsNothing);
    });

    testWidgets('goes once a second member joins', (tester) async {
      await pump(
        tester,
        household: _household(members: 2),
        lists: [_list],
        chores: [_currentChore()],
        expenses: [_expense()],
      );
      expect(find.text('You\'re the only one here'), findsNothing);
    });

    testWidgets('stays quiet while the member count is unknown',
        (tester) async {
      await pump(
        tester,
        household: _household(members: null),
        lists: [_list],
        chores: [_currentChore()],
        expenses: [_expense()],
        prefs: {'hub_quick_start_invited:$groupId': true},
      );
      expect(find.text('You\'re the only one here'), findsNothing);
    });
  });
}

CurrentChore _currentChore() => CurrentChore(
      chore: Chore(
        id: '44444444-4444-4444-4444-444444444444',
        groupId: groupId,
        name: 'Take out the bins',
        rotationType: 'round-robin',
        frequency: 'weekly',
        isActive: true,
        createdAt: DateTime.utc(2026, 1, 2),
        updatedAt: DateTime.utc(2026, 1, 2),
      ),
      dueStatus: 'due',
      assignedToMe: true,
    );

Expense _expense() => Expense(
      id: '55555555-5555-5555-5555-555555555555',
      groupId: groupId,
      payerId: '66666666-6666-6666-6666-666666666666',
      amount: 1200,
      baseAmount: 1200,
      description: 'Groceries',
      category: 'groceries',
      currency: 'EUR',
      date: DateTime.utc(2026, 1, 2),
      createdAt: DateTime.utc(2026, 1, 2),
    );
