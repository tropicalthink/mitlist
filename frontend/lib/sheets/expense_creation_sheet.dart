import 'dart:async';

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../l10n/app_localizations.dart';

import 'package:flutter/material.dart' hide Split;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/auth_models.dart';
import '../models/finance_models.dart';
import '../models/group_models.dart';
import '../providers/attachment_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/group_provider.dart';
import '../providers/section_provider.dart';
import '../providers/grocery_provider.dart';
import '../providers/list_provider.dart'
    show grocerySeedProvider, listRepositoryProvider;
import '../providers/oauth_provider.dart'
    show serverFeaturesProvider, serverProvidersAnswerProvider;
import '../repositories/finance_repository.dart';
import '../services/background_uploads.dart';
import '../router.dart' show currentGroupIdProvider;
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../utils/active_group_context.dart';
import '../utils/expense_categories.dart';
import '../utils/expense_history_guess.dart';
import '../utils/line_split.dart';
import '../utils/repeat_offer.dart';
import '../services/line_split_source.dart';
import '../screens/money/split_by_item_screen.dart';
import '../utils/format_currency.dart';
import '../utils/format_number.dart';
import '../services/product_events.dart';
import '../services/response_cache_interceptor.dart';
import '../screens/scanner/document_photo_reader.dart'
    show canReadDocumentPhotos;
import '../theme/theme.dart';
import '../moments/moment_director.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/animated_check_toggle.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_tap.dart';
import '../widgets/app_currency_dropdown.dart';
import '../widgets/app_input.dart';
import '../utils/friendly_error.dart';
import '../widgets/chip.dart';
import '../widgets/icons.dart';
import '../widgets/member_search.dart';
import '../widgets/skeleton.dart';

import '../widgets/app_switch.dart';
import '../widgets/app_toast.dart';
import '../utils/silent_failure.dart';

/// What the sheet closes with when the person chose to scan a receipt.
const Object _scanReceiptInstead = Object();

/// The single editor for money leaving the household — whether it happens once
/// or every month. A repeat schedule is a property of the expense, not a
/// separate kind of thing, so the same amount / payer / split / category form
/// backs both; picking a frequency swaps the create call for the recurring one.
class ExpenseCreationSheet extends ConsumerStatefulWidget {
  final String? initialDescription;
  final String? initialAmount;

  /// When the expense happened, e.g. the date printed on a scanned receipt.
  final DateTime? initialDate;
  final String? initialNotes;
  final File? receiptImage;

  /// How many of the household's own items a scanned receipt lists. With
  /// [rememberReceiptPurchases], the sheet offers to record them as bought;
  /// the caller records them once the expense is saved.
  final int receiptPurchaseCount;
  final ValueNotifier<bool>? rememberReceiptPurchases;

  /// Open shopping-list items the scanned receipt shows were bought. With
  /// [tickReceiptListItems], the sheet offers to tick them off; the caller
  /// does so once the expense is saved.
  final List<String> receiptListItemNames;
  final ValueNotifier<bool>? tickReceiptListItems;
  final ValueNotifier<bool>? dirtyNotifier;

  /// The recurring rule being edited, when opened from the recurring list.
  /// Null means "create".
  final RecurringExpense? initialRecurring;

  /// True when opened to manage a recurring rule. The repeat schedule is then
  /// mandatory — there is no "Never" option, because turning it off would mean
  /// the sheet silently stops managing the thing the caller opened it for.
  final bool recurringOnly;

  /// The expense being edited, with its splits when known. Null means
  /// "create".
  final Expense? initialExpense;

  const ExpenseCreationSheet({
    super.key,
    this.initialDescription,
    this.initialAmount,
    this.initialDate,
    this.initialNotes,
    this.receiptImage,
    this.receiptPurchaseCount = 0,
    this.rememberReceiptPurchases,
    this.receiptListItemNames = const [],
    this.tickReceiptListItems,
    this.dirtyNotifier,
    this.initialRecurring,
    this.recurringOnly = false,
    this.initialExpense,
    this.offerReceiptScan = false,
    this.quiet = false,
    this.onCreated,
    this.listItemIds = const [],
  });

  /// The shopping trip's priced lines this expense pays for (plans/072):
  /// sent to a server that says `trip_expense_lists`, which links the
  /// expense to their lists.
  final List<String> listItemIds;

  /// The new expense, once saved (a receipt's thread tells what it split).
  final ValueChanged<Expense>? onCreated;

  /// The caller shows the saved expense itself (the Money screen: the row
  /// lands and the balance rolls), so the save says nothing more (plan
  /// 072).
  final bool quiet;

  /// Shows "Scan a receipt" while nothing is typed: the person holding a
  /// receipt finds the scanner where they add the expense, not only behind
  /// the Money screen's camera icon.
  final bool offerReceiptScan;

