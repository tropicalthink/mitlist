import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chore_models.dart';
import '../models/group_models.dart';
import '../providers/chore_provider.dart';
import '../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../providers/group_provider.dart';
import '../router.dart' show currentGroupIdProvider;
import '../services/scan/grocery_suggestion_service.dart';
import '../theme/spacing.dart';
import '../utils/active_group_context.dart';
import '../utils/chore_catalog.dart';
import '../utils/chore_day.dart';
import '../utils/chore_guess_memory.dart';
import '../utils/chore_rhythm_label.dart';
import '../utils/chore_words.dart';
import '../moments/moment_director.dart';
import '../widgets/animated_check_toggle.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_input.dart';
import '../utils/friendly_error.dart';
import '../widgets/chip.dart';
import '../widgets/chores/person_chip.dart';
import '../widgets/member_search.dart';
import '../widgets/motion_size.dart';
import '../widgets/grocery_suggestion_field.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_tap.dart';
import '../l10n/app_localizations.dart';

import '../widgets/app_toast.dart';
import '../utils/silent_failure.dart';

/// How often a chore comes round, as the server names it.
typedef _Rhythm = ({String frequency, int interval});

const _Rhythm _weekly = (frequency: 'weekly', interval: 1);

/// The rhythms most chores have, one tap each.
const List<_Rhythm> _usualRhythms = [
  (frequency: 'daily', interval: 1),
  _weekly,
  (frequency: 'weekly', interval: 2),
  (frequency: 'monthly', interval: 1),
  (frequency: 'none', interval: 1),
  (frequency: 'adaptive', interval: 1),
];

class ChoreCreationSheet extends ConsumerStatefulWidget {
  final String? initialTitle;
  final String? initialDescription;

  /// When set, the sheet edits this chore in place instead of creating a new
  /// one: every field is prefilled and saving PATCHes the existing chore.
  final Chore? existingChore;
  final ValueNotifier<bool>? dirtyNotifier;

  const ChoreCreationSheet({
    super.key,
    this.initialTitle,
    this.initialDescription,
    this.existingChore,
    this.dirtyNotifier,
  });

  static Future<bool?> show(
    BuildContext context, {
    String? initialTitle,
    String? initialDescription,
    Chore? existingChore,
  }) async {
    final dirty = ValueNotifier<bool>(false);
    final l10n = AppLocalizations.of(context)!;
    final future = showAppBottomSheet<bool>(
      context: context,
      title:
          existingChore == null ? l10n.choreCreationTitle : l10n.choreEditTitle,
      isDirtyListenable: dirty,
      body: ChoreCreationSheet(
        initialTitle: initialTitle,
        initialDescription: initialDescription,
        existingChore: existingChore,
        dirtyNotifier: dirty,
      ),
    );
    unawaited(future.whenComplete(dirty.dispose));
    return future;
  }

  @override
  ConsumerState<ChoreCreationSheet> createState() => _ChoreCreationSheetState();
}

