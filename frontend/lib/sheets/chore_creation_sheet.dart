import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../models/group_models.dart';
import '../moments/moment_director.dart';
import '../moments/pieces/ink_marker.dart';
import '../providers/chore_provider.dart';
import '../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../providers/grocery_provider.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart' show grocerySeedProvider;
import '../repositories/chore_repository.dart';
import '../router.dart' show currentGroupIdProvider;
import '../services/response_cache_interceptor.dart';
import '../services/scan/grocery_suggestion_service.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import '../utils/active_group_context.dart';
import '../utils/chore_catalog.dart';
import '../utils/chore_day.dart';
import '../utils/chore_guess_memory.dart';
import '../utils/chore_next_due.dart';
import '../utils/chore_note.dart' show choreList;
import '../utils/chore_rhythm_label.dart';
import '../utils/chore_subtask_ideas.dart';
import '../utils/chore_words.dart';
import '../utils/friendly_error.dart';
import '../utils/keeps_typing.dart';
import '../utils/silent_failure.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_input.dart';
import '../widgets/app_tap.dart';
import '../widgets/app_toast.dart';
import '../widgets/chip.dart';
import '../widgets/chores/choices.dart';
import '../widgets/chores/person_chip.dart';
import '../widgets/chores/writing.dart';
import '../widgets/item_icon.dart';
import '../widgets/member_search.dart';
import '../widgets/motion_size.dart';
import '../widgets/steady_page.dart';

/// How often a chore comes round, as the server names it.
typedef _Rhythm = ({String frequency, int interval});

const _Rhythm _weekly = (frequency: 'weekly', interval: 1);

/// The rhythms most chores have, one tap each.
const List<_Rhythm> _usualRhythms = [
  (frequency: 'daily', interval: 1),
  (frequency: 'daily', interval: 2),
  _weekly,
  (frequency: 'weekly', interval: 2),
  (frequency: 'monthly', interval: 1),
  (frequency: 'adaptive', interval: 1),
  (frequency: 'none', interval: 1),
];

/// What can be said differently in the sentence, each with its choices over
/// the button.
enum _Blank { often, day, who, order, zone, effort, more }

/// What is written by hand under it.
enum _Writing { parts, supplies, notes }

/// One subtask as it is written: a line with an empty box.
class _Part {
  _Part({this.id, String title = '', this.ticked = false})
      : title = TextEditingController(text: title);

  final String? id;
  final TextEditingController title;
  final FocusNode focus = FocusNode();
  final bool ticked;

  String get words => title.text.trim();
  bool get empty => words.isEmpty;

  void dispose() {
    title.dispose();
    focus.dispose();
  }
}

/// Writing a chore down, and changing one: its name, marked in the colour of
/// whoever gets the first turn, then its plan as a sentence ("Every week ·
/// Sunday", "Everyone · Take turns"), each part of it pressed to say it
/// differently. Whatever is added is one more line of the same note, and
/// what can be chosen always stands in the same place, right over the
/// button, so the sentence never moves under somebody's finger.
class ChoreCreationSheet extends ConsumerStatefulWidget {
  const ChoreCreationSheet({
    super.key,
    this.initialTitle,
    this.initialDescription,
    this.existingChore,
    this.current,
    this.people,
    this.away,
    this.dirtyNotifier,
  });

  final String? initialTitle;
  final String? initialDescription;

  /// When set, the sheet edits this chore in place instead of creating a new
  /// one: every field is prefilled and saving PATCHes the existing chore.
  final Chore? existingChore;

  /// The chore as the tab has it, whose turn it is and its subtasks, so that
  /// they are there from the first frame. Read when left out.
  final CurrentChore? current;

  /// Who lives there, where the opener knows.
  final ChorePeople? people;

  /// And who of them is away.
  final List<MemberAway>? away;
  final ValueNotifier<bool>? dirtyNotifier;

