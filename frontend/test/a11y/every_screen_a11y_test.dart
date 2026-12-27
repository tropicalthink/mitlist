import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/screens/auth/handover_screen.dart';
import 'package:mitlist/screens/auth/login_screen.dart';
import 'package:mitlist/screens/auth/onboarding_screen.dart';
import 'package:mitlist/screens/auth/reset_password_screen.dart';
import 'package:mitlist/screens/auth/signup_screen.dart';
import 'package:mitlist/screens/auth/verify_email_screen.dart';
import 'package:mitlist/screens/auth/welcome_screen.dart';
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/screens/chores/chore_starter_screen.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/screens/home/activity_feed_screen.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/lists/invite_code_screen.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';
import 'package:mitlist/screens/money/month_spending_screen.dart';
import 'package:mitlist/screens/money/recurring_expenses_screen.dart';
import 'package:mitlist/screens/money/split_by_item_screen.dart';
import 'package:mitlist/screens/notifications/notification_preferences_screen.dart';
import 'package:mitlist/screens/notifications/notifications_screen.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_screen.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/cookbooks_screen.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/screens/scanner/scan_review_screen.dart';
import 'package:mitlist/screens/shopping/shopping_trip_screen.dart';
import 'package:mitlist/screens/you/about_screen.dart';
import 'package:mitlist/screens/you/account_screen.dart';
import 'package:mitlist/screens/you/handover_code_screen.dart';
import 'package:mitlist/screens/you/household_settings_screen.dart';
import 'package:mitlist/screens/you/shared_calendars_screen.dart';
import 'package:mitlist/screens/you/your_data_screen.dart';
import 'package:mitlist/services/scan/resolve_result.dart';
import 'package:mitlist/services/scan/scan_models.dart';
import 'package:mitlist/sheets/chore_creation_sheet.dart';
import 'package:mitlist/sheets/chore_zones_sheet.dart';
import 'package:mitlist/sheets/create_household_sheet.dart';
import 'package:mitlist/sheets/create_list_sheet.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/sheets/handover_code_sheet.dart';
import 'package:mitlist/sheets/invite_household_sheet.dart';
import 'package:mitlist/sheets/join_household_sheet.dart';
import 'package:mitlist/sheets/moved_out_sheet.dart';
import 'package:mitlist/sheets/plan_recipe_sheet.dart';
import 'package:mitlist/sheets/recipe_add_to_list_sheet.dart';
import 'package:mitlist/utils/line_split.dart';
import 'package:mitlist/widgets/fitting_title.dart';
import 'package:mitlist/widgets/pinwall/pinwall_composer.dart';

import '../support/a11y.dart';
import '../support/fake_network.dart';
import '../support/full_household.dart';
import '../support/hard_household.dart';
import '../support/offline_app.dart';
import '../support/semantics_audit.dart';

// Every main screen and sheet of a household in use, in German on a 360 dp
// phone: each control has one name, said once, a role, a way in with Tab and
// 44 dp to hit; at 200 % text nothing overflows.

typedef _Screen = ({
  String name,
  Widget Function(FullHousehold home) build,
  Future<void> Function(BuildContext context, FullHousehold home)? open,
  // What to press first, to get there from the screen.
  List<Finder Function()> press,
  Cleaning cleaning,
});

_Screen _screen(String name, Widget Function(FullHousehold) build) =>
    _pressed(name, build, const []);

_Screen _pressed(String name, Widget Function(FullHousehold) build,
        List<Finder Function()> press) =>
    (
      name: name,
      build: build,
      open: null,
      press: press,
      cleaning: Cleaning.unknown,
    );

/// The Chores tab of a household with a cleaning plan, or one to be had.
_Screen _cleaning(String name, List<Finder Function()> press,
        {Cleaning cleaning = Cleaning.running}) =>
    (
      name: name,
      build: (_) => const ChoresScreen(),
      open: null,
      press: press,
      cleaning: cleaning,
    );

_Screen _sheet(
        String name, Future<void> Function(BuildContext, FullHousehold) open) =>
    (
      name: name,
      build: (_) => const _Behind(),
      open: open,
      press: const [],
      cleaning: Cleaning.unknown,
    );

