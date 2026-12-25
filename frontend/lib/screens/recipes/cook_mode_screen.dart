import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart' show GroupMemberProfile;
import '../../models/recipe_models.dart';
import '../../moments/line_ink.dart';
import '../../moments/memory/cook_memory.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pen.dart' show StrokeKind;
import '../../moments/pieces/ink_stroke.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/meal_plan_provider.dart'
    show mealPlanRepositoryProvider;
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../providers/recipe_provider.dart';
import '../../repositories/recipe_repository.dart';
import '../../services/cook_timer_alarms.dart';
import '../../services/prompt_budget.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart' show MitlistTheme, MitlistTones;
import '../../theme/typography.dart';
import '../../utils/cook_mode.dart';
import '../../utils/household_cooks.dart';
import '../../utils/recipe_ingredient_sections.dart';
import '../../utils/recipe_quantity.dart';
import '../../utils/silent_failure.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/chip.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/item_icon.dart';
import '../../widgets/recipe_ingredient_rows.dart';
import '../../widgets/servings_stepper.dart';

import '../../widgets/app_toast.dart';
import '../../widgets/spinner.dart';
// ---------------------------------------------------------------------------
// Screen entry point
// ---------------------------------------------------------------------------

class CookModeScreen extends ConsumerStatefulWidget {
  final String recipeId;
  final Recipe? recipe;
  final List<RecipeIngredient>? ingredients;
  final List<RecipeStep>? steps;

  /// Servings to start from, such as the ones a meal plan set; the recipe's
  /// own when null.
  final int? servings;

  /// The planned meal being cooked, when opened from one: finishing records
  /// that meal as cooked.
  final String? mealPlanId;

  const CookModeScreen({
    super.key,
    required this.recipeId,
    this.recipe,
    this.ingredients,
    this.steps,
    this.servings,
    this.mealPlanId,
  });

  @override
  ConsumerState<CookModeScreen> createState() => _CookModeScreenState();
}

class _CookModeScreenState extends ConsumerState<CookModeScreen> {
  // Data
  Recipe? _recipe;
  List<RecipeIngredient> _ingredients = const [];
  List<RecipeStep> _steps = const [];
  bool _isLoading = true;
  bool _hasError = false;
  bool _liveLanded = false;
  bool _paintedSaved = false;

  // Phase A: mise en place
  int _selectedServings = 1;
  final Set<String> _gathered = {};

  // Phase B: cook flow
  bool _cookStarted = false;
  int _currentStepIndex = 0;

  /// This cooking's id in the household's cooked history: finishing twice
  /// (back a step, then Finish again) is still one cook.
  final String _cookId = const Uuid().v4();

  // Timers: map of stepIndex -> list of timers (one per parsed duration)
  final Map<int, List<_StepTimer>> _timers = {};
  Timer? _ticker;

  // Alarms that ring while the app is away; leaving takes each back.
  late final CookTimerAlarms _alarms = ref.read(cookTimerAlarmsProvider);
  final Set<int> _alarmIds = {};
  Future<bool>? _mayRing;