class _ChoreCreationSheetState extends ConsumerState<ChoreCreationSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _intervalController = TextEditingController();
  final TextEditingController _supplyController = TextEditingController();
  final FocusNode _supplyFocusNode = FocusNode();

  /// A chore comes back; one that does not is the exception.
  _Rhythm _rhythm = _weekly;

  /// The number and its unit are open, for a rhythm that is not a usual one.
  bool _ownRhythm = false;

  /// The days of a weekly chore. Until somebody says, it goes on the day with
  /// the least on it ([_quietDay]).
  final Set<String> _days = {};
  bool _daysSet = false;
  bool _dayTapped = false;
  String _quietDay = lightestWeekday(const [], DateTime.now());

  /// How the turn moves on between several people.
  String _order = 'round-robin';

  // Only chores that have them already still offer these two.
  bool _trackDateOnly = false;
  bool _rollover = false;
  bool _isSaving = false;
  bool _showMore = false;
  String? _category;
  String? _groupId;
  final List<String> _supplies = [];

  // What the name suggests (rhythm, zone, supplies) and what of it is on
  // screen because it was guessed. A choice the person makes is never
  // overwritten by a later guess.
  ChoreGuessMemory _guessMemory = ChoreGuessMemory();
  ChoreSuggestion _suggestion = ChoreSuggestion.none;
  bool _rhythmChosen = false;
  bool _zoneChosen = false;
  bool _rhythmGuessed = false;
  bool _zoneGuessed = false;

  /// How big a job it is, 1 to 3: guessed from the name until chosen.
  int _effort = _defaultEffort;
  bool _effortChosen = false;
  bool _effortGuessed = false;
  static const _defaultEffort = 2;

  /// Who lives here, for the who-picker. Loaded best-effort; the picker
  /// simply stays at "Everyone" if the lookup fails.
  List<GroupMemberProfile> _members = const [];

  /// Selected member ids. Empty = the whole household rotates.
  final Set<String> _who = {};

  /// Nobody's in particular: whoever gets to it.
  bool _noOne = false;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    if (widget.initialTitle != null) {
      _nameController.text = widget.initialTitle!;
    }
    _guessFromName();
    if (widget.initialDescription != null) {
      _descriptionController.text = widget.initialDescription!;
    }
    final existing = widget.existingChore;
    if (existing != null) _prefillFrom(existing);
    _intervalController.text = '${_rhythm.interval}';
    unawaited(_loadMembers());
  }

  /// Mirrors [_onCreate]'s state→request mapping in the other direction so an
  /// edited chore opens exactly as it was saved.
  void _prefillFrom(Chore chore) {
    _nameController.text = chore.name;
    _descriptionController.text = chore.description ?? '';
    _rhythm = (
      frequency: chore.frequency,
      interval: chore.periodInterval < 1 ? 1 : chore.periodInterval,
    );
    _daysSet = chore.frequency == 'weekly';
    _days.addAll(chore.periodConfig);
    _trackDateOnly = chore.trackDateOnly;
    _rollover = chore.rollover;
    _category = chore.category;
    _effort = chore.effort ??
        ChoreCatalog.guess(chore.name)?.kind?.effort ??
        _defaultEffort;
    _supplies.addAll(chore.supplies);
    _noOne = chore.assignmentType == 'no-assignment';
    if (!_noOne) {
      _who.addAll(chore.assignmentConfig);
      if (chore.assignmentType.isNotEmpty) _order = chore.assignmentType;
    }
    // A note is there to be read.
    _showMore = _descriptionController.text.isNotEmpty;
  }

  Future<void> _loadMembers() async {
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      final groupId =
          resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
      if (groupId == null) return;
      if (mounted) setState(() => _groupId = groupId);
      unawaited(_loadGuessMemory(groupId));
      unawaited(_findQuietDay(groupId));
      final groupService = await ref.read(groupServiceProviderAsync.future);
      final members = await groupService.listMembers(groupId);
      if (!mounted) return;
      setState(() => _members = [
            for (final m in members)
              if (m.isActive) m,
          ]);
    } catch (_) {
      // Who-picker falls back to "Everyone"; assignment still works.
    }
  }

  Future<void> _findQuietDay(String groupId) async {
    if (_daysSet) return;
    try {
      final repo = await ref.read(choreRepositoryProvider.future);
      final chores = await repo.getCurrentChoresOnce(groupId);
      if (!mounted) return;
      setState(() => _quietDay =
          lightestWeekday(chores.map((c) => c.chore), DateTime.now()));
    } catch (_) {
      // Tomorrow, then.
    }
  }

  void _markDirty() => widget.dirtyNotifier?.value = true;

  static String _effortLabel(AppLocalizations l10n, int effort) =>
      switch (effort) {
        1 => l10n.choreEffortQuick,
        3 => l10n.choreEffortBig,
        _ => l10n.choreEffortMedium,
      };

  Future<void> _loadGuessMemory(String groupId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final memory = await ChoreGuessMemory.load(prefs, groupId);
      if (!mounted) return;
      setState(() {
        _guessMemory = memory;
        _guessFromName();
      });
    } catch (_) {
      // Guesses fall back to the catalog's own.
    }
  }

  /// Fills in what the name tells (a new chore only): how often it comes
  /// round and its zone, until the person picks either themselves. A name
  /// the catalog doesn't know takes back what an earlier guess filled in.
  void _guessFromName() {
    if (widget.existingChore != null) return;
    final s = _guessMemory.suggest(_nameController.text, _readGroupZones());
    _suggestion = s;
    if (!_rhythmChosen) {
      final frequency = s.frequency;
      if (frequency != null) {
        _rhythm = (frequency: frequency, interval: s.interval);
        _rhythmGuessed = true;
      } else if (_rhythmGuessed) {
        _rhythm = _weekly;
        _rhythmGuessed = false;
      }
    }
    if (!_effortChosen) {
      final effort = s.kind?.effort;
      if (effort != null) {
        _effort = effort;
        _effortGuessed = true;
      } else if (_effortGuessed) {
        _effort = _defaultEffort;
        _effortGuessed = false;
      }
    }
    if (!_zoneChosen) {
      if (s.zone != null) {
        _category = s.zone;
        _zoneGuessed = true;
      } else if (_zoneGuessed) {
        _category = null;
        _zoneGuessed = false;
      }
    }
  }

  void _learnFromSave() {
    final groupId = _groupId;
    if (groupId == null) return;
    _guessMemory.learn(
      _nameController.text,
      frequency: _rhythm.frequency,
      interval: _rhythm.interval,
      zone: _category,
      zones: _readGroupZones(),
    );
    unawaited(() async {
      try {
        await _guessMemory.save(await SharedPreferences.getInstance(), groupId);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }());
  }

  /// More than one person lives here: from the member list once it loads,
  /// from the cached household before that, so Who doesn't pop in.
  bool get _sharedHousehold {
    if (_members.isNotEmpty) return _members.length > 1;
    final group = ref
        .read(cachedGroupsProvider)
        .valueOrNull
        ?.where((g) => g.id == _groupId)
        .firstOrNull;
    return (group?.memberCount ?? 0) > 1;
  }

  List<String> _activeGroupZones() {
    final groups = ref.watch(cachedGroupsProvider).valueOrNull;
    if (groups == null || groups.isEmpty) return const [];
    final groupId =
        resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    if (groupId == null) return const [];
    for (final group in groups) {
      if (group.id == groupId) return group.choreZones;
    }
    return const [];
  }

  /// Same lookup outside build, where `ref.watch` isn't allowed.
  List<String> _readGroupZones() {
    final groups = ref.read(cachedGroupsProvider).valueOrNull;
    if (groups == null || groups.isEmpty) return const [];
    final groupId =
        resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    if (groupId == null) return const [];
    for (final group in groups) {
      if (group.id == groupId) return group.choreZones;
    }
    return const [];
  }

  /// Zones are the household's, not the chore's, so editing them writes
  /// through to the group. They're editable from here because the moment you
  /// need a new zone is the moment you're filing a chore under one — sending
  /// people to household settings mid-create loses the chore. Offline the
  /// edit is queued and the cached household patched, so the new zone can be
  /// picked right away.
  Future<bool> _persistZones(List<String> zones) async {
    final l10n = AppLocalizations.of(context)!;
    final groups = ref.read(cachedGroupsProvider).valueOrNull ?? const [];
    final groupId =
        resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    if (groupId == null) return false;
    try {
      final repo = await ref.read(groupRepositoryProvider.future);
      await repo.updateGroupOfflineFirst(
          groupId, UpdateGroupRequest(choreZones: zones));
      // The repository already cached the result (server or patched copy).
      ref.invalidate(cachedGroupsProvider);
      await ref.read(cachedGroupsProvider.future);
      return true;
    } catch (e) {
      if (!mounted) return false;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
      return false;
    }
  }

  Future<void> _addZone() async {
    final l10n = AppLocalizations.of(context)!;
    final existing = _readGroupZones();
    // The field owns its controller. Disposing one of our own the moment the
    // dialog pops raced the closing keyboard: the IME flushes a final editing
    // value into a controller that no longer exists and the sheet falls over.
    var draft = '';
    final entered = await showAppDialog<String>(
      context: context,
      title: l10n.sheetGroupSettingsAddZone,
      body: AppInput(
        hint: l10n.sheetGroupSettingsZoneHint,
        maxLength: 40,
        textInputAction: TextInputAction.done,
        onChanged: (v) => draft = v,
        onSubmitted: (v) => Navigator.of(context, rootNavigator: true).pop(v),
      ),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
        AppButton(
          text: l10n.commonAdd,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(draft),
        ),
      ],
    );
    if (!mounted) return;

    final name = entered?.trim() ?? '';
    if (name.isEmpty) return;

    // Already there under some casing: just select it rather than duplicating.
    final match =
        existing.firstWhereOrNull((z) => z.toLowerCase() == name.toLowerCase());
    if (match != null) {
      setState(() {
        _category = match;
        _zoneChosen = true;
        _zoneGuessed = false;
      });
      _markDirty();
      return;
    }

    if (!await _persistZones([...existing, name])) return;
    if (!mounted) return;
    MomentDirector.of(context).touch();
    setState(() {
      _category = name;
      _zoneChosen = true;
      _zoneGuessed = false;
    });
    _markDirty();
  }

  Future<void> _removeZone(String zone) async {
    final l10n = AppLocalizations.of(context)!;
    MomentDirector.of(context).press();
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.choreCreationRemoveZoneTitle,
      body: Text(l10n.choreCreationRemoveZoneBody(zone)),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        AppButton(
          text: l10n.commonRemove,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    final remaining = _readGroupZones().where((z) => z != zone).toList();
    if (!await _persistZones(remaining)) return;
    if (!mounted) return;
    if (_category == zone) setState(() => _category = null);
  }

  bool get _canCreate => _nameController.text.trim().isNotEmpty && !_isSaving;

  Future<void> _onCreate() async {
    if (!_canCreate) return;

    setState(() => _isSaving = true);

    final existing = widget.existingChore;
    if (existing != null) {
      await _onSaveEdit(existing);
      return;
    }

    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      if (!mounted) return;
      if (groups.isEmpty) {
        setState(() => _isSaving = false);
        AppToast.info(context, _l10n.choreCreationJoinFirst);
        return;
      }

      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (groupId == null) {
        setState(() => _isSaving = false);
        return;
      }

      // Queued locally; the sheet closes on the local write. The outbox sends
      // it, and a rejection shows in the sync status sheet.
      final choreRepo = await ref.read(choreRepositoryProvider.future);
      await choreRepo.createOfflineFirst(
        CreateChoreRequest(
          groupId: groupId,
          name: _nameController.text.trim(),
          description: _descriptionController.text.trim().isEmpty
              ? null
              : _descriptionController.text.trim(),
          frequency: _rhythm.frequency,
          periodInterval: _rhythm.interval,
          periodConfig: _weekdays,
          assignmentType: _assignmentType,
          // Empty = whole household; one id = a fixed owner; several = the
          // rotation pool. The backend's rotation state honors this subset.
          assignmentConfig: _noOne ? const [] : _who.toList(),
          supplies: List.unmodifiable(_supplies),
          category: _category,
          effort: _effort,
        ),
      );

      _learnFromSave();
      if (!mounted) return;
      widget.dirtyNotifier?.value = false;
      // Toast before the pop: the messenger sits above this route, so the
      // confirmation outlives the sheet and lands on the list behind it.
      AppToast.success(context, _l10n.choreCreationChoreAdded);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(context, friendlyErrorMessage(e, _l10n));
    }
  }

  /// The backend's PATCH replaces name/schedule/assignment wholesale rather
  /// than merging, so the full chore is sent back, including what this sheet
  /// doesn't edit (rotation type, start date), echoed unchanged so it
  /// survives the round trip.
  ///
  /// Saved locally and queued, so editing works offline; the repository syncs
  /// it and refreshes the queue afterwards.
  Future<void> _onSaveEdit(Chore existing) async {
    try {
      final choreRepo = await ref.read(choreRepositoryProvider.future);
      await choreRepo.updateOfflineFirst(
        existing,
        UpdateChoreRequest(
          name: _nameController.text.trim(),
          // Empty means cleared: a missing field keeps the old one.
          description: _descriptionController.text.trim(),
          rotationType: existing.rotationType,
          frequency: _rhythm.frequency,
          periodInterval: _rhythm.interval,
          periodConfig: _weekdays,
          startDate: existing.startDate,
          trackDateOnly: _trackDateOnly,
          rollover: _rollover,
          assignmentType: _assignmentType,
          assignmentConfig: _noOne ? const [] : _who.toList(),
          // A server that did not say which there are must not be told none.
          supplies: existing.suppliesKnown || _supplies.isNotEmpty
              ? List.unmodifiable(_supplies)
              : null,
          // Empty means cleared: a missing field keeps the old one.
          category: _category ?? '',
          effort: _effort,
        ),
      );

      if (!mounted) return;
      widget.dirtyNotifier?.value = false;
      Navigator.of(context).pop(true);
      AppToast.success(context, _l10n.choreEditSaved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  /// The days a weekly chore is saved with, Monday first.
  List<String> get _weekdays => _rhythm.frequency != 'weekly'
      ? const []
      : _daysSet
          ? [
              for (final day in choreWeekdays)
                if (_days.contains(day)) day,
            ]
          : [_quietDay];

  /// Several people share the chore, so the order they take it in matters.
  bool get _rotates => !_noOne && _who.length != 1;

  String get _assignmentType => _noOne
      ? 'no-assignment'
      // One person's is a rotation of one.
      : _who.length == 1
          ? 'round-robin'
          : _order;

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _intervalController.dispose();
    _supplyController.dispose();
    _supplyFocusNode.dispose();
    super.dispose();
  }

  void _pickRhythm(_Rhythm rhythm, {bool own = false}) {
    setState(() {
      _rhythm = rhythm;
      _ownRhythm = own;
      _rhythmChosen = true;
      _rhythmGuessed = false;
    });
    _markDirty();
  }

  /// Opens the number and its unit, a step on from what is picked: one and
  /// two weeks are chips of their own.
  void _openOwnRhythm() {
    final next = _usualRhythms.contains(_rhythm)
        ? switch (_rhythm.frequency) {
            'daily' => (frequency: 'daily', interval: 2),
            'monthly' => (frequency: 'monthly', interval: 3),
            _ => (frequency: 'weekly', interval: 3),
          }
        : _rhythm;
    _intervalController.text = '${next.interval}';
    _pickRhythm(next, own: true);
  }

  /// The first tap moves the day; from then on taps add and take away.
  void _pickDay(String day) {
    setState(() {
      final now = _weekdays;
      _days
        ..clear()
        ..addAll(now);
      if (!_dayTapped && now.length == 1 && now.single != day) {
        _days
          ..clear()
          ..add(day);
      } else if (!_days.contains(day)) {
        _days.add(day);
      } else if (_days.length > 1) {
        _days.remove(day);
      }
      _daysSet = _dayTapped = true;
    });
    _markDirty();
  }

  void _pickPerson(String id) {
    setState(() {
      _noOne = false;
      if (!_who.add(id)) _who.remove(id);
    });
    _markDirty();
  }

  void _addSupply([String? submitted]) {
    final supply = (submitted ?? _supplyController.text).trim();
    if (supply.isEmpty) return;
    final alreadyAdded = _supplies.any(
      (existing) => existing.toLowerCase() == supply.toLowerCase(),
    );
    setState(() {
      if (!alreadyAdded) _supplies.add(supply);
      _supplyController.clear();
    });
    if (!alreadyAdded) _markDirty();
    _supplyFocusNode.requestFocus();
  }

  List<String> _suggestedSupplies(BuildContext context) {
    final kind = _suggestion.kind;
    if (kind == null) return const [];
    final lang = Localizations.localeOf(context).languageCode;
    final added = {for (final s in _supplies) s.toLowerCase()};
    return [
      for (final s in kind.suppliesIn(lang))
        if (!added.contains(s.toLowerCase())) s,
    ];
  }

  void _removeSupply(String supply) {
    setState(() => _supplies.remove(supply));
    _markDirty();
  }

  /// "Every 3 weeks", with the number also where it is one.
  static String _every(AppLocalizations l10n, String unit, int n) =>
      switch (unit) {
        'hourly' => l10n.choreEveryHours(n),
        'daily' => l10n.choreEveryDays(n),
        'monthly' => l10n.choreEveryMonths(n),
        'yearly' => l10n.choreEveryYears(n),
        _ => l10n.choreEveryWeeks(n),
      };

  /// Who does it, in one sentence.
  String _whoWords(AppLocalizations l10n, ChorePeople people) {
    if (_noOne) return l10n.choreWhyNobody;
    if (_who.length == 1) {
      return people.isMe(_who.single)
          ? l10n.choreWhyAlwaysYou
          : l10n.choreWhyAlways(people.called(l10n, _who.single));
    }
    final order = switch (_order) {
      'who-least-did-first' => l10n.choreCreationAssignHintLeast,
      'random' => l10n.choreCreationAssignHintRandom,
      'in-alphabetical-order' => l10n.choreCreationAssignHintAlpha,
      _ => l10n.choreCreationAssignHintTurns,
    };
    return _who.isEmpty
        ? order
        : '${l10n.choreWhoAmongSelected(_who.length)} $order';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = _l10n;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppInput(
          size: AppInputSize.lg,
          hint: l10n.choreCreationNameHint,
          controller: _nameController,
          textInputAction: TextInputAction.next,
          maxLength: 100,
          onChanged: (_) {
            _markDirty();
            setState(_guessFromName);
          },
        ),
        if (_rhythmGuessed || _zoneGuessed)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.xs),
            child: Text(
              l10n.choreGuessedFromName([
                if (_rhythmGuessed)
                  choreRhythmLabel(l10n, _rhythm.frequency, _rhythm.interval),
                if (_zoneGuessed && _category != null) _category!,
              ].join(' · ')),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ),
        ..._howOften(l10n),
        // Alone in the house there is nobody to share with, so who does it
        // is not a question.
        if (_sharedHousehold) ..._whoDoesIt(l10n, muted),
        const SizedBox(height: MitlistSpacing.sm),
        _MoreLine(
          text: [
            l10n.choreCreationMoreOptions,
            if (_category != null && !_zoneGuessed) _category!,
            if (_supplies.length == 1)
              l10n.choreSupplySingular(1)
            else if (_supplies.isNotEmpty)
              l10n.choreSupplyPlural(_supplies.length),
          ].join(' · '),
          open: _showMore,
          onTap: () => setState(() => _showMore = !_showMore),
        ),
        _Fold(open: _showMore, builder: () => _more(l10n, muted)),
        const SizedBox(height: MitlistSpacing.md),
        SizedBox(
          width: double.infinity,
          child: AppButton(
            variant: AppButtonVariant.solid,
            color: AppButtonColor.primary,
            size: AppButtonSize.lg,
            text: widget.existingChore != null
                ? (_isSaving ? l10n.commonSaving : l10n.commonSave)
                : (_isSaving ? l10n.commonAdding : l10n.choreAddChore),
            isLoading: _isSaving,
            onPressed: _canCreate ? _onCreate : null,
          ),
        ),
      ],
    );
  }

  List<Widget> _howOften(AppLocalizations l10n) {
    final usual = !_ownRhythm && _usualRhythms.contains(_rhythm);
    final bins = ChoreCatalog.guess(_nameController.text)?.kind?.id == 'bins';
    return [
      _Heading(l10n.choreHowOften),
      _Chips([
        for (final rhythm in _usualRhythms)
          AppChip(
            label: choreRhythmLabel(l10n, rhythm.frequency, rhythm.interval),
            selected: usual && rhythm == _rhythm,
            onSelected: (_) => _pickRhythm(rhythm),
          ),
        AppChip(
          label: usual || _ownRhythm
              ? l10n.choreOtherRhythm
              : choreRhythmLabel(l10n, _rhythm.frequency, _rhythm.interval),
          selected: !usual,
          onSelected: (_) => _openOwnRhythm(),
        ),
      ]),
      _Fold(
        open: _ownRhythm,
        builder: () => Padding(
          padding: const EdgeInsets.only(top: MitlistSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: MitlistSpacing.space16,
                child: AppInput(
                  semanticLabel: l10n.choreEveryHowMany,
                  controller: _intervalController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  onChanged: (typed) => _pickRhythm(
                    (
                      frequency: _rhythm.frequency,
                      interval: (int.tryParse(typed) ?? 1).clamp(1, 999),
                    ),
                    own: true,
                  ),
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: _Chips([
                  for (final unit in [
                    'daily',
                    'weekly',
                    'monthly',
                    'yearly',
                    if (widget.existingChore?.frequency == 'hourly') 'hourly',
                  ])
                    AppChip(
                      label: _every(l10n, unit, _rhythm.interval),
                      selected: _rhythm.frequency == unit,
                      onSelected: (_) => _pickRhythm(
                        (frequency: unit, interval: _rhythm.interval),
                        own: true,
                      ),
                    ),
                ]),
              ),
            ],
          ),
        ),
      ),
      _Fold(
        open: _rhythm.frequency == 'weekly',
        builder: () {
          final days = _weekdays;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The bins go out the evening before they are fetched, which is
              // the day to say here.
              _Heading(bins ? l10n.choreCollectionDay : l10n.choreWhichDay),
              _Chips([
                for (final (i, short) in [
                  l10n.choreDayMon,
                  l10n.choreDayTue,
                  l10n.choreDayWed,
                  l10n.choreDayThu,
                  l10n.choreDayFri,
                  l10n.choreDaySat,
                  l10n.choreDaySun,
                ].indexed)
                  AppChip(
                    label: short,
                    // 1 January 2024 was a Monday.
                    semanticLabel: DateFormat.EEEE(l10n.localeName)
                        .format(DateTime(2024, 1, 1 + i)),
                    selected: days.contains(choreWeekdays[i]),
                    onSelected: (_) => _pickDay(choreWeekdays[i]),
                  ),
              ]),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _whoDoesIt(AppLocalizations l10n, TextStyle? muted) {
    final people = ChorePeople.of(
      _members,
      me: ref.watch(currentUserIdProvider).valueOrNull,
    );
    Widget person(String id) => PersonChip(
          id: id,
          people: people,
          selected: !_noOne && _who.contains(id),
          onTap: () => _pickPerson(id),
        );
    final big = isBigHousehold(_members.length);
    return [
      _Heading(l10n.choreCreationAssignLabel),
      _Chips([
        AppChip(
          label: l10n.choreWhoEveryone,
          selected: !_noOne && _who.isEmpty,
          onSelected: (_) {
            setState(() {
              _noOne = false;
              _who.clear();
            });
            _markDirty();
          },
        ),
        if (!big)
          for (final id in people.living) person(id),
        AppChip(
          label: l10n.choreAnyoneTitle,
          selected: _noOne,
          onSelected: (_) {
            setState(() {
              _noOne = !_noOne;
              if (_noOne) _who.clear();
            });
            _markDirty();
          },
        ),
        // A big household: the people under the two choices, with a search,
        // the picked ones first.
        if (big)
          HouseholdPeopleList(
            wrap: true,
            spacing: MitlistSpacing.sm,
            people: [
              for (final m in _members) (id: m.userId, name: m.displayName),
            ],
            first: _who,
            itemBuilder: (context, id) => person(id),
          ),
      ]),
      const SizedBox(height: MitlistSpacing.sm),
      Text(_whoWords(l10n, people), style: muted),
    ];
  }

  /// What a chore can do without: nothing here has to be answered.
  Widget _more(AppLocalizations l10n, TextStyle? muted) {
    final zones = _activeGroupZones();
    final suggested = _suggestedSupplies(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_sharedHousehold && _rotates) ...[
          _Heading(l10n.choreWhoOrderLabel),
          _Chips([
            for (final (order, label) in [
              ('round-robin', l10n.choreCreationAssignTakeTurns),
              ('who-least-did-first', l10n.choreCreationAssignLeastDone),
              // Not offered any more, but a chore that has it keeps it.
              if (widget.existingChore?.assignmentType == 'random')
                ('random', l10n.choreCreationAssignRandom),
              if (widget.existingChore?.assignmentType ==
                  'in-alphabetical-order')
                ('in-alphabetical-order', l10n.choreCreationAssignAlphabetical),
            ])
              AppChip(
                label: label,
                selected: _order == order,
                onSelected: (_) {
                  setState(() => _order = order);
                  _markDirty();
                },
              ),
          ]),
        ],
        // Bigger jobs count for more when a turn goes to whoever has had the
        // least to do.
        if (_sharedHousehold) ...[
          _Heading(l10n.choreEffortLabel),
          _Chips([
            for (final effort in const [1, 2, 3])
              AppChip(
                label: _effortLabel(l10n, effort),
                selected: _effort == effort,
                onSelected: (_) {
                  setState(() {
                    _effort = effort;
                    _effortChosen = true;
                    _effortGuessed = false;
                  });
                  _markDirty();
                },
              ),
          ]),
        ],
        _Heading(l10n.choreCreationZoneLabel),
        _Chips([
          for (final zone in zones)
            AppChip(
              label: zone,
              selected: _category == zone,
              onSelected: (_) {
                setState(() {
                  _category = _category == zone ? null : zone;
                  _zoneChosen = true;
                  _zoneGuessed = false;
                });
                _markDirty();
              },
              onLongPress: () => unawaited(_removeZone(zone)),
            ),
          // Here even with no zones yet: this is how the first one is made.
          AppChip(
            label: l10n.sheetGroupSettingsAddZone,
            leading: const AppIcon(name: 'plus', size: 14),
            onSelected: (_) => unawaited(_addZone()),
          ),
        ]),
        if (zones.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Text(l10n.choreCreationZoneManageHint, style: muted),
        ],
        if (_groupId != null) ...[
          _Heading(l10n.choreDetailSupplies),
          // What this kind of chore usually uses up is offered and never
          // added unasked.
          if (_supplies.isNotEmpty || suggested.isNotEmpty) ...[
            _Chips([
              for (final supply in _supplies)
                AppChip(
                  label: supply,
                  semanticLabel: '${l10n.commonRemove} $supply',
                  selected: true,
                  leading: const AppIcon(name: 'xMark'),
                  onSelected: (_) => _removeSupply(supply),
                ),
              for (final supply in suggested)
                AppChip(
                  label: supply,
                  semanticLabel: '${l10n.commonAdd} $supply',
                  leading: const AppIcon(name: 'plus', size: 14),
                  onSelected: (_) {
                    setState(() => _supplies.add(supply));
                    _markDirty();
                  },
                ),
            ]),
            const SizedBox(height: MitlistSpacing.sm),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: GrocerySuggestionField(
                  controller: _supplyController,
                  focusNode: _supplyFocusNode,
                  groupId: _groupId!,
                  // The heading above already says Supplies.
                  suggestionContext: GrocerySuggestionContext.choreSupply,
                  onSubmitted: _addSupply,
                  submitOnSelect: true,
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              AppButton(
                text: l10n.commonAdd,
                size: AppButtonSize.sm,
                variant: AppButtonVariant.outline,
                onPressed: () => _addSupply(),
              ),
            ],
          ),
        ],
        const SizedBox(height: MitlistSpacing.md),
        AppInput(
          hint: l10n.choreCreationNotesHint,
          controller: _descriptionController,
          textInputAction: TextInputAction.newline,
          keyboardType: TextInputType.multiline,
          minLines: 1,
          maxLines: 5,
          maxLength: 500,
          onChanged: (_) => _markDirty(),
        ),
        if (widget.existingChore?.trackDateOnly ?? false) ...[
          const SizedBox(height: MitlistSpacing.md),
          _OptionToggle(
            value: _trackDateOnly,
            onChanged: (value) {
              setState(() => _trackDateOnly = value);
              _markDirty();
            },
            title: l10n.choreCreationLogWhenDone,
            helper: l10n.choreCreationLogWhenDoneHelper,
          ),
        ],
        if (widget.existingChore?.rollover ?? false) ...[
          const SizedBox(height: MitlistSpacing.md),
          _OptionToggle(
            value: _rollover,
            onChanged: (value) {
              setState(() => _rollover = value);
              _markDirty();
            },
            title: l10n.choreCreationRollOver,
            helper: l10n.choreCreationRollOverHelper,
          ),
        ],
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(
          top: MitlistSpacing.md,
          bottom: MitlistSpacing.sm,
        ),
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleSmall),
        ),
      );
}