  static Future<bool?> show(
    BuildContext context, {
    Future<bool?> Function()? onScanReceipt,
    String? initialDescription,
    String? initialAmount,
    DateTime? initialDate,
    String? initialNotes,
    File? receiptImage,
    int receiptPurchaseCount = 0,
    ValueNotifier<bool>? rememberReceiptPurchases,
    List<String> receiptListItemNames = const [],
    ValueNotifier<bool>? tickReceiptListItems,
    bool quiet = false,
    ValueChanged<Expense>? onCreated,
    List<String> listItemIds = const [],
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final dirty = ValueNotifier<bool>(false);
    final future = showAppBottomSheet<Object>(
      context: context,
      title: l10n.expenseCreationTitle,
      isDirtyListenable: dirty,
      body: ExpenseCreationSheet(
        offerReceiptScan: onScanReceipt != null && receiptImage == null,
        initialDescription: initialDescription,
        initialAmount: initialAmount,
        initialDate: initialDate,
        initialNotes: initialNotes,
        receiptImage: receiptImage,
        receiptPurchaseCount: receiptPurchaseCount,
        rememberReceiptPurchases: rememberReceiptPurchases,
        receiptListItemNames: receiptListItemNames,
        tickReceiptListItems: tickReceiptListItems,
        dirtyNotifier: dirty,
        quiet: quiet,
        onCreated: onCreated,
        listItemIds: listItemIds,
      ),
    );
    unawaited(future.whenComplete(dirty.dispose));
    final result = await future;
    // "Scan a receipt" closed this sheet; the scan opens its own, filled in.
    if (result == _scanReceiptInstead && onScanReceipt != null) {
      return onScanReceipt();
    }
    return result is bool ? result : null;
  }

  /// Opens the sheet on a saved expense: the same form, filled in, saving the
  /// changes as one edit.
  static Future<bool?> showEdit(
    BuildContext context,
    Expense expense, {
    bool quiet = false,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final dirty = ValueNotifier<bool>(false);
    final future = showAppBottomSheet<bool>(
      context: context,
      title: l10n.expenseEditTitle,
      isDirtyListenable: dirty,
      body: ExpenseCreationSheet(
        dirtyNotifier: dirty,
        initialExpense: expense,
        quiet: quiet,
      ),
    );
    unawaited(future.whenComplete(dirty.dispose));
    return future;
  }

  /// Opens the same sheet locked to a repeat schedule, for creating or editing
  /// a recurring rule.
  static Future<bool?> showRecurring(
    BuildContext context, {
    RecurringExpense? existing,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final dirty = ValueNotifier<bool>(false);
    final future = showAppBottomSheet<bool>(
      context: context,
      title: existing == null
          ? l10n.expenseCreationRecurringTitle
          : l10n.expenseCreationRecurringEditTitle,
      isDirtyListenable: dirty,
      body: ExpenseCreationSheet(
        dirtyNotifier: dirty,
        initialRecurring: existing,
        recurringOnly: true,
      ),
    );
    unawaited(future.whenComplete(dirty.dispose));
    return future;
  }

  @override
  ConsumerState<ExpenseCreationSheet> createState() =>
      _ExpenseCreationSheetState();
}

class _ExpenseCreationSheetState extends ConsumerState<ExpenseCreationSheet> {
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  // Starts empty: a foreign expense must get an explicit rate, never an
  // accidental 1:1 conversion.
  final TextEditingController _fxRateController = TextEditingController();
  final Map<String, TextEditingController> _splitControllers = {};

  /// Lets a blocked submit scroll the live split summary into view instead of
  /// failing silently with only a haptic buzz.
  final GlobalKey _splitSummaryKey = GlobalKey();
  List<GroupMemberProfile> _members = [];
  final Set<String> _selectedMemberIds = {};
  String _splitMode = 'equal';
  String _currency = 'USD';
  String _category = 'other';
  String? _groupId;
  bool _categoryWasChosen = false;
  bool _categoryWasSuggested = false;

  /// The household's past expenses, for "like last time" (empty while
  /// editing, where the expense's own split stands).
  List<Expense> _history = const [];

  /// The household's past expenses by [expenseKey], for "Make it repeat?".
  Map<String, List<Expense>> _historyByKey = const {};

  /// Description keys of the household's repeating expenses, and those this
  /// household said not to suggest repeating.
  Set<String> _ruleKeys = const {};
  Set<String> _dismissedRepeat = const {};
  bool _repeatOfferTaken = false;

  /// The person chose the split themselves; history never overrides it.
  bool _splitTouched = false;

  /// The split on screen came from the last expense with this description.
  bool _splitFromHistory = false;

  /// Who each line of an itemised expense is for ([_itemLines], read from
  /// the notes when the split by item was set); null when the split is not
  /// by item. The split itself is these lines' parts as exact amounts, so
  /// any server takes it.
  List<Set<String>>? _itemPeople;
  List<ExpenseLine> _itemLines = const [];
  List<List<String>> _itemKeys = const [];

  /// The receipt's lines in the notes, when there are at least two.
  List<ExpenseLine> get _lines =>
      _isRecurring ? const [] : parseExpenseLines(_notesController.text);
  Timer? _categoryDebounce;
  int _categorySuggestionGeneration = 0;
  String? _payerId;

  /// Everyone in the household's roster by id, people who moved out too, so
  /// a saved expense they paid still names them.
  Map<String, String> _rosterNames = const {};

  /// The current user's id, used to render "you" in the collapsed summary line.
  String? _myId;

  /// Whether the reader may change who shares this expense: anyone on a
  /// server with an admin (it decides), else (D-82) someone whose money is
  /// in it; a split not known yet is left to the server.
  bool get _mayChangeSplit {
    final expense = widget.initialExpense;
    final me = _myId;
    if (expense == null || me == null) return true;
    if (!(ref.read(serverFeaturesProvider).valueOrNull?.householdSeniority ??
        false)) {
      return true;
    }
    return expense.involves(me) != false;
  }

  /// Whether the payer + split editor is expanded. Collapsed by default so the
  /// common case (paid by you, split equally) reads as one calm sentence —
  /// tap to change. Forced open whenever the split isn't a plain equal split
  /// so a custom split is never hidden behind the summary.
  bool _showSplitEditor = false;

  /// The household's base currency. Splits and balances are denominated in it;
  /// [_currency] may differ when recording a foreign-currency expense.
  String _groupCurrency = 'USD';
  // 0 until the user enters a rate, so an untouched foreign expense fails
  // validation rather than recording at 1:1.
  double _fxRate = 0.0;
  DateTime _date = DateTime.now();
  bool _membersLoading = true;
  bool _membersFailed = false;
  bool _isSaving = false;

  String? _descriptionError;
  String? _amountError;
  String? _fxRateError;

  /// True when the chosen expense currency differs from the household base
  /// currency, which is when an FX rate is needed.
  bool get _isForeignCurrency => _currency != _groupCurrency;

  /// True when the current FX rate was prefilled by the live-rate service.
  /// Reset to false the moment the user edits the field.
  bool _rateAutoFilled = false;

  /// Bumped by every live-rate lookup and every typed rate. A lookup applies
  /// its answer only while it is still the latest thing to touch the rate, so
  /// a slow answer can't land on another currency or over a typed rate.
  int _rateEdits = 0;

  /// Frequencies the backend accepts as presets (it also parses raw cron, which
  /// the UI deliberately doesn't expose).
  static const List<String> _repeatFrequencies = [
    'daily',
    'weekly',
    'biweekly',
    'monthly',
    'quarterly',
    'yearly',
  ];

  /// The repeat schedule, or null for a one-off expense.
  String? _repeatFrequency;

  /// When the first (or next) occurrence is charged. Only meaningful while
  /// [_isRecurring]; the one-off path uses [_date] instead. A day (its
  /// local midnight), as the date picker gives: the server writes a rule at
  /// nine on its day, not at the time the sheet happened to open.
  DateTime _nextDue = () {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1);
  }();

  /// Whether the user picked a start date. An edit sends [_nextDue] only
  /// then: the server moves a rule's next_due as occurrences post, and the
  /// copy this sheet opened with may already be behind it.
  bool _nextDueChanged = false;
  bool _showRepeatEditor = false;

  /// Whether the category chip row is unfolded.
  bool _showCategoryEditor = false;

  /// The rule's stored splits, used to restore the editor once members load.
  Map<String, RecurringSplitInput> _initialSplitInputs = const {};

  /// The split editor as an edit opened it ([_splitFingerprint]), so saving
  /// sends a split only when the person changed it. What the editor can show
  /// is not always the saved split: someone who moved out is not offered, and
  /// an unknown split opens as everyone equally; sending either would move
  /// money nobody asked to move.
  String? _openedSplit;

  String get _splitFingerprint => [
        _splitMode,
        for (final s
            in _buildSplitRequests()
              ..sort((a, b) => a.userId.compareTo(b.userId)))
          '${s.userId}:${s.amount}:${s.shares}:${s.percentage}',
      ].join('|');

  bool get _isRecurring => _repeatFrequency != null;

  /// Receipts attach to a recorded expense, not to a schedule, so the scan flow
  /// never offers a repeat toggle rather than silently dropping the image.
  bool get _canOfferRepeat =>
      widget.receiptImage == null && widget.initialExpense == null;

  @override
  void initState() {
    super.initState();
    if (widget.initialDescription != null) {
      _descriptionController.text = widget.initialDescription!;
    }
    final initialAmount = widget.initialAmount;
    if (initialAmount != null) {
      // Callers write it as the keyboard does (deviceDecimalText), with
      // the currency's decimals: "18.02", "18,02", "500" in yen.
      _amountController.text = initialAmount;
      _amountController.selection = TextSelection.fromPosition(
        TextPosition(offset: _amountController.text.length),
      );
    }
    if (widget.initialDate != null) _date = widget.initialDate!;
    if (widget.initialNotes != null) {
      _notesController.text = widget.initialNotes!;
    }
    final recurring = widget.initialRecurring;
    if (recurring != null) {
      _descriptionController.text = recurring.description;
      _amountController.text = deviceDecimalText(
          recurring.amount / 100, currencyDecimalDigits(recurring.currency));
      _category = recurring.category;
      _categoryWasChosen = true; // never re-suggest over a saved category
      _payerId = recurring.payerId;
      _repeatFrequency = _repeatFrequencies.contains(recurring.frequency)
          ? recurring.frequency
          : 'monthly';
      _nextDue = recurring.nextDue.toLocal();
      // 'payer_only' is the legacy mode for rules created before splits were
      // configurable; it has no editor, so it opens as an equal split.
      _splitMode =
          recurring.splitMode == 'payer_only' || recurring.splitMode.isEmpty
              ? 'equal'
              : recurring.splitMode;
      _initialSplitInputs = {
        for (final input in recurring.splitInputs) input.userId: input,
      };
    } else if (widget.recurringOnly) {
      _repeatFrequency = 'monthly';
    }
    final expense = widget.initialExpense;
    if (expense != null) {
      _descriptionController.text = expense.description;
      _amountController.text = deviceDecimalText(
          expense.amount / 100, currencyDecimalDigits(expense.currency));
      _category = expense.category;
      _categoryWasChosen = true;
      _payerId = expense.payerId;
      _date = expense.date.toLocal();
      _notesController.text = expense.notes;
      _currency = expense.currency;
      if (expense.fxRate > 0 && expense.fxRate != 1.0) {
        _fxRate = expense.fxRate;
        _fxRateController.text = _trimTrailingZeros(expense.fxRate);
      }
      final splits = expense.splits ?? const <Split>[];
      final amounts = [for (final s in splits) s.amount];
      // The mode a split was made with is not stored: amounts no more than
      // a cent apart read as an equal split, anything else as exact amounts.
      final even = amounts.isEmpty ||
          amounts.reduce(math.max) - amounts.reduce(math.min) <= 1;
      _splitMode = even ? 'equal' : 'amount';
      _initialSplitInputs = {
        for (final s in splits)
          s.userId: RecurringSplitInput(userId: s.userId, amount: s.amount),
      };
    }
    _loadGroupContext();
  }

  void _markDirty() => widget.dirtyNotifier?.value = true;

  /// Resolves the active household once, then loads its members and currency.
  /// A single `listGroups` round-trip backs both the split list and the
  /// currency shown on the amount field.
  Future<void> _loadGroupContext() async {
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      final groupService = await ref.read(groupServiceProviderAsync.future);
      final groups = await ref.read(cachedGroupsProvider.future);
      if (!mounted) return;
      if (groups.isEmpty) {
        setState(() => _membersLoading = false);
        return;
      }
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (groupId == null) {
        setState(() => _membersLoading = false);
        return;
      }
      // Cache first: the person saved at sign-in, the cached household and
      // the member list the server last sent fill the form at once, so Save
      // works before the network answers. The live lookups run side by side
      // (an offline open never waits out three timeouts) and correct it.
      final cachedGroup = groups.where((g) => g.id == groupId).firstOrNull;
      List<GroupMemberProfile>? cachedMembers;
      try {
        cachedMembers = await ResponseCacheInterceptor.savedOnly(
            () => groupService.listMembers(groupId));
      } catch (_) {
        // Cache first: a miss leaves the live list to load below.
      }
      if (!mounted) return;
      final cachedMe = authService.cachedMe;
      var appliedFromCache = false;
      if (cachedMe != null &&
          cachedGroup != null &&
          cachedMembers != null &&
          cachedMembers.isNotEmpty) {
        _applyGroupContext(groupId, cachedMe, cachedGroup, cachedMembers,
            rosterFromCache: false);
        appliedFromCache = true;
      }
      final lookups = await Future.wait<Object?>([
        authService
            .getMe()
            .then<Object?>((u) => u)
            .catchError((Object _) => cachedMe),
        groupService
            .getGroup(groupId)
            .then<Object?>((g) => g)
            .catchError((Object _) => cachedGroup),
        groupService
            .listMembers(groupId)
            .then<Object?>((m) => m)
            .catchError((Object _) => null),
      ]);
      if (!mounted) return;
      final me = lookups[0] as User?;
      final group = lookups[1] as Group?;
      if (me == null || group == null) {
        if (appliedFromCache) return;
        throw StateError('no household context');
      }
      final fetchedMembers = lookups[2] as List<GroupMemberProfile>?;
      if (appliedFromCache && fetchedMembers == null) return;
      // Never fetched online: fall back to everyone the cached balances know.
      // The split editor opens so the participants are visible, never a
      // silent split among a possibly partial roster.
      final rosterFromCache = fetchedMembers == null;
      final members = fetchedMembers ?? await _membersFromCache(groupId, me);
      if (!mounted) return;
      _applyGroupContext(groupId, me, group, members,
          rosterFromCache: rosterFromCache);
      _scheduleCategorySuggestion(_descriptionController.text);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _membersLoading = false;
        _membersFailed = true;
      });
    }
  }

  /// Fills the household part of the form. Applied a second time (the live
  /// answer after the cached one), it keeps what the person chose: someone
  /// they left out stays out, a currency they picked stays, and only people
  /// new to the roster join the split.
  void _applyGroupContext(
    String groupId,
    User me,
    Group group,
    List<GroupMemberProfile> members, {
    required bool rosterFromCache,
  }) {
    final firstApply = _groupId == null;
    final previousRoster = {for (final m in _members) m.userId};
    // Former members stay in the roster for history; a new split only goes
    // between people who are still in the household (the server refuses
    // one that names someone who left).
    final active = members.where((m) => m.isActive).toList();
    final previousGroupCurrency = _groupCurrency;
    final splitUntouched =
        _openedSplit == null || _openedSplit == _splitFingerprint;
    setState(() {
      if (rosterFromCache) _showSplitEditor = true;
      _groupId = groupId;
      _groupCurrency = group.currency;
      if (widget.initialExpense == null &&
          (firstApply || _currency == previousGroupCurrency)) {
        _currency = group.currency;
      }
      _members = active;
      _rosterNames = {for (final m in members) m.userId: m.displayName};
      _membersLoading = false;
      _membersFailed = false;
      _myId = me.id;
      // A rule the job paused because its payer left still names them, and
      // the server will not take it back that way: it reopens paid by the
      // person editing it, with the payer row unfolded to show the change.
      // A saved expense keeps its payer: who paid it does not change when
      // they move out.
      if (widget.initialExpense == null &&
          _payerId != null &&
          !active.any((m) => m.userId == _payerId)) {
        _payerId = me.id;
        _showSplitEditor = true;
      }
      _payerId ??= me.id;
      if (firstApply) {
        // Editing a rule restores its own participants; everything else
        // starts with the whole household selected. A roster rebuilt from
        // cached balances also names people who left, and nothing says who
        // did, so it starts with only the person adding.
        // A rule split between everyone is split between everyone living
        // here now, people who moved in since it was saved too (D-62).
        final everyone = widget.initialRecurring?.splitEveryone == true &&
            _splitMode == 'equal' &&
            !rosterFromCache;
        final restored = everyone
            ? {for (final m in active) m.userId}
            : _initialSplitInputs.keys
                .where((id) => active.any((m) => m.userId == id))
                .toSet();
        _selectedMemberIds
          ..clear()
          ..addAll(restored.isNotEmpty
              ? restored
              : rosterFromCache
                  ? {me.id}
                  : active.map((m) => m.userId));
        if (widget.initialRecurring case final rule?
            when !everyone && !rosterFromCache) {
          _keepProportionsOf(restored, rule.amount);
        }
      } else {
        final ids = {for (final m in active) m.userId};
        _selectedMemberIds
          ..retainWhere(ids.contains)
          ..addAll(ids.difference(previousRoster));
      }
      if (firstApply && widget.initialExpense == null) {
        unawaited(_loadHistory(groupId));
        unawaited(_maybeSplitByItem());
      }
      for (final member in active) {
        _splitControllers.putIfAbsent(
          member.userId,
          () => TextEditingController(
            text: _initialSplitText(_initialSplitInputs[member.userId]),
          ),
        );
      }
      if (widget.initialExpense != null && splitUntouched) {
        _openedSplit = _splitFingerprint;
      }
    });
  }

  /// Members the device can name without the server: everyone in the cached
  /// balances plus the current user. Only used when the member list itself
  /// was never loaded online. Balances also name people who left, so these
  /// are offered, not put in the split.
  Future<List<GroupMemberProfile>> _membersFromCache(
      String groupId, User me) async {
    final byId = <String, GroupMemberProfile>{};
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      final summary = await repo.getSummaryOnce(groupId);
      for (final b in summary?.balances ?? const <BalanceEntry>[]) {
        byId[b.userId] = GroupMemberProfile(
            userId: b.userId, displayName: b.displayName, role: 'member');
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    byId.putIfAbsent(
      me.id,
      () => GroupMemberProfile(
          userId: me.id, displayName: me.fullName.trim(), role: 'member'),
    );
    return byId.values.toList();
  }

  /// Reads the household's saved expenses for "like last time", then looks
  /// up whatever was typed while they loaded.
  Future<void> _loadHistory(String groupId) async {
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      final history = await repo.getExpensesByGroupOnce(groupId);
      final byKey = <String, List<Expense>>{};
      for (final e in history) {
        (byKey[expenseKey(e.description)] ??= []).add(e);
      }
      Set<String> ruleKeys = const {};
      try {
        final rules = await repo.getRecurringExpensesOnce(groupId);
        ruleKeys = {
          for (final r in rules ?? const []) expenseKey(r.description)
        };
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
      final prefs = await SharedPreferences.getInstance();
      final dismissed =
          prefs.getStringList(_repeatDismissedPref(groupId)) ?? const [];
      if (!mounted) return;
      _history = history;
      setState(() {
        _historyByKey = byKey;
        _ruleKeys = ruleKeys;
        _dismissedRepeat = dismissed.toSet();
      });
      _scheduleCategorySuggestion(_descriptionController.text);
    } catch (_) {
      // No history: the word list and the grocery model still guess.
    }
  }

  void _retryLoad() {
    setState(() {
      _membersLoading = true;
      _membersFailed = false;
    });
    _loadGroupContext();
  }

  void _scheduleCategorySuggestion(String description) {
    final generation = ++_categorySuggestionGeneration;
    _categoryDebounce?.cancel();
    if (_groupId == null || description.trim().length < 2) {
      if (_splitFromHistory) setState(() => _applyHistorySplit(null));
      return;
    }
    if (_categoryWasChosen && !_canUseHistorySplit) return;
    _categoryDebounce = Timer(const Duration(milliseconds: 100), () async {
      // The household's own last expense of this name comes first: its
      // category and its split, before any word list or the grocery model.
      final past = guessFromHistory(description, _history);
      if (mounted && generation == _categorySuggestionGeneration) {
        setState(() => _applyHistorySplit(past?.split));
      }
      if (past?.category != null) {
        if (!mounted ||
            generation != _categorySuggestionGeneration ||
            _categoryWasChosen) {
          return;
        }
        setState(() {
          _category = past!.category!;
          _categoryWasSuggested = true;
        });
        return;
      }
      if (_categoryWasChosen) return;
      String? suggestion;
      try {
        await ref.read(grocerySeedProvider.future);
        suggestion = await ref
            .read(groceryExpenseCategoryServiceProvider)
            .suggest(description, _groupId!);
      } catch (_) {
        return;
      }
      if (!mounted ||
          generation != _categorySuggestionGeneration ||
          _categoryWasChosen) {
        return;
      }
      setState(() {
        if (suggestion != null) {
          _category = suggestion;
          _categoryWasSuggested = true;
        } else if (_categoryWasSuggested) {
          _category = 'other';
          _categoryWasSuggested = false;
        }
      });
    });
  }

  /// Attempts to prefill the FX rate field from the live-rate advisory endpoint.
  /// On any failure (feature disabled, network error, provider down) this is a
  /// no-op and the field stays empty for manual entry — never blocking the form.
  Future<void> _fetchAndPrefillRate(String from, String to) async {
    final lookup = ++_rateEdits;
    try {
      final financeService = await ref.read(financeServiceProviderAsync.future);
      if (!mounted) return;
      final rate =
          await financeService.fetchAdvisoryFxRate(from, to, date: _date);
      if (!mounted || rate == null || rate <= 0) return;
      if (lookup != _rateEdits || _currency != from) return;
      setState(() {
        _fxRate = rate;
        _fxRateController.text = deviceDecimalText(rate, 6)
            .replaceAll(RegExp(r'0+$'), '')
            .replaceAll(RegExp(r'[.,]$'), '');
        _rateAutoFilled = true;
        _fxRateError = null;
      });
    } catch (_) {
      // Fail-soft: leave field empty for manual entry.
    }
  }

  /// A rule that named someone who has left opens as the job runs it: the
  /// people still here keep their proportions, scaled back to 100% (or to
  /// the rule's amount), so it saves as it opened.
  void _keepProportionsOf(Set<String> kept, int ruleAmount) {
    if (kept.isEmpty || kept.length == _initialSplitInputs.length) return;
    final ids = [
      for (final id in _initialSplitInputs.keys)
        if (kept.contains(id)) id
    ];
    final (total, weightOf) = switch (_splitMode) {
      'percentage' => (10000, (RecurringSplitInput i) => i.percentage),
      'amount' => (ruleAmount, (RecurringSplitInput i) => i.amount),
      _ => (0, (RecurringSplitInput i) => 0),
    };
    final weights = [for (final id in ids) weightOf(_initialSplitInputs[id]!)];
    if (total <= 0 || weights.any((w) => w <= 0)) return;
    final parts = FinanceRepository.apportion(total, weights);
    _initialSplitInputs = {
      for (var i = 0; i < ids.length; i++)
        ids[i]: _splitMode == 'percentage'
            ? RecurringSplitInput(userId: ids[i], percentage: parts[i])
            : RecurringSplitInput(userId: ids[i], amount: parts[i]),
    };
  }

  /// The split-editor value a restored rule should show for one member. Mirrors
  /// the units the editor writes: currency for exact, whole percent for
  /// percentage (stored as basis points), a bare count for shares.
  String _initialSplitText(RecurringSplitInput? input) {
    if (input == null) return '1';
    return switch (_splitMode) {
      'amount' => deviceDecimalText(
          input.amount / 100, currencyDecimalDigits(_groupCurrency)),
      'percentage' => _trimTrailingZeros(input.percentage / 100),
      'shares' => input.shares == 0 ? '1' : '${input.shares}',
      _ => '1',
    };
  }

  static String _trimTrailingZeros(double value) =>
      value == value.roundToDouble()
          ? value.toStringAsFixed(0)
          : deviceDecimalText(value, 2);

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
    _markDirty();
    // A looked-up rate was for the old day; a typed one stays the user's.
    if (_isForeignCurrency &&
        (_rateAutoFilled || _fxRateController.text.isEmpty)) {
      unawaited(_fetchAndPrefillRate(_currency, _groupCurrency));
    }
  }

  /// Unlike the expense date, a schedule only points forward.
  Future<void> _pickNextDue() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = _nextDue.isBefore(today) ? today : _nextDue;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    if (DateUtils.isSameDay(picked, _nextDue)) return;
    setState(() {
      _nextDue = picked;
      _nextDueChanged = true;
    });
    _markDirty();
  }

  void _onRepeatChanged(String? frequency) {
    setState(() {
      _repeatFrequency = frequency;
      if (frequency != null) {
        // The recurring job materialises expenses at fx_rate=1, so a rule in
        // anything but the household currency would produce splits in the
        // wrong denomination. Repeating means base currency, always.
        _currency = _groupCurrency;
        _fxRate = 1.0;
        _fxRateController.clear();
        _fxRateError = null;
        _rateAutoFilled = false;
      }
    });
    _markDirty();
  }

  String _repeatSummaryLabel(AppLocalizations l10n) =>
      switch (_repeatFrequency) {
        'daily' => l10n.expenseCreationRepeatDaily,
        'weekly' => l10n.expenseCreationRepeatWeekly,
        'biweekly' => l10n.expenseCreationRepeatBiweekly,
        'monthly' => l10n.expenseCreationRepeatMonthly,
        'quarterly' => l10n.expenseCreationRepeatQuarterly,
        'yearly' => l10n.expenseCreationRepeatYearly,
        _ => l10n.expenseCreationRepeatNever,
      };

  String _frequencyChipLabel(AppLocalizations l10n, String frequency) =>
      switch (frequency) {
        'daily' => l10n.recurringFrequencyDaily,
        'weekly' => l10n.recurringFrequencyWeekly,
        'biweekly' => l10n.recurringFrequencyBiweekly,
        'monthly' => l10n.recurringFrequencyMonthly,
        'quarterly' => l10n.recurringFrequencyQuarterly,
        _ => l10n.recurringFrequencyYearly,
      };

  /// Payer name for the collapsed summary line: "you" for the current user,
  /// otherwise the chosen member's display name.
  String _payerLabel(AppLocalizations l10n) {
    if (_payerId == null || _payerId == _myId) {
      return l10n.expenseCreationSummaryYou;
    }
    for (final m in _members) {
      if (m.userId == _payerId) {
        return m.displayName.isNotEmpty
            ? m.displayName
            : l10n.expenseCreationSummaryYou;
      }
    }
    final former = _rosterNames[_payerId]?.trim() ?? '';
    return former.isNotEmpty ? former : l10n.expenseCreationSummaryYou;
  }

  /// Plain-language split descriptor for the collapsed summary line.
  String _splitHowLabel(AppLocalizations l10n) => switch (_splitMode) {
        'amount' => l10n.expenseCreationSplitHowExact,
        'shares' => l10n.expenseCreationSplitHowShares,
        'percentage' => l10n.expenseCreationSplitHowPercent,
        _ => l10n.expenseCreationSplitHowEqual,
      };

  void _onSplitModeChanged(String mode) {
    setState(() {
      _splitMode = mode;
      _splitTouched = true;
      _splitFromHistory = false;
      _itemPeople = null;
    });
    _markDirty();
  }

  void _onSplitMemberChanged(String memberId, bool selected) {
    setState(() {
      _splitTouched = true;
      _splitFromHistory = false;
      _itemPeople = null;
      if (selected) {
        _selectedMemberIds.add(memberId);
      } else {
        _selectedMemberIds.remove(memberId);
      }
    });
    _markDirty();
  }

  /// The sections the person is in (plans/064), as split choices: the
  /// people of each who live here. None without sections.
  List<({String name, Set<String> ids})> _mySections() {
    final groupId = _groupId;
    final me = _myId;
    if (groupId == null || me == null) return const [];
    // Only a big household's split shows them; a small one never asks.
    if (!isBigHousehold(_members.length)) return const [];
    final sections =
        ref.watch(householdSectionsProvider(groupId)).valueOrNull ?? const [];
    final here = {for (final m in _members) m.userId};
    return [
      for (final s in sections)
        if (s.memberIds.contains(me))
          (name: s.name, ids: s.memberIds.where(here.contains).toSet()),
    ];
  }

  /// A section's people at once.
  void _onSplitSelectPeople(Set<String> ids) {
    setState(() {
      _selectedMemberIds
        ..clear()
        ..addAll(ids);
    });
    _markDirty();
  }

  /// Everyone or no one at once (a big household's split).
  void _onSplitSelectAll(bool everyone) {
    setState(() {
      _selectedMemberIds.clear();
      if (everyone) _selectedMemberIds.addAll(_members.map((m) => m.userId));
    });
    _markDirty();
  }

  void _onSplitValueChanged() {
    setState(() {
      _splitTouched = true;
      _splitFromHistory = false;
      _itemPeople = null;
    });
    _markDirty();
  }

  /// Whether a new expense may take its split from the household's history:
  /// not while editing a saved expense or a rule, and never over a split the
  /// person set.
  bool get _canUseHistorySplit =>
      !_splitTouched &&
      _itemPeople == null &&
      widget.initialExpense == null &&
      widget.initialRecurring == null &&
      _members.isNotEmpty;

  /// The sum the split's exact amounts must make: the amount, in the
  /// household currency.
  int? get _splitTotalCents {
    final total = _parseAmountToCents(_amountController.text);
    if (total == null) return null;
    if (!_isForeignCurrency) return total;
    return _fxRate > 0 ? (total * _fxRate).round() : null;
  }

  /// Puts the split by item into the split editor as exact amounts.
  void _applyItemSplit() {
    final people = _itemPeople;
    final total = _splitTotalCents;
    if (people == null || total == null || total <= 0) return;
    final parts = lineSplitAmounts(_itemLines, people, total);
    if (parts.isEmpty) return;
    _splitMode = 'amount';
    _splitFromHistory = false;
    _selectedMemberIds
      ..clear()
      ..addAll(parts.keys);
    for (final member in _members) {
      _splitControllers[member.userId]?.text = deviceDecimalText(
          (parts[member.userId] ?? 0) / 100,
          currencyDecimalDigits(_groupCurrency));
    }
  }

  /// A new itemised expense (a scanned receipt) whose lines this household
  /// has split by item before is split the same way unasked; the split line
  /// says so and one tap changes it.
  Future<void> _maybeSplitByItem() async {
    final lines = _lines;
    final groupId = _groupId;
    if (lines.isEmpty ||
        groupId == null ||
        _members.length < 2 ||
        widget.initialExpense != null ||
        _splitTouched) {
      return;
    }
    try {
      final defaults =
          await ref.read(lineSplitSourceProvider).load(groupId, lines);
      final members = [for (final m in _itemParticipants) m.userId];
      if (!mounted || _splitTouched || !defaults.knowsAnyOf(members)) return;
      setState(() {
        _itemLines = lines;
        _itemKeys = defaults.keys;
        _itemPeople = defaults.peopleFor(members);
        _applyItemSplit();
      });
    } catch (_) {
      // Splitting by item stays one tap away.
    }
  }

  Future<void> _openSplitByItem() async {
    final lines = _lines;
    final groupId = _groupId;
    final total = _splitTotalCents;
    if (lines.isEmpty || groupId == null || total == null || total <= 0) {
      return;
    }
    MomentDirector.of(context).touch();
    final members = [for (final m in _itemParticipants) m.userId];
    final same = _itemPeople != null &&
        _itemLines.length == lines.length &&
        [
          for (var i = 0; i < lines.length; i++)
            _itemLines[i].name == lines[i].name &&
                _itemLines[i].cents == lines[i].cents,
        ].every((s) => s);
    var keys = _itemKeys;
    var initial = _itemPeople;
    if (!same) {
      final defaults =
          await ref.read(lineSplitSourceProvider).load(groupId, lines);
      keys = defaults.keys;
      initial = defaults.peopleFor(members);
    }
    if (!mounted) return;
    final chosen = await SplitByItemScreen.open(
      context,
      lines: lines,
      members: _itemParticipants,
      initial: initial!,
      totalCents: total,
      currency: _groupCurrency,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _itemLines = lines;
      _itemKeys = keys;
      _itemPeople = chosen;
      _splitTouched = true;
      _applyItemSplit();
    });
    _markDirty();
  }

  /// "Mo €31.80, Ana €4.20": each person's part of the split by item.
  String _itemPartsLabel() {
    final names = {for (final m in _members) m.userId: m.displayName};
    return [
      for (final m in _members)
        if (_selectedMemberIds.contains(m.userId))
          '${names[m.userId]} ${formatCurrency(
            _parseAmountToCents(_splitControllers[m.userId]?.text ?? '') ?? 0,
            _groupCurrency,
          )}',
    ].join(', ');
  }

  /// Who a split by item is between: the people in the split now (in a big
  /// household, the few who shared this shop), everyone when that is fewer
  /// than two.
  List<GroupMemberProfile> get _itemParticipants {
    final inSplit = _itemPeople == null
        ? _selectedMemberIds
        : {for (final who in _itemPeople!) ...who};
    final chosen = [
      for (final m in _members)
        if (inSplit.contains(m.userId)) m,
    ];
    return chosen.length >= 2 ? chosen : _members;
  }

  static String _repeatDismissedPref(String groupId) =>
      'repeat_offer_dismissed:$groupId';

  /// 'monthly' or 'weekly' when this new expense looks like a bill the
  /// household adds on that rhythm and has no repeating expense for yet.
  String? get _repeatOffer {
    if (!_canOfferRepeat ||
        _isRecurring ||
        widget.recurringOnly ||
        _repeatOfferTaken) {
      return null;
    }
    final key = expenseKey(_descriptionController.text);
    if (key.length < 2 ||
        _ruleKeys.contains(key) ||
        _dismissedRepeat.contains(key)) {
      return null;
    }
    return repeatRhythm(
      _descriptionController.text,
      _date,
      _historyByKey[key] ?? const [],
      amountCents: _parseAmountToCents(_amountController.text),
    );
  }

  /// One tap: the repeating expense is made now (offline-first), starting a
  /// month or a week after this one, with this one's amount and split. The
  /// expense being added is still saved as usual.
  Future<void> _makeItRepeat(String rhythm) async {
    final l10n = AppLocalizations.of(context)!;
    final groupId = _groupId;
    final amount = _splitTotalCents;
    if (groupId == null || amount == null || amount <= 0) return;
    final firstDue = firstRepeatAfter(_date, rhythm);
    // A bill paid on the 31st first repeats on a short month's last day;
    // the rule keeps to the 31st after that, where the server can be told.
    var keepsDay = rhythm == 'monthly' && firstDue.day != _date.day;
    if (keepsDay) {
      try {
        keepsDay = (await ref
                .read(serverFeaturesProvider.future)
                .timeout(const Duration(seconds: 2)))
            .recurringAnchorDay;
      } catch (_) {
        keepsDay = false;
      }
      if (!mounted) return;
    }
    try {
      final repo = await ref.read(financeRepositoryProvider.future);
      await repo.createRecurringExpenseOfflineFirst(
        CreateRecurringExpenseRequest(
          groupId: groupId,
          payerId: await _resolvePayerId(),
          amount: amount,
          description: _descriptionController.text.trim(),
          category: _category,
          currency: _groupCurrency,
          frequency: rhythm,
          nextDue: firstDue,
          isActive: true,
          splitMode: _splitMode,
          splitInputs: _buildRecurringSplitInputs(),
          anchorDay: keepsDay ? _date.day : null,
        ),
      );
      if (!mounted) return;
      setState(() => _repeatOfferTaken = true);
      final date = DateFormat.MMMd(l10n.localeName).format(firstDue);
      AppToast.success(
        context,
        rhythm == 'weekly'
            ? l10n.repeatOfferDoneWeekly(date)
            : l10n.repeatOfferDoneMonthly(date),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  /// Never suggested again for this bill in this household.
  Future<void> _dismissRepeatOffer() async {
    final groupId = _groupId;
    final key = expenseKey(_descriptionController.text);
    if (groupId == null) return;
    MomentDirector.of(context).touch();
    setState(() => _dismissedRepeat = {..._dismissedRepeat, key});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _repeatDismissedPref(groupId), _dismissedRepeat.toList());
  }

  /// A saved split by item teaches the household who these lines are for.
  void _rememberItemSplit(String groupId) {
    final people = _itemPeople;
    if (people == null) return;
    unawaited(ref
        .read(lineSplitSourceProvider)
        .remember(groupId, _itemKeys, people)
        .then<void>((_) {},
            onError: (Object e, StackTrace st) => reportSilentFailure(e, st)));
  }

  /// Shows [pattern] in the split editor, or puts back the plain "everyone,
  /// equally" when it is null and the split on screen came from history.
  void _applyHistorySplit(SplitPattern? pattern) {
    if (!_canUseHistorySplit) return;
    final active = {for (final m in _members) m.userId};
    // "Everyone" last time is everyone now, people who joined since too:
    // the plain split, nothing to copy.
    if (pattern != null && pattern.everyoneThen) pattern = null;
    final people = pattern == null
        ? const <String>[]
        : pattern.weights.keys.where(active.contains).toList();
    if (people.isEmpty) {
      if (!_splitFromHistory) return;
      _splitMode = 'equal';
      _selectedMemberIds
        ..clear()
        ..addAll(active);
      _splitFromHistory = false;
      return;
    }
    final copied = pattern!;
    _splitMode = copied.mode;
    _selectedMemberIds
      ..clear()
      ..addAll(people);
    for (final id in people) {
      final weight = copied.weights[id]!;
      _splitControllers[id]?.text = switch (copied.mode) {
        'shares' => '$weight',
        'percentage' => _trimTrailingZeros(weight / 100),
        _ => '1',
      };
    }
    _splitFromHistory = true;
  }

  bool get _canCreate =>
      _descriptionController.text.trim().isNotEmpty &&
      _amountController.text.trim().isNotEmpty &&
      !_membersLoading &&
      _selectedMemberIds.isNotEmpty &&
      !_isSaving;

  /// Brings a blocked submit's cause into view — the live split summary shows
  /// the reason in red, but it may be scrolled off or folded away.
  void _revealSplitProblem() {
    MomentDirector.of(context).press();
    final summaryContext = _splitSummaryKey.currentContext;
    if (summaryContext != null) {
      unawaited(
        Scrollable.ensureVisible(
          summaryContext,
          duration:
              MitlistAnimations.resolve(context, MitlistAnimations.medium),
          curve: MitlistAnimations.easeMove,
          alignment: 0.5,
        ),
      );
    }
  }

  Future<void> _onSubmit() => _isRecurring
      ? _onSaveRecurring()
      : widget.initialExpense != null
          ? _onSaveEdit()
          : _onCreate();

  /// Saves the changes to [ExpenseCreationSheet.initialExpense] as one edit:
  /// only what changed is sent, and the split only when the people or their
  /// amounts differ from what the server would make of the old split anyway.
  Future<void> _onSaveEdit() async {
    final l10n = AppLocalizations.of(context)!;
    final before = widget.initialExpense!;
    if (!_canCreate) return;
    final amount = _parseAmountToCents(_amountController.text);
    if (amount == null) {
      setState(() => _amountError = _amountErrorText(l10n));
      return;
    }
    if (_isForeignCurrency && _fxRate <= 0) {
      setState(() => _fxRateError = l10n.expenseCreationValidationRate);
      return;
    }
    final fxRate = _isForeignCurrency ? _fxRate : 1.0;
    final baseAmount = _isForeignCurrency ? (amount * _fxRate).round() : amount;
    // Without it the server keeps the split (rescaled to a new amount) and
    // the stored rate, and refuses an edit that names them.
    final splitEditable =
        (ref.read(serverFeaturesProvider).valueOrNull?.expenseSplitEdit ??
                false) &&
            _mayChangeSplit;
    final summary = computeSplitSummary(
      l10n: l10n,
      mode: _splitMode,
      selectedIds: _selectedMemberIds,
      controllers: _splitControllers,
      totalCents: baseAmount,
      currency: _groupCurrency,
    );
    final splitTouched = _openedSplit != _splitFingerprint;
    final moneyChanged = amount != before.amount ||
        _currency != before.currency ||
        (_isForeignCurrency && fxRate != before.fxRate);
    if (splitEditable && (splitTouched || moneyChanged) && !summary.isValid) {
      _revealSplitProblem();
      return;
    }

    final payerId = await _resolvePayerId();
    if (!mounted) return;
    final description = _descriptionController.text.trim();
    final notes = _notesController.text.trim();
    final dateChanged =
        DateUtils.dateOnly(_date) != DateUtils.dateOnly(before.date.toLocal());

    final splitRequests = _buildSplitRequests();
    final wanted = FinanceRepository.localExpenseSplits(
      expenseId: before.id,
      request: {
        'amount': amount,
        'base_amount': baseAmount,
        'payer_id': payerId,
        'split_mode': _splitMode,
        'splits': [for (final s in splitRequests) s.toJson()],
      },
      createdAt: before.createdAt,
    );
    final kept = FinanceRepository.splitsAfterEdit(
      before,
      Expense(
        id: before.id,
        groupId: before.groupId,
        payerId: payerId,
        amount: amount,
        baseAmount: baseAmount,
        fxRate: fxRate,
        description: description,
        category: _category,
        currency: _currency,
        notes: notes,
        date: _date,
        createdAt: before.createdAt,
      ),
    );
    final splitChanged = splitEditable &&
        splitTouched &&
        (kept == null || !_sameShares(kept, wanted));

    final request = UpdateExpenseRequest(
      payerId: payerId != before.payerId ? payerId : null,
      amount: moneyChanged ? amount : null,
      baseAmount: moneyChanged && splitEditable ? baseAmount : null,
      fxRate: moneyChanged && splitEditable ? fxRate : null,
      currency: _currency != before.currency ? _currency : null,
      description: description != before.description ? description : null,
      category: _category != before.category ? _category : null,
      notes: notes != before.notes ? notes : null,
      date: dateChanged ? _date.toUtc() : null,
      splitMode: splitChanged ? _splitMode : null,
      splits: splitChanged ? splitRequests : null,
    );
    if (request.toJson().isEmpty) {
      widget.dirtyNotifier?.value = false;
      Navigator.of(context).pop(false);
      return;
    }

    setState(() => _isSaving = true);
    try {
      final financeRepo = await ref.read(financeRepositoryProvider.future);
      await financeRepo.updateExpenseOfflineFirst(before.id, request);
      _rememberItemSplit(before.groupId);
      if (!mounted) return;
      widget.dirtyNotifier?.value = false;
      Navigator.of(context).pop(true);
      if (!widget.quiet) AppToast.success(context, l10n.expenseEditSaved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  /// Whether [a] and [b] charge the same people the same amounts.
  static bool _sameShares(List<Split> a, List<Split> b) {
    final owed = <String, int>{};
    for (final s in a) {
      owed[s.userId] = (owed[s.userId] ?? 0) + s.amount;
    }
    for (final s in b) {
      owed[s.userId] = (owed[s.userId] ?? 0) - s.amount;
    }
    return owed.values.every((v) => v == 0);
  }

  /// Creates or updates the recurring rule. Splits go over as a stored config
  /// the job rebuilds on every occurrence, so a rule charges the same people
  /// the same way each time instead of landing entirely on the payer.
  Future<void> _onSaveRecurring() async {
    final l10n = AppLocalizations.of(context)!;
    if (!_canCreate) return;

    final amount = _parseAmountToCents(_amountController.text);
    if (amount == null) {
      setState(() => _amountError = _amountErrorText(l10n));
      return;
    }

    final summary = computeSplitSummary(
      l10n: l10n,
      mode: _splitMode,
      selectedIds: _selectedMemberIds,
      controllers: _splitControllers,
      totalCents: amount,
      currency: _groupCurrency,
    );
    if (!summary.isValid) {
      _revealSplitProblem();
      return;
    }

    setState(() => _isSaving = true);

    try {
      final financeRepo = await ref.read(financeRepositoryProvider.future);
      final groups = await ref.read(cachedGroupsProvider.future);

      if (!mounted) return;
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (groupId == null) {
        setState(() => _isSaving = false);
        AppToast.info(context, l10n.choreCreationJoinFirst);
        return;
      }

      // Offline-first: the rule is queued and shows in the list at once.
      final payerId = await _resolvePayerId();
      final existing = widget.initialRecurring;
      if (existing != null) {
        await financeRepo.updateRecurringExpenseOfflineFirst(
          groupId,
          existing.id,
          UpdateRecurringExpenseRequest(
            payerId: payerId,
            amount: amount,
            description: _descriptionController.text.trim(),
            category: _category,
            currency: _groupCurrency,
            frequency: _repeatFrequency,
            nextDue: _nextDueChanged ? _nextDue : null,
            splitMode: _splitMode,
            splitInputs: _buildRecurringSplitInputs(),
          ),
        );
      } else {
        await financeRepo.createRecurringExpenseOfflineFirst(
          CreateRecurringExpenseRequest(
            groupId: groupId,
            payerId: payerId,
            amount: amount,
            description: _descriptionController.text.trim(),
            category: _category,
            currency: _groupCurrency,
            frequency: _repeatFrequency!,
            nextDue: _nextDue,
            isActive: true,
            splitMode: _splitMode,
            splitInputs: _buildRecurringSplitInputs(),
          ),
        );
      }

      if (!mounted) return;
      widget.dirtyNotifier?.value = false;
      Navigator.of(context).pop(true);
      AppToast.success(
        context,
        existing != null
            ? l10n.expenseCreationRecurringSaved
            : l10n.expenseCreationRecurringAdded,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  Future<void> _onCreate() async {
    final l10n = AppLocalizations.of(context)!;
    if (!_canCreate) return;

    final amount = _parseAmountToCents(_amountController.text);
    if (amount == null) {
      setState(() => _amountError = _amountErrorText(l10n));
      return;
    }

    if (_isForeignCurrency && _fxRate <= 0) {
      setState(() => _fxRateError = l10n.expenseCreationValidationRate);
      return;
    }

    // Splits and balances live in the household base currency, so the split
    // summary is reconciled against the converted (base) amount.
    final baseAmount = _isForeignCurrency ? (amount * _fxRate).round() : amount;

    final summary = computeSplitSummary(
      l10n: l10n,
      mode: _splitMode,
      selectedIds: _selectedMemberIds,
      controllers: _splitControllers,
      totalCents: baseAmount,
      currency: _groupCurrency,
    );
    if (!summary.isValid) {
      _revealSplitProblem();
      return;
    }

    setState(() => _isSaving = true);

    try {
      final financeRepo = await ref.read(financeRepositoryProvider.future);
      final groups = await ref.read(cachedGroupsProvider.future);

      if (!mounted) return;
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (groupId == null) {
        setState(() => _isSaving = false);
        AppToast.info(context, l10n.choreCreationJoinFirst);
        return;
      }

      final payerId = await _resolvePayerId();
      final splitUserIds = _selectedMemberIds.toList();
      final splitRequests = _buildSplitRequests();
      // A trip's lines go only to a server that takes them (plans/072);
      // asked once, the answer is cached.
      final tripLines = widget.listItemIds.isEmpty
          ? const <String>[]
          : await ref
                  .read(serverProvidersAnswerProvider.future)
                  .then((answer) => answer?['trip_expense_lists'] == true)
                  .catchError((Object _) => false)
              ? await _currentLineIds(widget.listItemIds)
              : const <String>[];
      // Offline-first: the row lands in the local cache (which every money
      // surface watches) and the POST queues for the sync session.
      final expense = await financeRepo.createExpenseOfflineFirst(
        CreateExpenseRequest(
          groupId: groupId,
          payerId: payerId,
          amount: amount,
          baseAmount: baseAmount,
          fxRate: _isForeignCurrency ? _fxRate : 1.0,
          description: _descriptionController.text.trim(),
          category: _category,
          notes: _notesController.text.trim(),
          currency: _currency,
          date: _date.toUtc(),
          splitMode: _splitMode,
          splitUserIds: _splitMode == 'equal' ? splitUserIds : const [],
          splits: _splitMode == 'equal' ? const [] : splitRequests,
          listItemIds: tripLines,
        ),
      );
      unawaited(ProductEvents.instance.noteItemAdded(groupId, 'expense'));
      _rememberItemSplit(groupId);
      widget.onCreated?.call(expense);

      final receipt = widget.receiptImage;
      if (receipt != null) {
        final bytes = await receipt.readAsBytes();
        if (!mounted) return;
        _uploadReceipt(financeRepo, groupId, expense.id, receipt, bytes);
      }

      if (!mounted) return;
      widget.dirtyNotifier?.value = false;
      Navigator.of(context).pop(true);
      if (!widget.quiet) {
        AppToast.success(context, l10n.expenseCreationExpenseAdded);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  /// [lines] under the ids they have by now: one made on this device may
  /// have synced since the trip ended, and the server knows no other id.
  Future<List<String>> _currentLineIds(List<String> lines) async {
    try {
      final lists = await ref.read(listRepositoryProvider.future);
      return [for (final id in lines) lists.resolveItemId(id)];
    } catch (_) {
      return lines;
    }
  }

  /// The chosen payer, defaulting to the current user — from the household
  /// load, else the user saved at sign-in, so saving never needs `/auth/me`.
  Future<String> _resolvePayerId() async {
    final known = _payerId ?? _myId;
    if (known != null) return known;
    final authService = await ref.read(authServiceProviderAsync.future);
    final cached = authService.cachedMe;
    if (cached != null) return cached.id;
    return (await authService.getMe()).id;
  }

  /// Uploads the scanned receipt behind the closed sheet and attaches it once
  /// the expense has its server id. The expense's Money row shows the
  /// upload, and a retry when it fails (offline, or the expense cannot sync
  /// yet); the expense itself is saved and queued either way.
  void _uploadReceipt(
    FinanceRepository financeRepo,
    String groupId,
    String expenseId,
    File receipt,
    Uint8List bytes,
  ) {
    // Lazy reads for the upload, which outlives this sheet.
    final container = ProviderScope.containerOf(context, listen: false);
    ref.read(backgroundUploadsProvider).add(
          ownerId: expenseId,
          bytes: bytes,
          resolveOwnerId: financeRepo.resolveId,
          upload: () async {
            final attachments =
                await container.read(attachmentRepositoryProvider.future);
            final attachment = await attachments.uploadAttachment(
              groupId: groupId,
              purpose: 'expense_receipt',
              filename: receipt.path.split('/').last,
              contentType: 'image/jpeg',
              bytes: bytes,
            );
            return attachment.id;
          },
          attach: (attachmentId) async {
            // Attaching needs the server id, so push the queued create now.
            final serverId = await financeRepo.syncExpenseNow(expenseId);
            if (serverId == null) {
              if (await financeRepo.waitsToSync(expenseId)) {
                throw const OwnerNotSyncedYet();
              }
              throw StateError('expense cannot sync');
            }
            final financeService =
                await container.read(financeServiceProviderAsync.future);
            await financeService.attachExpenseReceipt(
              groupId: groupId,
              expenseId: serverId,
              attachmentId: attachmentId,
            );
          },
        );
  }

  int? _parseAmountToCents(String value) {
    final parsed = parseTypedNumber(value).value;
    if (parsed == null || parsed <= 0) {
      return null;
    }
    if (parsed > 9999999) {
      return null; // Reject unrealistically large values.
    }
    return (parsed * 100).round();
  }

  /// Why the amount field was refused: a number that reads two ways is asked
  /// about by name, anything else gets the plain "enter a valid amount".
  String _amountErrorText(AppLocalizations l10n) {
    final whole = parseTypedNumber(_amountController.text).ambiguousWhole;
    return whole == null
        ? l10n.expenseCreationValidationAmount
        : l10n.expenseCreationAmountAmbiguous(whole);
  }

  /// Percent shares that can't be written exactly — three ways at 33.33% each —
  /// round to 9999 basis points, and the server requires exactly 10000. The
  /// editor deliberately accepts those (±0.05%), so the leftover is settled
  /// here instead of surfacing as "percentages must total 100%" on a form that
  /// just showed a green tick.
  ///
  /// The adjustment goes to the largest shares first: a basis point is the
  /// smallest distortion there, and it can never push a small share to zero,
  /// which the server rejects outright.
  Map<String, int> _percentageBasisPoints() {
    final points = <String, int>{};
    var assigned = 0;
    for (final userId in _selectedMemberIds) {
      final raw = _splitControllers[userId]?.text.trim() ?? '';
      final value = parseTypedNumber(raw).value ?? 0;
      final basisPoints = (value * 100).round();
      points[userId] = basisPoints;
      assigned += basisPoints;
    }

    // Nothing entered yet: leave it alone and let validation refuse the submit
    // rather than inventing a distribution.
    if (assigned <= 0) return points;

    var remainder = 10000 - assigned;
    if (remainder == 0) return points;

    // A member at 0 is not taking part (see [_buildSplitRequests]), so the
    // leftover never lands on them.
    final byDescendingShare = points.keys
        .where((id) => points[id]! > 0)
        .toList()
      ..sort((a, b) => points[b]!.compareTo(points[a]!));
    final step = remainder > 0 ? 1 : -1;
    // Repeat the sweep in case a single pass can't absorb it — with the ±0.05%
    // tolerance the remainder is a handful of basis points, but this keeps the
    // loop correct rather than relying on that.
    while (remainder != 0) {
      var changed = false;
      for (final userId in byDescendingShare) {
        if (remainder == 0) break;
        final next = points[userId]! + step;
        if (next <= 0) continue; // a zero share is rejected by the server
        points[userId] = next;
        remainder -= step;
        changed = true;
      }
      if (!changed) break; // nowhere left to put it; let the server object
    }
    return points;
  }

  /// The household has only this person: known from the member list once
  /// it loads, and from the cached household before that, so the split line
  /// neither pops in nor out.
  bool get _aloneInHousehold {
    if (!_membersLoading) return _members.length == 1;
    final groups = ref.read(cachedGroupsProvider).valueOrNull;
    final group = groups?.where((g) => g.id == _groupId).firstOrNull ??
        (_groupId == null && groups?.length == 1 ? groups!.first : null);
    return group?.memberCount == 1;
  }

  /// A member left at 0 pays nothing, which is the same as not taking part,
  /// and the server refuses a 0 weight, so such members are left out of the
  /// request rather than sent and rejected after the sheet said "added".
  List<CreateExpenseSplitRequest> _buildSplitRequests() {
    final percentages = _splitMode == 'percentage'
        ? _percentageBasisPoints()
        : const <String, int>{};
    return _selectedMemberIds.map((userId) {
      final raw = _splitControllers[userId]?.text.trim() ?? '';
      switch (_splitMode) {
        case 'amount':
          return CreateExpenseSplitRequest(
            userId: userId,
            amount: _parseAmountToCents(raw) ?? 0,
          );
        case 'percentage':
          return CreateExpenseSplitRequest(
            userId: userId,
            percentage: percentages[userId] ?? 0,
          );
        case 'shares':
          return CreateExpenseSplitRequest(
            userId: userId,
            shares: int.tryParse(raw) ?? 0,
          );
        default:
          return CreateExpenseSplitRequest(userId: userId);
      }
    }).where((split) {
      if (_splitMode == 'equal') return true;
      final weight =
          (split.amount ?? 0) + (split.shares ?? 0) + (split.percentage ?? 0);
      return weight > 0;
    }).toList();
  }

  /// The recurring twin of [_buildSplitRequests]. Kept separate because the
  /// recurring payload always carries all three weights (the Go struct has no
  /// omitempty), whereas the expense payload sends only the one in play.
  List<RecurringSplitInput> _buildRecurringSplitInputs() {
    final percentages = _splitMode == 'percentage'
        ? _percentageBasisPoints()
        : const <String, int>{};
    return _selectedMemberIds.map((userId) {
      final raw = _splitControllers[userId]?.text.trim() ?? '';
      switch (_splitMode) {
        case 'amount':
          return RecurringSplitInput(
            userId: userId,
            amount: _parseAmountToCents(raw) ?? 0,
          );
        case 'percentage':
          return RecurringSplitInput(
            userId: userId,
            percentage: percentages[userId] ?? 0,
          );
        case 'shares':
          return RecurringSplitInput(
            userId: userId,
            shares: int.tryParse(raw) ?? 0,
          );
        default:
          return RecurringSplitInput(userId: userId);
      }
    }).where((split) {
      if (_splitMode == 'equal') return true;
      return split.amount + split.shares + split.percentage > 0;
    }).toList();
  }

  @override
  void dispose() {
    _categoryDebounce?.cancel();
    _descriptionController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    _fxRateController.dispose();
    for (final controller in _splitControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalCents = _parseAmountToCents(_amountController.text);
    // Foreign expenses have no known base value until a positive rate is set,
    // so the split preview waits rather than reconciling against a 1:1 guess.
    final baseCents = totalCents == null
        ? null
        : _isForeignCurrency
            ? (_fxRate > 0 ? (totalCents * _fxRate).round() : null)
            : totalCents;
    final l10n = AppLocalizations.of(context)!;
    // The payer + split editor stays folded for the common case, but is forced
    // open whenever the split isn't a plain equal split among everyone — a
    // custom split, or a rule that leaves someone out, is never hidden behind
    // the one-line summary.
    // An empty member list means "still loading" or "no household" — neither is
    // a partial split, so neither should force the editor open.
    final splitsEveryone =
        _members.isEmpty || _selectedMemberIds.length == _members.length;
    // A split by item states itself on its own line, so it stays folded.
    final splitEditorOpen = _showSplitEditor ||
        (_itemPeople == null && (_splitMode != 'equal' || !splitsEveryone));
    final lines = _lines;
    // An older server refuses an edit that carries the split, currency or
    // rate, so there those stay as saved and only the rest is offered.
    final splitEditable = widget.initialExpense == null ||
        ((ref.watch(serverFeaturesProvider).valueOrNull?.expenseSplitEdit ??
                false) &&
            _mayChangeSplit);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Amount + currency (hero row) ──────────────────────────────
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: AppInput(
                size: AppInputSize.lg,
                hint: l10n.expenseCreationAmountHint,
                semanticLabel: l10n.expenseCreationSplitValuesAmount,
                controller: _amountController,
                textInputAction: TextInputAction.next,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                // The button beside the field says the currency.
                prefixIcon: ExcludeSemantics(
                  child: _CurrencyPrefix(currency: _currency),
                ),
                errorText: _amountError,
                onChanged: (_) {
                  _markDirty();
                  setState(() {
                    _amountError = null;
                    // A split by item follows the amount.
                    _applyItemSplit();
                  });
                },
              ),
            ),
            const SizedBox(width: MitlistSpacing.xs),
            // A repeating expense is always booked in the household currency,
            // so the selector steps aside rather than offering a choice that
            // would be silently overridden on save.
            if (!_isRecurring && splitEditable)
              _CompactCurrencyButton(
                value: _currency,
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _currency = value;
                    _rateAutoFilled = false;
                    if (_currency == _groupCurrency) {
                      // Back to base currency: no conversion needed.
                      _fxRate = 1.0;
                      _fxRateController.clear();
                      _fxRateError = null;
                    } else {
                      // Switched to a foreign currency: clear stale rate, then
                      // attempt to prefill from the advisory endpoint.
                      _fxRate = 0.0;
                      _fxRateController.clear();
                      _fxRateError = null;
                    }
                  });
                  // Attempt advisory prefill for foreign currencies (fail-soft).
                  if (_currency != _groupCurrency) {
                    _fetchAndPrefillRate(_currency, _groupCurrency);
                  }
                  _markDirty();
                },
              ),
          ],
        ),
        if (_isForeignCurrency) ...[
          if (splitEditable) ...[
            const SizedBox(height: MitlistSpacing.sm),
            AppInput(
              hint: l10n.expenseCreationRateHint(_currency, _groupCurrency),
              controller: _fxRateController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              errorText: _fxRateError,
              onChanged: (value) {
                _markDirty();
                setState(() {
                  _fxRate =
                      parseTypedNumber(value, maxFractionDigits: 8).value ?? 0;
                  _fxRateError = null;
                  _rateAutoFilled = false; // user overrode the prefilled value
                  _rateEdits++;
                });
              },
            ),
            if (_rateAutoFilled) ...[
              const SizedBox(height: MitlistSpacing.xs),
              _AutoFilledRateHint(text: l10n.expenseCreationRateAutoFilled),
            ],
          ],
          if (totalCents != null && baseCents != null) ...[
            const SizedBox(height: MitlistSpacing.xs),
            _ConversionPreview(
              original: formatCurrency(totalCents, _currency),
              converted: formatCurrency(baseCents, _groupCurrency),
            ),
          ],
        ],
        if (widget.offerReceiptScan &&
            canReadDocumentPhotos &&
            _amountController.text.isEmpty &&
            _descriptionController.text.isEmpty) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton(
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              icon: const AppIcon(name: 'camera'),
              text: l10n.expenseScanReceiptTooltip,
              onPressed: () {
                MomentDirector.of(context).touch();
                Navigator.of(context).pop(_scanReceiptInstead);
              },
            ),
          ),
        ],
        // ── Description + payer (what & who) ──────────────────────────
        const SizedBox(height: MitlistSpacing.lg),
        AppInput(
          hint: l10n.expenseCreationWhatsItFor,
          controller: _descriptionController,
          textInputAction: TextInputAction.next,
          maxLength: 200,
          errorText: _descriptionError,
          onChanged: (_) {
            _markDirty();
            setState(() => _descriptionError = null);
            _scheduleCategorySuggestion(_descriptionController.text);
          },
        ),
        // ── Category (folded: the description usually picks it) ───────
        // A full chip row here carried the same visual weight as the amount
        // and the description, so the sheet read as one flat list of equally
        // important things. The category is nearly always already right — the
        // description suggests it — so it states itself in one line and only
        // unfolds when someone disagrees.
        const SizedBox(height: MitlistSpacing.lg),
        _SummaryLine(
          text: '${l10n.expenseCreationCategoryLabel} · '
              '${expenseCategoryLabel(l10n, _category)}',
          icon: expenseCategoryIcon(_category),
          expanded: _showCategoryEditor,
          onTap: () =>
              setState(() => _showCategoryEditor = !_showCategoryEditor),
        ),
        AnimatedSize(
          duration: MitlistAnimations.resolve(context, MitlistAnimations.fast),
          curve: MitlistAnimations.easeMove,
          alignment: Alignment.topCenter,
          child: _showCategoryEditor
              ? Padding(
                  padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                  child: Wrap(
                    spacing: MitlistSpacing.xs,
                    runSpacing: MitlistSpacing.xs,
                    children: [
                      for (final key in expenseCategoryKeys)
                        AppChip(
                          label: expenseCategoryLabel(l10n, key),
                          leading: expenseCategoryIcon(key) == null
                              ? null
                              : Icon(expenseCategoryIcon(key)),
                          selected: _category == key,
                          onSelected: (_) {
                            setState(() {
                              _category = key;
                              _categoryWasChosen = true;
                              _categoryWasSuggested = false;
                            });
                            _categoryDebounce?.cancel();
                            _markDirty();
                          },
                        ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
        // ── Paid by + split (folded to one calm line; tap to change) ──
        // Mirrors Splitwise/Tricount: the common case reads as a sentence
        // ("Paid by you · split equally") and only unfolds the full payer +
        // split editor when tapped — or automatically when the split isn't a
        // plain equal split, so a custom split is never hidden.
        if (_members.isEmpty && !_membersLoading) ...[
          // No household to split with: show the join prompt directly, nothing
          // to fold.
          const SizedBox(height: MitlistSpacing.lg),
          _SplitOptions(
            summaryKey: _splitSummaryKey,
            members: _members,
            loading: _membersLoading,
            failed: _membersFailed,
            selectedMemberIds: _selectedMemberIds,
            splitMode: _splitMode,
            controllers: _splitControllers,
            totalCents: baseCents,
            currency: _groupCurrency,
            onRetry: _retryLoad,
            onModeChanged: _onSplitModeChanged,
            onMemberChanged: _onSplitMemberChanged,
            onSelectAll: _onSplitSelectAll,
            sections: _mySections(),
            onSelectPeople: _onSplitSelectPeople,
            onValueChanged: _onSplitValueChanged,
          ),
        ] else if (!_aloneInHousehold) ...[
          // Alone in the house, "Paid by you · split equally" with yourself
          // is a line that says nothing; it appears with a second member.
          const SizedBox(height: MitlistSpacing.md),
          _SummaryLine(
            text: l10n.expenseCreationSummaryPaidBySplit(
              _payerLabel(l10n),
              _splitHowLabel(l10n),
            ),
            hint: l10n.expenseCreationEditSplitSemantic,
            expanded: splitEditorOpen,
            onTap: () => setState(() => _showSplitEditor = !_showSplitEditor),
          ),
          if (_splitFromHistory)
            Padding(
              padding: const EdgeInsets.only(top: MitlistSpacing.xs),
              child: Text(
                l10n.expenseCreationSplitLikeLastTime,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          if (lines.isNotEmpty && _members.length >= 2 && splitEditable) ...[
            const SizedBox(height: MitlistSpacing.sm),
            _SummaryLine(
              key: const ValueKey('split-by-item-line'),
              text: _itemPeople == null
                  ? l10n.splitByItemLine(lines.length)
                  : l10n.splitByItemLineParts(_itemPartsLabel()),
              hint: l10n.splitByItemTitle,
              icon: AppIcons.receiptPercent,
              expanded: false,
              expandable: false,
              onTap: _openSplitByItem,
            ),
          ],
          AnimatedSize(
            duration:
                MitlistAnimations.resolve(context, MitlistAnimations.fast),
            curve: MitlistAnimations.easeMove,
            alignment: Alignment.topCenter,
            child: splitEditorOpen
                ? Padding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_membersLoading)
                          const _PaidBySkeleton()
                        else if (_members.isNotEmpty)
                          _PaidByRow(
                            members: _members,
                            payerId: _payerId,
                            onChanged: (id) {
                              setState(() => _payerId = id);
                              _markDirty();
                            },
                          ),
                        const SizedBox(height: MitlistSpacing.lg),
                        if (splitEditable)
                          _SplitOptions(
                            summaryKey: _splitSummaryKey,
                            members: _members,
                            loading: _membersLoading,
                            failed: _membersFailed,
                            selectedMemberIds: _selectedMemberIds,
                            splitMode: _splitMode,
                            controllers: _splitControllers,
                            totalCents: baseCents,
                            currency: _groupCurrency,
                            onRetry: _retryLoad,
                            onModeChanged: _onSplitModeChanged,
                            onMemberChanged: _onSplitMemberChanged,
                            onSelectAll: _onSplitSelectAll,
                            sections: _mySections(),
                            onSelectPeople: _onSplitSelectPeople,
                            onValueChanged: _onSplitValueChanged,
                          )
                        else
                          Text(
                            l10n.expenseEditSplitNeedsServerUpdate,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
        // ── Date ──────────────────────────────────────────────────────
        // One control, two meanings: when this happened, or when the schedule
        // first fires. A rule has no "expense date" to record.
        // Same quiet row as the lines around it — as an outline button it read
        // as an action on a par with saving, which it isn't.
        const SizedBox(height: MitlistSpacing.sm),
        _SummaryLine(
          text: _isRecurring
              ? l10n.expenseCreationStartsOn(
                  MaterialLocalizations.of(context).formatMediumDate(_nextDue),
                )
              : '${l10n.expenseCreationDatePrefix} · '
                  '${MaterialLocalizations.of(context).formatMediumDate(_date)}',
          expanded: false,
          expandable: false,
          onTap: _isRecurring ? _pickNextDue : _pickDate,
        ),
        // A bill the household adds on a rhythm: offered here, once, quietly.
        if (_repeatOffer case final rhythm?) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Row(
            key: const ValueKey('repeat-offer'),
            children: [
              const SizedBox(width: MitlistSpacing.md),
              Expanded(
                child: Text(
                  rhythm == 'weekly'
                      ? l10n.repeatOfferWeekly
                      : l10n.repeatOfferMonthly,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
              AppButton(
                variant: AppButtonVariant.ghost,
                size: AppButtonSize.sm,
                icon: const AppIcon(name: 'repeat'),
                text: l10n.repeatOfferAction,
                onPressed: () => _makeItRepeat(rhythm),
              ),
              IconButton(
                tooltip: l10n.repeatOfferDismiss,
                icon: const AppIcon(name: 'xMark', size: 18),
                onPressed: _dismissRepeatOffer,
              ),
            ],
          ),
        ],
        // ── Repeat (folded to one line, like the split summary) ───────
        if (_canOfferRepeat) ...[
          const SizedBox(height: MitlistSpacing.sm),
          _SummaryLine(
            text: _repeatSummaryLabel(l10n),
            expanded: _showRepeatEditor,
            onTap: () => setState(() => _showRepeatEditor = !_showRepeatEditor),
          ),
          AnimatedSize(
            duration:
                MitlistAnimations.resolve(context, MitlistAnimations.fast),
            curve: MitlistAnimations.easeMove,
            alignment: Alignment.topCenter,
            child: _showRepeatEditor
                ? Padding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: MitlistSpacing.sm,
                          runSpacing: MitlistSpacing.sm,
                          children: [
                            if (!widget.recurringOnly)
                              AppChip(
                                label: l10n.expenseCreationRepeatNeverOption,
                                selected: _repeatFrequency == null,
                                onSelected: (_) => _onRepeatChanged(null),
                              ),
                            for (final frequency in _repeatFrequencies)
                              AppChip(
                                label: _frequencyChipLabel(l10n, frequency),
                                selected: _repeatFrequency == frequency,
                                onSelected: (_) => _onRepeatChanged(frequency),
                              ),
                          ],
                        ),
                        if (_isRecurring) ...[
                          const SizedBox(height: MitlistSpacing.sm),
                          Text(
                            l10n.expenseCreationRepeatCurrencyHint(
                                _groupCurrency),
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
        // ── Notes (optional, recedes) ─────────────────────────────────
        // A recurring rule has nowhere to store notes, so the field is absent
        // rather than accepting text that would be dropped on save.
        if (!_isRecurring) ...[
          const SizedBox(height: MitlistSpacing.sm),
          AppInput(
            variant: AppInputVariant.soft,
            hint: l10n.expenseCreationNotesHint,
            controller: _notesController,
            textInputAction: TextInputAction.newline,
            keyboardType: TextInputType.multiline,
            minLines: 1,
            maxLines: 4,
            onChanged: (_) {
              _markDirty();
              // Lines typed or removed show or hide "Split by item".
              setState(() {});
            },
          ),
          if (widget.rememberReceiptPurchases case final remember?
              when widget.receiptPurchaseCount > 0) ...[
            const SizedBox(height: MitlistSpacing.md),
            ValueListenableBuilder<bool>(
              valueListenable: remember,
              builder: (context, value, _) => AppSwitchListTile(
                title: l10n.receiptRememberPurchases,
                subtitle: l10n
                    .receiptRememberPurchasesDesc(widget.receiptPurchaseCount),
                value: value,
                onChanged: (next) => remember.value = next,
              ),
            ),
          ],
          if (widget.tickReceiptListItems case final tick?
              when widget.receiptListItemNames.isNotEmpty) ...[
            const SizedBox(height: MitlistSpacing.md),
            ValueListenableBuilder<bool>(
              valueListenable: tick,
              builder: (context, value, _) => AppSwitchListTile(
                title: l10n
                    .receiptTickListItems(widget.receiptListItemNames.length),
                subtitle: widget.receiptListItemNames.join(', '),
                value: value,
                onChanged: (next) => tick.value = next,
              ),
            ),
          ],
        ],
        const SizedBox(height: MitlistSpacing.lg),
        SizedBox(
          width: double.infinity,
          child: AppButton(
            variant: AppButtonVariant.solid,
            color: AppButtonColor.primary,
            size: AppButtonSize.lg,
            text: _submitLabel(l10n),
            isLoading: _isSaving,
            onPressed: _canCreate ? _onSubmit : null,
          ),
        ),
      ],
    );
  }

  /// A schedule is saved, not added — which also keeps the submit button from
  /// echoing the recurring screen's "Add recurring" FAB behind the sheet.
  String _submitLabel(AppLocalizations l10n) {
    if (_isRecurring || widget.initialExpense != null) {
      return _isSaving ? l10n.commonSaving : l10n.commonSave;
    }
    return _isSaving ? l10n.commonAdding : l10n.expenseAddExpense;
  }
}

/// A number typed into a money field: [value] is null when the text is not a
/// number the sheet accepts. [ambiguousWhole] is set instead when the text
/// reads both as a whole number with a thousands separator and as a decimal
/// ("1,200" where a comma is the decimal point), so the sheet can ask rather
/// than guess; it holds the whole-number reading.
typedef TypedNumber = ({double? value, String? ambiguousWhole});

/// [value] with [fractionDigits] decimals and the device's decimal point
/// ("12.50", "12,50"), so a prefilled number reads like one the person types
/// and [parseTypedNumber] reads it back.
String deviceDecimalText(num value, int fractionDigits) => value
    .toStringAsFixed(fractionDigits)
    .replaceAll('.', deviceNumberSymbols().DECIMAL_SEP);

/// Reads [text] with the device locale's separators. A form only one reading
/// fits is accepted whatever the locale ("12,50" can only be a decimal, and
/// "1.234,56" only groups with the dot); the locale settles a lone separator
/// followed by exactly three digits, and anything it cannot settle is
/// ambiguous. At most [maxFractionDigits] decimals are accepted.
TypedNumber parseTypedNumber(String text, {int maxFractionDigits = 2}) {
  const TypedNumber invalid = (value: null, ambiguousWhole: null);
  // Spaces (\s covers the no-break ones) and apostrophes only ever group.
  final s = text.trim().replaceAll(RegExp(r"[\s'’]"), '');
  if (!RegExp(r'^[0-9.,]*[0-9][0-9.,]*$').hasMatch(s)) return invalid;

  final marks = s.replaceAll(RegExp('[0-9]'), '');
  var whole = s;
  var fraction = '';
  if (marks.isNotEmpty) {
    final first = marks[0];
    final last = marks[marks.length - 1];
    if (first != last) {
      // Both marks: the last one is the decimal point, the other groups.
      if (marks.indexOf(last) != marks.length - 1) return invalid;
      final at = s.lastIndexOf(last);
      whole = s.substring(0, at);
      fraction = s.substring(at + 1);
      if (!_isGrouped(whole, first)) return invalid;
    } else if (marks.length > 1) {
      // One mark, several times: only grouping fits.
      if (!_isGrouped(s, last)) return invalid;
    } else {
      final at = s.indexOf(last);
      final before = s.substring(0, at);
      final after = s.substring(at + 1);
      final symbols = deviceNumberSymbols();
      if (after.length != 3 || !_isGrouped(s, last)) {
        whole = before;
        fraction = after;
      } else if (last == symbols.GROUP_SEP) {
        // Grouping, the way this locale writes it.
      } else if (last == symbols.DECIMAL_SEP && maxFractionDigits >= 3) {
        whole = before;
        fraction = after;
      } else {
        return (value: null, ambiguousWhole: '$before$after');
      }
    }
  }
  if (fraction.length > maxFractionDigits) return invalid;
  final digits = whole.replaceAll(RegExp('[.,]'), '');
  final value = double.tryParse(
      '${digits.isEmpty ? '0' : digits}.${fraction.isEmpty ? '0' : fraction}');
  return (value: value, ambiguousWhole: null);
}

/// True when [mark] groups [number]'s digits in threes: "1,234,567", not
/// "12,34" or "0,500".
bool _isGrouped(String number, String mark) {
  final groups = number.split(mark);
  final head = groups.first;
  if (head.isEmpty || head.length > 3) return false;
  if (groups.length > 1 && head.startsWith('0')) return false;
  return groups.skip(1).every((g) => RegExp(r'^[0-9]{3}$').hasMatch(g));
}

/// Whether dividing [totalCents] by [weights] as the server does leaves some
/// participant a zero share, which the server refuses ("too small to split").
bool _someoneOwesNothing(int totalCents, List<int> weights) {
  if (weights.any((w) => w <= 0)) return false; // reported on its own
  return FinanceRepository.apportion(totalCents, weights).any((p) => p <= 0);
}

/// Result of reconciling the split inputs against the expense total.
class SplitSummary {
  final String text;
  final bool isValid;

  const SplitSummary(this.text, this.isValid);
}

/// Computes a human-readable, live breakdown of how the expense divides, plus
/// whether the split is internally consistent (sums to the total / to 100%).
SplitSummary computeSplitSummary({
  required AppLocalizations l10n,
  required String mode,
  required Set<String> selectedIds,
  required Map<String, TextEditingController> controllers,
  required int? totalCents,
  required String currency,
}) {
  final n = selectedIds.length;
  if (n == 0) {
    return SplitSummary(l10n.expenseCreationSelectSplitter, false);
  }
  if (totalCents == null) {
    return SplitSummary(l10n.expenseCreationEnterAmount, false);
  }

  double parseValue(String userId) =>
      parseTypedNumber(controllers[userId]?.text ?? '').value ?? 0;

  // A value typed but unreadable ("1,200" where that could mean 1.20) must
  // not pass as 0, which would leave that member out of the split.
  if (mode == 'amount' || mode == 'percentage') {
    for (final id in selectedIds) {
      final text = controllers[id]?.text.trim() ?? '';
      if (text.isNotEmpty && parseTypedNumber(text).value == null) {
        return SplitSummary(l10n.expenseCreationValidationAmount, false);
      }
    }
  }
  // The server weighs shares in whole numbers; "0.5" must not pass as 0.
  if (mode == 'shares') {
    for (final id in selectedIds) {
      final text = controllers[id]?.text.trim() ?? '';
      if (text.isNotEmpty && int.tryParse(text) == null) {
        return SplitSummary(l10n.expenseCreationSharesWhole, false);
      }
    }
  }

  switch (mode) {
    case 'amount':
      var assignedCents = 0;
      var negative = false;
      for (final id in selectedIds) {
        final v = parseValue(id);
        if (v < 0) negative = true;
        assignedCents += (v * 100).round();
      }
      final remaining = totalCents - assignedCents;
      final assignedLabel = l10n.expenseCreationSplitAssignedOf(
        formatCurrency(assignedCents, currency),
        formatCurrency(totalCents, currency),
      );
      if (negative) {
        return SplitSummary(
          l10n.expenseCreationSplitAmountsNegative(assignedLabel),
          false,
        );
      }
      if (remaining > 0) {
        return SplitSummary(
          l10n.expenseCreationSplitLeftToAssign(
            assignedLabel,
            formatCurrency(remaining, currency),
          ),
          false,
        );
      }
      if (remaining < 0) {
        return SplitSummary(
          l10n.expenseCreationSplitOver(
            assignedLabel,
            formatCurrency(-remaining, currency),
          ),
          false,
        );
      }
      return SplitSummary(assignedLabel, true);

    case 'percentage':
      double sum = 0;
      var outOfRange = false;
      for (final id in selectedIds) {
        final v = parseValue(id);
        if (v < 0 || v > 100) outOfRange = true;
        sum += v;
      }
      final sumLabel = formatDecimal(sum, maxDecimals: 1);
      if (outOfRange) {
        return SplitSummary(
          l10n.expenseCreationSplitPercentRange(sumLabel),
          false,
        );
      }
      final balanced = (sum - 100).abs() < 0.05;
      if (balanced &&
          _someoneOwesNothing(totalCents,
              [for (final id in selectedIds) (parseValue(id) * 100).round()])) {
        return SplitSummary(l10n.expenseCreationSplitTooSmall, false);
      }
      return SplitSummary(
          l10n.expenseCreationSplitPercentOf100(sumLabel), balanced);

    case 'shares':
      var totalShares = 0;
      var negative = false;
      for (final id in selectedIds) {
        final v = int.tryParse((controllers[id]?.text ?? '').trim()) ?? 0;
        if (v < 0) negative = true;
        totalShares += v;
      }
      if (negative) {
        return SplitSummary(l10n.expenseCreationSharesNegative, false);
      }
      if (totalShares <= 0) {
        return SplitSummary(l10n.expenseCreationAssignShare, false);
      }
      if (_someoneOwesNothing(totalCents, [
        for (final id in selectedIds)
          int.tryParse((controllers[id]?.text ?? '').trim()) ?? 0
      ])) {
        return SplitSummary(l10n.expenseCreationSplitTooSmall, false);
      }
      final perShare = (totalCents / totalShares).round();
      return SplitSummary(
        l10n.expenseCreationSplitSharesPerShare(
          totalShares,
          formatCurrency(perShare, currency),
        ),
        true,
      );

    default: // equal
      if (totalCents < n) {
        // The server refuses a split that leaves someone owing nothing.
        return SplitSummary(l10n.expenseCreationSplitTooSmall, false);
      }
      final perPerson = totalCents ~/ n;
      final remainder = totalCents - perPerson * n;
      final each = l10n.expenseCreationSplitEach(
        formatCurrency(perPerson, currency),
      );
      return SplitSummary(
        remainder == 0
            ? each
            : l10n.expenseCreationSplitApproxEach(
                formatCurrency(perPerson, currency),
              ),
        true,
      );
  }
}

class _SplitOptions extends StatelessWidget {
  final Key summaryKey;
  final List<GroupMemberProfile> members;
  final bool loading;
  final bool failed;
  final Set<String> selectedMemberIds;
  final String splitMode;
  final Map<String, TextEditingController> controllers;
  final int? totalCents;
  final String currency;
  final VoidCallback onRetry;
  final ValueChanged<String> onModeChanged;
  final void Function(String memberId, bool selected) onMemberChanged;
  final ValueChanged<bool> onSelectAll;

  /// The person's sections (plans/064): one chip each picks its people.
  final List<({String name, Set<String> ids})> sections;
  final ValueChanged<Set<String>> onSelectPeople;
  final VoidCallback onValueChanged;

  const _SplitOptions({
    required this.summaryKey,
    required this.members,
    required this.loading,
    required this.failed,
    required this.selectedMemberIds,
    required this.splitMode,
    required this.controllers,
    required this.totalCents,
    required this.currency,
    required this.onRetry,
    required this.onModeChanged,
    required this.onMemberChanged,
    required this.onSelectAll,
    this.sections = const [],
    required this.onSelectPeople,
    required this.onValueChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    if (loading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.expenseCreationSplitWith, style: textTheme.labelMedium),
          const SizedBox(height: MitlistSpacing.md),
          for (var i = 0; i < 3; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: MitlistSpacing.sm),
              child: _SplitRowSkeleton(),
            ),
        ],
      );
    }

    if (failed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.expenseCreationCouldNotLoadMembers,
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: MitlistSpacing.sm),
          AppButton(
            text: l10n.commonRetry,
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            size: AppButtonSize.sm,
            onPressed: onRetry,
          ),
        ],
      );
    }

    if (members.isEmpty) {
      return Text(
        l10n.expenseCreationJoinHouseholdSplit,
        style: textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    final summary = computeSplitSummary(
      l10n: l10n,
      mode: splitMode,
      selectedIds: selectedMemberIds,
      controllers: controllers,
      totalCents: totalCents,
      currency: currency,
    );
    final summaryColor = totalCents == null
        ? colorScheme.onSurfaceVariant
        : summary.isValid
            ? colorScheme.tertiary
            : colorScheme.error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Keep the total the split reconciles against in view, so editing many
        // member rows never means scrolling back up to remember the amount.
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.expenseCreationSplitMode,
                style: textTheme.labelMedium,
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            // Nothing to reconcile against until there is an amount.
            if (totalCents != null)
              Text(
                l10n.expenseCreationSplitTotal(
                  formatCurrency(totalCents!, currency),
                ),
                style: textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.sm,
          children: [
            AppChip(
              label: l10n.expenseCreationSplitEqual,
              selected: splitMode == 'equal',
              onSelected: (_) => onModeChanged('equal'),
            ),
            AppChip(
              label: l10n.expenseCreationSplitExact,
              selected: splitMode == 'amount',
              onSelected: (_) => onModeChanged('amount'),
            ),
            AppChip(
              label: l10n.expenseCreationSplitShares,
              selected: splitMode == 'shares',
              onSelected: (_) => onModeChanged('shares'),
            ),
            AppChip(
              label: l10n.expenseCreationSplitPercent,
              selected: splitMode == 'percentage',
              onSelected: (_) => onModeChanged('percentage'),
            ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Text(
          _modeHint(splitMode, context),
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        if (splitMode != 'equal')
          Padding(
            padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
            child: Row(
              children: [
                const Spacer(),
                SizedBox(
                  width: splitMode == 'amount' ? 116 : 96,
                  child: Text(
                    _valueLabel(splitMode, context),
                    textAlign: TextAlign.end,
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        // A big household: everyone or no one in one tap, then pick people.
        if (isBigHousehold(members.length)) ...[
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              AppChip(
                label: l10n.expenseCreationSplitEveryone,
                selected: selectedMemberIds.length == members.length,
                onSelected: (_) => onSelectAll(true),
              ),
              AppChip(
                label: l10n.expenseCreationSplitNoOne,
                selected: selectedMemberIds.isEmpty,
                onSelected: (_) => onSelectAll(false),
              ),
              for (final section in sections)
                if (section.ids.isNotEmpty)
                  AppChip(
                    label: section.name,
                    selected: selectedMemberIds.length == section.ids.length &&
                        selectedMemberIds.containsAll(section.ids),
                    onSelected: (_) => onSelectPeople(section.ids),
                  ),
            ],
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
        HouseholdPeopleList(
          people: [
            for (final m in members) (id: m.userId, name: m.displayName)
          ],
          // The people who share it first, once it is not everyone.
          first: selectedMemberIds.length < members.length
              ? [
                  for (final m in members)
                    if (selectedMemberIds.contains(m.userId)) m.userId,
                ]
              : const [],
          itemBuilder: (context, id) {
            final member = members.firstWhere((m) => m.userId == id);
            final selected = selectedMemberIds.contains(member.userId);
            return Padding(
              padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
              child: Row(
                children: [
                  AnimatedCheckToggle(
                    value: selected,
                    onChanged: (value) => onMemberChanged(member.userId, value),
                    semanticLabelOn:
                        l10n.expenseCreationRemoveFromSplit(member.displayName),
                    semanticLabelOff:
                        l10n.expenseCreationAddToSplit(member.displayName),
                  ),
                  Expanded(
                    child: Text(
                      member.displayName,
                      style: textTheme.bodyMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (splitMode != 'equal') ...[
                    const SizedBox(width: MitlistSpacing.sm),
                    SizedBox(
                      width: splitMode == 'amount' ? 116 : 96,
                      child: Semantics(
                        label:
                            '${member.displayName} ${_valueLabel(splitMode, context)}',
                        child: AppInput(
                          // Money fields read as money: a currency prefix and a
                          // "0.00" hint, matching the main amount input. Shares
                          // and percent are bare counts.
                          prefixIcon: splitMode == 'amount'
                              ? _CurrencyPrefix(currency: currency)
                              : null,
                          hint: switch (splitMode) {
                            'percentage' => '50',
                            'amount' => '0.00',
                            _ => '1',
                          },
                          controller: controllers[member.userId],
                          enabled: selected,
                          keyboardType: TextInputType.numberWithOptions(
                            decimal: splitMode != 'shares',
                          ),
                          onChanged: (_) => onValueChanged(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Row(
          key: summaryKey,
          children: [
            AppIcon(
              name: summary.isValid ? 'checkCircle' : 'alertCircleOutline',
              size: 16,
              color: summaryColor,
            ),
            const SizedBox(width: MitlistSpacing.xs),
            Expanded(
              child: Text(
                summary.text,
                style: textTheme.bodySmall?.copyWith(
                  color: summaryColor,
                  fontWeight: summary.isValid ? null : FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _modeHint(String mode, BuildContext context) => switch (mode) {
        'amount' => AppLocalizations.of(context)!.expenseCreationSplitHintExact,
        'percentage' =>
          AppLocalizations.of(context)!.expenseCreationSplitHintPercent,
        'shares' =>
          AppLocalizations.of(context)!.expenseCreationSplitHintShares,
        _ => AppLocalizations.of(context)!.expenseCreationSplitHintEqual,
      };

  String _valueLabel(String mode, BuildContext context) => switch (mode) {
        'amount' =>
          AppLocalizations.of(context)!.expenseCreationSplitValuesAmount,
        'percentage' =>
          AppLocalizations.of(context)!.expenseCreationSplitValuesPercent,
        _ => AppLocalizations.of(context)!.expenseCreationSplitSharesLabel,
      };
}

/// A tappable one-line summary that folds the payer + split editor away for the
/// common case, in the spirit of Splitwise/Tricount. Reads as a sentence
/// ("Paid by you · split equally") with an expand chevron; hard-edged bordered
/// box so it reads as an editable control, not static text.
class _SummaryLine extends StatelessWidget {
  final String text;

  /// What a screen reader adds after [text], where that does not say what a
  /// press is for.
  final String? hint;
  final bool expanded;
  final VoidCallback onTap;

  /// A row that opens a picker instead of unfolding in place keeps the same
  /// quiet grammar but takes a chevron-right — an expand caret would promise
  /// something the tap doesn't do.
  final bool expandable;

  /// A picture before the words; it changes with a soft cross-fade, so a
  /// category guessed while typing visibly arrives.
  final IconData? icon;

  const _SummaryLine({
    super.key,
    required this.text,
    this.hint,
    required this.expanded,
    required this.onTap,
    this.expandable = true,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return AppTap(
      label: text,
      hint: hint,
      onTap: onTap,
      expanded: expandable ? expanded : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.sm,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: colorScheme.outlineVariant, width: 1.5),
        ),
        child: Row(
          children: [
            AnimatedSwitcher(
              duration:
                  MitlistAnimations.resolve(context, MitlistAnimations.fast),
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: icon == null
                  ? const SizedBox.shrink(key: ValueKey('no-icon'))
                  : Padding(
                      key: ValueKey(icon),
                      padding: const EdgeInsets.only(right: MitlistSpacing.sm),
                      child: Icon(
                        icon,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
            Expanded(
              child: Text(
                text,
                style: textTheme.bodyMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            if (expandable)
              AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration:
                    MitlistAnimations.resolve(context, MitlistAnimations.fast),
                curve: MitlistAnimations.easeMove,
                child: Icon(
                  Icons.expand_more,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              )
            else
              Icon(
                Icons.chevron_right,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}

/// Subtle inline notice that the FX rate was prefilled by the advisory service.
/// Disappears as soon as the user edits the field.
class _AutoFilledRateHint extends StatelessWidget {
  final String text;

  const _AutoFilledRateHint({required this.text});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        AppIcon(
          name: 'arrowPath',
          size: 14,
          color: MitlistTones.of(context).primaryText,
        ),
        const SizedBox(width: MitlistSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: textTheme.bodySmall?.copyWith(
              color: MitlistTones.of(context).primaryText,
            ),
          ),
        ),
      ],
    );
  }
}

class _ConversionPreview extends StatelessWidget {
  final String original;
  final String converted;

  const _ConversionPreview({required this.original, required this.converted});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        AppIcon(
          name: 'arrowPath',
          size: 16,
          color: colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: MitlistSpacing.xs),
        Expanded(
          child: Text(
            '$original ≈ $converted',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Minimal inline currency selector — just the 3-letter code + chevron in muted
/// text. Keeps the amount row clean; tap to open the system dropdown menu.
class _CompactCurrencyButton extends StatelessWidget {
  final String value;
  final ValueChanged<String?>? onChanged;

  const _CompactCurrencyButton({required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final items = currencyDropdownItems(l10n);
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: value,
        style: textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
        icon: Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 16,
          color: colorScheme.onSurfaceVariant,
        ),
        items: items,
        // Closed, it shows only the code ("EUR"), so the amount keeps the
        // row's width; the open menu still names each currency.
        selectedItemBuilder: (context) => [
          for (final item in items)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(item.value ?? '', maxLines: 1),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

class _CurrencyPrefix extends StatelessWidget {
  final String currency;

  const _CurrencyPrefix({required this.currency});

  @override
  Widget build(BuildContext context) {
    return Center(
      widthFactor: 1,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          currencySymbol(currency).trim(),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

class _PaidByRow extends StatelessWidget {
  final List<GroupMemberProfile> members;
  final String? payerId;
  final ValueChanged<String> onChanged;

  const _PaidByRow({
    required this.members,
    required this.payerId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.expenseCreationPaidBy,
          style: textTheme.labelMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: MitlistSpacing.xs),
        // A big household shows the payer and a few more, with a search.
        HouseholdPeopleList(
          wrap: true,
          people: [
            for (final m in members) (id: m.userId, name: m.displayName)
          ],
          first: [if (payerId != null) payerId!],
          itemBuilder: (context, id) {
            final member = members.firstWhere((m) => m.userId == id);
            return AppChip(
              label: member.displayName,
              selected: member.userId == payerId,
              onSelected: (_) => onChanged(member.userId),
            );
          },
        ),
      ],
    );
  }
}

class _SplitRowSkeleton extends StatelessWidget {
  const _SplitRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        AppSkeleton(width: 24, height: 24),
        SizedBox(width: MitlistSpacing.sm),
        AppSkeleton(width: 120, height: 16),
      ],
    );
  }
}

/// Reserves the "Paid by" row while members load so it doesn't pop in and shift
/// the form, matching the skeleton treatment used by the split list.
class _PaidBySkeleton extends StatelessWidget {
  const _PaidBySkeleton();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.expenseCreationPaidBy,
          style: textTheme.labelMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: MitlistSpacing.xs),
        Row(
          children: const [
            AppSkeleton(width: 88, height: 32),
            SizedBox(width: MitlistSpacing.xs),
            AppSkeleton(width: 72, height: 32),
          ],
        ),
      ],
    );
  }
}
