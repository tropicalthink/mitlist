import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/services/cook_timer_alarms.dart';
import 'package:mitlist/services/prompt_budget.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone's alarms as the OS keeps them: one per id, a new one with the
/// same id replaces the old.
class _FakeAlarms implements CookTimerAlarms {
  _FakeAlarms(
      {this.isSupported = true, this.allowed = false, this.grant = true});

  @override
  final bool isSupported;
  bool allowed;
  final bool grant;
  int asks = 0;
  final Map<int, CookTimerAlarm> pending = {};

  @override
  Future<bool> isAllowed() async => allowed;

  @override
  Future<bool> requestPermission() async {
    asks++;
    allowed = grant;
    return grant;
  }

  @override
  Future<void> schedule(CookTimerAlarm alarm) async =>
      pending[alarm.id] = alarm;

  @override
  Future<void> cancel(int id) async => pending.remove(id);
}

Recipe _recipe() => Recipe(
      id: 'r1',
      title: 'Lasagne',
      description: '',
      author: '',
      sourceUrl: '',
      videoUrl: '',
      imageUrl: null,
      prepTime: 10,
      cookTime: 20,
      servings: 4,
      nutritionJson: '',
      equipmentJson: '',
      imageOptions: const [],
      tags: const [],
      ratingValue: 0,
      ratingCount: 0,
      createdAt: DateTime(2024),
      updatedAt: DateTime(2024),
    );

RecipeStep _step(String id, String text, int pos) =>
    RecipeStep(id: id, recipeId: 'r1', description: text, position: pos);

final _steps = [
  _step('s1', 'Simmer the sauce 1 min, then rest 2 min.', 0),
  _step('s2', 'Bake for 25 min.', 1),
];

Widget _app(_FakeAlarms alarms, PromptBudget budget, {bool pushed = false}) {
  Widget cook() => CookModeScreen(
        recipeId: 'r1',
        recipe: _recipe(),
        ingredients: const [],
        steps: _steps,
      );
  return ProviderScope(
    overrides: [
      cookTimerAlarmsProvider.overrideWithValue(alarms),
      promptBudgetProvider.overrideWithValue(budget),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: pushed
          ? Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => cook())),
                  child: const Text('recipe page'),
                ),
              ),
            )
          : cook(),
    ),
  );
}

Future<AppLocalizations> _startCooking(
    WidgetTester tester, _FakeAlarms alarms, PromptBudget budget,
    {bool pushed = false}) async {
  await tester.pumpWidget(_app(alarms, budget, pushed: pushed));
  if (pushed) {
    await tester.tap(find.text('recipe page'));
    await tester.pumpAndSettle();
  }
  await tester.pump();
  final l10n = AppLocalizations.of(tester.element(find.text('Start cooking')))!;
  await tester.tap(find.text('Start cooking'));
  await tester.pump();
  return l10n;
}

Future<void> _startTimer(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).first);
  await tester.pump();
  await tester.pump();
}

