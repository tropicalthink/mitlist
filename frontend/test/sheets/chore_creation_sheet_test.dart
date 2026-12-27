import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/sheets/chore_creation_sheet.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/chore_day.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/member_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/chores/support/chores_harness.dart';
import '../support/a11y.dart' show loadAppFonts;
import '../support/memory_db.dart';

/// Writing a chore down, and changing one: everything it can say, in the
/// fewest presses, and nothing that is written ever moves under a finger.
class _Suggestions extends GrocerySuggestionService {
  _Suggestions(super.db) : super(prior: HouseholdPriorService(db));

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

const _alone = [
  GroupMemberProfile(userId: 'me', displayName: 'Sam Ortiz', role: 'member'),
];
const _three = [
  ..._alone,
  GroupMemberProfile(
      userId: aylinId, displayName: 'Aylin Demir', role: 'member'),
  GroupMemberProfile(
      userId: theoId, displayName: 'Theo Laurent', role: 'member'),
];

void main() {
  setUpAll(loadAppFonts);

  late FakeChoreRepo repo;
  late FakeGroupRepo groups;
  late _Suggestions words;
  late AppLocalizations l10n;

  Future<void> still(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    CurrentChore? editing,
    String? title,
    List<GroupMemberProfile> members = _three,
    List<String> zones = const ['Kitchen', 'Bathroom'],
    List<CurrentChore> chores = const [],
    Size size = const Size(390, 844),
    Locale? locale,
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({'current_group_id': choresGroupId});
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = memoryDb();
    addTearDown(db.close);
    words = _Suggestions(db);
    repo = FakeChoreRepo([if (editing != null) editing, ...chores]);
    groups = FakeGroupRepo(Group(
      id: choresGroupId,
      name: 'Lindenstrasse 12',
      memberCount: members.length,
      choreZones: zones,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith((ref) async => 'me'),
          cachedGroupsProvider.overrideWith((ref) async => [groups.group]),
          groupRepositoryProvider.overrideWith((ref) async => groups),
          groupServiceProviderAsync.overrideWith(
              (ref) async => FakeGroupService(const [], false, members)),
          choreServiceProviderAsync
              .overrideWith((ref) async => OfflineChoreService()),
          choreRepositoryProvider.overrideWith((ref) async => repo),
          grocerySeedProvider.overrideWith((ref) async {}),
          grocerySuggestionServiceProvider.overrideWithValue(words),
        ],
        child: MaterialApp(
          theme: MitlistTheme.light,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                l10n = AppLocalizations.of(context)!;
                // The tab bar keeps both, for its badges.
                ref
                  ..watch(cachedGroupsProvider)
                  ..watch(cachedCurrentChoresByGroupProvider(choresGroupId));
                return TextButton(
                  onPressed: () => ChoreCreationSheet.show(
                    context,
                    initialTitle: title,
                    current: editing,
                  ),
                  child: const Text('open'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await still(tester);
    await tester.tap(find.text('open'));
    await still(tester);
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder button() => find
      .descendant(
          of: find.byType(ChoreCreationSheet), matching: find.byType(AppButton))
      .last;

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await still(tester);
  }

  /// Presses a blank of the sentence, then one of its choices.
  Future<void> say(WidgetTester tester, String blank, String choice) async {
    await tap(tester, key('chore-blank-$blank'));
    await tap(tester, find.text(choice).last);
  }

  Future<void> name(WidgetTester tester, String words) async {
    await tester.enterText(key('chore-name'), words);
    await still(tester);
  }

  Future<CreateChoreRequest> add(WidgetTester tester) async {
    await tester.tap(button());
    await still(tester);
    expect(find.byType(ChoreCreationSheet), findsNothing);
    return repo.created.single;
  }

  Future<UpdateChoreRequest> save(WidgetTester tester) async {
    await tester.tap(button());
    await still(tester);
    expect(find.byType(ChoreCreationSheet), findsNothing);
    return repo.updated.last;
  }

  /// What a blank of the sentence says.
  String said(WidgetTester tester, String blank) => tester
      .widget<Text>(find
          .descendant(
              of: key('chore-blank-$blank'), matching: find.byType(Text))
          .first)
      .data!;

  group('the name tells the rest', () {
    testWidgets('a known chore needs nothing but its name', (tester) async {
      await open(tester);
      await name(tester, 'Clean the oven');
      expect(find.bySemanticsLabel('From the name: Every month, Kitchen'),
          findsOneWidget);
      expect(said(tester, 'often'), 'Every month');
      expect(said(tester, 'zone'), 'Kitchen');

      final made = await add(tester);
      expect(made.name, 'Clean the oven');
      expect(made.frequency, 'monthly');
      expect(made.periodInterval, 1);
      expect(made.category, 'Kitchen');
      expect(made.effort, 3);
      expect(made.supplies, isEmpty,
          reason: 'supplies are offered, never added unasked');
      expect(repo.createdParts.single, isEmpty);
    });

    testWidgets('one it does not know comes back every week', (tester) async {
      await open(tester);
      await name(tester, 'Clean the oven');
      await name(tester, 'Call the landlord');
      expect(find.bySemanticsLabel(RegExp('From the name')), findsNothing);
      final made = await add(tester);
      expect(made.frequency, 'weekly');
      expect(made.periodConfig, hasLength(1));
      expect(made.category, isNull);
      expect(made.effort, isNull, reason: 'nobody said, and it counts as 2');
    });

    testWidgets('what was chosen by hand is kept when the name changes',
        (tester) async {
      await open(tester);
      await name(tester, 'Clean the oven');
      await say(tester, 'often', 'Every week');
      await tap(tester, key('chore-add-Effort'));
      await tap(tester, find.text('Quick'));
      await name(tester, 'Clean the oven and hob');
      final made = await add(tester);
      expect(made.frequency, 'weekly');
      expect(made.effort, 1);
      expect(made.category, 'Kitchen');
    });

    testWidgets('alone nobody asks who, nor how big it is', (tester) async {
      await open(tester, members: _alone);
      await name(tester, 'Call the landlord');
      expect(key('chore-blank-who'), findsNothing);
      expect(key('chore-add-Effort'), findsNothing);
      expect((await add(tester)).effort, isNull);
    });
  });

  group('how often, and which day', () {
    testWidgets('it goes on the day with the least on it', (tester) async {
      await open(tester, chores: [
        for (final day in choreWeekdays)
          if (day != 'friday') rhythmChore(day, 'About $day', weekdays: [day]),
      ]);
      await name(tester, 'Tidy the shed');
      expect(said(tester, 'day'), 'Friday');
      expect((await add(tester)).periodConfig, ['friday']);
    });

    testWidgets('that day is right from the first frame', (tester) async {
      final free = choreWeekdays[(DateTime.now().weekday + 2) % 7];
      await open(tester, chores: [
        for (final day in choreWeekdays)
          if (day != free) rhythmChore(day, 'About $day', weekdays: [day]),
      ]);
      final settled = said(tester, 'day');
      await tester.binding.handlePopRoute();
      await still(tester);
      await tester.tap(find.text('open'));
      await tester.pump();
      expect(said(tester, 'day'), settled);
      expect(settled.toLowerCase(), free);
    });

    testWidgets('one press moves its day, the next ones add', (tester) async {
      await open(tester,
          editing: rhythmChore('c', 'Tidy the shed', weekdays: ['monday']));
      await say(tester, 'day', 'Thu');
      expect(said(tester, 'day'), 'Thursday');
      await tap(tester, find.text('Mon'));
      expect(said(tester, 'day'), 'Mon and Thu');
      expect((await save(tester)).periodConfig, ['monday', 'thursday']);
    });

    testWidgets('one that had no day is not put on one by an edit',
        (tester) async {
      await open(tester, editing: rhythmChore('c', 'Tidy the shed'));
      expect(said(tester, 'day'), 'No set day');
      expect((await save(tester)).periodConfig, isEmpty);
    });

    testWidgets('every three weeks is two presses', (tester) async {
      await open(tester);
      await name(tester, 'Tidy the shed');
      await say(tester, 'often', 'Another rhythm');
      final made = await add(tester);
      expect((made.frequency, made.periodInterval), ('weekly', 3));
    });

    testWidgets('"every" agrees with what it counts, in German and French',
        (tester) async {
      await open(tester,
          locale: const Locale('de'),
          editing: rhythmChore('c', 'Blumen', frequency: 'yearly'));
      await tap(tester, key('chore-blank-often'));
      expect(find.text('Jeden Tag'), findsOneWidget);
      expect(find.text('Jedes Jahr'), findsWidgets);
      expect(find.text('Jede Tag'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await open(tester,
          locale: const Locale('fr'),
          editing: rhythmChore('c', 'Plantes', interval: 5));
      await tap(tester, key('chore-blank-often'));
      expect(find.text('Toutes les 5 semaines'), findsWidgets);
      expect(find.text('Tous les 5 jours'), findsOneWidget);
    });
  });

  group('who', () {
    testWidgets('takes turns, unless somebody says otherwise', (tester) async {
      await open(tester);
      await name(tester, 'Bins');
      expect(said(tester, 'who'), 'Everyone');
      expect(said(tester, 'order'), 'Take turns');
      await say(tester, 'order', 'Least done');
      expect(said(tester, 'order'), 'Least done');
      final made = await add(tester);
      expect(made.assignmentType, 'who-least-did-first');
      expect(made.assignmentConfig, isEmpty);
    });

    testWidgets('one person\'s has no order', (tester) async {
      await open(tester);
      await name(tester, 'Bins');
      await say(tester, 'who', 'Aylin');
      expect(said(tester, 'who'), 'Always Aylin');
      expect(key('chore-blank-order'), findsNothing);
      final made = await add(tester);
      expect(made.assignmentType, 'round-robin');
      expect(made.assignmentConfig, [aylinId]);
    });

    testWidgets('everybody picked one by one is everyone', (tester) async {
      await open(tester);
      await name(tester, 'Bins');
      await tap(tester, key('chore-blank-who'));
      for (final person in ['Aylin', 'Theo']) {
        await tap(tester, find.text(person).last);
      }
      expect(said(tester, 'who'), 'Aylin and Theo');
      await tap(tester, find.text('You').last);
      expect(said(tester, 'who'), 'Everyone');
      expect((await add(tester)).assignmentConfig, isEmpty);
    });

    testWidgets('it can wait for whoever gets to it, in German at 360 wide',
        (tester) async {
      await open(tester,
          locale: const Locale('de'), size: const Size(360, 780));
      await name(tester, 'Regal aufräumen');
      await say(tester, 'who', 'Wer dazu kommt');
      final made = await add(tester);
      expect(made.assignmentType, 'no-assignment');
      expect(made.assignmentConfig, isEmpty);
    });

    testWidgets('a big household is searched', (tester) async {
      const names = ['Ines', 'Jonas', 'Kaito', 'Lea', 'Mira', 'Nils'];
      String idOf(int i) =>
          '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}';
      await open(tester, members: [
        for (var i = 0; i < 30; i++)
          GroupMemberProfile(
            userId: idOf(i),
            displayName: '${names[i % names.length]} ${i ~/ names.length + 1}',
            role: 'member',
          ),
      ]);
      await name(tester, 'Bins');
      await tap(tester, key('chore-blank-who'));
      expect(find.byType(MemberSearchField), findsOneWidget);
      expect(find.text('Lea 4'), findsNothing);
      await tester.enterText(find.byType(MemberSearchField), 'lea');
      await still(tester);
      await tap(tester, find.text('Lea 4'));
      await tester.enterText(find.byType(MemberSearchField), '');
      await still(tester);
      expect(find.text('Lea 4'), findsWidgets, reason: 'still in view');
      // Lea 4 is the 22nd.
      expect((await add(tester)).assignmentConfig, [idOf(21)]);
    });
  });

  group('zones are the household\'s', () {
    testWidgets('picked, and taken away again', (tester) async {
      await open(tester);
      await name(tester, 'Call the landlord');
      await tap(tester, key('chore-add-Zone'));
      await tap(tester, key('chore-zone-Bathroom'));
      expect(said(tester, 'zone'), 'Bathroom');
      await tap(tester, key('chore-blank-zone'));
      await tap(tester, key('chore-zone-Bathroom'));
      expect(key('chore-blank-zone'), findsNothing);
      expect((await add(tester)).category, isNull);
    });

    testWidgets('a new one is made where it is needed', (tester) async {
      await open(tester, zones: const []);
      await name(tester, 'Sweep the steps');
      await tap(tester, key('chore-add-Zone'));
      await tap(tester, find.text(l10n.sheetGroupSettingsAddZone));
      await tester.enterText(find.byType(TextField).last, 'Stairwell');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await still(tester);
      expect(groups.savedZones.single, ['Stairwell']);
      expect(said(tester, 'zone'), 'Stairwell');
      expect((await add(tester)).category, 'Stairwell');
    });

    testWidgets('one that is there is picked, however it is written',
        (tester) async {
      await open(tester);
      await name(tester, 'Call the landlord');
      await tap(tester, key('chore-add-Zone'));
      await tap(tester, find.text(l10n.sheetGroupSettingsAddZone));
      await tester.enterText(find.byType(TextField).last, 'bathroom');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await still(tester);
      expect(groups.savedZones, isEmpty);
      expect(said(tester, 'zone'), 'Bathroom');
    });

    testWidgets('held, one is removed, after a question', (tester) async {
      await open(tester);
      await tap(tester, key('chore-add-Zone'));
      await tester.longPress(key('chore-zone-Bathroom'));
      await still(tester);
      await tester.tap(find.text(l10n.commonRemove));
      await still(tester);
      expect(groups.savedZones.single, ['Kitchen']);
      expect(key('chore-zone-Bathroom'), findsNothing);
    });
  });

  group('subtasks are written like a list', () {
    /// The lines, the empty one included.
    List<String> lines(WidgetTester tester) => [
          for (final field in tester.widgetList<TextField>(find.descendant(
              of: key('chore-line-parts'), matching: find.byType(TextField))))
            field.controller!.text,
        ];
    Finder line(int i) => find
        .descendant(
            of: key('chore-line-parts'), matching: find.byType(TextField))
        .at(i);

    testWidgets('Return goes on, what is half typed counts too',
        (tester) async {
      await open(tester);
      await name(tester, 'Clean the kitchen');
      await tap(tester, key('chore-add-Subtasks'));
      expect(lines(tester), ['']);
      await tester.enterText(line(0), 'Hob');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await still(tester);
      expect(lines(tester), ['Hob', '']);
      expect(tester.widget<TextField>(line(1)).focusNode!.hasFocus, isTrue);
      await tester.enterText(line(1), 'Sink');
      await still(tester);
      await add(tester);
      expect(repo.createdParts.single, ['Hob', 'Sink']);
    });

    testWidgets('several pasted are several, and an emptied one goes',
        (tester) async {
      await open(tester);
      await name(tester, 'Clean the kitchen');
      await tap(tester, key('chore-add-Subtasks'));
      await tester.enterText(line(0), 'Hob\nSink\n\nBins');
      await still(tester);
      expect(lines(tester), ['Hob', 'Sink', 'Bins', '']);
      await tester.enterText(line(1), '');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await still(tester);
      expect(lines(tester), ['Hob', 'Bins', '']);
      await add(tester);
      expect(repo.createdParts.single, ['Hob', 'Bins']);
    });

    testWidgets('the usual ones are one press each', (tester) async {
      await open(tester);
      await name(tester, 'Clean the bathroom');
      await tap(tester, key('chore-add-Subtasks'));
      final ideas = find.byWidgetPredicate((widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('chore-idea-'));
      expect(ideas, findsWidgets);
      final idea = (tester.widget(ideas.first).key! as ValueKey<String>)
          .value
          .substring('chore-idea-'.length);
      await tap(tester, ideas.first);
      expect(lines(tester), [idea, '']);
      expect(key('chore-idea-$idea'), findsNothing);
      await add(tester);
      expect(repo.createdParts.single, [idea]);
    });
  });

  group('supplies', () {
    testWidgets('typed with commas, and the last one half typed',
        (tester) async {
      await open(tester);
      await name(tester, 'Clean the oven');
      await tap(tester, key('chore-add-Supplies'));
      await tester.enterText(key('chore-supply'), 'Dish soap, spon');
      await still(tester);
      expect(key('chore-supply-Dish soap'), findsOneWidget);
      expect(words.context, GrocerySuggestionContext.choreSupply);
      expect((await add(tester)).supplies, ['Dish soap', 'spon']);
    });

    testWidgets('the usual ones are offered', (tester) async {
      await open(tester);
      await name(tester, 'Clean the oven');
      await tap(tester, key('chore-add-Supplies'));
      await tap(tester, key('chore-idea-Oven cleaner'));
      expect((await add(tester)).supplies, ['Oven cleaner']);
    });

    testWidgets('one pressed is words again, where it stood', (tester) async {
      await open(tester);
      await name(tester, 'Clean the oven');
      await tap(tester, key('chore-add-Supplies'));
      await tester.enterText(key('chore-supply'), 'Soap, Rags, ');
      await still(tester);
      await tap(tester, key('chore-supply-Soap'));
      expect(tester.widget<TextField>(key('chore-supply')).controller!.text,
          'Soap');
      await tester.enterText(key('chore-supply'), 'Dish soap');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await still(tester);
      expect((await add(tester)).supplies, ['Dish soap', 'Rags']);
    });
  });

  group('changing one', () {
    final plants = rhythmChore(
      'c',
      'Water plants',
      notes: 'Balcony too',
      interval: 2,
      weekdays: const ['tuesday'],
      category: 'Plants',
      supplies: const ['Watering can'],
      people: const [aylinId, theoId],
      parts: const [
        ('Balcony', null, Duration.zero),
        ('Kitchen sill', null, Duration.zero),
      ],
    );

    testWidgets('everything it does not touch goes back as it was',
        (tester) async {
      await open(tester, editing: plants);
      await name(tester, 'Water all plants');
      final to = await save(tester);
      expect(to.name, 'Water all plants');
      expect(to.description, 'Balcony too');
      expect(to.rotationType, 'sequential');
      expect((to.frequency, to.periodInterval), ('weekly', 2));
      expect(to.periodConfig, ['tuesday']);
      expect(to.assignmentType, 'round-robin');
      expect(to.assignmentConfig, [aylinId, theoId]);
      expect(to.supplies, ['Watering can']);
      expect(to.category, 'Plants');
      expect(repo.rewritten, isEmpty, reason: 'its subtasks are as they were');
    });

    testWidgets('its subtasks: one renamed, one gone, one new; and undone',
        (tester) async {
      await open(tester, editing: plants);
      final lines = find.descendant(
          of: key('chore-line-parts'), matching: find.byType(TextField));
      await tester.enterText(lines.at(0), 'Balcony, both sides');
      await tester.enterText(lines.at(1), '');
      await tester.enterText(lines.at(2), 'Bathroom');
      await still(tester);
      await save(tester);
      expect(repo.rewritten.single.lines, [
        (id: 'c-0', title: 'Balcony, both sides'),
        (id: null, title: 'Bathroom'),
      ]);
      expect(repo.rewritten.single.removed, ['c-1']);

      await tester.tap(find.text(l10n.commonUndo));
      await still(tester);
      expect(repo.updated.last.name, 'Water plants');
      expect(repo.rewritten.last.lines, [
        (id: 'c-0', title: 'Balcony'),
        (id: null, title: 'Kitchen sill'),
      ]);
      expect(repo.rewritten.last.removed, ['made-1']);
    });

    testWidgets('notes emptied are told as emptied', (tester) async {
      await open(tester, editing: plants);
      await tester.enterText(key('chore-notes'), '');
      expect((await save(tester)).description, '');
    });

    testWidgets('supplies the server did not say are not cleared',
        (tester) async {
      final chore = rhythmChore('c', 'Tidy the shed').chore;
      await open(
        tester,
        editing: CurrentChore(
          chore: Chore(
            id: 'c',
            groupId: chore.groupId,
            name: chore.name,
            rotationType: 'none',
            frequency: 'weekly',
            isActive: true,
            suppliesKnown: false,
            createdAt: chore.createdAt,
            updatedAt: chore.updatedAt,
          ),
          dueStatus: 'later',
          assignedToMe: false,
        ),
      );
      expect((await save(tester)).supplies, isNull);
    });

    testWidgets('what only an older app asks for is left as it is',
        (tester) async {
      final chore = rhythmChore('c', 'Tidy the shed').chore;
      await open(
        tester,
        editing: CurrentChore(
          chore: Chore(
            id: 'c',
            groupId: chore.groupId,
            name: chore.name,
            rotationType: 'none',
            frequency: 'weekly',
            trackDateOnly: true,
            rollover: true,
            isActive: true,
            createdAt: chore.createdAt,
            updatedAt: chore.updatedAt,
          ),
          dueStatus: 'later',
          assignedToMe: false,
        ),
      );
      final to = await save(tester);
      expect(to.rollover, isTrue);
      expect(to.trackDateOnly, isTrue);
    });
  });

  testWidgets('added, it can be taken back from the toast', (tester) async {
    await open(tester);
    await name(tester, 'Bins');
    await add(tester);
    expect(find.text(l10n.choreCreationChoreAdded), findsOneWidget);
    await tester.tap(find.text(l10n.commonUndo));
    await still(tester);
    expect(repo.calls, contains('delete local-1'));
  });

  testWidgets('without a name nothing is added; the name is asked for',
      (tester) async {
    await open(tester);
    FocusManager.instance.primaryFocus?.unfocus();
    await still(tester);
    await tester.tap(button());
    await still(tester);
    expect(repo.created, isEmpty);
    expect(
        tester
            .widget<TextField>(find.descendant(
                of: find.byType(ChoreCreationSheet),
                matching: find.byType(TextField)))
            .focusNode!
            .hasFocus,
        isTrue);
  });

  testWidgets('two quick presses add it once', (tester) async {
    await open(tester);
    await name(tester, 'Bins');
    await tester.tap(button());
    await tester.tap(button(), warnIfMissed: false);
    await still(tester);
    expect(repo.created, hasLength(1));
  });

  testWidgets('half written, it is not thrown away by a slip', (tester) async {
    await open(tester);
    await name(tester, 'Bins');
    await tester.tapAt(const Offset(195, 10));
    await still(tester);
    expect(find.byType(ChoreCreationSheet), findsOneWidget);
  });

  // The brief's bar: the sentence stays where it is by the pixel while its
  // choices come and go under it, in each frame, in every language and size.
  for (final (locale, size, scale) in const [
    ('en', Size(390, 844), 1.0),
    ('de', Size(360, 780), 1.0),
    ('es', Size(360, 780), 1.0),
    ('nl', Size(360, 780), 1.0),
    ('fr', Size(360, 780), 1.0),
    ('fr', Size(360, 640), 1.3),
  ]) {
    testWidgets('nothing written moves when it is pressed ($locale, $scale)',
        (tester) async {
      await open(
        tester,
        locale: Locale(locale),
        size: size,
        textScale: scale,
        editing: rhythmChore('c', 'Tidy the shed',
            weekdays: const ['monday'], category: 'Kitchen'),
      );
      const said = ['often', 'day', 'who', 'order', 'zone'];
      final page = find
          .ancestor(of: key('chore-name'), matching: find.byType(Scrollable))
          .first;
      Map<String, Offset> places() => {
            for (final line in ['chore-name', ...said.map(_blank)])
              line: tester.getTopLeft(key(line)),
          };
      for (final blank in said) {
        await tester.ensureVisible(key(_blank(blank)));
        await still(tester);
        final before = places();
        // Closed or open, and in every frame between.
        for (var press = 0; press < 2; press++) {
          await tester.tap(key(_blank(blank)));
          final scrolled = tester.state<ScrollableState>(page).position.pixels;
          for (var frame = 0; frame < 30; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            // It only ever moves to keep the pressed words in sight.
            final by =
                tester.state<ScrollableState>(page).position.pixels - scrolled;
            if (size.height > 700) expect(by, 0, reason: '$blank, $frame');
            for (final MapEntry(:key, :value) in places().entries) {
              expect(value.dy + by, moreOrLessEquals(before[key]!.dy),
                  reason: '$key while $blank is pressed, frame $frame');
              expect(value.dx, moreOrLessEquals(before[key]!.dx));
            }
          }
          if (press == 0 && size.height < 700) {
            await tester.ensureVisible(key(_blank(blank)));
            await still(tester);
            before.addAll(places());
          }
        }
      }
    });
  }

  testWidgets('with the keyboard up the button is there, and so is the line',
      (tester) async {
    await open(tester, size: const Size(360, 640));
    await name(tester, 'Clean the kitchen');
    await tap(tester, key('chore-add-Subtasks'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await still(tester);
    final top = 640 - 280.0;
    for (var i = 0; i < 6; i++) {
      final line = find
          .descendant(
              of: key('chore-line-parts'), matching: find.byType(TextField))
          .at(i);
      await tester.enterText(line, 'Part $i');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await still(tester);
      final writing = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.focusNode!.hasFocus);
      expect(tester.getBottomLeft(writing).dy, lessThanOrEqualTo(top),
          reason: 'line $i');
      expect(tester.getBottomLeft(button()).dy, lessThanOrEqualTo(top));
      expect(tester.getTopLeft(writing).dy, greaterThan(0));
    }
  });

  testWidgets('with keys alone: Enter opens the choices, Escape closes them',
      (tester) async {
    await open(tester, editing: rhythmChore('c', 'Tidy the shed'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    Future<void> until(bool Function() there) async {
      for (var i = 0; i < 30 && !there(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(there(), isTrue);
    }

    bool on(Finder what) {
      final at = FocusManager.instance.primaryFocus?.context;
      return at != null &&
          find
              .descendant(
                  of: what, matching: find.byElementPredicate((e) => e == at))
              .evaluate()
              .isNotEmpty;
    }

    await until(() => on(key('chore-blank-often')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await still(tester);
    expect(find.text('Every day'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await still(tester);
    expect(find.text('Every day'), findsNothing);
    expect(find.byType(ChoreCreationSheet), findsOneWidget);
  });

  testWidgets('a screen reader hears each part with what it is',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, editing: rhythmChore('c', 'Tidy the shed'));
    expect(find.bySemanticsLabel('How often: Every week'), findsOneWidget);
    expect(find.bySemanticsLabel('Who: Everyone'), findsOneWidget);
    semantics.dispose();
  });
}

String _blank(String name) => 'chore-blank-$name';
