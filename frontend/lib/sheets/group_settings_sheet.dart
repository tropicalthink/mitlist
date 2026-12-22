import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../models/attachment_models.dart';
import '../models/group_models.dart';
import '../models/member_claim_models.dart';
import '../providers/attachment_provider.dart';
import '../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../providers/group_provider.dart';
import '../providers/list_provider.dart' show sseServiceProvider;
import '../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../providers/household_departure_provider.dart';
import '../providers/member_claims_provider.dart';
import '../providers/presence_provider.dart';
import '../providers/section_provider.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/settings_list.dart';
import '../theme/spacing.dart';
import '../widgets/alert.dart';
import '../widgets/app_button.dart';
import '../widgets/app_divider.dart';
import '../widgets/app_card.dart';
import '../widgets/app_currency_dropdown.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_input.dart';
import '../widgets/supporter_badge.dart';
import '../widgets/member_search.dart';
import '../utils/format_number.dart';
import '../utils/household_seniority.dart';
import '../utils/friendly_error.dart';
import '../l10n/app_localizations.dart';
import '../services/api_error_mapper.dart' show ApiException;
import '../services/device_time_zone.dart';
import '../services/response_cache_interceptor.dart';
import '../services/sse_service.dart' show SseEvent;
import '../utils/coalesced_refresh.dart';
import '../utils/live_events.dart';
import 'chore_zones_sheet.dart';
import 'invite_household_sheet.dart';
import 'moved_out_sheet.dart';
import 'that_was_me_sheet.dart';

import '../widgets/app_toast.dart';
import '../widgets/household_sections_card.dart';
import '../widgets/member_claim_line.dart';
import '../widgets/moved_out_ask_line.dart';
import '../moments/pieces/ink_ring.dart';
import '../moments/re_ink_host.dart';
import '../providers/ripple_provider.dart';
import '../utils/ripples.dart';
import '../widgets/member_badge.dart';

class GroupSettingsSheet extends ConsumerStatefulWidget {
  const GroupSettingsSheet({super.key, required this.groupId});

  final String groupId;

  /// Opens household settings, a page of its own (/you/household).
  static Future<void> show(BuildContext context, {required String groupId}) =>
      context.pushNamed<void>(
        'householdSettings',
        queryParameters: {'id': groupId},
      );

  @override
  ConsumerState<GroupSettingsSheet> createState() => _GroupSettingsSheetState();
}

class _GroupSettingsSheetState extends ConsumerState<GroupSettingsSheet> {
  bool _isLoading = true;
  bool _isDeleting = false;
  bool _isLeaving = false;
  String? _error;
  String? _meId;

  Group? _group;
  List<GroupMemberProfile> _members = [];
  StorageUsage? _storageUsage;

  /// A big household's member list: its search, and whether all of the
  /// active and of the former members are open.
  final _memberSearch = TextEditingController();
  bool _showAllMembers = false;
  bool _showFormerMembers = false;

  bool _isSaving = false;

  /// This device's IANA zone, offered when the household's differs.
  String? _deviceZone;

  /// Who moved in since this person last looked at the roster: their ink is
  /// drawn round their badge, once (plan 072, Together + First).
  Set<String> _drawIn = const {};