final _screens = <_Screen>[
  _screen('Home', (_) => const HouseholdHubScreen()),
  _screen('Lists', (_) => const ListsScreen()),
  _screen(
      'List',
      (_) => const ListDetailScreen(
          listId: Household.listId, initialListName: Household.listName)),
  _screen('Shopping trip', (_) => const ShoppingTripScreen()),
  _screen('Money', (_) => const ExpensesScreen()),
  _screen(
      'Month',
      (_) => const MonthSpendingScreen(
          groupId: Household.groupId, currency: 'EUR')),
  _screen('Repeating', (_) => const RecurringExpensesScreen()),
  _screen('Chores', (_) => const ChoresScreen()),
  _screen('Recipes', (_) => const RecipesScreen()),
  _screen(
      'Recipe', (_) => const RecipeDetailScreen(recipeId: Household.recipeId)),
  _screen('Recipe form', (_) => const RecipeCreationScreen(startManual: true)),
  _screen(
      'Cook mode',
      (home) => CookModeScreen(
            recipeId: Household.recipeId,
            recipe: Recipe.fromJson(home.recipe),
            ingredients: [
              for (final i in home.ingredients) RecipeIngredient.fromJson(i),
            ],
            steps: [for (final s in home.steps) RecipeStep.fromJson(s)],
          )),
  _screen('Meal plan', (_) => const MealPlanScreen(groupId: Household.groupId)),
  _screen('Calendar', (_) => const CalendarScreen()),
  _screen(
      'Pinwall',
      (home) => PinwallBoardScreen(
            groupId: Household.groupId,
            me: null,
            posts: [for (final p in home.posts) PinwallPost.fromJson(p)],
          )),
  _screen('Feed', (_) => const ActivityFeedScreen(groupId: Household.groupId)),
  _screen('Notifications', (_) => const NotificationsScreen()),
  _screen(
      'Notification switches', (_) => const NotificationPreferencesScreen()),
  _screen('You', (_) => const AccountScreen()),
  _screen('Household settings',
      (_) => const HouseholdSettingsScreen(groupId: Household.groupId)),
  _screen('Shared calendars', (_) => const SharedCalendarsScreen()),
  _screen('Your data', (_) => const YourDataScreen()),
  _screen('About', (_) => const AboutScreen()),
  for (final from in HandoverFrom.values)
    _screen('Other device ${from.name}', (_) => HandoverCodeScreen(from: from)),
  _screen(
      'From the other device', (_) => const HandoverScreen(code: 'K7PM-3XQD')),
  _screen('Welcome', (_) => const WelcomeScreen()),
  _screen('Login', (_) => const LoginScreen()),
  _screen('Sign up', (_) => const SignupScreen()),
  _sheet('New expense', (c, _) => ExpenseCreationSheet.show(c)),
  _sheet('New chore', (c, _) => ChoreCreationSheet.show(c)),
  _sheet('New list', (c, _) => CreateListSheet.show(c)),
  _sheet('Invite',
      (c, _) => InviteHouseholdSheet.show(c, groupId: Household.groupId)),
  _sheet('Join', (c, _) => JoinHouseholdSheet.show(c)),
  _sheet(
      'Plan recipe',
      (c, home) => PlanRecipeSheet.show(c,
          recipe: Recipe.fromJson(home.recipe), servings: 2)),
  _sheet('New note',
      (c, _) => PinwallComposer.show(c, groupId: Household.groupId, me: null)),
  _pressed(
      'Line being edited',
      (_) => const ListDetailScreen(
          listId: Household.listId, initialListName: Household.listName),
      [() => find.textContaining('Vollkornbrot')]),
  _pressed('Settle up', (_) => const ExpensesScreen(),
      [() => find.text('Ausgleich')]),
  _pressed('Expense', (_) => const ExpensesScreen(),
      [() => find.textContaining('Market run')]),
  _pressed('Chore', (_) => const ChoresScreen(),
      [() => find.textContaining('Take out the bins')]),
  _cleaning('Chores done lately', [() => find.text('Zuletzt erledigt')],
      cleaning: Cleaning.offered),
  _cleaning('Every chore', [() => find.byKey(const ValueKey('chores-rest'))],
      cleaning: Cleaning.offered),
  _cleaning('Cleaning plan', const []),
  _cleaning(
      'An area this week', [_planned('cell-${FullHousehold.areaId(1)}-0')]),
  _cleaning(
      'An area next week', [_planned('cell-${FullHousehold.areaId(0)}-1')]),
  _cleaning('New cleaning plan', [() => find.text('Putzplan anlegen')],
      cleaning: Cleaning.offered),
  _cleaning('Cleaning plan being changed', [() => find.text('Ändern')]),
  for (final blank in const ['every', 'day', 'who'])
    _cleaning('Cleaning plan $blank',
        [() => find.text('Ändern'), _planned('blank-$blank')]),
  _cleaning('An area being changed', [
    () => find.text('Ändern'),
    _planned('name-${FullHousehold.areaId(1)}'),
  ]),
  _pressed(
      'Month view', (_) => const CalendarScreen(), [() => find.text('Monat')]),
  _pressed('Households', (_) => const HouseholdHubScreen(),
      [() => find.byType(FittingTitle)]),
  _pressed('Payment', (_) => const ExpensesScreen(),
      [() => find.text('Ausgleich'), () => find.text('Eintragen')]),
  _pressed('Why this balance', (_) => const ExpensesScreen(),
      [() => find.byKey(const ValueKey('expense-balance-amount'))]),
  _pressed(
      'List menu',
      (_) => const ListDetailScreen(
          listId: Household.listId, initialListName: Household.listName),
      [() => find.byTooltip('Listenoptionen')]),
  _screen(
      'Code to say',
      (_) => const InviteCodeScreen(
          groupId: Household.groupId, householdName: Household.name)),
  _screen(
      'Split by item',
      (home) => SplitByItemScreen(
            lines: const [
              ExpenseLine('Hafermilch Barista Edition', 289),
              ExpenseLine('Proteinriegel', 450),
            ],
            members: [
              for (final m in home.members) GroupMemberProfile.fromJson(m),
            ],
            initial: const [
              {Household.me, Household.sam},
              {Household.sam},
            ],
            totalCents: 739,
            currency: 'EUR',
          )),
  _screen('Cookbooks', (_) => const CookbooksScreen()),
  _screen('Chore starter',
      (_) => const ChoreStarterScreen(groupId: Household.groupId)),
  _screen('Set up', (_) => const OnboardingScreen()),
  _screen('New password', (_) => const ResetPasswordScreen()),
  _screen('Proof of email', (_) => const VerifyEmailScreen()),
  // Lines read well, half and badly, one crossed out, one that is on the list.
  _screen('Scan check', (_) => _scanCheck),
  _pressed(
      'Scan check in hand', (_) => _scanCheck, [() => find.text('Eintippen')]),
  _sheet('Code from the other device', (c, _) => showHandoverCodeSheet(c)),
  _sheet('New household', (c, _) => CreateHouseholdSheet.show(c)),
  _sheet('Moved out', (c, _) => MovedOutSheet.show(c, name: 'Sam')),
  _sheet(
      'Zones', (c, _) => ChoreZonesSheet.show(c, groupId: Household.groupId)),
  _sheet(
      'Recipe to list',
      (c, home) => RecipeAddToListSheet.show(c,
              recipeId: Household.recipeId,
              recipeTitle: Household.recipe,
              recipeServings: 2,
              ingredients: [
                for (final i in home.ingredients) RecipeIngredient.fromJson(i),
              ])),
];

