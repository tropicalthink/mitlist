import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../l10n/app_localizations.dart';
import '../../models/recipe_models.dart';
import '../../providers/recipe_provider.dart';
import '../../repositories/recipe_repository.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/cook_mode.dart';
import '../../utils/haptics.dart';
import '../../utils/recipe_ingredient_sections.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/chip.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/recipe_ingredient_rows.dart';

import '../../widgets/app_toast.dart';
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

  const CookModeScreen({
    super.key,
    required this.recipeId,
    this.recipe,
    this.ingredients,
    this.steps,
    this.servings,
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

  // Timers: map of stepIndex -> list of timers (one per parsed duration)
  final Map<int, List<_StepTimer>> _timers = {};
  Timer? _ticker;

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
      final qty = formatScaledQuantity(ing.quantity, _scale);
      final unit = ing.unit.isNotEmpty ? ' ${ing.unit}' : '';
      return '$qty$unit ${ing.name}'.trim();
    } else {
      // No amount: the line as written, or the name when the note is shown
      // apart (see noteBesideName).
      final base = noteBesideName(ing).isNotEmpty || ing.rawText.isEmpty
          ? ing.name
          : ing.rawText;
      if (_scale == 1.0) return base;
      return '$base (unscaled)';
    }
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

  void _checkTimerCompletion() {
    final now = DateTime.now();
    for (final entry in _timers.entries) {
      for (final t in entry.value) {
        if (t.running && !t.completed && t.endTime != null) {
          if (now.isAfter(t.endTime!)) {
            t.completed = true;
            t.running = false;
            _fireTimerComplete();
          }
        }
      }
    }
  }

  void _fireTimerComplete() {
    final l10n = AppLocalizations.of(context)!;
    unawaited(Haptics.success());
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    if (disableAnimations) {
      AppToast.info(context, l10n.cookModeTimerDone);
    } else {
      _flashScreen();
    }
  }

  void _flashScreen() {
    final l10n = AppLocalizations.of(context)!;
    // Full-screen 300ms primary-color flash via overlay.
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _TimerFlash(
        onDone: () {
          entry.remove();
          if (mounted) {
            AppToast.info(context, l10n.cookModeTimerDone);
          }
        },
      ),
    );
    overlay.insert(entry);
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
    t.endTime = DateTime.now().add(duration);
    if (_ticker == null || !(_ticker?.isActive ?? false)) {
      _startTicker();
    }
    setState(() {});
  }

  String _timerLabel(int stepIndex, int timerIndex, StepDuration wait) {
    final l10n = AppLocalizations.of(context)!;
    if ((_timers[stepIndex]?.length ?? 0) <= timerIndex) {
      return formatStepDuration(wait, l10n);
    }
    final t = _timers[stepIndex]![timerIndex];
    if (t.completed) return l10n.commonDone;
    if (!t.running) return formatStepDuration(wait, l10n);
    final remaining = t.endTime!.difference(DateTime.now());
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
          final rem = t.endTime!.difference(DateTime.now());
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
      // Mark as finished.
      setState(() => _currentStepIndex = _steps.length);
      return;
    }
    unawaited(Haptics.light());
    setState(() {
      _currentStepIndex++;
      _currentStepOffscreen = false;
    });
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = _stepKeys[_currentStepIndex];
      if (key?.currentContext != null) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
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
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = _stepKeys[index];
      if (key?.currentContext != null) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
          alignment: 0.15,
        );
      }
    });
  }

  void _scrollToCurrentStep() {
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final key = _stepKeys[_currentStepIndex];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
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
    } catch (_) {}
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
      return _FinishedView(onExit: () => Navigator.of(context).maybePop());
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
            // Servings stepper
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md,
                vertical: MitlistSpacing.sm,
              ),
              child: Row(
                children: [
                  Text(
                    l10n.cookModeServings,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const Spacer(),
                  Semantics(
                    label: l10n.cookModeDecreaseServings,
                    button: true,
                    child: GestureDetector(
                      onTap: selectedServings > 1
                          ? () => onServingsChanged(selectedServings - 1)
                          : null,
                      child: Container(
                        width: MitlistSpacing.space11,
                        height: MitlistSpacing.space11,
                        decoration: BoxDecoration(
                          border: Border.all(color: colorScheme.outline),
                          borderRadius: BorderRadius.zero,
                        ),
                        child: Center(
                          child: AppIcon(
                            name: 'minus',
                            color: selectedServings > 1
                                ? colorScheme.onSurface
                                : colorScheme.onSurface.withValues(alpha: 0.3),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: MitlistSpacing.space12,
                    child: Center(
                      child: Text(
                        '$selectedServings',
                        style: MitlistTypography.figure(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    label: l10n.cookModeIncreaseServings,
                    button: true,
                    child: GestureDetector(
                      onTap: () => onServingsChanged(selectedServings + 1),
                      child: Container(
                        width: MitlistSpacing.space11,
                        height: MitlistSpacing.space11,
                        decoration: BoxDecoration(
                          border: Border.all(color: colorScheme.outline),
                          borderRadius: BorderRadius.zero,
                        ),
                        child: Center(
                          child: AppIcon(
                            name: 'plus',
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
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
                        note: noteBesideName(ing),
                        isGathered: gathered.contains(ing.id),
                        onTap: () => onGatherToggle(ing.id),
                      ),
                  ],
                ],
              ),
            ),
            // Start cooking button
            Container(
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
          ],
        ),
      ),
    );
  }
}

class _GatherRow extends StatelessWidget {
  final String label;
  final String note;
  final bool isGathered;
  final VoidCallback onTap;

  const _GatherRow({
    required this.label,
    this.note = '',
    required this.isGathered,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    return Semantics(
      label:
          '${note.isEmpty ? label : '$label, $note'}, ${isGathered ? l10n.cookModeGathered : l10n.cookModeNotGathered}',
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.md,
            vertical: MitlistSpacing.sm,
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  border: Border.all(
                    color:
                        isGathered ? colorScheme.primary : colorScheme.outline,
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
              const SizedBox(width: MitlistSpacing.md),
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
                        child: Semantics(
                          label: l10n.cookModeBackToStep(currentStepIndex + 1),
                          button: true,
                          child: GestureDetector(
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
                    ),
                ],
              ),
            ),
            // Bottom zone: Ingredients handle + Done
            _BottomZone(
              ingredients: ingredients,
              scale: scale,
              scaledLabel: scaledLabel,
              isLast: isLast,
              onAdvance: onAdvance,
              colorScheme: colorScheme,
              theme: theme,
            ),
          ],
        ),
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
      return Semantics(
        label: l10n.cookModeStepDone(stepNumber),
        button: true,
        child: InkWell(
          onTap: onJump,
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
                    color: colorScheme.primary),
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
                    color: colorScheme.primary,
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
                      final label = timerLabel(stepIndex, ti, dur);
                      final isRunning = (timers[stepIndex]?.length ?? 0) > ti &&
                          timers[stepIndex]![ti].running;
                      final isDoneTimer = label == l10n.commonDone;
                      return Semantics(
                        label: l10n.cookModeTimerStart(label),
                        button: true,
                        child: GestureDetector(
                          onTap: isRunning || isDoneTimer
                              ? null
                              : () => onStartTimer(stepIndex, ti, dur.low),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: MitlistSpacing.md,
                              vertical: MitlistSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: isDoneTimer
                                  ? colorScheme.primaryContainer
                                  : isRunning
                                      ? colorScheme.primary
                                      : colorScheme.surface,
                              border: Border.all(
                                color: colorScheme.primary,
                                width: 2,
                              ),
                              borderRadius: BorderRadius.zero,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIcon(
                                  name: 'clockOutline',
                                  size: 14,
                                  color: isDoneTimer
                                      ? colorScheme.onPrimaryContainer
                                      : isRunning
                                          ? colorScheme.onPrimary
                                          : colorScheme.primary,
                                ),
                                const SizedBox(width: MitlistSpacing.xs),
                                Text(
                                  label,
                                  style: MitlistTypography.figure(
                                    color: isDoneTimer
                                        ? colorScheme.onPrimaryContainer
                                        : isRunning
                                            ? colorScheme.onPrimary
                                            : colorScheme.primary,
                                  ).copyWith(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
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
    return Semantics(
      label: l10n.cookModeStepJump(stepNumber, description),
      button: true,
      child: InkWell(
        onTap: onJump,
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
        final qty = formatScaledQuantity(ing.quantity, scale);
        final unit = ing.unit.isNotEmpty ? ' ${ing.unit}' : '';
        spans.add(TextSpan(
          text: ' ($qty$unit)',
          style: TextStyle(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w400,
          ),
        ));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return RichText(
      text: TextSpan(
        style: theme.textTheme.headlineSmall?.copyWith(
          fontSize: 28,
          height: 1.35,
          color: colorScheme.onSurface,
        ),
        children: spans,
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
                child: Semantics(
                  label: isLast
                      ? l10n.cookModeFinishCooking
                      : l10n.cookModeAdvanceStep,
                  button: true,
                  child: GestureDetector(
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
    return Semantics(
      label: l10n.cookModeShowIngredients,
      button: true,
      child: GestureDetector(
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
                    child: RecipeIngredientLabel(
                      scaledLabel(ing),
                      note: noteBesideName(ing),
                      style: theme.textTheme.bodyMedium,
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
              AppIcon(name: 'listBullet', color: colorScheme.primary),
              const SizedBox(height: MitlistSpacing.xs),
              Text(
                l10n.cookModeIngredients,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Finished state
// ---------------------------------------------------------------------------

class _FinishedView extends StatelessWidget {
  final VoidCallback onExit;

  const _FinishedView({required this.onExit});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(MitlistSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  name: 'checkCircle',
                  size: 64,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: MitlistSpacing.lg),
                Text(
                  l10n.cookModeFinished,
                  style: theme.textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: MitlistSpacing.xl),
                AppButton(
                  text: l10n.commonDone,
                  size: AppButtonSize.lg,
                  onPressed: onExit,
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
      body: Center(child: CircularProgressIndicator()),
    );
  }
}

// ---------------------------------------------------------------------------
// Timer flash overlay
// ---------------------------------------------------------------------------

class _TimerFlash extends StatefulWidget {
  final VoidCallback onDone;

  const _TimerFlash({required this.onDone});

  @override
  State<_TimerFlash> createState() => _TimerFlashState();
}

class _TimerFlashState extends State<_TimerFlash>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _controller.forward().then((_) {
      _controller.reverse().then((_) {
        widget.onDone();
      });
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return IgnorePointer(
          child: Container(
            color:
                colorScheme.primary.withValues(alpha: _controller.value * 0.6),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Timer data
// ---------------------------------------------------------------------------

class _StepTimer {
  bool running = false;
  bool completed = false;
  DateTime? endTime;
}