  @override
  void initState() {
    super.initState();
    _loadData();
    ref.listenManual(
      unseenRipplesProvider(
          (groupId: widget.groupId, feature: RippleFeature.household)),
      (_, __) => _reviewRipples(),
    );
    deviceTimeZone().then((zone) {
      if (mounted) setState(() => _deviceZone = zone);
    });
    _liveSub = ref.read(sseServiceProvider).events.listen((event) {
      if (event.groupId != widget.groupId) return;
      if (event.changesMembers || event.type == 'group:updated') {
        _live.schedule(0);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_liveSub?.cancel());
    _live.cancel();
    _memberSearch.dispose();
    super.dispose();
  }

  /// Shows [group] and the rest.
  void _show(
    Group group,
    List<GroupMemberProfile> members,
    String? meId,
    StorageUsage? storageUsage,
  ) {
    setState(() {
      _group = group;
      _members = members;
      _meId = meId;
      _storageUsage = storageUsage;
      _isLoading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _reviewRipples());
  }

  /// The roster's part of a join: a ring in the newcomer's ink, the first
  /// time this person sees them here. A rejoin is not new ink; whoever no
  /// longer lives there has nothing to draw. Each is told once.
  void _reviewRipples() {
    if (!mounted || _isLoading) return;
    final unseen = ref
        .read(unseenRipplesProvider(
            (groupId: widget.groupId, feature: RippleFeature.household)))
        .valueOrNull;
    if (unseen == null || unseen.isEmpty) return;
    final joins = [
      for (final r in unseen)
        if (r.kind == RippleKind.join) r,
    ];
    if (joins.isEmpty) return;
    final draw = <String>{
      for (final r in joins)
        if (!r.rejoined &&
            r.personId != null &&
            _members.any((m) => m.userId == r.personId && m.isActive))
          r.personId!,
    };
    unawaited(ref
        .read(rippleLedgerProvider(widget.groupId).notifier)
        .markSeen(RippleFeature.household, joins));
    if (draw.isEmpty) return;
    setState(() => _drawIn = {..._drawIn, ...draw});
  }

  /// Someone joined, left, goes by a new name, or changed the household
  /// while it is open here.
  StreamSubscription<SseEvent>? _liveSub;
  late final CoalescedRefresh<int> _live = CoalescedRefresh((_) async {
    if (mounted) await _loadData(quiet: true);
  });

  /// Reads the household again. [quiet]: nobody asked, so a failure keeps
  /// what is shown and says nothing.
  Future<void> _loadData({bool quiet = false}) async {
    setState(() {
      _isLoading = _group == null;
      _error = null;
    });
    var liveLanded = false;
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      // Claims follow the roster (D-83); not before the first frame.
      if (mounted) ref.invalidate(memberClaimsProvider(widget.groupId));
      final repo = await ref.read(groupRepositoryProvider.future);
      final attachmentSvc =
          await ref.read(attachmentServiceProviderAsync.future);
      Future<String?> meId() => ref
          .read(currentUserIdProvider.future)
          .then<String?>((id) => id)
          .catchError((_) => null);

      // The household as this device saved it, with last visit's members
      // and storage, paints at once; the server's answers replace it.
      Future<T?> saved<T>(Future<T> Function() load) =>
          ResponseCacheInterceptor.savedOnly(load)
              .then<T?>((value) => value)
              .catchError((Object _) => null);
      // Only to open with: what is shown already is as new as that copy, or
      // newer.
      if (_group == null) {
        unawaited(() async {
          final (cached, members, me, storage) = await (
            repo.getCachedGroup(widget.groupId),
            saved(() => svc.listMembers(widget.groupId)),
            meId(),
            saved(() => attachmentSvc.getStorageUsage(groupId: widget.groupId)),
          ).wait;
          if (cached == null || liveLanded || !mounted) return;
          final group = await repo.applyPendingEdits(cached);
          if (liveLanded || !mounted) return;
          _show(group, members ?? const [], me, storage);
        }()
            .catchError((Object _) {}));
      }
      // Offline the household's details come from the device's cache, so
      // the sheet still opens (and a rename can be queued); only the parts
      // the server alone knows (members, storage) may be missing.
      Future<Group> loadGroup() async {
        try {
          return await svc.getGroup(widget.groupId);
        } catch (_) {
          final cached = await repo.getCachedGroup(widget.groupId);
          if (cached == null) rethrow;
          return cached;
        }
      }

      Future<List<GroupMemberProfile>> loadMembers() async {
        try {
          return await svc.listMembers(widget.groupId);
        } catch (_) {
          if (await repo.getCachedGroup(widget.groupId) == null) rethrow;
          return _members;
        }
      }

      final results = await Future.wait<Object?>([
        loadGroup(),
        loadMembers(),
        meId(),
        attachmentSvc
            .getStorageUsage(groupId: widget.groupId)
            .then<StorageUsage?>((value) => value)
            .catchError((_) => null),
      ]);
      liveLanded = true;
      if (!mounted) return;
      // A rename still queued offline is newer than any server answer.
      final group = await repo.applyPendingEdits(results[0] as Group);
      if (!mounted) return;
      _show(
        group,
        results[1] as List<GroupMemberProfile>,
        results[2] as String?,
        results[3] as StorageUsage?,
      );
    } catch (e) {
      liveLanded = true;
      if (!mounted) return;
      if (_group != null) {
        setState(() => _isLoading = false);
        if (quiet) return;
        AppToast.error(
            context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
        return;
      }
      setState(() {
        _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
        _isLoading = false;
      });
    }
  }

  /// Saves one change to the household's details (name and description,
  /// currency, time zone). Online the server answers first (so a refusal
  /// reaches the person who asked); offline the edit is applied to the
  /// cached household and queued. A recorded expense fixes the currency for
  /// good, which the toast says.
  Future<void> _updateGroup(UpdateGroupRequest request) async {
    final l10n = AppLocalizations.of(context)!;
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final repo = await ref.read(groupRepositoryProvider.future);
      final result =
          await repo.updateGroupOfflineFirst(widget.groupId, request);
      if (!mounted) return;
      setState(() {
        _group = result.group ?? _group;
        _isSaving = false;
      });
      if (result.queued) {
        // The cache is already patched; repaint its readers without waiting
        // on a network that is not there.
        ref.invalidate(cachedGroupsProvider);
      } else {
        // The server has the change; the household list catches up behind
        // the confirmation.
        unawaited(refreshCachedGroups(ref).catchError((Object _) {}));
      }
      AppToast.success(context, l10n.sheetGroupSettingsSaved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(
          context,
          _isCurrencyRefusal(e)
              ? l10n.sheetGroupSettingsCurrencyLocked
              : friendlyErrorMessage(e, l10n));
    }
  }

  /// The name and description, edited together.
  Future<void> _editName() async {
    final group = _group;
    if (group == null) return;
    final l10n = AppLocalizations.of(context)!;
    final edit = await showAppBottomSheet<({String name, String description})>(
      context: context,
      title: l10n.sheetGroupSettingsName,
      body: _NameForm(
        name: group.name,
        description: group.description ?? '',
      ),
    );
    if (edit == null || !mounted) return;
    final oldDesc = group.description ?? '';
    if (edit.name == group.name && edit.description == oldDesc) return;
    await _updateGroup(UpdateGroupRequest(
      name: edit.name != group.name ? edit.name : null,
      description: edit.description != oldDesc ? edit.description : null,
    ));
  }

  Future<void> _editCurrency() async {
    final group = _group;
    if (group == null) return;
    final l10n = AppLocalizations.of(context)!;
    final currency = await showAppBottomSheet<String>(
      context: context,
      title: l10n.currencyDropdownLabel,
      body: _CurrencyForm(currency: group.currency),
    );
    if (currency == null || currency == group.currency || !mounted) return;
    await _updateGroup(UpdateGroupRequest(currency: currency));
  }

  /// The household's time zone, what it decides, and this phone's when it
  /// differs: the one change people need after moving or after a household
  /// made elsewhere.
  Future<void> _showTimeZone(String zone) async {
    final l10n = AppLocalizations.of(context)!;
    final device = _deviceZone;
    final offerDevice = _mayAdminister && device != null && device != zone;
    final useDevice = await showAppBottomSheet<bool>(
      context: context,
      title: l10n.sheetGroupSettingsTimeZone,
      body: Builder(
        builder: (sheetContext) {
          final textTheme = Theme.of(sheetContext).textTheme;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_readableZone(zone), style: textTheme.titleMedium),
              const SizedBox(height: MitlistSpacing.xs),
              Text(
                l10n.sheetGroupSettingsTimeZoneDesc,
                style: textTheme.bodySmall?.copyWith(
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              if (offerDevice) ...[
                const SizedBox(height: MitlistSpacing.md),
                AppButton(
                  text: l10n.sheetGroupSettingsUseDeviceTimeZone(
                      _readableZone(device)),
                  variant: AppButtonVariant.outline,
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                ),
              ],
            ],
          );
        },
      ),
    );
    if (useDevice != true || device == null || !mounted) return;
    await _updateGroup(UpdateGroupRequest(timeZone: device));
  }

  static String _readableZone(String zone) => zone.replaceAll('_', ' ');

  /// Whether [error] is the server refusing the currency field: it does once
  /// the household has recorded money.
  static bool _isCurrencyRefusal(Object error) {
    final response = error is ApiException ? error.cause?.response : null;
    final data = response?.data;
    return response?.statusCode == 400 &&
        data is Map &&
        data['field'] == 'currency';
  }

  Future<void> _confirmRemoveMember(GroupMemberProfile member) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.sheetGroupSettingsRemoveMember,
      body:
          Text(l10n.sheetGroupSettingsRemoveMemberConfirm(member.displayName)),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonRemove,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      await svc.removeMember(widget.groupId, member.userId);
      if (!mounted) return;
      setState(() {
        // Removal is soft on the server: the person moves to the former
        // members list so their history keeps its name.
        _members = [
          for (final m in _members)
            m.userId == member.userId ? m.copyWith(leftAt: DateTime.now()) : m,
        ];
      });
      // The rest of the app reads members from caches this sheet does not
      // own: the hub's household card shows the cached member count and the
      // pinwall resolves presence through the roster provider. Left alone,
      // both keep showing the removed person until the next cold start.
      ref.invalidate(boardMembersProvider(widget.groupId));
      unawaited(refreshCachedGroups(ref));
      AppToast.success(
          context, l10n.sheetGroupSettingsMemberRemoved(member.displayName));
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  /// The household after [member] changed, and the caches that show members
  /// elsewhere (Home's count, the pinwall's faces).
  void _replaceMember(
    GroupMemberProfile member,
    GroupMemberProfile Function(GroupMemberProfile) change,
  ) {
    setState(() {
      _members = [
        for (final m in _members) m.userId == member.userId ? change(m) : m,
      ];
    });
    ref.invalidate(boardMembersProvider(widget.groupId));
    unawaited(refreshCachedGroups(ref).catchError((Object _) {}));
  }

  /// Removes someone the reader may remove (D-82: they moved in later, or are
  /// a guest unseen for a week) at once, with Undo in the toast instead of a
  /// dialog first. Their money stays theirs to see and settle.
  Future<void> _removeWithUndo(GroupMemberProfile member) async {
    final l10n = AppLocalizations.of(context)!;
    // The toast outlives this screen, so its Undo must too.
    final container = ProviderScope.containerOf(context);
    final app = Navigator.of(context, rootNavigator: true).context;
    final groupId = widget.groupId;
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      await svc.removeMember(widget.groupId, member.userId);
      if (!mounted) return;
      _replaceMember(
        member,
        (m) => m.copyWith(
          leftAt: DateTime.now(),
          canRemove: false,
          canAskMovedOut: false,
          canRestore: true,
        ),
      );
      AppToast.undo(
        context,
        message: l10n.sheetGroupSettingsMemberRemoved(member.displayName),
        onUndo: () => mounted
            ? _restore(member, toast: false)
            : _restoreFromElsewhere(container, app, groupId, member.userId),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  /// [_restore] for an Undo tapped after these settings were left.
  static Future<void> _restoreFromElsewhere(ProviderContainer container,
      BuildContext app, String groupId, String userId) async {
    try {
      final svc = await container.read(groupServiceProviderAsync.future);
      await svc.restoreMember(groupId, userId);
      container.invalidate(boardMembersProvider(groupId));
      await container.read(refreshCachedGroupsProvider)();
    } catch (e) {
      if (!app.mounted) return;
      AppToast.error(app, friendlyErrorMessage(e, AppLocalizations.of(app)!));
    }
  }

  /// Puts back someone removed in the last day, with their move-in day.
  Future<void> _restore(GroupMemberProfile member, {bool toast = true}) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      await svc.restoreMember(widget.groupId, member.userId);
      if (!mounted) return;
      _replaceMember(
          member, (m) => m.copyWith(clearLeftAt: true, canRestore: false));
      if (toast) {
        AppToast.success(context, l10n.memberRestoredToast(member.displayName));
      }
      unawaited(_loadData());
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  /// "Moved out" about someone who moved in before the reader: a small sheet
  /// names the week they have to say they still live here.
  Future<void> _askMovedOut(GroupMemberProfile member) async {
    final l10n = AppLocalizations.of(context)!;
    final yes = await MovedOutSheet.show(context, name: member.displayName);
    if (!yes || !mounted) return;
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      final day = await svc.askMovedOut(widget.groupId, member.userId) ??
          DateUtils.dateOnly(DateTime.now())
              .add(const Duration(days: kMovedOutNoticeDays));
      if (!mounted) return;
      _replaceMember(
        member,
        (m) => m.copyWith(
          leavesOn: day,
          leaveRequestedBy: _meId,
          canAskMovedOut: false,
        ),
      );
      AppToast.success(
          context, l10n.movedOutAskedToast(member.displayName, _day(day)));
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  /// The one who said "Moved out" takes it back.
  Future<void> _withdrawMovedOut(GroupMemberProfile member) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      await svc.cancelMovedOut(widget.groupId, member.userId);
      if (!mounted) return;
      _replaceMember(
        member,
        (m) => m.copyWith(clearLeavesOn: true, clearLeaveRequest: true),
      );
      AppToast.success(
          context, l10n.movedOutWithdrawnToast(member.displayName));
      unawaited(_loadData());
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  /// Whether this server runs households without an admin (D-82).
  bool get _seniority =>
      ref.watch(serverFeaturesProvider).valueOrNull?.householdSeniority ??
      false;

  /// Whether the reader may give [member] a last day (D-62): their own, or
  /// anyone's as an admin (with seniority: anyone they may remove), on a
  /// server that takes it, in a household with someone else to stay on.
  bool _maySetStay(GroupMemberProfile member) =>
      (ref.watch(serverFeaturesProvider).valueOrNull?.memberStay ?? false) &&
      member.isActive &&
      (member.userId == _meId ||
          (_seniority
              ? member.canRemove && !member.isAskedAbout
              : _iAmAdmin)) &&
      _members.where((m) => m.isActive).length > 1;

  String _day(DateTime day) =>
      DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag())
          .format(day);

  /// "Staying until": what a last day does, then the day (or, when one is
  /// set, keeping them on). The server passes on their turns after it and
  /// ends the membership once it is over.
  Future<void> _editStay(GroupMemberProfile member) async {
    final l10n = AppLocalizations.of(context)!;
    final mine = member.userId == _meId;
    final current = member.leavesOn;
    final choice = await showAppDialog<String>(
      context: context,
      title: l10n.memberStayTitle,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (current != null) ...[
            Text(
              mine
                  ? l10n.memberStaySetYou(_day(current))
                  : l10n.memberStaySet(member.displayName, _day(current)),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: MitlistSpacing.sm),
          ],
          Text(l10n.memberStayExplain),
        ],
      ),
      actions: [
        if (current != null) ...[
          AppButton(
            text: l10n.memberStayKeep,
            variant: AppButtonVariant.outline,
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop('clear'),
          ),
          const SizedBox(width: MitlistSpacing.sm),
        ],
        AppButton(
          text: current == null ? l10n.memberStayPick : l10n.memberStayChange,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop('pick'),
        ),
      ],
    );
    if (!mounted || choice == null) return;
    DateTime? day;
    if (choice == 'pick') {
      final today = DateUtils.dateOnly(DateTime.now());
      day = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: today.add(const Duration(days: 365)),
        initialDate: current != null && !current.isBefore(today)
            ? current
            : today.add(const Duration(days: 7)),
        helpText: l10n.memberStayTitle,
      );
      if (day == null || !mounted) return;
    }
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      final saved = await svc.setMemberStay(widget.groupId, member.userId, day);
      if (!mounted) return;
      setState(() {
        _members = [
          for (final m in _members)
            m.userId == member.userId
                ? m.copyWith(leavesOn: saved, clearLeavesOn: saved == null)
                : m,
        ];
      });
      AppToast.success(
        context,
        switch ((saved, mine)) {
          (final DateTime d, true) => l10n.memberStaySetYou(_day(d)),
          (final DateTime d, false) =>
            l10n.memberStaySet(member.displayName, _day(d)),
          (null, true) => l10n.memberStayClearedYou,
          (null, false) => l10n.memberStayCleared(member.displayName),
        },
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  /// Leaving needs someone to stay: a household with nobody else in it is
  /// deleted instead. A last admin may leave; the server hands the household
  /// to its longest-standing remaining member.
  bool get _canLeave =>
      _meId != null &&
      _members.any((m) => m.isActive && m.userId == _meId) &&
      _members.any((m) => m.isActive && m.userId != _meId);

  Future<void> _confirmLeaveGroup() async {
    final l10n = AppLocalizations.of(context)!;
    final meId = _meId;
    if (meId == null) return;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.sheetGroupSettingsLeave,
      body: Text(l10n.sheetGroupSettingsLeaveConfirm),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.sheetGroupSettingsLeaveAction,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isLeaving = true);
    final endingHere = ref.read(householdsEndingHereProvider)
      ..add(widget.groupId);
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      await svc.removeMember(widget.groupId, meId);
      await ref.read(moveOffHouseholdProvider)(forget: widget.groupId);
      endingHere.remove(widget.groupId);
      if (!mounted) return;
      Navigator.of(context).pop();
      AppToast.success(
          context, l10n.sheetGroupSettingsLeftHousehold(_group?.name ?? ''));
    } catch (e) {
      endingHere.remove(widget.groupId);
      if (!mounted) return;
      setState(() => _isLeaving = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  Future<void> _confirmDeleteGroup() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.sheetGroupSettingsDelete,
      body: Text(l10n.sheetGroupSettingsDeleteConfirm),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isDeleting = true);
    final endingHere = ref.read(householdsEndingHereProvider)
      ..add(widget.groupId);
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      await svc.deleteGroup(widget.groupId);
      await ref.read(moveOffHouseholdProvider)(forget: widget.groupId);
      endingHere.remove(widget.groupId);
      if (!mounted) return;
      // Only the sheet closes: it was opened from a tab (Home, You), and a
      // second pop took the tab's own page with it.
      Navigator.of(context).pop();
      AppToast.success(context, l10n.sheetGroupSettingsHouseholdDeleted);
    } catch (e) {
      endingHere.remove(widget.groupId);
      if (!mounted) return;
      setState(() => _isDeleting = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.all(MitlistSpacing.md),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppAlert(type: AppAlertType.error, message: _error!),
            const SizedBox(height: MitlistSpacing.md),
            AppButton(text: l10n.commonRetry, onPressed: _loadData),
          ],
        ),
      );
    }