Finder Function() _planned(String key) =>
    () => find.byKey(ValueKey('plan-$key'));

final _scanCheck = ScanReviewScreen(
  scanResult: GroceryScanResult(
    imageBytes: _paper,
    items: [
      for (final (i, (name, level)) in const [
        ('Vollkornbrot', ConfidenceLevel.autoAccept),
        ('Waschpulver Wattestäbchen', ConfidenceLevel.autoAccept),
        ('Kräuter', ConfidenceLevel.review),
        ('Schwamm für Besteck', ConfidenceLevel.ask),
      ].indexed)
        GroceryPrediction(
          id: name,
          rawText: name,
          itemName: name,
          displayName: name,
          quantity: i == 1 ? 2 : 1,
          confidenceLevel: level,
          place: OcrPlace(120, 80.0 + i * 60, 160, 40, 0.05),
          alternatives: const [ResolveAlternative(displayName: 'Schwämme')],
        ),
    ],
    ignored: const [
      GroceryPrediction(
        id: 'out',
        rawText: 'Tomaten',
        itemName: 'Tomaten',
        displayName: 'Tomaten',
        markStatus: MarkStatus.crossedOut,
        place: OcrPlace(120, 340, 160, 40, 0.05),
      ),
    ],
  ),
  groupId: Household.groupId,
  userId: Household.me,
  targetListId: Household.listId,
  targetListName: Household.listName,
);

final _paper = Uint8List.fromList(img.encodePng(
    img.Image(width: 300, height: 400)..clear(img.ColorRgb8(240, 240, 235))));

/// What is as it should be.
const _known = [
  // A sheet's handle, for screen readers only: keys have Escape, a mouse the
  // page beside the sheet.
  '"Schließen" at 1,',
  // Links in the middle of a sentence are as tall as its lines.
  'small: "Nutzungsbedingungen"',
  'small: "Datenschutzerklärung"',
];