  // Scroll
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _stepKeys = {};
  bool _currentStepOffscreen = false;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    if (widget.recipe != null &&
        widget.ingredients != null &&
        widget.steps != null) {
      _recipe = widget.recipe;
      _ingredients = widget.ingredients!;
      _steps = widget.steps!;
      _selectedServings = (widget.servings ?? _recipe!.servings).clamp(1, 9999);
      _isLoading = false;
      _initStepKeys();
    } else {
      _load();
    }
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    _ticker?.cancel();
    for (final id in _alarmIds) {
      unawaited(_alarms.cancel(id));
    }
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _initStepKeys() {
    for (int i = 0; i < _steps.length; i++) {
      _stepKeys[i] = GlobalKey();
    }
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      // Cooking happens in kitchens with bad signal: the repository answers
      // from the cache (or the queued create of a recipe made offline).
      final repo = await ref.read(recipeRepositoryProvider.future);
      final recipeLoad = repo.loadRecipe(widget.recipeId);
      final ingredientsLoad = repo
          .loadIngredients(widget.recipeId)
          .catchError((Object _) => const <RecipeIngredient>[]);
      final stepsLoad = repo
          .loadSteps(widget.recipeId)
          .catchError((Object _) => const <RecipeStep>[]);
      unawaited(_paintSaved(repo));
      final recipe = await recipeLoad;
      final ingredients = await ingredientsLoad;
      final steps = await stepsLoad;
      if (!mounted) return;
      _liveLanded = true;
      setState(() {
        _recipe = recipe;
        _isLoading = false;
        // Once cooking has begun, the steps and ticks on screen stay put.
        if (_cookStarted && _steps.isNotEmpty) return;
        _ingredients = ingredients;
        _steps = steps;
        if (!_paintedSaved) {
          _selectedServings =
              (widget.servings ?? recipe.servings).clamp(1, 9999);
        }
        _initStepKeys();
      });
    } catch (_) {
      if (!mounted) return;
      if (_paintedSaved) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  /// Paints the recipe as this device saved it while the network answers,
  /// unless the network got there first.
  Future<void> _paintSaved(RecipeRepository repo) async {
    final saved = await repo.loadSavedDetail(widget.recipeId);
    final recipe = saved.recipe;
    if (!mounted || _liveLanded || recipe == null) return;
    if (saved.ingredients.isEmpty && saved.steps.isEmpty) return;
    _paintedSaved = true;
    setState(() {
      _recipe = recipe;
      _ingredients = saved.ingredients;
      _steps = saved.steps;
      _selectedServings = (widget.servings ?? recipe.servings).clamp(1, 9999);
      _isLoading = false;
      _initStepKeys();
    });
  }

  // ---------------------------------------------------------------------------
  // Scroll tracking
  // ---------------------------------------------------------------------------

  void _onScroll() {
    if (!_cookStarted || _steps.isEmpty) return;
    final key = _stepKeys[_currentStepIndex];
    if (key == null || key.currentContext == null) return;
    final RenderObject? ro = key.currentContext!.findRenderObject();
    if (ro == null || ro is! RenderBox) return;
    final pos = ro.localToGlobal(Offset.zero);
    final screenH = MediaQuery.sizeOf(context).height;
    final offscreen = pos.dy > screenH || pos.dy + ro.size.height < 0;
    if (offscreen != _currentStepOffscreen) {
      setState(() => _currentStepOffscreen = offscreen);
    }
  }

  // ---------------------------------------------------------------------------
  // Scaling helpers
  // ---------------------------------------------------------------------------

  double get _scale {
    final recipe = _recipe;
    if (recipe == null) return 1.0;
    return cookScale(recipe.servings, _selectedServings);
  }

  String _scaledLabel(RecipeIngredient ing) {
    if (ing.quantity > 0) {
      final amount = formatAmount(ing.quantity, ing.unit,
          quantityMax: ing.quantityMax,
          scale: _scale,
          locale: AppLocalizations.of(context)!.localeName);
      return '$amount ${ing.name}'.trim();
    }
    // No amount ("salt to taste"): the line as written at any servings, or
    // the name when the note is shown apart (see noteBesideName).
    return noteBesideName(ing).isNotEmpty || ing.rawText.isEmpty
        ? ing.name
        : ing.rawText;
  }

  // ---------------------------------------------------------------------------
  // Timer management
  // ---------------------------------------------------------------------------

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      _checkTimerCompletion();
    });
  }

  bool get _inFront {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  int _alarmId(int step, int timer) =>
      cookTimerAlarmId(widget.recipeId, step, timer);

  /// Takes back a timer's alarm: it ends in front, where the app's own toast
  /// says so, or it stopped while its alarm was being set.
  void _dropAlarm(int step, int timer) {
    if (_alarmIds.remove(_alarmId(step, timer))) {
      unawaited(_alarms.cancel(_alarmId(step, timer)));
    }
  }

  void _checkTimerCompletion() {
    final now = clock.now();
    final inFront = _inFront;
    final finished = <({int step, int timer})>[];
    for (final entry in _timers.entries) {
      for (final (i, t) in entry.value.indexed) {
        if (t.running && !t.completed && t.endTime != null) {
          if (now.isAfter(t.endTime!)) {
            t.completed = true;
            t.running = false;
            finished.add((step: entry.key, timer: i));
            if (inFront) _dropAlarm(entry.key, i);
          } else if (inFront && t.endTime!.difference(now) <= _alarmFrontLead) {
            _dropAlarm(entry.key, i);
          }
        }
      }
    }
    // Timers that end on the same tick are one moment: one buzz.
    if (finished.isNotEmpty) _fireTimerComplete(finished);
  }

  /// One buzz: while the app is in front the success toast naming the
  /// step's timer plays it. Away, the phone's alarm rings for a timer that
  /// has one, else a buzz alone. The chip itself turns done.
  void _fireTimerComplete(List<({int step, int timer})> finished) {
    final l10n = AppLocalizations.of(context)!;
    if (!_inFront) {
      if (finished.any((f) => !_alarmIds.contains(_alarmId(f.step, f.timer)))) {
        MomentDirector.of(context).contact();
      }
      return;
    }
    final message = finished.length == 1
        ? _timerDoneMessage(l10n, finished.single.step, finished.single.timer)
        : l10n.cookModeTimerDone;
    AppToast.success(context, message);
  }

  String _timerDoneMessage(AppLocalizations l10n, int step, int timer) {
    if (step < _steps.length) {
      final s = _steps[step];
      final waits =
          parseStepDurations(s.description.isNotEmpty ? s.description : s.name);
      if (timer < waits.length) {
        return l10n.cookModeTimerDoneStep(
            step + 1, formatStepDuration(waits[timer], l10n));
      }
    }
    return l10n.cookModeTimerDone;
  }

  /// Sets the timer's alarm, so it reaches the cook with the phone locked or
  /// another app open. Without permission, or where there are no alarms
  /// (web), the timer works in front as before and nothing more is said.
  Future<void> _setAlarm(int step, int timer, DateTime endTime) async {
    final l10n = AppLocalizations.of(context)!;
    final alarm = CookTimerAlarm(
      id: _alarmId(step, timer),
      at: endTime,
      title: _recipe!.title,
      body: _timerDoneMessage(l10n, step, timer),
      channel: l10n.cookModeTimerAlarmChannel,
    );
    _mayRing ??= mayRingCookTimers(_alarms, ref.read(promptBudgetProvider));
    if (!await _mayRing! || !_stillRunning(step, timer, endTime)) return;
    _alarmIds.add(alarm.id);
    await _alarms.schedule(alarm);
    // Cook mode closed or the timer ended while the alarm was being set.
    if (!_stillRunning(step, timer, endTime)) _dropAlarm(step, timer);
  }

  bool _stillRunning(int step, int timer, DateTime endTime) {
    final t = _timers[step]?.elementAtOrNull(timer);
    return mounted &&
        t != null &&
        t.running &&
        t.endTime == endTime &&
        endTime.difference(clock.now()) > _alarmFrontLead;
  }

  void _startTimer(int stepIndex, int timerIndex, Duration duration) {
    _timers.putIfAbsent(stepIndex, () => []);
    while (_timers[stepIndex]!.length <= timerIndex) {
      _timers[stepIndex]!.add(_StepTimer());
    }
    final t = _timers[stepIndex]![timerIndex];
    if (t.running) return;
    t.running = true;
    t.completed = false;
    t.endTime = clock.now().add(duration);
    if (_ticker == null || !(_ticker?.isActive ?? false)) {
      _startTicker();
    }
    setState(() {});
    unawaited(_setAlarm(stepIndex, timerIndex, t.endTime!));
  }

  String _timerLabel(int stepIndex, int timerIndex, StepDuration wait) {
    final l10n = AppLocalizations.of(context)!;
    if ((_timers[stepIndex]?.length ?? 0) <= timerIndex) {
      return formatStepDuration(wait, l10n);
    }
    final t = _timers[stepIndex]![timerIndex];
    if (t.completed) return l10n.commonDone;
    if (!t.running) return formatStepDuration(wait, l10n);
    final remaining = t.endTime!.difference(clock.now());
    return formatCountdown(
        remaining < Duration.zero ? Duration.zero : remaining);
  }

  // Active timers for glance bar.
  List<({int step, int timer, Duration remaining})> get _activeTimers {
    final result = <({int step, int timer, Duration remaining})>[];
    for (final entry in _timers.entries) {
      for (int ti = 0; ti < entry.value.length; ti++) {
        final t = entry.value[ti];
        if (t.running && !t.completed && t.endTime != null) {
          final rem = t.endTime!.difference(clock.now());
          result.add((
            step: entry.key + 1,
            timer: ti,
            remaining: rem < Duration.zero ? Duration.zero : rem,
          ));
        }
      }
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------------

  void _advanceStep() {
    if (_currentStepIndex >= _steps.length - 1) {
      // The dish is done, and so are its timers: one left running from an
      // early step made leaving ask whether to stop cooking.
      _ticker?.cancel();
      for (final id in _alarmIds) {
        unawaited(_alarms.cancel(id));
      }
      _alarmIds.clear();
      setState(() {
        _timers.clear();
        _currentStepIndex = _steps.length;
      });
      return;
    }
    MomentDirector.of(context).contact();
    setState(() {
      _currentStepIndex++;
      _currentStepOffscreen = false;
    });
    final duration = MitlistAnimations.resolve(
        context, SpringCurve.settleTime(MitlistSprings.settle));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = _stepKeys[_currentStepIndex];
      if (key?.currentContext != null) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          duration: duration,
          curve: const SpringCurve(MitlistSprings.settle),
          alignment: 0.15,
        );
      }
    });
  }

  void _jumpToStep(int index) {
    setState(() {
      _currentStepIndex = index;
      _currentStepOffscreen = false;
    });
    final duration = MitlistAnimations.resolve(
        context, SpringCurve.settleTime(MitlistSprings.settle));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = _stepKeys[index];
      if (key?.currentContext != null) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          duration: duration,
          curve: const SpringCurve(MitlistSprings.settle),
          alignment: 0.15,
        );
      }
    });
  }

  void _scrollToCurrentStep() {
    final duration = MitlistAnimations.resolve(
        context, SpringCurve.settleTime(MitlistSprings.settle));
    final key = _stepKeys[_currentStepIndex];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: duration,
        curve: const SpringCurve(MitlistSprings.settle),
        alignment: 0.15,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Equipment parsing (reuse detail screen pattern)
  // ---------------------------------------------------------------------------

  static List<String> _parseEquipment(String jsonStr) {
    if (jsonStr.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is List) {
        return decoded.whereType<String>().toList();
      }
    } on FormatException {
      // Not in the expected format: nothing to read.
    }
    return [];
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  /// Leaving stops running timers, so back and the close button ask first
  /// while one is running; otherwise they leave at once.
  Future<void> _confirmLeave() async {
    final l10n = AppLocalizations.of(context)!;
    final leave = await showAppDialog<bool>(
      context: context,
      title: l10n.cookModeLeaveTitle,
      body: Text(l10n.cookModeLeaveBody),
      actions: [
        AppButton(
          text: l10n.cookModeKeepCooking,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        AppButton(
          text: l10n.cookModeLeaveConfirm,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (leave != true || !mounted) return;
    _ticker?.cancel();
    _timers.clear();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _activeTimers.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: _buildPhase(context),
    );
  }

  Widget _buildPhase(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) return const _LoadingView();
    if (_hasError || _recipe == null) {
      return Scaffold(
        body: Center(
          child: AppEmptyState(
            title: l10n.cookModeCouldNotLoad,
            description: l10n.commonCheckConnection,
            action: AppButton(
              text: l10n.commonRetry,
              variant: AppButtonVariant.outline,
              onPressed: _load,
            ),
          ),
        ),
      );
    }

    if (!_cookStarted) {
      return _MiseEnPlaceView(
        recipe: _recipe!,
        ingredients: _ingredients,
        scale: _scale,
        selectedServings: _selectedServings,
        gathered: _gathered,
        onServingsChanged: (v) => setState(() => _selectedServings = v),
        onGatherToggle: (id) => setState(() {
          if (_gathered.contains(id)) {
            _gathered.remove(id);
          } else {
            _gathered.add(id);
          }
        }),
        onStart: () => setState(() => _cookStarted = true),
        scaledLabel: _scaledLabel,
        parseEquipment: _parseEquipment,
      );
    }

    // Phase B: finished?
    if (_currentStepIndex >= _steps.length) {
      return _FinishedView(
        cookId: _cookId,
        recipeId: widget.recipeId,
        recipe: _recipe ?? widget.recipe,
        servings: _selectedServings,
        mealPlanId: widget.mealPlanId,
        onExit: () => Navigator.of(context).maybePop(),
      );
    }

    return _CookFlowView(
      recipe: _recipe!,
      steps: _steps,
      ingredients: _ingredients,
      currentStepIndex: _currentStepIndex,
      stepKeys: _stepKeys,
      scrollController: _scrollController,
      currentStepOffscreen: _currentStepOffscreen,
      activeTimers: _activeTimers,
      scale: _scale,
      timers: _timers,
      scaledLabel: _scaledLabel,
      onAdvance: _advanceStep,
      onJumpToStep: _jumpToStep,
      onScrollToCurrentStep: _scrollToCurrentStep,
      onStartTimer: _startTimer,
      timerLabel: _timerLabel,
    );
  }
}

// ---------------------------------------------------------------------------
// Phase A: Mise en place
// ---------------------------------------------------------------------------

class _MiseEnPlaceView extends StatelessWidget {
  final Recipe recipe;
  final List<RecipeIngredient> ingredients;
  final double scale;
  final int selectedServings;
  final Set<String> gathered;
  final ValueChanged<int> onServingsChanged;
  final ValueChanged<String> onGatherToggle;
  final VoidCallback onStart;
  final String Function(RecipeIngredient) scaledLabel;
  final List<String> Function(String) parseEquipment;

  const _MiseEnPlaceView({
    required this.recipe,
    required this.ingredients,
    required this.scale,
    required this.selectedServings,
    required this.gathered,
    required this.onServingsChanged,
    required this.onGatherToggle,
    required this.onStart,
    required this.scaledLabel,
    required this.parseEquipment,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final equipmentList = parseEquipment(recipe.equipmentJson);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                MitlistSpacing.md,
                MitlistSpacing.md,
                MitlistSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      recipe.title,
                      style: theme.textTheme.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const AppIcon(name: 'xMark'),
                    tooltip: l10n.cookModeClose,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md,
                vertical: MitlistSpacing.sm,
              ),
              child: ServingsStepper(
                servings: selectedServings,
                onChanged: onServingsChanged,
              ),
            ),
            // Equipment chips
            if (equipmentList.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MitlistSpacing.md,
                  vertical: MitlistSpacing.xs,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: MitlistSpacing.sm,
                    runSpacing: MitlistSpacing.sm,
                    children: equipmentList
                        .map((e) => AppChip(label: e, selected: false))
                        .toList(),
                  ),
                ),
              ),
            ],
            const Divider(height: 1, thickness: 1),
            // Ingredient gather list
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(
                  bottom: MitlistSpacing.md,
                ),
                children: [
                  for (final group in groupIngredients(ingredients)) ...[
                    if (group.heading.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MitlistSpacing.md,
                        ),
                        child: RecipeIngredientGroupHeading(group.heading),
                      ),
                    for (final ing in group.items)
                      _GatherRow(
                        label: scaledLabel(ing),
                        name: ing.name.isNotEmpty ? ing.name : ing.rawText,
                        note: noteBesideName(ing),
                        isGathered: gathered.contains(ing.id),
                        onTap: () => onGatherToggle(ing.id),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      // The page's own bar, so a toast floats above the button, not on it.
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: colorScheme.outline, width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(MitlistSpacing.md),
            child: SizedBox(
              width: double.infinity,
              child: AppButton(
                text: l10n.cookModeStartCooking,
                size: AppButtonSize.lg,
                onPressed: onStart,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GatherRow extends StatelessWidget {
  final String label;

  /// What the ingredient is, for its picture.
  final String name;
  final String note;
  final bool isGathered;
  final VoidCallback onTap;

  const _GatherRow({
    required this.label,
    required this.name,
    this.note = '',
    required this.isGathered,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    return AppTap(
      label:
          '${note.isEmpty ? label : '$label, $note'}, ${isGathered ? l10n.cookModeGathered : l10n.cookModeNotGathered}',
      checked: isGathered,
      button: false,
      onTap: onTap,
      ink: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.sm,
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: MitlistAnimations.resolve(
                  context, MitlistAnimations.checkToggle),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                border: Border.all(
                  color: isGathered ? colorScheme.primary : colorScheme.outline,
                  width: 2,
                ),
                borderRadius: BorderRadius.zero,
                color: isGathered ? colorScheme.primary : Colors.transparent,
              ),
              child: isGathered
                  ? AppIcon(
                      name: 'check',
                      size: 16,
                      color: colorScheme.onPrimary,
                    )
                  : null,
            ),
            const SizedBox(width: MitlistSpacing.sm),
            ItemIcon(name: name, dimmed: isGathered),
            const SizedBox(width: MitlistSpacing.xs),
            Expanded(
              child: RecipeIngredientLabel(
                label,
                note: note,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      decoration:
                          isGathered ? TextDecoration.lineThrough : null,
                      color: isGathered ? colorScheme.onSurfaceVariant : null,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Phase B: Cook flow
// ---------------------------------------------------------------------------

class _CookFlowView extends StatelessWidget {
  final Recipe recipe;
  final List<RecipeStep> steps;
  final List<RecipeIngredient> ingredients;
  final int currentStepIndex;
  final Map<int, GlobalKey> stepKeys;
  final ScrollController scrollController;
  final bool currentStepOffscreen;
  final List<({int step, int timer, Duration remaining})> activeTimers;
  final double scale;
  final Map<int, List<_StepTimer>> timers;
  final String Function(RecipeIngredient) scaledLabel;
  final VoidCallback onAdvance;
  final ValueChanged<int> onJumpToStep;
  final VoidCallback onScrollToCurrentStep;
  final void Function(int stepIndex, int timerIndex, Duration) onStartTimer;
  final String Function(int stepIndex, int timerIndex, StepDuration) timerLabel;

  const _CookFlowView({
    required this.recipe,
    required this.steps,
    required this.ingredients,
    required this.currentStepIndex,
    required this.stepKeys,
    required this.scrollController,
    required this.currentStepOffscreen,
    required this.activeTimers,
    required this.scale,
    required this.timers,
    required this.scaledLabel,
    required this.onAdvance,
    required this.onJumpToStep,
    required this.onScrollToCurrentStep,
    required this.onStartTimer,
    required this.timerLabel,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isLast = currentStepIndex == steps.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Glance bar
            _GlanceBar(
              stepIndex: currentStepIndex,
              stepCount: steps.length,
              activeTimers: activeTimers,
              colorScheme: colorScheme,
            ),
            // Step flow
            Expanded(
              child: Stack(
                children: [
                  ListView.builder(
                    controller: scrollController,
                    padding: const EdgeInsets.only(
                      top: MitlistSpacing.sm,
                      bottom: MitlistSpacing.space20 + MitlistSpacing.space16,
                    ),
                    itemCount: steps.length,
                    itemBuilder: (context, index) {
                      final step = steps[index];
                      final desc = step.description.isNotEmpty
                          ? step.description
                          : step.name;
                      final isCurrent = index == currentStepIndex;
                      final isDone = index < currentStepIndex;

                      return _StepRow(
                        key: stepKeys[index],
                        stepNumber: index + 1,
                        description: desc,
                        isCurrent: isCurrent,
                        isDone: isDone,
                        ingredients: ingredients,
                        scale: scale,
                        scaledLabel: scaledLabel,
                        stepIndex: index,
                        timers: timers,
                        onJump: () => onJumpToStep(index),
                        onStartTimer: onStartTimer,
                        timerLabel: timerLabel,
                        colorScheme: colorScheme,
                        theme: theme,
                      );
                    },
                  ),
                  // Back to current step pill
                  if (currentStepOffscreen)
                    Positioned(
                      top: MitlistSpacing.md,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: AppTap(
                          onTap: onScrollToCurrentStep,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: MitlistSpacing.md,
                              vertical: MitlistSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              borderRadius: BorderRadius.zero,
                              border: Border.all(
                                color: colorScheme.primary,
                                width: 2,
                              ),
                            ),
                            child: Text(
                              l10n.cookModeBackToStep(currentStepIndex + 1),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      // Ingredients handle and Done
      bottomNavigationBar: _BottomZone(
        ingredients: ingredients,
        scale: scale,
        scaledLabel: scaledLabel,
        isLast: isLast,
        onAdvance: onAdvance,
        colorScheme: colorScheme,
        theme: theme,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Glance bar
// ---------------------------------------------------------------------------

class _GlanceBar extends StatelessWidget {
  final int stepIndex;
  final int stepCount;
  final List<({int step, int timer, Duration remaining})> activeTimers;
  final ColorScheme colorScheme;

  const _GlanceBar({
    required this.stepIndex,
    required this.stepCount,
    required this.activeTimers,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: colorScheme.outline, width: 1),
        ),
      ),
      child: Row(
        children: [
          Text(
            l10n.cookModeStepOf(stepIndex + 1, stepCount),
            style: MitlistTypography.figure(color: colorScheme.onSurface),
          ),
          if (activeTimers.isNotEmpty) ...[
            const SizedBox(width: MitlistSpacing.md),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: activeTimers.map((t) {
                    return Padding(
                      padding: const EdgeInsets.only(right: MitlistSpacing.sm),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MitlistSpacing.sm,
                          vertical: MitlistSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          border: Border.all(
                            color: colorScheme.primary,
                            width: 1,
                          ),
                          borderRadius: BorderRadius.zero,
                        ),
                        child: Text(
                          l10n.cookModeTimerGlance(
                              t.step, formatCountdown(t.remaining)),
                          style: MitlistTypography.figure(
                            color: colorScheme.onPrimaryContainer,
                          ).copyWith(fontSize: 11),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ] else
            const Spacer(),
          IconButton(
            icon: AppIcon(name: 'xMark', color: colorScheme.onSurface),
            tooltip: l10n.cookModeExitTooltip,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Step row
// ---------------------------------------------------------------------------

class _StepRow extends StatelessWidget {
  final int stepNumber;
  final String description;
  final bool isCurrent;
  final bool isDone;
  final List<RecipeIngredient> ingredients;
  final double scale;
  final String Function(RecipeIngredient) scaledLabel;
  final int stepIndex;
  final Map<int, List<_StepTimer>> timers;
  final VoidCallback onJump;
  final void Function(int stepIndex, int timerIndex, Duration) onStartTimer;
  final String Function(int stepIndex, int timerIndex, StepDuration) timerLabel;
  final ColorScheme colorScheme;
  final ThemeData theme;

  const _StepRow({
    super.key,
    required this.stepNumber,
    required this.description,
    required this.isCurrent,
    required this.isDone,
    required this.ingredients,
    required this.scale,
    required this.scaledLabel,
    required this.stepIndex,
    required this.timers,
    required this.onJump,
    required this.onStartTimer,
    required this.timerLabel,
    required this.colorScheme,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (isDone) {
      return AppTap(
        label: l10n.cookModeStepDone(stepNumber),
        onTap: onJump,
        ink: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.md,
            vertical: MitlistSpacing.sm,
          ),
          child: Row(
            children: [
              AppIcon(
                  name: 'checkCircleOutline',
                  size: 16,
                  color: MitlistTones.of(context).primaryText),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: Text(
                  '$stepNumber. $description',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    decoration: TextDecoration.lineThrough,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (isCurrent) {
      final durations = parseStepDurations(description);
      final matches = matchIngredients(description, ingredients);

      return Semantics(
        label: l10n.cookModeCurrentStep(stepNumber),
        child: Container(
          margin: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.md,
            vertical: MitlistSpacing.sm,
          ),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: colorScheme.primary, width: 4),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: MitlistSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.cookModeStepLabel(stepNumber),
                  style: MitlistTypography.figure(
                    color: MitlistTones.of(context).primaryText,
                  ),
                ),
                const SizedBox(height: MitlistSpacing.sm),
                _buildStepText(context, description, matches),
                // Timer chips
                if (durations.isNotEmpty) ...[
                  const SizedBox(height: MitlistSpacing.sm),
                  Wrap(
                    spacing: MitlistSpacing.sm,
                    runSpacing: MitlistSpacing.sm,
                    children: List.generate(durations.length, (ti) {
                      final dur = durations[ti];
                      final started = (timers[stepIndex]?.length ?? 0) > ti;
                      final isRunning =
                          started && timers[stepIndex]![ti].running;
                      final isDoneTimer =
                          started && timers[stepIndex]![ti].completed;
                      return _TimerChip(
                        label: timerLabel(stepIndex, ti, dur),
                        running: isRunning,
                        done: isDoneTimer,
                        onStart: () => onStartTimer(stepIndex, ti, dur.low),
                      );
                    }),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    // Upcoming step
    return AppTap(
      label: l10n.cookModeStepJump(stepNumber, description),
      onTap: onJump,
      ink: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '$stepNumber.',
                style: MitlistTypography.figure(
                  color: colorScheme.onSurfaceVariant,
                ).copyWith(fontSize: 13),
              ),
            ),
            Expanded(
              child: Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds the current step text with inline ingredient quantity highlights.
  Widget _buildStepText(
      BuildContext context, String text, List<IngredientMatch> matches) {
    if (matches.isEmpty) {
      return Text(
        text,
        style: theme.textTheme.headlineSmall?.copyWith(
          fontSize: 28,
          height: 1.35,
        ),
      );
    }

    final spans = <InlineSpan>[];
    int cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final ing = m.ingredient;
      // Matched name
      spans.add(TextSpan(
        text: text.substring(m.start, m.end),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ));
      // How much, in brackets after the name: "the onion (1)" reads as a
      // note, where " · 1" in orange read like a stray mark.
      if (ing.quantity > 0) {
        final amount = formatAmount(
          ing.quantity,
          ing.unit,
          quantityMax: ing.quantityMax,
          scale: scale,
          locale: AppLocalizations.of(context)!.localeName,
        );
        spans.add(
          TextSpan(
            text: ' ($amount)',
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w400,
            ),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    // Text.rich, not RichText: it follows the system text size like the
    // plain steps do.
    return Text.rich(
      TextSpan(children: spans),
      style: theme.textTheme.headlineSmall?.copyWith(
        fontSize: 28,
        height: 1.35,
        color: colorScheme.onSurface,
      ),
    );
  }
}

/// One of a step's timers: its length to tap, the countdown while it runs,
/// and a calm done state (green, a check) when it has finished.
class _TimerChip extends StatelessWidget {
  const _TimerChip({
    required this.label,
    required this.running,
    required this.done,
    required this.onStart,
  });

  final String label;
  final bool running;
  final bool done;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final (fill, ink, edge) = done
        ? (
            scheme.tertiaryContainer,
            scheme.onTertiaryContainer,
            scheme.tertiary,
          )
        // Tonal while it runs: Next step is the screen's one solid.
        : running
            ? (
                scheme.primaryContainer,
                scheme.onPrimaryContainer,
                scheme.primary
              )
            : (
                scheme.surface,
                MitlistTones.of(context).primaryText,
                scheme.primary,
              );
    return AppTap(
      label: done ? l10n.cookModeTimerDone : l10n.cookModeTimerStart(label),
      button: !done && !running,
      onTap: running || done ? null : onStart,
      child: AnimatedContainer(
        duration:
            MitlistAnimations.resolve(context, MitlistAnimations.checkToggle),
        curve: const SpringCurve(MitlistSprings.snap),
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
        decoration: BoxDecoration(
          color: fill,
          // A chip, like AppChip: rounded, with a hairline-weight edge (the
          // 2px edge belongs to solid buttons).
          border: Border.all(color: edge),
          borderRadius:
              const BorderRadius.all(Radius.circular(MitlistTheme.radiusFull)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
                name: done ? 'check' : 'clockOutline', size: 14, color: ink),
            const SizedBox(width: MitlistSpacing.xs),
            Text(
              label,
              style:
                  MitlistTypography.figure(color: ink).copyWith(fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom zone
// ---------------------------------------------------------------------------

class _BottomZone extends StatelessWidget {
  final List<RecipeIngredient> ingredients;
  final double scale;
  final String Function(RecipeIngredient) scaledLabel;
  final bool isLast;
  final VoidCallback onAdvance;
  final ColorScheme colorScheme;
  final ThemeData theme;

  const _BottomZone({
    required this.ingredients,
    required this.scale,
    required this.scaledLabel,
    required this.isLast,
    required this.onAdvance,
    required this.colorScheme,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: colorScheme.outline, width: 1),
        ),
        color: colorScheme.surface,
      ),
      child: SafeArea(
        top: false,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Ingredients handle (bottom-left)
              if (ingredients.isNotEmpty)
                _IngredientsHandle(
                  ingredients: ingredients,
                  scaledLabel: scaledLabel,
                  colorScheme: colorScheme,
                  theme: theme,
                ),
              // Done zone (full-width when no ingredients, otherwise expanded)
              Expanded(
                child: AppTap(
                  label: isLast
                      ? l10n.cookModeFinishCooking
                      : l10n.cookModeAdvanceStep,
                  onTap: onAdvance,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 88),
                    color: colorScheme.primary,
                    child: Center(
                      child: Text(
                        isLast ? l10n.cookModeFinish : l10n.cookModeDoneArrow,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colorScheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IngredientsHandle extends StatelessWidget {
  final List<RecipeIngredient> ingredients;
  final String Function(RecipeIngredient) scaledLabel;
  final ColorScheme colorScheme;
  final ThemeData theme;

  const _IngredientsHandle({
    required this.ingredients,
    required this.scaledLabel,
    required this.colorScheme,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppTap(
      label: l10n.cookModeShowIngredients,
      onTap: () => showAppBottomSheet(
        context: context,
        title: l10n.cookModeIngredients,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final group in groupIngredients(ingredients)) ...[
              if (group.heading.isNotEmpty)
                RecipeIngredientGroupHeading(group.heading),
              for (final ing in group.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                  child: Row(
                    children: [
                      ItemIcon(
                        name: ing.name.isNotEmpty ? ing.name : ing.rawText,
                        size: 16,
                      ),
                      const SizedBox(width: MitlistSpacing.xs),
                      Expanded(
                        child: RecipeIngredientLabel(
                          scaledLabel(ing),
                          note: noteBesideName(ing),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 88),
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: colorScheme.outline, width: 1),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon(
                name: 'listBullet',
                color: MitlistTones.of(context).primaryText),
            const SizedBox(height: MitlistSpacing.xs),
            Text(
              l10n.cookModeIngredients,
              style: theme.textTheme.labelSmall?.copyWith(
                color: MitlistTones.of(context).primaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Finished state
// ---------------------------------------------------------------------------

/// The end of cooking (plan 072, Done + Memory). The recipe gets its cooked
/// mark: a tick drawn in the cook's hand and ink, dated. Arriving here
/// records the cook in the household's cooked history (plans/064), once per
/// cooking; the page carries its Undo, so there is one answer and no toast.
/// When the household's count is known to be true it says what the house
/// remembers: the first time anyone made it here, or a round number.
class _FinishedView extends ConsumerStatefulWidget {
  final String cookId;
  final String recipeId;
  final Recipe? recipe;
  final int servings;
  final String? mealPlanId;
  final VoidCallback onExit;

  const _FinishedView({
    required this.cookId,
    required this.recipeId,
    required this.recipe,
    required this.servings,
    required this.mealPlanId,
    required this.onExit,
  });

  @override
  ConsumerState<_FinishedView> createState() => _FinishedViewState();
}

class _FinishedViewState extends ConsumerState<_FinishedView> {
  /// The tick is drawn (false until the first frame, so it draws in).
  bool _drawn = false;

  /// The cook as recorded, until Undo takes it back.
  RecipeCook? _cook;
  RecipeRepository? _repo;
  String? _groupId;

  /// What the house remembers, when the director let it speak.
  String? _memory;
  bool _undoing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      MomentDirector.of(context).play(
        RecipeCooked(widget.recipeId),
        reduceMotion: !MitlistAnimations.enabled(context),
      );
      setState(() => _drawn = true);
    });
    unawaited(_record());
  }

  Future<void> _record() async {
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final groupId = await container.read(cookHouseholdProvider.future);
      if (groupId == null || groupId.isEmpty || !mounted) return;
      final repo = await container.read(recipeRepositoryProvider.future);
      final mealPlanId =
          widget.mealPlanId ?? await _plannedToday(container, groupId);
      final cook = await repo.recordCookOfflineFirst(
        groupId: groupId,
        recipeId: widget.recipeId,
        id: widget.cookId,
        servings: widget.servings,
        mealPlanId: mealPlanId,
      );
      container.invalidate(householdCooksProvider(groupId));
      if (!mounted) return;
      setState(() {
        _cook = cook;
        _repo = repo;
        _groupId = groupId;
      });
      await _remember(container, groupId, cook);
    } catch (e, st) {
      // The cook did not save: say so. Cooking itself already finished.
      reportSilentFailure(e, st);
      if (mounted) {
        AppToast.error(
          context,
          AppLocalizations.of(context)!.cookModeCouldNotRecord,
        );
      }
    }
  }

  /// The meal planned for today this was, when the recipe was opened from the
  /// kitchen instead of from the plan: without it the plan still offers to
  /// mark tonight's dinner cooked, and that counts it twice. None when today's
  /// is cooked already, or that cannot be told in a moment.
  Future<String?> _plannedToday(
      ProviderContainer container, String groupId) async {
    try {
      final plans = await container.read(mealPlanRepositoryProvider.future);
      final now = clock.now();
      final today = [
        for (final plan in await plans.knownPlans(groupId))
          if (plan.cookedRecipeId == widget.recipeId &&
              DateUtils.isSameDay(plan.date, now))
            plan.id,
      ];
      if (today.isEmpty) return null;
      final cooks = await container
          .read(householdCooksProvider(groupId).future)
          .timeout(const Duration(seconds: 2));
      return today.firstWhereOrNull((id) => cooks.forMeal(id) == null);
    } catch (_) {
      return null;
    }
  }

  /// The memory line, only from counts known to be true (law 3).
  Future<void> _remember(
    ProviderContainer container,
    String groupId,
    RecipeCook cook,
  ) async {
    final recipe = widget.recipe;
    if (recipe == null) return;
    HouseholdCooks cooks;
    try {
      cooks = await container.read(householdCooksProvider(groupId).future);
    } catch (_) {
      return;
    }
    if (!mounted || _cook == null) return;
    final memory = cookMemoryFor(
      cooks,
      recipeId: recipe.id,
      recipeGroupId: recipe.groupId,
      serverCount: recipe.cookCount,
      cookId: cook.id,
    );
    if (memory == null) return;
    final times = switch (memory) {
      FirstCook() => 1,
      CookedTimes(:final times) => times,
    };
    final play = MomentDirector.of(context).play(
      CookRemembered(recipe.id, times),
      reduceMotion: !MitlistAnimations.enabled(context),
    );
    if (!play.words) return;
    final l10n = AppLocalizations.of(context)!;
    final language = Localizations.localeOf(context).languageCode;
    setState(() {
      _memory = switch (memory) {
        FirstCook() => l10n.momentCookFirst,
        CookedTimes(:final times) =>
          l10n.momentCookTimes(writtenOrdinal(times, language)),
      };
    });
  }

  Future<void> _undo() async {
    final cook = _cook;
    final repo = _repo;
    final groupId = _groupId;
    if (cook == null || repo == null || groupId == null || _undoing) return;
    MomentDirector.of(context).touch();
    final container = ProviderScope.containerOf(context, listen: false);
    // The mark is taken back in the same ink: the pen runs backwards.
    setState(() {
      _undoing = true;
      _drawn = false;
      _memory = null;
    });
    try {
      await repo.undoCookOfflineFirst(cook);
      container.invalidate(householdCooksProvider(groupId));
      if (mounted) setState(() => _cook = null);
    } catch (e, st) {
      reportSilentFailure(e, st);
      if (!mounted) return;
      setState(() => _drawn = true);
      AppToast.error(
          context, AppLocalizations.of(context)!.commonSomethingWentWrong);
    } finally {
      if (mounted) setState(() => _undoing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onExit = widget.onExit;
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final me = ref.watch(currentUserIdProvider).valueOrNull;
    final groupId = _groupId;
    final roster = groupId == null
        ? const <String>[]
        : [
            for (final m
                in ref.watch(boardMembersProvider(groupId)).valueOrNull ??
                    const <GroupMemberProfile>[])
              m.userId,
          ];
    final ink = LineInk.of(
      makerId: me,
      meId: me,
      roster: roster,
      theme: theme,
      own: true,
    );
    final cook = _cook;
    final dated = cook == null
        ? null
        : l10n.momentCookedOn(
            DateFormat.MMMMEEEEd(locale).format(cook.cookedAt.toLocal()));
    final calm = MitlistAnimations.enabled(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(MitlistSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: dated,
                  child: SizedBox.square(
                    key: const ValueKey('cook-finished-mark'),
                    dimension: MitlistSpacing.space16,
                    child: InkStroke(
                      kind: StrokeKind.tick,
                      drawn: _drawn,
                      hand: ink.hand,
                      ink: ink.ink,
                      own: true,
                    ),
                  ),
                ),
                const SizedBox(height: MitlistSpacing.lg),
                Text(
                  l10n.cookModeFinished,
                  style: theme.textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                // The date the mark was made: the recipe's cooked mark.
                AnimatedOpacity(
                  opacity: dated == null ? 0 : 1,
                  duration: calm ? MitlistAnimations.medium : Duration.zero,
                  child: Padding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                    child: Text(
                      dated ?? '',
                      key: const ValueKey('cook-finished-date'),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
                if (_memory case final memory?)
                  Padding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.md),
                    child: Text(
                      memory,
                      key: const ValueKey('cook-finished-memory'),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                const SizedBox(height: MitlistSpacing.xl),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: MitlistSpacing.sm,
                  runSpacing: MitlistSpacing.sm,
                  children: [
                    if (cook != null)
                      AppButton(
                        text: l10n.commonUndo,
                        variant: AppButtonVariant.ghost,
                        size: AppButtonSize.lg,
                        onPressed: _undoing ? null : _undo,
                      ),
                    AppButton(
                      text: l10n.commonDone,
                      size: AppButtonSize.lg,
                      onPressed: onExit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Loading view
// ---------------------------------------------------------------------------

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: AppSpinner.page()),
    );
  }
}

// ---------------------------------------------------------------------------
// Timer data
// ---------------------------------------------------------------------------

/// How long before a timer ends in front cook mode takes its alarm back:
/// longer than a tick, so an exact alarm never rings over the toast.
const _alarmFrontLead = Duration(seconds: 2);

class _StepTimer {
  bool running = false;
  bool completed = false;
  DateTime? endTime;
}