    // Who lives here first: it is what people come for. Then the
    // household's details as one list of rows, each opening its own small
    // sheet or page, and leaving at the end.
    return ReInkHost(
      groupId: widget.groupId,
      feature: RippleFeature.household,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MovedOutAskLine(
            groupId: widget.groupId,
            padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
            onAnswered: _loadData,
          ),
          MemberClaimLine(
            groupId: widget.groupId,
            padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
            onAnswered: _loadData,
          ),
          _buildMembersSection(),
          const SizedBox(height: MitlistSpacing.lg),
          _buildSettingsSection(),
          const SizedBox(height: MitlistSpacing.lg),
          _buildDangerZone(),
        ],
      ),
    );
  }

  /// Sections are offered to a big household on a server that has them; a
  /// small household never asks the server about sections.
  bool get _showsSections =>
      isBigHousehold(_members.where((m) => m.isActive).length) &&
      (ref.watch(serverFeaturesProvider).valueOrNull?.sections ?? false);

  /// The household's details, one row each with what it is set to. Products
  /// and shops are the household in use's (their pages read it), so they
  /// show on its settings only.
  Widget _buildSettingsSection() {
    final l10n = AppLocalizations.of(context)!;
    final group = _group;
    final may = _mayAdminister;
    final zones = group?.choreZones ?? const <String>[];
    final zone = group?.timeZone;
    final description = group?.description?.trim() ?? '';
    final sections = _showsSections
        ? ref.watch(householdSectionsProvider(widget.groupId)).valueOrNull
        : null;
    final storage = _storageUsage;

    return SettingsSection(
      children: [
        SettingsRow(
          icon: const AppIcon(name: 'homeOutline'),
          label: l10n.commonName,
          value: group?.name,
          subtitle: description.isEmpty ? null : description,
          onTap: may ? _editName : null,
        ),
        SettingsRow(
          icon: const AppIcon(name: 'banknotes'),
          label: l10n.currencyDropdownLabel,
          value: group?.currency,
          onTap: may ? _editCurrency : null,
        ),
        if (zone != null)
          SettingsRow(
            icon: const AppIcon(name: 'clockOutline'),
            label: l10n.sheetGroupSettingsTimeZone,
            value: _readableZone(zone),
            onTap: () => _showTimeZone(zone),
          ),
        SettingsRow(
          icon: const AppIcon(name: 'cleaningServices'),
          label: l10n.sheetGroupSettingsChoreZonesLabel,
          value: l10n.householdChoreZonesCount(zones.length),
          onTap: () async {
            await ChoreZonesSheet.show(context, groupId: widget.groupId);
            if (mounted) await _loadData();
          },
        ),
        if (sections != null)
          SettingsRow(
            icon: const AppIcon(name: 'squares2x2'),
            label: l10n.sectionsTitle,
            value: l10n.householdSectionsCount(sections.length),
            onTap: _showSections,
          ),
        if (storage != null)
          SettingsRow(
            icon: const AppIcon(name: 'paperclip'),
            label: l10n.householdStorageTitle,
            subtitle: _storageUsed(storage, l10n),
            onTap: () => _showStorage(storage),
          ),
      ],
    );
  }

  void _showSections() {
    final l10n = AppLocalizations.of(context)!;
    showAppBottomSheet<void>(
      context: context,
      title: l10n.sectionsTitle,
      body: HouseholdSectionsCard(
        groupId: widget.groupId,
        activeMembers: _members.where((m) => m.isActive).length,
        meId: _meId,
        // With seniority anyone edits sections (D-82).
        isAdmin: _seniority || _iAmAdmin,
        serverHasSections: true,
        framed: false,
      ),
    );
  }

  String _storageUsed(StorageUsage usage, AppLocalizations l10n) {
    final used = formatBytes(usage.usedBytes);
    return usage.unlimited
        ? l10n.householdStorageUsedUnlimited(used)
        : l10n.householdStorageUsedOf(used, formatBytes(usage.limitBytes));
  }

  /// How full the household's photo storage is, and what uploads still
  /// hold.
  void _showStorage(StorageUsage usage) {
    final l10n = AppLocalizations.of(context)!;
    final total = usage.usedBytes + usage.reservedBytes;
    final progress = usage.unlimited || usage.limitBytes <= 0
        ? 0.0
        : (total / usage.limitBytes).clamp(0.0, 1.0);
    showAppBottomSheet<void>(
      context: context,
      title: l10n.householdStorageTitle,
      body: Builder(
        builder: (sheetContext) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _storageUsed(usage, l10n),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(sheetContext).textTheme.bodyMedium,
            ),
            if (!usage.unlimited) ...[
              const SizedBox(height: MitlistSpacing.sm),
              LinearProgressIndicator(
                value: progress,
                minHeight: MitlistSpacing.xs,
                semanticsLabel: l10n.householdStorageProgressLabel,
              ),
            ],
            if (usage.reservedBytes > 0) ...[
              const SizedBox(height: MitlistSpacing.sm),
              Text(
                l10n.householdStoragePending(formatBytes(usage.reservedBytes)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color:
                          Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // Notification preferences are personal, not household settings: each
  // member sets their own under You > Notifications, one card per household.

  Widget _buildMembersSection() {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final active = [
      for (final m in _members)
        if (m.isActive) m
    ];
    final former = [
      for (final m in _members)
        if (!m.isActive) m
    ];
    final big = isBigHousehold(active.length);
    final query = big ? _memberSearch.text : '';
    final searching = query.trim().isNotEmpty;
    List<GroupMemberProfile> visible(
        List<GroupMemberProfile> people, bool showAll, List<int> hidden) {
      final byId = {for (final m in people) m.userId: m};
      final v = bigHouseholdVisible(
        people: [for (final m in people) (id: m.userId, name: m.displayName)],
        query: query,
        first: [if (_meId != null) _meId!],
        showAll: showAll,
      );
      hidden.add(v.hidden);
      return [for (final id in v.shown) byId[id]!];
    }

    // Who moved in first decides (D-82), so that is the order.
    if (_seniority) {
      active
        ..clear()
        ..addAll(byMoveIn(_members.where((m) => m.isActive)));
    }
    final hidden = <int>[];
    final shownActive = big ? visible(active, _showAllMembers, hidden) : active;
    final hiddenActive = hidden.isEmpty ? 0 : hidden.first;
    final foldFormer = big || former.length > 5;
    final shownFormer = searching ? visible(former, true, []) : former;
    final formerOpen = searching || _showFormerMembers;

    return AppCard(
      variant: AppCardVariant.outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // One line where it fits; with large text the button goes under.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text(l10n.sheetGroupSettingsMembersLabel,
                      style: textTheme.titleSmall),
                ),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    '${_members.where((m) => m.isActive).length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall
                        ?.copyWith(color: textTheme.titleSmall?.color),
                  ),
                  const SizedBox(width: MitlistSpacing.sm),
                  AppButton(
                    size: AppButtonSize.sm,
                    variant: AppButtonVariant.ghost,
                    text: l10n.sheetGroupSettingsInvite,
                    icon: const AppIcon(name: 'userPlus'),
                    onPressed: () => InviteHouseholdSheet.show(
                      context,
                      groupId: widget.groupId,
                    ),
                  ),
                ]),
              ],
            ),
          ),
          if (active.length > kHouseholdSizeNote) ...[
            const SizedBox(height: MitlistSpacing.xs),
            Text(
              l10n.sheetGroupSettingsVeryBigNote(active.length),
              style: textTheme.bodySmall,
            ),
          ],
          if (active.isNotEmpty) ...[
            const SizedBox(height: MitlistSpacing.sm),
            if (big)
              MemberSearchField(
                controller: _memberSearch,
                onChanged: (_) => setState(() {}),
              ),
            const AppDivider(),
            ...shownActive.map(_buildMemberTile),
            if (big)
              MemberListFooter(
                hidden: hiddenActive,
                total: active.length,
                showAll: _showAllMembers,
                searching: searching,
                matched: shownActive.length + shownFormer.length,
                onToggle: () =>
                    setState(() => _showAllMembers = !_showAllMembers),
              ),
          ],
          if (former.isNotEmpty && !foldFormer) ...[
            const SizedBox(height: MitlistSpacing.md),
            Semantics(
              header: true,
              child: Text(l10n.sheetGroupSettingsFormerMembersLabel,
                  style: textTheme.titleSmall),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            const AppDivider(),
            ...former.map(_buildMemberTile),
          ],
          // A big or long-lived household folds its former members: a hall
          // where people come and go would list hundreds.
          if (shownFormer.isNotEmpty && foldFormer) ...[
            const SizedBox(height: MitlistSpacing.md),
            AppButton(
              text: l10n.sheetGroupSettingsFormerMembersCount(former.length),
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              icon: AppIcon(
                  name: formerOpen ? 'chevronUp' : 'chevronDown', size: 16),
              onPressed: searching
                  ? null
                  : () =>
                      setState(() => _showFormerMembers = !_showFormerMembers),
            ),
            if (formerOpen) ...[
              const AppDivider(),
              ...shownFormer.map(_buildMemberTile),
            ],
          ],
        ],
      ),
    );
  }

  /// Only an admin may remove someone (the server enforces it too).
  bool get _iAmAdmin =>
      _members.any((m) => m.userId == _meId && m.isActive && m.role == 'admin');

  /// Whether to offer changing the household's details and time zone and
  /// deleting it, which the server allows admins only. A known member sees
  /// them read-only; while the roster cannot say (offline), they stay
  /// offered and the server decides.
  bool get _mayAdminister =>
      _seniority ||
      _iAmAdmin ||
      !_members.any((m) => m.userId == _meId && m.isActive);

  /// Deleting the household: with seniority only its last member may
  /// (everyone else leaves); before, whoever may administer it.
  bool get _mayDelete => _seniority
      ? !_members.any((m) => m.isActive && m.userId != _meId)
      : _mayAdminister;

  static String _roleLabel(String role, AppLocalizations l10n) =>
      switch (role) {
        'admin' => l10n.householdRoleAdmin,
        'member' => l10n.householdRoleMember,
        _ => role,
      };

  /// The row's words: with seniority (D-82) when they moved in, or when a
  /// quiet guest was last here, and their last day, which reads as a
  /// question while it is someone else's word; before, the role.
  String _memberSubtitle(GroupMemberProfile member, AppLocalizations l10n) {
    if (!member.isActive) return l10n.sheetGroupSettingsFormerMember;
    final String head;
    if (!_seniority) {
      head = _roleLabel(member.role, l10n);
    } else if (isQuietGuest(member)) {
      head = l10n.memberLastHere(daysSince(member.lastSeenAt!));
    } else if (member.firstJoinedAt case final joined?) {
      head = l10n.memberMovedIn(
        DateFormat.yMMMM(Localizations.localeOf(context).toLanguageTag())
            .format(joined.toLocal()),
      );
    } else {
      head = l10n.householdRoleMember;
    }
    final claim = _claims?.on(member.userId);
    final String headWithClaim;
    if (claim == null) {
      headWithClaim = head;
    } else if (claim.claimerId == _meId) {
      final at = claim.completesAt;
      headWithClaim = at == null
          ? l10n.memberClaimMineWaiting
          : l10n.memberClaimMineOn(_when(at));
    } else {
      headWithClaim = l10n.memberClaimTheirs(_nameOf(claim.claimerId, l10n));
    }
    final day = member.leavesOn;
    if (day == null) return headWithClaim;
    final leaves = _seniority && member.isAskedAbout
        ? l10n.memberAskedMovedOut(_day(day))
        : l10n.memberLeavesOn(_day(day));
    return '$headWithClaim · $leaves';
  }

  /// The household's open "That was me" claims (D-83); null on a server
  /// without `member_merge`.
  MemberClaims? get _claims =>
      ref.watch(memberClaimsProvider(widget.groupId)).valueOrNull;

  String _nameOf(String userId, AppLocalizations l10n) {
    final name = _members
        .where((m) => m.userId == userId)
        .map((m) => m.displayName.trim())
        .firstOrNull;
    return name == null || name.isEmpty ? l10n.activityMember : name;
  }

  String _when(DateTime at) =>
      DateFormat.MMMEd(Localizations.localeOf(context).toLanguageTag())
          .add_jm()
          .format(at.toLocal());

  /// "That was me" about [member], a guest the reader may claim: the review
  /// sheet first, as a merge has no undo.
  Future<void> _claimMember(GroupMemberProfile member) async {
    final l10n = AppLocalizations.of(context)!;
    final pair = _members.where((m) => m.isActive).length == 2;
    final outcome = await ThatWasMeSheet.show(
      context,
      groupId: widget.groupId,
      guestId: member.userId,
      guestName: member.displayName,
    );
    if (!mounted || outcome != ThatWasMeOutcome.claimed) return;
    AppToast.success(
      context,
      pair
          ? l10n.thatWasMePairToast(
              _when(DateTime.now().add(const Duration(days: 1))))
          : l10n.thatWasMeAskedToast,
    );
    unawaited(_loadData());
  }

  /// A housemate's "That was me": yes or no, after the same review.
  Future<void> _reviewClaim(
      GroupMemberProfile member, MemberClaim claim) async {
    final l10n = AppLocalizations.of(context)!;
    final person = _nameOf(claim.claimerId, l10n);
    final outcome = await ThatWasMeSheet.show(
      context,
      groupId: widget.groupId,
      guestId: member.userId,
      guestName: member.displayName,
      claimerName: person,
    );
    if (!mounted || outcome == ThatWasMeOutcome.none) return;
    AppToast.success(
      context,
      outcome == ThatWasMeOutcome.merged
          ? l10n.thatWasMeMergedToast(member.displayName, person)
          : l10n.thatWasMeRefusedToast,
    );
    // The merge is seen happening: the roster re-inks as soon as the feed
    // has it (plan 072, thread 9).
    if (outcome == ThatWasMeOutcome.merged) {
      ref.invalidate(householdRipplesProvider(widget.groupId));
    }
    unawaited(_loadData());
  }

  /// The reader takes their own "That was me" back.
  Future<void> _takeBackClaim(GroupMemberProfile member) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final svc = await ref.read(groupServiceProviderAsync.future);
      await svc.refuseMemberClaim(widget.groupId, member.userId);
      if (!mounted) return;
      AppToast.success(context, l10n.thatWasMeTakenBackToast);
      unawaited(_loadData());
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  /// The one thing the reader may do with [member]'s row besides their last
  /// day, as the server says (D-82); null when nothing.
  Widget? _seniorityAction(GroupMemberProfile member, AppLocalizations l10n) {
    if (!_seniority || member.userId == _meId) return null;
    Widget button(String key, String text, VoidCallback onPressed,
        {String? tooltip}) {
      final child = AppButton(
        key: ValueKey('$key-${member.userId}'),
        text: text,
        // Every row has one: say whose.
        semanticLabel: tooltip ?? '$text, ${member.displayName}',
        size: AppButtonSize.sm,
        variant: AppButtonVariant.ghost,
        onPressed: onPressed,
      );
      return tooltip == null
          ? child
          : Tooltip(
              message: tooltip,
              excludeFromSemantics: true,
              child: child,
            );
    }

    // "That was me" (D-83): an open claim on this guest decides the row;
    // else a guest the reader may claim offers it beside the rest.
    final claims = _claims;
    if (member.isActive && claims != null) {
      final claim = claims.on(member.userId);
      if (claim != null) {
        if (claim.canWithdraw) {
          return button('member-claim-take-back', l10n.memberClaimTakeBack,
              () => _takeBackClaim(member));
        }
        if (claim.canConfirm) {
          return button('member-claim-review', l10n.memberClaimReview,
              () => _reviewClaim(member, claim));
        }
        return null;
      }
      if (claims.claimable.contains(member.userId)) {
        final claimButton = button(
            'member-claim', l10n.memberClaimAction, () => _claimMember(member));
        final other = _plainAction(member, l10n, button);
        return other == null
            ? claimButton
            : Wrap(children: [claimButton, other]);
      }
    }
    return _plainAction(member, l10n, button);
  }

  /// The row's D-82 action (restore, withdraw a "Moved out", remove, ask
  /// "Moved out"), null when none.
  Widget? _plainAction(
    GroupMemberProfile member,
    AppLocalizations l10n,
    Widget Function(String key, String text, VoidCallback onPressed,
            {String? tooltip})
        button,
  ) {
    if (!member.isActive) {
      return member.canRestore
          ? button('member-restore', l10n.memberRestoreAction,
              () => _restore(member))
          : null;
    }
    if (member.isAskedAbout && member.leaveRequestedBy == _meId) {
      return button('member-withdraw', l10n.movedOutWithdraw,
          () => _withdrawMovedOut(member));
    }
    if (member.canRemove) {
      return button(
          'member-remove', l10n.commonRemove, () => _removeWithUndo(member),
          tooltip:
              l10n.sheetGroupSettingsRemoveMemberTooltip(member.displayName));
    }
    if (member.canAskMovedOut && !member.isAskedAbout) {
      return button('member-moved-out', l10n.memberMovedOutAction,
          () => _askMovedOut(member));
    }
    return null;
  }

  /// Everyone who ever lived there: the colours' slots.
  List<String> get _rosterIds => [for (final m in _members) m.userId];

  static String _firstNameOf(GroupMemberProfile member) {
    final name = member.displayName.trim();
    return name.isEmpty ? name : name.split(RegExp(r'\s+')).first;
  }

  Widget _buildMemberTile(GroupMemberProfile member) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final mine = member.userId == _meId;
    // A guest nobody has seen for a week fades (D-82): usually one person's
    // lost session, which anyone may remove.
    final quiet = _seniority && isQuietGuest(member);
    // Someone else's last day is set by tapping their row (an admin's
    // choice), so a big household is not a column of icons; the reader's
    // own row has the button.
    final stayByTap = _maySetStay(member) && !mine;
    final action = _seniorityAction(member, l10n);
    final tile = ListTile(
      contentPadding: EdgeInsets.zero,
      // Beside the name, not beside the middle of the row's button.
      titleAlignment: ListTileTitleAlignment.top,
      onTap: stayByTap ? () => _editStay(member) : null,
      // Each person in their own colour and ink (plan 072); whoever no
      // longer lives there keeps theirs, faded.
      leading: Opacity(
        opacity: quiet ? 0.5 : 1,
        child: InkRing(
          userId: member.userId,
          roster: _rosterIds,
          play: _drawIn.contains(member.userId),
          size: MitlistSpacing.space10,
          announcement: l10n.listMemberJoined(_firstNameOf(member)),
          child: MemberBadge(
            userId: member.userId,
            initials: member.displayName.isNotEmpty
                ? String.fromCharCode(member.displayName.runes.first)
                : '?',
            roster: _rosterIds,
            size: MitlistSpacing.space10,
            inked: member.isActive,
            faded: !member.isActive,
          ),
        ),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              member.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: quiet ? TextStyle(color: scheme.onSurfaceVariant) : null,
            ),
          ),
          if (member.supporter) ...[
            const SizedBox(width: MitlistSpacing.xs),
            const SupporterBadge(),
          ],
        ],
      ),
      // The row's action sits under its words, so a long name or German
      // keeps the whole width at 360.
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _memberSubtitle(member, l10n),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          // The button's own padding lines its word up with the name.
          if (action != null)
            Transform.translate(
              offset: const Offset(-MitlistSpacing.space3, 0),
              child: action,
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_maySetStay(member) && mine)
            IconButton(
              tooltip: l10n.memberStayTitle,
              icon: AppIcon(name: 'calendarDays', size: 20),
              onPressed: () => _editStay(member),
            ),
          if (!_seniority &&
              _iAmAdmin &&
              member.isActive &&
              member.userId != _meId)
            IconButton(
              tooltip: l10n
                  .sheetGroupSettingsRemoveMemberTooltip(member.displayName),
              icon: AppIcon(name: 'minusCircleOutline', size: 20),
              onPressed: () => _confirmRemoveMember(member),
            ),
        ],
      ),
    );
    if (!stayByTap) return tile;
    return Semantics(
      onTapHint: l10n.memberStayTooltip(member.displayName),
      // The card's fill would hide the row's ink.
      child: Material(type: MaterialType.transparency, child: tile),
    );
  }

  Widget _buildDangerZone() {
    final l10n = AppLocalizations.of(context)!;
    final busy = _isDeleting || _isLeaving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_canLeave)
          AppButton(
            text: l10n.sheetGroupSettingsLeave,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.neutral,
            isLoading: _isLeaving,
            onPressed: busy ? null : _confirmLeaveGroup,
          ),
        if (_mayDelete)
          AppButton(
            text: _isDeleting
                ? l10n.commonDeleting
                : l10n.sheetGroupSettingsDelete,
            variant: AppButtonVariant.ghost,
            color: AppButtonColor.error,
            isLoading: _isDeleting,
            onPressed: busy ? null : _confirmDeleteGroup,
          ),
      ],
    );
  }
}