  static Future<bool?> show(
    BuildContext context, {
    String? initialTitle,
    String? initialDescription,
    Chore? existingChore,
    CurrentChore? current,
    ChorePeople? people,
    List<MemberAway>? away,
  }) async {
    final dirty = ValueNotifier<bool>(false);
    final l10n = AppLocalizations.of(context)!;
    final existing = existingChore ?? current?.chore;
    final future = showAppBottomSheet<bool>(
      context: context,
      title: existing == null ? l10n.choreCreationTitle : l10n.choreEditTitle,
      isDirtyListenable: dirty,
      bodyScrolls: false,
      body: ChoreCreationSheet(
        initialTitle: initialTitle,
        initialDescription: initialDescription,
        existingChore: existing,
        current: current,
        people: people,
        away: away,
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
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _supply = TextEditingController();
  final _nameFocus = FocusNode();
  final _notesFocus = FocusNode();
  final _supplyFocus = FocusNode();
  final _tray = GlobalKey();
  final _blanks = {for (final blank in _Blank.values) blank: GlobalKey()};

  /// What is being chosen, and what is being written; never both.
  _Blank? _open;
  _Writing? _writing;

  /// What has a place in the note although nothing stands there yet.
  final Set<_Writing> _added = {};

  /// The first frame has been shown: what comes from now on arrives.
  bool _shown = false;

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
  bool _trackDateOnly = false;
  bool _rollover = false;
  String? _zone;

  /// A zone is being named over the button.
  bool _namingZone = false;
  final List<String> _supplies = [];

  /// Where in the line the supply being typed belongs; null for its end.
  int? _supplyAt;

  /// What the words typed there may mean.
  List<GrocerySuggestion> _found = const [];
  Timer? _lookUp;
  int _lookUps = 0;

  /// The subtasks, the last one always an empty line to write the next on.
  final List<_Part> _parts = [];

  /// Those the chore came with, by id, to say what is gone and to put back.
  List<({String id, String title})> _partsBefore = const [];

  // What the name suggests (rhythm, zone, effort) and what of it is on
  // screen because it was guessed. A choice the person makes is never
  // overwritten by a later guess.
  ChoreGuessMemory _guessMemory = ChoreGuessMemory();
  ChoreSuggestion _suggestion = ChoreSuggestion.none;
  bool _rhythmChosen = false;
  bool _rhythmGuessed = false;
  bool _zoneChosen = false;
  bool _zoneGuessed = false;

  /// How big a job it is, 1 to 3; null while nobody said and the name does
  /// not tell.
  int? _effort;
  bool _effortChosen = false;

  /// Who lives here, first in first, as a rotation goes.
  List<String> _household = const [];
  ChorePeople _people = ChorePeople.none;

  /// Selected member ids. Empty = the whole household rotates.
  final Set<String> _who = {};

  /// Nobody's in particular: whoever gets to it.
  bool _noOne = false;

  /// The household's chores and time away, for whose turn is first.
  List<CurrentChore> _rows = const [];
  List<MemberAway> _away = const [];
  bool _isSaving = false;

  static const _maxName = 100;
  static const _maxNotes = 500;
  static const _maxLine = 200;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  Chore? get _existing => widget.existingChore;

  @override
  void initState() {
    super.initState();
    _people = widget.people ?? ChorePeople.none;
    _household = [
      for (final id in _people.fullNames.keys)
        if (_people.living.contains(id)) id,
    ];
    _away = widget.away ?? const [];
    // The day and whose turn it is are right from the first frame where the
    // app has the chores already.
    final groupId = _existing?.groupId ??
        resolveActiveGroupId(
            ref.read(cachedGroupsProvider).valueOrNull ?? const [],
            ref.read(currentGroupIdProvider));
    if (groupId != null) {
      _takeRows(
          ref.read(cachedCurrentChoresByGroupProvider(groupId)).valueOrNull ??
              const []);
    }
    _name.text = widget.initialTitle ?? '';
    _notes.text = widget.initialDescription ?? '';
    _guessFromName();
    if (_existing case final chore?) _prefillFrom(chore);
    if (_notes.text.isNotEmpty) _added.add(_Writing.notes);
    for (final focus in [_nameFocus, _notesFocus, _supplyFocus]) {
      focus.addListener(_focusMoved);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _shown = true);
    unawaited(_load());
  }

  /// Mirrors [_plan] in the other direction, so an edited chore opens exactly
  /// as it was saved.
  void _prefillFrom(Chore chore) {
    _name.text = chore.name;
    _notes.text = chore.description ?? '';
    _rhythm = (
      frequency: chore.frequency,
      interval: chore.periodInterval < 1 ? 1 : chore.periodInterval,
    );
    // One that was never put on a day is not put on one by an edit.
    _daysSet = chore.frequency == 'weekly';
    _days.addAll(chore.periodConfig);
    _trackDateOnly = chore.trackDateOnly;
    _rollover = chore.rollover;
    _zone = (chore.category ?? '').isEmpty ? null : chore.category;
    _effort = chore.effort;
    _supplies.addAll(chore.supplies);
    _noOne = chore.assignmentType == 'no-assignment';
    if (!_noOne) {
      _who.addAll(chore.assignmentConfig);
      if (chore.assignmentType.isNotEmpty) _order = chore.assignmentType;
    }
    if (widget.current?.subtasks case final parts?) _takeParts(parts);
  }

  void _takeRows(List<CurrentChore> rows) {
    _rows = rows;
    _quietDay = lightestWeekday(rows.map((row) => row.chore), DateTime.now());
  }

  void _takeParts(List<ChoreSubtask> parts) {
    _partsBefore = [for (final p in parts) (id: p.id, title: p.title)];
    if (parts.isEmpty) return;
    _parts.insertAll(0, [
      for (final p in parts)
        _follow(_Part(id: p.id, title: p.title, ticked: p.completed)),
    ]);
    if (!_parts.last.empty) _parts.add(_follow(_Part()));
  }

  _Part _follow(_Part part) => part..focus.addListener(_focusMoved);

  @override
  void dispose() {
    _lookUp?.cancel();
    for (final part in _parts) {
      part.dispose();
    }
    _name.dispose();
    _notes.dispose();
    _supply.dispose();
    _nameFocus.dispose();
    _notesFocus.dispose();
    _supplyFocus.dispose();
    super.dispose();
  }

  // ---- What the device knows -------------------------------------------------

  Future<void> _load() async {
    final String groupId;
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      final active = _existing?.groupId ??
          resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
      if (active == null || !mounted) return;
      groupId = active;
    } catch (e, st) {
      reportSilentFailure(e, st);
      return;
    }
    unawaited(_loadPeople(groupId));
    unawaited(_loadGuessMemory(groupId));
    await _loadChores(groupId);
  }

  Future<void> _loadPeople(String groupId) async {
    void take(List<GroupMemberProfile> members, String? me) {
      if (!mounted || members.isEmpty) return;
      setState(() {
        _people = ChorePeople.of(members, me: me);
        _household = [
          for (final m in members)
            if (m.isActive) m.userId,
        ];
      });
    }

    try {
      final me = await ref.read(currentUserIdProvider.future);
      final service = await ref.read(groupServiceProviderAsync.future);
      if (_household.isEmpty) {
        try {
          take(
            await ResponseCacheInterceptor.savedOnly(
                () => service.listMembers(groupId)),
            me,
          );
        } catch (_) {
          // Never read on this device; asked for below.
        }
      }
      take(await service.listMembers(groupId), me);
    } catch (_) {
      // "Everyone" needs no names, and the rest waits for a connection.
    }
  }

  Future<void> _loadChores(String groupId) async {
    try {
      final repo = await ref.read(choreRepositoryProvider.future);
      var rows = await repo.getCurrentChoresOnce(groupId);
      if (!mounted) return;
      CurrentChore? own() => rows.firstWhereOrNull(
          (row) => row.chore.id == repo.resolveId(_existing?.id ?? ''));
      setState(() => _takeRows(rows));
      if (_existing case final chore? when widget.current?.subtasks == null) {
        // A server that sends them apart is asked for this chore's.
        if (own()?.subtasks == null) {
          await repo.readSubtasks(chore);
          rows = await repo.getCurrentChoresOnce(groupId);
        }
        final parts = own()?.subtasks;
        if (!mounted || parts == null || _partsBefore.isNotEmpty) return;
        setState(() => _takeParts(parts));
      }
    } catch (_) {
      // Tomorrow, then, and whoever moved in first.
    }
    try {
      final service = await ref.read(choreServiceProviderAsync.future);
      final away = await ResponseCacheInterceptor.savedOnly(
          () => service.listAway(groupId));
      if (mounted && (away ?? const []).isNotEmpty) {
        setState(() => _away = away!);
      }
    } catch (_) {
      // The server passes over whoever is away.
    }
  }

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

  String get _lang {
    final code = Localizations.localeOf(context).languageCode;
    return ChoreCatalog.languages.contains(code) ? code : 'en';
  }

  Group? _groupIn(List<Group>? groups) {
    final id = _existing?.groupId ??
        resolveActiveGroupId(
            groups ?? const [], ref.read(currentGroupIdProvider));
    return groups?.firstWhereOrNull((group) => group.id == id);
  }

  Group? get _group => _groupIn(ref.read(cachedGroupsProvider).valueOrNull);
  List<String> get _zones => _group?.choreZones ?? const [];

  /// More than one person lives here: from the member list once it loads,
  /// from the cached household before that, so who does it does not pop in.
  bool get _shared => _household.isNotEmpty
      ? _household.length > 1
      : (_group?.memberCount ?? 0) > 1;

  // ---- What the name tells ---------------------------------------------------

  /// Fills in what the name tells (a new chore only): how often it comes
  /// round, its zone and how big it is, until the person says so themselves.
  /// A name the catalog doesn't know takes back what an earlier guess filled
  /// in. Answers whether anything on screen changed.
  bool _guessFromName() {
    if (_existing != null) return false;
    final before = (_rhythm, _zone, _rhythmGuessed, _zoneGuessed, _suggestion);
    final s = _guessMemory.suggest(_name.text, _zones);
    _suggestion = s;
    if (!_rhythmChosen) {
      if (s.frequency case final frequency?) {
        _rhythm = (frequency: frequency, interval: s.interval);
        _rhythmGuessed = true;
      } else if (_rhythmGuessed) {
        _rhythm = _weekly;
        _rhythmGuessed = false;
      }
    }
    if (!_effortChosen) _effort = s.kind?.effort;
    if (!_zoneChosen) {
      if (s.zone != null) {
        _zone = s.zone;
        _zoneGuessed = true;
      } else if (_zoneGuessed) {
        _zone = null;
        _zoneGuessed = false;
      }
    }
    return before !=
        (_rhythm, _zone, _rhythmGuessed, _zoneGuessed, _suggestion);
  }

  void _learnFromSave(String groupId) {
    _guessMemory.learn(
      _name.text,
      frequency: _rhythm.frequency,
      interval: _rhythm.interval,
      zone: _zone,
      zones: _zones,
    );
    unawaited(() async {
      try {
        await _guessMemory.save(await SharedPreferences.getInstance(), groupId);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }());
  }

  void _named(String _) {
    _dirty();
    if (_guessFromName()) setState(() {});
  }

  void _dirty() => widget.dirtyNotifier?.value = true;

  // ---- The plan --------------------------------------------------------------

  bool get _onDays => _rhythm.frequency == 'weekly';

  /// The days a weekly chore is saved with, Monday first.
  List<String> get _weekdays => !_onDays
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

  /// The chore as it stands here, everything but its subtasks.
  Chore get _plan {
    final now = DateTime.now();
    return Chore(
      id: _existing?.id ?? '',
      groupId: _existing?.groupId ?? '',
      name: _name.text.trim(),
      description: _notes.text.trim(),
      rotationType: _existing?.rotationType ?? 'none',
      frequency: _rhythm.frequency,
      periodInterval: _rhythm.interval,
      periodConfig: _weekdays,
      startDate: _existing?.startDate,
      trackDateOnly: _trackDateOnly,
      rollover: _rollover,
      assignmentType: _assignmentType,
      // Empty = whole household; one id = a fixed owner; several = the
      // rotation pool. The backend's rotation state honors this subset.
      assignmentConfig: _noOne ? const [] : _who.toList(),
      supplies: List.unmodifiable(_supplies),
      // A server that did not say which there are must not be told none.
      suppliesKnown: (_existing?.suppliesKnown ?? true) || _supplies.isNotEmpty,
      category: _zone,
      effort: _effort,
      isActive: true,
      createdAt: _existing?.createdAt ?? now,
      updatedAt: now,
    );
  }

  /// Who gets the first turn, in whose colour the name is marked; null for
  /// whoever gets to it.
  String? get _first {
    if (_noOne || _rhythm.frequency == 'adaptive') return null;
    final among = [
      for (final id in _household)
        if (_who.isEmpty || _who.contains(id)) id,
    ];
    final own = widget.current ??
        _rows.firstWhereOrNull((row) => row.chore.id == _existing?.id);
    if (own != null) {
      final turn = own.pendingAssignment;
      final holder =
          turn != null && own.turnOpen ? turn.userId : own.nextAssigneeUserId;
      if (holder != null && among.contains(holder)) return holder;
    }
    final now = DateTime.now();
    return whoStarts(
      _rows.where((row) => row.chore.id != _existing?.id),
      order: among,
      due: nextChoreDue(now, _plan) ?? now,
      away: _away,
    );
  }

  // ---- Choosing --------------------------------------------------------------

  void _toggle(_Blank blank) {
    final byKeys =
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final typing = _typing;
    _tidy();
    setState(() {
      _open = _open == blank ? null : blank;
      _writing = null;
      _namingZone = false;
      if (blank == _Blank.often) _ownRhythm = !_usualRhythms.contains(_rhythm);
    });
    MomentDirector.of(context).touch();
    if (typing) FocusManager.instance.primaryFocus?.unfocus();
    if (_open == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _open != blank) return;
      _bringIntoView(_blanks[blank]!);
      final tray = _tray.currentContext;
      if (tray == null) return;
      // Whoever pressed with a key, or hears the page, goes on in the
      // choices; Escape brings them back.
      if (byKeys && !typing) {
        Focus.of(tray).traversalDescendants.firstOrNull?.requestFocus();
      }
      if (MediaQuery.accessibleNavigationOf(context)) {
        tray.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
      }
    });
  }

  /// The part of the sentence that is being said differently stays in sight
  /// when its choices take the room under it.
  void _bringIntoView(GlobalKey key) {
    Future<void> show() async {
      final at = key.currentContext;
      if (!mounted || at == null || !at.mounted) return;
      await Scrollable.ensureVisible(
        at,
        duration: MitlistAnimations.resolve(
            context, SpringCurve.settleTime(MitlistSprings.snap)),
        curve: const SpringCurve(MitlistSprings.snap),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }

    // Once the choices have all their room.
    final wait = MitlistAnimations.resolve(context, MitlistAnimations.fast);
    if (wait == Duration.zero) {
      unawaited(show());
    } else {
      unawaited(Future<void>.delayed(wait, show));
    }
  }

  /// Closes the choices; what was chosen stands in the sentence.
  void _close() {
    final blank = _open;
    if (blank == null) return;
    setState(() {
      _open = null;
      _namingZone = false;
    });
    if (MediaQuery.accessibleNavigationOf(context)) {
      _blanks[blank]!
          .currentContext
          ?.findRenderObject()
          ?.sendSemanticsEvent(const FocusSemanticEvent());
    }
  }

  void _choose(VoidCallback change, {bool close = true}) {
    MomentDirector.of(context).touch();
    setState(change);
    _dirty();
    if (close) _close();
  }

  void _pickRhythm(_Rhythm rhythm, {bool own = false}) => _choose(() {
        _rhythm = rhythm;
        _ownRhythm = own;
        _rhythmChosen = true;
        _rhythmGuessed = false;
      }, close: !own);

  /// Opens the number and its unit, a step on from what is picked: the usual
  /// ones are chips of their own.
  void _openOwnRhythm() => _pickRhythm(
        _usualRhythms.contains(_rhythm)
            ? switch (_rhythm.frequency) {
                'daily' => (frequency: 'daily', interval: 3),
                'monthly' => (frequency: 'monthly', interval: 3),
                _ => (frequency: 'weekly', interval: 3),
              }
            : _rhythm,
        own: true,
      );

  /// The first tap moves the day; from then on taps add and take away.
  void _pickDay(String day) => _choose(() {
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
      }, close: false);

  void _pickPerson(String id) => _choose(() {
        _noOne = false;
        if (!_who.add(id)) _who.remove(id);
        // Everybody picked is everyone.
        if (_who.containsAll(_household)) _who.clear();
      }, close: false);

  void _pickZone(String? zone) => _choose(() {
        _zone = zone;
        _zoneChosen = true;
        _zoneGuessed = false;
        _namingZone = false;
      });

  /// Zones are the household's, not the chore's, so editing them writes
  /// through to the group. They're editable from here because the moment you
  /// need a new zone is the moment you're filing a chore under one — sending
  /// people to household settings mid-create loses the chore. Offline the
  /// edit is queued and the cached household patched, so the new zone can be
  /// picked right away.
  Future<bool> _persistZones(List<String> zones) async {
    final l10n = _l10n;
    final groupId = _group?.id;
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
      if (mounted) AppToast.error(context, friendlyErrorMessage(e, l10n));
      return false;
    }
  }

  Future<void> _nameZone(String typed) async {
    final name = typed.trim();
    if (name.isEmpty) return setState(() => _namingZone = false);
    // Already there under some casing: just select it rather than duplicating.
    final match =
        _zones.firstWhereOrNull((z) => z.toLowerCase() == name.toLowerCase());
    if (match == null && !await _persistZones([..._zones, name])) return;
    if (mounted) _pickZone(match ?? name);
  }

  Future<void> _removeZone(String zone) async {
    final l10n = _l10n;
    MomentDirector.of(context).press();
    void close(bool yes) => Navigator.of(context, rootNavigator: true).pop(yes);
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.choreCreationRemoveZoneTitle,
      body: Text(l10n.choreCreationRemoveZoneBody(zone)),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () => close(false),
        ),
        AppButton(
          text: l10n.commonRemove,
          color: AppButtonColor.error,
          onPressed: () => close(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    if (!await _persistZones([..._zones.where((z) => z != zone)])) return;
    if (mounted && _zone == zone) setState(() => _zone = null);
  }

  // ---- Writing ---------------------------------------------------------------

  bool get _typing =>
      _nameFocus.hasFocus ||
      _notesFocus.hasFocus ||
      _supplyFocus.hasFocus ||
      _parts.any((part) => part.focus.hasFocus);

  void _focusMoved() {
    if (!mounted) return;
    final writing = _notesFocus.hasFocus
        ? _Writing.notes
        : _supplyFocus.hasFocus
            ? _Writing.supplies
            : _parts.any((part) => part.focus.hasFocus)
                ? _Writing.parts
                : null;
    final open = _typing ? null : _open;
    if (writing == _writing && open == _open) return;
    final left = _writing;
    setState(() {
      _writing = writing;
      _open = open;
    });
    if (left != null && left != writing) _tidy(left);
  }

  /// Puts what was half typed where it belongs, and takes the empty lines
  /// away.
  void _tidy([_Writing? left]) {
    if (left == null || left == _Writing.supplies) _addTypedSupply();
    if (left == null || left == _Writing.parts) {
      final gone = [
        for (final part in _parts.take(_parts.isEmpty ? 0 : _parts.length - 1))
          if (part.empty) part,
      ];
      if (gone.isNotEmpty) setState(() => gone.forEach(_dropPart));
    }
  }

  void _add(_Writing what) {
    MomentDirector.of(context).touch();
    setState(() {
      _added.add(what);
      _open = null;
      if (what == _Writing.parts && _parts.isEmpty) {
        _parts.add(_follow(_Part()));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (what) {
        case _Writing.parts:
          _parts.last.focus.requestFocus();
        case _Writing.supplies:
          _supplyFocus.requestFocus();
        case _Writing.notes:
          _notesFocus.requestFocus();
      }
    });
  }

  /// The line being written stays in sight when another came before it.
  void _followWriting() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final line =
            FocusManager.instance.primaryFocus?.context?.findRenderObject();
        if (!mounted || line is! RenderBox) return;
        line.showOnScreen(
          rect: (Offset.zero & line.size).inflate(MitlistSpacing.md),
          duration: MitlistAnimations.resolve(
              context, SpringCurve.settleTime(MitlistSprings.snap)),
          curve: const SpringCurve(MitlistSprings.snap),
        );
      });

  // Subtasks.

  void _partTyped(_Part part, String title) {
    _dirty();
    // Several lines pasted are several subtasks.
    final lines = [
      for (final line in title.split(RegExp(r'[\r\n]+')))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    if (title.contains('\n') && lines.isNotEmpty) {
      final at = _parts.indexOf(part);
      part.title.value = TextEditingValue(
        text: lines.first,
        selection: TextSelection.collapsed(offset: lines.first.length),
      );
      setState(() => _parts.insertAll(at + 1, [
            for (final line in lines.skip(1)) _follow(_Part(title: line)),
          ]));
    }
    if (!_parts.last.empty) setState(() => _parts.add(_follow(_Part())));
  }

  /// Return: on to the next line, or done after an empty one.
  void _partDone(_Part part) {
    if (part.empty) return part.focus.unfocus();
    final next = _parts.indexOf(part) + 1;
    if (next < _parts.length) _parts[next].focus.requestFocus();
  }

  /// Backspace on an empty line takes it away and goes back to the one
  /// before.
  KeyEventResult _partKey(_Part part, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.backspace ||
        part.title.text.isNotEmpty) {
      return KeyEventResult.ignored;
    }
    final at = _parts.indexOf(part);
    if (at > 0) _parts[at - 1].focus.requestFocus();
    if (at < _parts.length - 1) setState(() => _dropPart(part));
    return KeyEventResult.handled;
  }

  void _dropPart(_Part part) {
    _parts.remove(part);
    // Its field is still on screen until this frame is over.
    WidgetsBinding.instance.addPostFrameCallback((_) => part.dispose());
  }

  void _addPart(String title) {
    setState(
        () => _parts.insert(_parts.length - 1, _follow(_Part(title: title))));
    _dirty();
    _followWriting();
  }

  // Supplies.

  void _supplyTyped(String typed) {
    _dirty();
    if (typed.contains(',')) {
      final parts = typed.split(',');
      final rest = parts.removeLast().trimLeft();
      setState(() => parts.forEach(_putSupply));
      _supply.value = TextEditingValue(
        text: rest,
        selection: TextSelection.collapsed(offset: rest.length),
      );
    }
    _lookUpSupply(_supply.text);
  }

  void _putSupply(String typed) {
    final supply = typed.trim();
    if (supply.isEmpty) return;
    final at = _supplyAt ?? _supplies.length;
    if (_supplies.any((s) => s.toLowerCase() == supply.toLowerCase())) return;
    _supplies.insert(at, supply);
    if (_supplyAt != null) _supplyAt = at + 1;
  }

  void _addTypedSupply() {
    if (_supply.text.trim().isEmpty && _supplyAt == null) return;
    setState(() {
      _putSupply(_supply.text);
      _supplyAt = null;
      _supply.clear();
      _found = const [];
    });
    _lookUps++;
  }

  void _supplyDone(String _) {
    if (_supply.text.trim().isEmpty) return _supplyFocus.unfocus();
    _addTypedSupply();
  }

  void _addSupply(String supply) {
    setState(() {
      _supply.clear();
      _found = const [];
      _putSupply(supply);
      _supplyAt = null;
    });
    _lookUps++;
    _dirty();
    _followWriting();
  }

  /// A supply pressed is words again, where it stood.
  void _openSupply(int at) {
    _addTypedSupply();
    final supply = _supplies[at];
    setState(() {
      _supplies.removeAt(at);
      _supplyAt = at;
    });
    _supply.value = TextEditingValue(
      text: supply,
      selection: TextSelection.collapsed(offset: supply.length),
    );
    _add(_Writing.supplies);
  }

  KeyEventResult _supplyKey(KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.backspace ||
        _supply.text.isNotEmpty) {
      return KeyEventResult.ignored;
    }
    final before = (_supplyAt ?? _supplies.length) - 1;
    if (before >= 0) {
      _dirty();
      _openSupply(before);
    }
    return KeyEventResult.handled;
  }