/// Counts every buzz the app asks the phone for.
int Function() _countBuzzes(WidgetTester tester) {
  var buzzes = 0;
  tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') buzzes++;
    return null;
  });
  // Plan 072: a finished whole plays the phone's own success pattern, one
  // buzz however many beats it has.
  const native = MethodChannel('me.mitlist/haptics');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(native,
      (call) async {
    buzzes++;
    return true;
  });
  addTearDown(() {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(native, null);
  });
  return () => buzzes;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'starting a timer sets one alarm for when it ends, naming the recipe '
      'and the step', (tester) async {
    final alarms = _FakeAlarms(allowed: true);
    final budget = PromptBudget();
    final l10n = await _startCooking(tester, alarms, budget);
    await tester.tap(find.text('Bake for 25 min.'));
    await tester.pump();
    final started = clock.now();
    await _startTimer(tester, '25 min');

    expect(alarms.pending.values, hasLength(1));
    final alarm = alarms.pending.values.single;
    expect(alarm.at, started.add(const Duration(minutes: 25)));
    expect(alarm.title, 'Lasagne');
    expect(alarm.body, l10n.cookModeTimerDoneStep(2, '25 min'));
    expect(alarm.channel, l10n.cookModeTimerAlarmChannel);
    // Already allowed: nothing asked, the session's prompt left for others.
    expect(alarms.asks, 0);
    expect(budget.hasRoom, isTrue);
    await tester.pump(const Duration(minutes: 26));
  });

  testWidgets(
      'the phone is asked once, through the prompt budget, when the first '
      'timer starts', (tester) async {
    final alarms = _FakeAlarms();
    final budget = PromptBudget();
    await _startCooking(tester, alarms, budget);
    expect(alarms.asks, 0, reason: 'nothing is asked before a timer starts');

    await _startTimer(tester, '1 min');
    expect(alarms.asks, 1);
    expect(budget.hasRoom, isFalse);
    await _startTimer(tester, '2 min');
    expect(alarms.asks, 1);
    expect(alarms.pending, hasLength(2));
    await tester.pump(const Duration(minutes: 3));
  });

  testWidgets(
      'with the session\'s prompt already used, nothing is asked or set and '
      'the timer still ends in front with its toast', (tester) async {
    final alarms = _FakeAlarms();
    final budget = PromptBudget()..tryClaim(AppPrompt.widgetPromo);
    final buzzes = _countBuzzes(tester);
    final l10n = await _startCooking(tester, alarms, budget);

    await _startTimer(tester, '1 min');
    expect(alarms.asks, 0);
    expect(alarms.pending, isEmpty);

    await tester.pump(const Duration(seconds: 62));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(l10n.cookModeTimerDoneStep(1, '1 min')), findsOneWidget);
    expect(buzzes(), 1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a refusal sets no alarm and is never asked again on the phone',
      (tester) async {
    final alarms = _FakeAlarms(grant: false);
    await _startCooking(tester, alarms, PromptBudget());
    await _startTimer(tester, '1 min');
    expect(alarms.asks, 1);
    expect(alarms.pending, isEmpty);
    await tester.pump(const Duration(minutes: 2));

    // A later app run: a fresh budget, cook mode opened again.
    await tester.pumpWidget(const SizedBox());
    final later = PromptBudget();
    await _startCooking(tester, alarms, later);
    await _startTimer(tester, '1 min');
    expect(alarms.asks, 1);
    expect(later.hasRoom, isTrue);
    expect(alarms.pending, isEmpty);
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets(
      'a timer ending in front takes its alarm back before it could ring, '
      'and buzzes once', (tester) async {
    final alarms = _FakeAlarms(allowed: true);
    final buzzes = _countBuzzes(tester);
    final l10n = await _startCooking(tester, alarms, PromptBudget());
    await _startTimer(tester, '1 min');
    expect(alarms.pending, hasLength(1));

    await tester.pump(const Duration(seconds: 55));
    expect(alarms.pending, hasLength(1));
    await tester.pump(const Duration(seconds: 4));
    expect(alarms.pending, isEmpty,
        reason: 'the phone has nothing to ring when the timer ends');

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(l10n.cookModeTimerDoneStep(1, '1 min')), findsOneWidget);
    expect(buzzes(), 1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('leaving cook mode takes its alarms back', (tester) async {
    final alarms = _FakeAlarms(allowed: true);
    final l10n =
        await _startCooking(tester, alarms, PromptBudget(), pushed: true);
    await _startTimer(tester, '1 min');
    await _startTimer(tester, '2 min');
    expect(alarms.pending, hasLength(2));

    await tester.tap(find.byTooltip(l10n.cookModeExitTooltip));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(l10n.cookModeLeaveConfirm));
    await tester.pumpAndSettle();
    expect(find.text('recipe page'), findsOneWidget);
    expect(alarms.pending, isEmpty);
  });

  testWidgets(
      'away from the app, the alarm rings for the timer and the app adds no '
      'buzz of its own', (tester) async {
    final alarms = _FakeAlarms(allowed: true);
    final buzzes = _countBuzzes(tester);
    await _startCooking(tester, alarms, PromptBudget());
    await _startTimer(tester, '1 min');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 62));
    expect(alarms.pending, hasLength(1));
    expect(buzzes(), 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('away from the app without an alarm, the timer still buzzes',
      (tester) async {
    final alarms = _FakeAlarms(grant: false);
    final buzzes = _countBuzzes(tester);
    await _startCooking(tester, alarms, PromptBudget());
    await _startTimer(tester, '1 min');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 62));
    expect(alarms.pending, isEmpty);
    expect(buzzes(), 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'where the phone has no alarms (web), nothing is asked or set and the '
      'prompt budget stays free', (tester) async {
    final alarms = _FakeAlarms(isSupported: false);
    final budget = PromptBudget();
    await _startCooking(tester, alarms, budget);
    await _startTimer(tester, '1 min');
    expect(alarms.asks, 0);
    expect(alarms.pending, isEmpty);
    expect(budget.hasRoom, isTrue);
    await tester.pump(const Duration(minutes: 2));
  });

  test('each recipe step timer has an alarm id of its own', () {
    expect(cookTimerAlarmId('r1', 1, 0), cookTimerAlarmId('r1', 1, 0));
    final ids = {
      for (final r in ['r1', 'r2'])
        for (var s = 0; s < 20; s++)
          for (var t = 0; t < 3; t++) cookTimerAlarmId(r, s, t),
    };
    expect(ids, hasLength(2 * 20 * 3));
    expect(ids.every((id) => id >= 0 && id <= 0x7fffffff), isTrue);
  });

  testWidgets('finishing the dish ends its timers, so leaving asks nothing',
      (tester) async {
    final alarms = _FakeAlarms(allowed: true);
    final l10n =
        await _startCooking(tester, alarms, PromptBudget(), pushed: true);
    await _startTimer(tester, '2 min');
    await tester
        .tap(find.bySemanticsLabel(RegExp('^${l10n.cookModeAdvanceStep}')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    await tester
        .tap(find.bySemanticsLabel(RegExp('^${l10n.cookModeFinishCooking}')));
    await tester.pump(const Duration(seconds: 1));
    expect(alarms.pending, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(l10n.cookModeLeaveTitle), findsNothing);
    expect(find.text('recipe page'), findsOneWidget);
  });
}