/// Household settings' name sheet: the name and its description. Pops with
/// both, trimmed; the name may not be empty.
class _NameForm extends StatefulWidget {
  const _NameForm({required this.name, required this.description});

  final String name;
  final String description;

  @override
  State<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends State<_NameForm> {
  late final _name = TextEditingController(text: widget.name);
  late final _description = TextEditingController(text: widget.description);

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop<({String name, String description})>(
        (name: name, description: _description.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppInput(
          label: l10n.sheetGroupSettingsName,
          hint: l10n.sheetGroupSettingsName,
          controller: _name,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppInput(
          label: l10n.commonDescription,
          hint: l10n.sheetGroupSettingsDescriptionHint,
          controller: _description,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        AppButton(
          text: l10n.commonSave,
          onPressed: _name.text.trim().isEmpty ? null : _save,
        ),
      ],
    );
  }
}

/// Household settings' currency sheet. Pops with the chosen currency.
class _CurrencyForm extends StatefulWidget {
  const _CurrencyForm({required this.currency});

  final String currency;

  @override
  State<_CurrencyForm> createState() => _CurrencyFormState();
}

class _CurrencyFormState extends State<_CurrencyForm> {
  late String _currency = widget.currency;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCurrencyDropdown(
          value: _currency,
          onChanged: (v) {
            if (v != null) setState(() => _currency = v);
          },
        ),
        const SizedBox(height: MitlistSpacing.lg),
        AppButton(
          text: l10n.commonSave,
          onPressed: () => Navigator.of(context).pop(_currency),
        ),
      ],
    );
  }
}