  void _lookUpSupply(String typed) {
    _lookUp?.cancel();
    final asked = ++_lookUps;
    if (typed.trim().length < 2) {
      if (_found.isNotEmpty) setState(() => _found = const []);
      return;
    }
    _lookUp = Timer(const Duration(milliseconds: 180), () async {
      final groupId = _group?.id;
      if (groupId == null) return;
      var found = const <GrocerySuggestion>[];
      try {
        await ref.read(grocerySeedProvider.future);
        found = await ref.read(grocerySuggestionServiceProvider).suggest(
              typed,
              groupId,
              suggestionContext: GrocerySuggestionContext.choreSupply,
            );
      } catch (_) {
        // What is typed is added as it is.
      }
      if (mounted && asked == _lookUps) setState(() => _found = found);
    });
  }

  /// What this kind of chore uses up, then what the household's others do.
  List<String> _supplyIdeas() {
    final there = {for (final s in _supplies) s.toLowerCase()};
    return [
      for (final s in [
        ...?(_suggestion.kind ?? ChoreCatalog.guess(_name.text)?.kind)
            ?.suppliesIn(_lang),
        for (final row in _rows) ...row.chore.supplies,
      ])
        if (there.add(s.toLowerCase())) s,
    ].take(8).toList();
  }

  List<String> _partIdeas() {
    final there = {for (final part in _parts) part.words.toLowerCase()};
    return [
      for (final idea in choreSubtaskIdeas(
          _suggestion.kind ?? ChoreCatalog.guess(_name.text)?.kind, _lang))
        if (!there.contains(idea.toLowerCase())) idea,
    ];
  }