class _Chips extends StatelessWidget {
  const _Chips(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: MitlistSpacing.sm,
        runSpacing: MitlistSpacing.sm,
        children: children,
      );
}

/// Part of the form that opens in place.
class _Fold extends StatelessWidget {
  const _Fold({required this.open, required this.builder});

  final bool open;
  final Widget Function() builder;

  @override
  Widget build(BuildContext context) => MotionSize(
        child: open
            ? SizedBox(width: double.infinity, child: builder())
            : const SizedBox(width: double.infinity),
      );
}

/// The line that opens what a chore can do without.
class _MoreLine extends StatelessWidget {
  const _MoreLine({
    required this.text,
    required this.open,
    required this.onTap,
  });

  final String text;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return AppTap(
      onTap: onTap,
      expanded: open,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                text,
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: color),
              ),
            ),
            const SizedBox(width: MitlistSpacing.xs),
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 18,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String title;
  final String helper;

  const _OptionToggle({
    required this.value,
    required this.onChanged,
    required this.title,
    required this.helper,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    // One tick box: the square, its title and what it does.
    return AppTap(
      button: false,
      checked: value,
      onTap: () => onChanged(!value),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeFocus(
            child: ExcludeSemantics(
              child: AnimatedCheckToggle(value: value, onChanged: onChanged),
            ),
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.xs),
                    child: Text(title, style: textTheme.bodyMedium),
                  ),
                  const SizedBox(height: MitlistSpacing.xs),
                  Text(
                    helper,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