class _Behind extends StatelessWidget {
  const _Behind();

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.expand());
}

Future<void> _open(
    WidgetTester tester, OfflineApp app, FullHousehold home, _Screen screen,
    {TransitionBuilder? wrap, required Size size, bool dark = false}) async {
  app.net.link = const Healthy();
  app.connectivity.setOnline(true);
  // What the app asks the window for its size, not only the canvas.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await app.open(tester, screen.build(home),
      locale: a11yLocale, wrap: wrap, size: size, dark: dark);
  // A photo is decoded outside the test's clock.
  if (screen.name.startsWith('Scan')) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  }
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  for (final press in screen.press) {
    if (screen.cleaning != Cleaning.unknown) {
      // Under the note, which is taller than a phone at large text.
      for (var i = 0; i < 20 && press().evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ChoresScreen), const Offset(0, -300));
        await tester.pump();
      }
      await tester.ensureVisible(press().first);
      await tester.pump();
    }
    await tester.tap(press().first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }
  if (screen.open case final open?) {
    open(tester.element(find.byType(_Behind)), home).ignore();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }
}

void main() {
  final only = Platform.environment['A11Y_ONLY']?.split(',');
  setUpAll(loadAppFonts);
  setUp(() {
    OfflineApp.setUpPlatform();
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => Directory.systemTemp.path);
  });

  for (final screen in _screens) {
    if (only != null && !only.contains(screen.name)) continue;
    for (final dark in [false, true]) {
      testWidgets(
          '${screen.name} can be heard and worked with keys'
          '${dark ? ' (dark)' : ''}', (tester) async {
        final semantics = tester.ensureSemantics();
        final home = FullHousehold()..cleaning = screen.cleaning;
        final app = OfflineApp(server: home);
        // Tall, so what a phone shows by scrolling is there at once.
        await _open(tester, app, home, screen,
            size: const Size(360, 2000), dark: dark);
        if (Platform.environment['A11Y_SPEAK'] != null && !dark) {
          for (final line in spoken(tester)) {
            // ignore: avoid_print
            print('SAY|${screen.name}|$line');
          }
        }
        final problems = auditSemantics(tester, allow: _known);
        for (final p in problems) {
          // ignore: avoid_print
          print('A11Y|${screen.name}|$p');
        }
        final replaced =
            dark ? const <String>[] : await fieldsReplacedByTyping(tester);
        semantics.dispose();
        await app.dispose(tester);
        expect(problems, isEmpty);
        expect(replaced, isEmpty, reason: 'typing makes these new fields');
      });
    }

    testWidgets('${screen.name} holds German at 200 % on 360 dp',
        (tester) async {
      final home = FullHousehold()..cleaning = screen.cleaning;
      final app = OfflineApp(server: home);
      final (overflows, done) = catchOverflows();
      addTearDown(done);
      await _open(tester, app, home, screen,
          wrap: largeText, size: const Size(360, 800));
      final cut = cutTexts(tester);
      final broken = brokenWords(tester);
      final bars = tallFootBars(tester);
      final sums = cutSums(tester);
      done();
      for (final o in overflows) {
        // ignore: avoid_print
        print('OVER|${screen.name}|$o');
      }
      for (final c in cut) {
        // ignore: avoid_print
        print('CUT|${screen.name}|$c');
      }
      for (final b in broken) {
        // ignore: avoid_print
        print('BROKEN|${screen.name}|$b');
      }
      await app.dispose(tester);
      expect(overflows, isEmpty);
      expect(sums, isEmpty);
      expect(broken, isEmpty);
      expect(bars, isEmpty);
    });

    // The names a household gives are its own: as long and as odd as they
    // come, at both text sizes.
    for (final hard in Hard.values) {
      for (final large in [false, true]) {
        testWidgets(
            '${screen.name} holds ${hard.name} names'
            '${large ? ' at 200 %' : ''}', (tester) async {
          final home = HardHousehold(hard)..cleaning = screen.cleaning;
          final app = OfflineApp(server: home);
          final (overflows, done) = catchOverflows();
          addTearDown(done);
          await _open(tester, app, home, screen,
              wrap: large ? largeText : null, size: const Size(360, 800));
          done();
          for (final o in overflows) {
            // ignore: avoid_print
            print('HARD|${screen.name}|${hard.name}|$large|$o');
          }
          await app.dispose(tester);
          expect(overflows, isEmpty);
        });
      }
    }
  }
}