  // ---- Saving ----------------------------------------------------------------

  Future<void> _save() async {
    if (_isSaving) return;
    if (_name.text.trim().isEmpty) return _nameFocus.requestFocus();
    _tidy();
    setState(() => _isSaving = true);
    try {
      final repo = await ref.read(choreRepositoryProvider.future);
      if (!mounted) return;
      final saved = _existing == null
          ? await _create(repo)
          : await _change(repo, _existing!);
      if (saved == null || !mounted) {
        if (mounted) setState(() => _isSaving = false);
        return;
      }
      widget.dirtyNotifier?.value = false;
      // Toast before the pop: the messenger sits above this route, so the
      // confirmation outlives the sheet and lands on the note behind it.
      AppToast.undo(
        context,
        message: _existing == null
            ? _l10n.choreCreationChoreAdded
            : _l10n.choreEditSaved,
        onUndo: () => unawaited(saved().onError(reportSilentFailure)),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(context, friendlyErrorMessage(e, _l10n));
    }
  }

  /// Queued locally; the sheet closes on the local write. The outbox sends
  /// it, and a rejection shows in the sync status sheet. Answers how to take
  /// it back.
  Future<Future<void> Function()?> _create(ChoreRepository repo) async {
    final groups = await ref.read(cachedGroupsProvider.future);
    if (!mounted) return null;
    if (groups.isEmpty) {
      AppToast.info(context, _l10n.choreCreationJoinFirst);
      return null;
    }
    final groupId =
        resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    if (groupId == null) return null;
    final plan = _plan;
    final made = await repo.createOfflineFirst(
      CreateChoreRequest(
        groupId: groupId,
        name: plan.name,
        description: plan.description!.isEmpty ? null : plan.description,
        frequency: plan.frequency,
        periodInterval: plan.periodInterval,
        periodConfig: plan.periodConfig,
        trackDateOnly: plan.trackDateOnly,
        rollover: plan.rollover,
        assignmentType: plan.assignmentType,
        assignmentConfig: plan.assignmentConfig,
        supplies: plan.supplies,
        category: plan.category,
        effort: plan.effort,
      ),
      subtasks: [
        for (final part in _parts)
          if (!part.empty) part.words,
      ],
      startsWith: _first,
    );
    _learnFromSave(groupId);
    return () => repo.deleteOfflineFirst(made.chore.id,
        groupId: groupId, name: plan.name);
  }

  /// Saves the edit of [existing] locally and queues it.
  Future<Future<void> Function()> _change(
      ChoreRepository repo, Chore existing) async {
    await repo.updateOfflineFirst(existing, _asSaved(_plan));
    final lines = [
      for (final part in _parts)
        if (!part.empty) (id: part.id, title: part.words),
    ];
    final kept = {for (final line in lines) line.id};
    final before = _partsBefore;
    final same = const ListEquality<Object?>().equals(
      [for (final line in lines) (line.id, line.title)],
      [for (final line in before) (line.id, line.title)],
    );
    var made = const <String>[];
    if (!same) {
      made = await repo.setSubtasksOfflineFirst(
        existing,
        lines: lines,
        removed: [
          for (final line in before)
            if (!kept.contains(line.id)) line.id,
        ],
      );
    }
    return () async {
      await repo.updateOfflineFirst(existing, _asSaved(existing));
      if (same) return;
      await repo.setSubtasksOfflineFirst(
        existing,
        lines: [
          for (final line in before)
            (id: kept.contains(line.id) ? line.id : null, title: line.title),
        ],
        removed: made,
      );
    };
  }

  /// The backend's PATCH replaces name, schedule and assignment wholesale
  /// rather than merging, so the full chore is sent back, including what this
  /// sheet doesn't edit (rotation type, start date), echoed unchanged so it
  /// survives the round trip.
  static UpdateChoreRequest _asSaved(Chore chore) => UpdateChoreRequest(
        name: chore.name,
        // Empty means cleared: a missing field keeps the old one.
        description: chore.description ?? '',
        rotationType: chore.rotationType,
        frequency: chore.frequency,
        periodInterval: chore.periodInterval,
        periodConfig: chore.periodConfig,
        startDate: chore.startDate,
        trackDateOnly: chore.trackDateOnly,
        rollover: chore.rollover,
        assignmentType: chore.assignmentType,
        assignmentConfig: chore.assignmentConfig,
        supplies: chore.suppliesKnown ? chore.supplies : null,
        category: chore.category ?? '',
        effort: chore.effort,
      );

  // ---- The page --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    ref.watch(cachedGroupsProvider);
    final l10n = _l10n;
    final height = MediaQuery.sizeOf(context).height;
    return CallbackShortcuts(
      bindings: {
        if (_open != null)
          const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: SteadyPage(
        // Room to write from the start, so that the sheet does not grow at
        // every line, and for the tallest choices under a whole sentence.
        least: (height * 0.9).clamp(0, 640) - MitlistSpacing.xxl,
        footAtRest: _open == null &&
            _writing != _Writing.parts &&
            _writing != _Writing.supplies,
        onTapBeside: _tapBeside,
        page: Padding(
          padding: const EdgeInsets.fromLTRB(
            MitlistSpacing.lg,
            0,
            MitlistSpacing.lg,
            MitlistSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _note(l10n),
          ),
        ),
        foot: TextFieldTapRegion(child: _foot(l10n)),
      ),
    );
  }

  /// What can be chosen, and the button right under it: beside it where the
  /// keyboard of a phone on its side leaves no height for both.
  Widget _foot(AppLocalizations l10n) {
    final height = MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final beside = height < 320 && MediaQuery.sizeOf(context).width > 480;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Flexible(
          child: Flex(
            direction: beside ? Axis.horizontal : Axis.vertical,
            mainAxisSize: beside ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment:
                beside ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
            children: [
              Flexible(
                fit: beside ? FlexFit.tight : FlexFit.loose,
                child: SingleChildScrollView(
                  child: MotionSize(
                    child: KeyedSubtree(
                      key: ValueKey((_open, _writing)),
                      child: Arriving(
                        arrives: _shown,
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          child: Semantics(
                            key: _tray,
                            container: true,
                            explicitChildNodes: true,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: MitlistSpacing.space3),
                              child: _choices(l10n),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  beside ? MitlistSpacing.sm : MitlistSpacing.lg,
                  0,
                  MitlistSpacing.lg,
                  beside ? 0 : MitlistSpacing.lg,
                ),
                child: AppButton(
                  size: beside ? AppButtonSize.md : AppButtonSize.lg,
                  text: _existing != null
                      ? (_isSaving ? l10n.commonSaving : l10n.commonSave)
                      : (_isSaving ? l10n.commonAdding : l10n.choreAddChore),
                  isLoading: _isSaving,
                  onPressed: _save,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _tapBeside() {
    _tidy();
    FocusManager.instance.primaryFocus?.unfocus();
    _close();
  }

  /// The chore as it is written so far, a line for each thing said about it.
  List<Widget> _note(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final words = theme.textTheme.bodyLarge;
    final muted = words?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final writesParts = _parts.isNotEmpty;
    final writesSupplies =
        _supplies.isNotEmpty || _added.contains(_Writing.supplies);
    return [
      MarkedNameField(
        controller: _name,
        focusNode: _nameFocus,
        hint: l10n.choreCreationNameHint,
        maxLength: _maxName,
        autofocus: _existing == null && widget.initialTitle == null,
        marker: MarkerInk.of(
          _first,
          theme: theme,
          roster: _people.names.keys,
          former: _people.former,
        ),
        onChanged: _named,
        onSubmitted: (_) => _nameFocus.unfocus(),
      ),
      if (_existing == null) _guessed(l10n, theme),
      ..._sentence(l10n),
      if (writesParts)
        _line(
          'parts',
          Column(
            children: [
              for (final part in _parts)
                WrittenPart(
                  key: ObjectKey(part),
                  title: part.title,
                  focusNode: part.focus,
                  ticked: part.ticked,
                  next: part == _parts.last,
                  maxLength: _maxLine,
                  onChanged: (title) => _partTyped(part, title),
                  onDone: () => _partDone(part),
                  onKey: (event) => _partKey(part, event),
                ),
            ],
          ),
          above: MitlistSpacing.xs,
        ),
      if (writesSupplies) _line('supplies', _supplyLine(l10n, words, muted)),
      if (_added.contains(_Writing.notes))
        _line(
          'notes',
          FieldName(
            hint: l10n.choreCreationNotesHint,
            controller: _notes,
            child: TextField(
              key: const ValueKey('chore-notes'),
              controller: _notes,
              focusNode: _notesFocus,
              style: words,
              keyboardType: TextInputType.multiline,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(_maxNotes)],
              onChanged: (_) => _dirty(),
              decoration: bareWords(
                muted,
                hintText: l10n.choreCreationNotesHint,
                pad: MitlistSpacing.space3,
              ),
            ),
          ),
        ),
    ];
  }

  Widget _line(String key, Widget child, {double above = 0}) => Arriving(
        key: ValueKey('chore-line-$key'),
        arrives: _shown,
        child: Padding(
          padding: EdgeInsets.only(top: above),
          child: child,
        ),
      );

  /// What was read out of the name; its line is kept free while there is
  /// nothing, so that the sentence under it stays where it is.
  Widget _guessed(AppLocalizations l10n, ThemeData theme) {
    final what = [
      if (_rhythmGuessed)
        choreRhythmLabel(l10n, _rhythm.frequency, _rhythm.interval),
      if (_zoneGuessed && _zone != null) _zone!,
    ];
    final style = theme.textTheme.bodySmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.xs),
      child: Semantics(
        liveRegion: what.isNotEmpty,
        child: SizedBox(
          height: MediaQuery.textScalerOf(context).scale(style.fontSize!) *
              style.height!,
          width: double.infinity,
          // Large text is written smaller here before it is cut.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              what.isEmpty ? ' ' : l10n.choreGuessedFromName(what.join(', ')),
              maxLines: 1,
              style: style,
            ),
          ),
        ),
      ),
    );
  }

  Widget _blank(_Blank blank, String what, String words, {Key? key}) =>
      KeyedSubtree(
        key: key ?? _blanks[blank],
        child: SentenceBlank(
          key: ValueKey('chore-blank-${blank.name}'),
          what: what,
          words: words,
          open: _open == blank,
          onTap: () => _toggle(blank),
        ),
      );

  List<Widget> _sentence(AppLocalizations l10n) {
    final bins = _onDays && ChoreCatalog.guess(_name.text)?.kind?.id == 'bins';
    final zone = _zone != null || _open == _Blank.zone;
    final effort = _open == _Blank.effort ||
        (_existing == null ? _effortChosen : _effort != null) && _shared;
    return [
      SentenceLine(blanks: [
        _blank(_Blank.often, l10n.choreHowOften,
            choreRhythmLabel(l10n, _rhythm.frequency, _rhythm.interval)),
        if (_onDays)
          _blank(
            _Blank.day,
            // The bins go out the evening before they are fetched, which is
            // the day to say here.
            bins ? l10n.choreCollectionDay : l10n.choreWhichDay,
            bins
                ? l10n.chorePutOutOn(_dayWords(l10n))
                : toBeginningOfSentenceCase(_dayWords(l10n), l10n.localeName),
          ),
      ]),
      // Alone in the house there is nobody to share with, so who does it is
      // not a question.
      if (_shared)
        SentenceLine(blanks: [
          _blank(_Blank.who, l10n.choreCreationAssignLabel, _whoWords(l10n)),
          if (_rotates)
            _blank(_Blank.order, l10n.choreWhoOrderLabel,
                choreOrderLabel(l10n, _order)),
        ]),
      if (zone || effort)
        _line(
          'zone',
          SentenceLine(blanks: [
            if (zone)
              _blank(_Blank.zone, l10n.choreCreationZoneLabel,
                  _zone ?? l10n.choreCreationZoneLabel),
            if (effort)
              _blank(_Blank.effort, l10n.choreEffortLabel,
                  choreEffortLabel(l10n, _effort ?? 2)),
          ]),
        ),
      if (_rollover)
        _line(
          'rollover',
          SentenceLine(blanks: [
            _blank(_Blank.more, l10n.choreCreationMoreOptions,
                l10n.choreCreationRollOver),
          ]),
        ),
      if (_trackDateOnly)
        _line(
          'log',
          SentenceLine(blanks: [
            _blank(
              _Blank.more,
              l10n.choreCreationMoreOptions,
              l10n.choreCreationLogWhenDone,
              key: _rollover ? const ValueKey('chore-blank-log') : null,
            ),
          ]),
        ),
    ];
  }

  /// "Sunday", or "Mon and Thu".
  String _dayWords(AppLocalizations l10n) {
    final days = _weekdays;
    if (days.isEmpty) return l10n.choreNoSetDay;
    final format = days.length == 1
        ? DateFormat.EEEE(l10n.localeName)
        : DateFormat.E(l10n.localeName);
    return choreList(l10n, [
      for (final day in days)
        // 1 January 2024 was a Monday.
        format.format(DateTime(2024, 1, 1 + choreWeekdays.indexOf(day))),
    ]);
  }

  String _whoWords(AppLocalizations l10n) {
    if (_noOne) return l10n.choreAnyoneTitle;
    if (_who.isEmpty) return l10n.choreWhoEveryone;
    if (_who.length == 1) return choreAlwaysLabel(l10n, _people, _who.single);
    return choreList(l10n, [
      for (final id in _people.living)
        if (_who.contains(id)) _people.called(l10n, id),
      for (final id in _who)
        if (!_people.living.contains(id)) _people.called(l10n, id),
    ]);
  }

  Widget _supplyLine(
      AppLocalizations l10n, TextStyle? words, TextStyle? muted) {
    final writing =
        _writing == _Writing.supplies || _supplies.isEmpty || _supplyAt != null;
    final field = writing
        ? Focus(
            key: const ValueKey('chore-supply-line'),
            canRequestFocus: false,
            onKeyEvent: (_, event) => _supplyKey(event),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minWidth: MitlistSpacing.space12),
              child: IntrinsicWidth(
                child: FieldName(
                  name: l10n.choreAddSupply,
                  controller: _supply,
                  child: TextField(
                    key: const ValueKey('chore-supply'),
                    controller: _supply,
                    focusNode: _supplyFocus,
                    style: words,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: keepsTyping(),
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(_maxName),
                    ],
                    onChanged: _supplyTyped,
                    onSubmitted: _supplyDone,
                    // Keeps the focus.
                    onEditingComplete: () {},
                    decoration: bareWords(
                      muted,
                      hintText: _supplies.isEmpty ? '…' : null,
                      pad: MitlistSpacing.space3,
                    ),
                  ),
                ),
              ),
            ),
          )
        : null;
    final at = _supplyAt ?? _supplies.length;
    // The line under a supply has its room below; words without one stand on
    // the same height.
    const beside = EdgeInsets.only(bottom: MitlistSpacing.xs);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Padding(
          padding: beside.copyWith(right: MitlistSpacing.sm),
          child: Text(l10n.choreSuppliesLead, style: muted),
        ),
        for (final (i, supply) in _supplies.indexed) ...[
          if (i == at && field != null) ...[
            Padding(padding: beside, child: field),
            Padding(
              padding: beside.copyWith(right: MitlistSpacing.sm),
              child: Text(',', style: words),
            ),
          ],
          AppTap(
            key: ValueKey('chore-supply-$supply'),
            onTap: () => _openSupply(i),
            label: supply,
            hint: l10n.commonChange,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, MitlistSpacing.space2,
                  MitlistSpacing.sm, MitlistSpacing.space2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: Underlined(
                      color: Theme.of(context).colorScheme.outline,
                      child: Padding(
                        padding:
                            const EdgeInsets.only(bottom: MitlistSpacing.xs),
                        child: Text(
                          supply,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: words?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                  if (i < _supplies.length - 1 ||
                      field != null && at >= _supplies.length)
                    Text(',', style: words),
                ],
              ),
            ),
          ),
        ],
        if (at >= _supplies.length && field != null)
          Padding(padding: beside, child: field),
        if (field == null)
          AppTap(
            key: const ValueKey('chore-supply-more'),
            onTap: () => _add(_Writing.supplies),
            label: l10n.choreAddSupply,
            child: SizedBox.square(
              dimension: MitlistSpacing.space11,
              child: Center(
                child: AppIcon(
                  name: 'plus',
                  size: 18,
                  color: MitlistTones.of(context).primaryText,
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ---- What can be chosen, right over the button -----------------------------

  static const _side = EdgeInsets.symmetric(horizontal: MitlistSpacing.lg);

  Widget _chips(List<Widget> chips) => Padding(
        padding: _side,
        child: Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: chips,
        ),
      );

  Widget _choices(AppLocalizations l10n) => switch (_open) {
        _Blank.often => _often(l10n),
        _Blank.day => _dayRow(l10n),
        _Blank.who => _whoChips(l10n),
        _Blank.order => _rowsOf([
            for (final (order, hint) in [
              ('round-robin', l10n.choreCreationAssignHintTurns),
              ('who-least-did-first', l10n.choreCreationAssignHintLeast),
              ('random', l10n.choreCreationAssignHintRandom),
              ('in-alphabetical-order', l10n.choreCreationAssignHintAlpha),
            ])
              ChoiceRow(
                title: choreOrderLabel(l10n, order),
                hint: hint,
                chosen: _order == order,
                oneOf: true,
                onTap: () => _choose(() => _order = order),
              ),
          ]),
        _Blank.zone => _zoneChips(l10n),
        _Blank.effort => _chips([
            for (final effort in const [1, 2, 3])
              AppChip(
                label: choreEffortLabel(l10n, effort),
                selected: (_effort ?? 2) == effort,
                onSelected: (_) => _choose(() {
                  _effort = effort;
                  _effortChosen = true;
                }),
              ),
          ]),
        _Blank.more => _rowsOf([
            ChoiceRow(
              title: l10n.choreCreationRollOver,
              hint: l10n.choreCreationRollOverHelper,
              chosen: _rollover,
              onTap: () => _choose(() => _rollover = !_rollover, close: false),
            ),
            ChoiceRow(
              title: l10n.choreCreationLogWhenDone,
              hint: l10n.choreCreationLogWhenDoneHelper,
              chosen: _trackDateOnly,
              onTap: () =>
                  _choose(() => _trackDateOnly = !_trackDateOnly, close: false),
            ),
          ]),
        null => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._offered(l10n),
              _adds(l10n),
            ],
          ),
      };

  /// What the lines being written usually say, one press each.
  List<Widget> _offered(AppLocalizations l10n) {
    final chips = switch (_writing) {
      _Writing.parts => [
          for (final idea in _partIdeas())
            AppChip(
              key: ValueKey('chore-idea-$idea'),
              label: idea,
              semanticHint: l10n.commonAdd,
              onSelected: (_) => _addPart(idea),
            ),
        ],
      _Writing.supplies when _supply.text.trim().length > 1 => [
          for (final found in _found)
            AppChip(
              key: ValueKey('chore-idea-${found.name}'),
              label: found.name,
              semanticHint: l10n.commonAdd,
              leading: ItemIcon(name: found.name, size: 16),
              // The word typed is kept where it says more than the name.
              onSelected: (_) => _addSupply(found.matched.isNotEmpty
                  ? found.name
                  : GrocerySuggestionService.labelForSelection(
                      _supply.text, found.name)),
            ),
        ],
      _Writing.supplies => [
          for (final idea in _supplyIdeas())
            AppChip(
              key: ValueKey('chore-idea-$idea'),
              label: idea,
              semanticHint: l10n.commonAdd,
              leading: ItemIcon(name: idea, size: 16),
              onSelected: (_) => _addSupply(idea),
            ),
        ],
      _ => const <Widget>[],
    };
    if (chips.isEmpty) return const [];
    return [
      SideScroll(children: chips),
      const SizedBox(height: MitlistSpacing.sm),
    ];
  }

  /// What the chore can do without: each becomes a line of the note.
  Widget _adds(AppLocalizations l10n) {
    Widget add(String label, VoidCallback onTap) => AppChip(
          key: ValueKey('chore-add-$label'),
          label: label,
          leading: const AppIcon(name: 'plus', size: 14),
          semanticHint: l10n.commonAdd,
          onSelected: (_) => onTap(),
        );
    return SideScroll(children: [
      if (_parts.isEmpty)
        add(l10n.choreDetailSubtasks, () => _add(_Writing.parts)),
      if (_supplies.isEmpty && !_added.contains(_Writing.supplies))
        add(l10n.choreDetailSupplies, () => _add(_Writing.supplies)),
      if (!_added.contains(_Writing.notes))
        add(l10n.recipeCreationNotesInput, () => _add(_Writing.notes)),
      if (_zone == null)
        add(l10n.choreCreationZoneLabel, () => _toggle(_Blank.zone)),
      if (_shared && !(_existing == null ? _effortChosen : _effort != null))
        add(l10n.choreEffortLabel, () => _toggle(_Blank.effort)),
      AppChip(
        label: l10n.choreCreationMoreOptions,
        onSelected: (_) => _toggle(_Blank.more),
      ),
    ]);
  }

  Widget _often(AppLocalizations l10n) {
    if (!_ownRhythm) {
      return _chips([
        for (final rhythm in _usualRhythms)
          AppChip(
            label: choreRhythmLabel(l10n, rhythm.frequency, rhythm.interval),
            selected: rhythm == _rhythm,
            onSelected: (_) => _pickRhythm(rhythm),
          ),
        AppChip(
          label: l10n.choreOtherRhythm,
          onSelected: (_) => _openOwnRhythm(),
        ),
      ]);
    }
    final units = [
      'daily',
      'weekly',
      'monthly',
      'yearly',
      if (_existing?.frequency == 'hourly') 'hourly',
    ];
    final unit = units.contains(_rhythm.frequency) ? _rhythm.frequency : null;
    return _chips([
      CountStepper(
        count: _rhythm.interval,
        what: l10n.choreEveryHowMany,
        words: choreRhythmLabel(l10n, _rhythm.frequency, _rhythm.interval),
        onChanged: (count) => _pickRhythm(
          (frequency: unit ?? 'weekly', interval: count),
          own: true,
        ),
      ),
      for (final other in units)
        AppChip(
          label: choreRhythmLabel(l10n, other, _rhythm.interval),
          selected: unit == other,
          onSelected: (_) => _pickRhythm(
            (frequency: other, interval: _rhythm.interval),
            own: true,
          ),
        ),
    ]);
  }

  Widget _dayRow(AppLocalizations l10n) {
    final days = _weekdays;
    final chips = [
      for (final (i, short) in [
        l10n.choreDayMon,
        l10n.choreDayTue,
        l10n.choreDayWed,
        l10n.choreDayThu,
        l10n.choreDayFri,
        l10n.choreDaySat,
        l10n.choreDaySun,
      ].indexed)
        DayChip(
          label: short,
          // 1 January 2024 was a Monday.
          name:
              DateFormat.EEEE(l10n.localeName).format(DateTime(2024, 1, 1 + i)),
          selected: days.contains(choreWeekdays[i]),
          onTap: () => _pickDay(choreWeekdays[i]),
        ),
    ];
    return Padding(
      padding: _side,
      child: LayoutBuilder(
        builder: (context, room) {
          final each = room.maxWidth / 7;
          // The whole week in one line where a finger still fits each day.
          if (each < MitlistSpacing.space11 ||
              MediaQuery.textScalerOf(context).scale(10) > 12) {
            return Wrap(
              spacing: MitlistSpacing.sm,
              runSpacing: MitlistSpacing.sm,
              children: chips,
            );
          }
          return Row(
              children: [for (final chip in chips) Expanded(child: chip)]);
        },
      ),
    );
  }

  Widget _whoChips(AppLocalizations l10n) {
    Widget person(String id) => PersonChip(
          id: id,
          people: _people,
          selected: !_noOne && _who.contains(id),
          onTap: () => _pickPerson(id),
        );
    final big = isBigHousehold(_people.living.length);
    return _chips([
      AppChip(
        label: l10n.choreWhoEveryone,
        selected: !_noOne && _who.isEmpty,
        onSelected: (_) => _choose(() {
          _noOne = false;
          _who.clear();
        }),
      ),
      if (!big)
        for (final id in _people.living) person(id),
      AppChip(
        label: l10n.choreAnyoneTitle,
        selected: _noOne,
        onSelected: (_) => _choose(() {
          _noOne = true;
          _who.clear();
        }),
      ),
      // A big household: the people under the two choices, with a search,
      // the picked ones first.
      if (big)
        HouseholdPeopleList(
          wrap: true,
          spacing: MitlistSpacing.sm,
          people: [
            for (final id in _people.living)
              (id: id, name: _people.fullNames[id]!),
          ],
          first: _who,
          itemBuilder: (context, id) => person(id),
        ),
    ]);
  }

  Widget _zoneChips(AppLocalizations l10n) => _chips([
        for (final zone in _zones)
          AppChip(
            key: ValueKey('chore-zone-$zone'),
            label: zone,
            selected: _zone == zone,
            onSelected: (_) => _pickZone(_zone == zone ? null : zone),
            onLongPress: () => unawaited(_removeZone(zone)),
          ),
        // Here even with no zones yet: this is how the first one is made.
        if (_namingZone)
          NewZoneField(
            hint: l10n.sheetGroupSettingsZoneHint,
            onDone: (name) => unawaited(_nameZone(name)),
          )
        else
          AppChip(
            label: l10n.sheetGroupSettingsAddZone,
            leading: const AppIcon(name: 'plus', size: 14),
            onSelected: (_) => setState(() => _namingZone = true),
          ),
      ]);

  Widget _rowsOf(List<Widget> rows) => Padding(
        padding: _side,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const Divider(height: 1),
              row,
            ],
          ],
        ),
      );
}
