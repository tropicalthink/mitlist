import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../models/activity_models.dart';
import '../../models/auth_models.dart';
import '../../models/group_models.dart';
import '../../providers/activity_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chore_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/home_provider.dart';
import '../../providers/oauth_provider.dart';
import '../../providers/pinwall_provider.dart';
import '../../providers/recipe_provider.dart';
import '../../providers/onboarding_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../repositories/hub_repository.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/group_id_validator.dart';
import '../../services/home_first_visit.dart';
import '../../services/sse_service.dart';
import '../../utils/active_group_context.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/list_tile_accent.dart';
import '../../moments/moment_director.dart';
import '../../widgets/offline_banner.dart' show ScreenErrorShown;
import '../../widgets/load_error_state.dart';
import '../../widgets/dismiss_keyboard_on_tap.dart';
import '../../widgets/fitting_title.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/hub/activity_wall.dart';
import '../../widgets/hub/hub_skeleton.dart';
import '../../widgets/list/save_account_line.dart';
import '../../widgets/hub/pinwall_section.dart';
import '../../widgets/hub/needs_you_section.dart';
import '../../widgets/hub/quick_add_sheet.dart';
import '../../widgets/calendar_tour.dart';
import '../../widgets/member_claim_line.dart';
import '../../widgets/moved_out_ask_line.dart';
import '../../providers/meal_plan_provider.dart';
import '../../widgets/shell_trailing_actions.dart';
import '../../sheets/create_household_sheet.dart';
import '../../sheets/invite_household_sheet.dart';
import '../../sheets/join_household_sheet.dart';
import '../../sheets/group_settings_sheet.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/live_events.dart';
import '../../utils/member_names.dart';
import '../../utils/on_screen.dart';
import '../../utils/silent_failure.dart';
import '../../moments/re_ink_host.dart';
import '../../utils/ripples.dart';
import '../../widgets/app_refresh.dart';

class _HubSnapshot {
  const _HubSnapshot({
    required this.activities,
    required this.activityError,
  });

  final List<ActivityLogModel> activities;
  final bool activityError;
}

class HouseholdHubScreen extends ConsumerStatefulWidget {
  final String? groupId;

  const HouseholdHubScreen({super.key, this.groupId});

  @override
  ConsumerState<HouseholdHubScreen> createState() => _HouseholdHubScreenState();
}

class _HouseholdHubScreenState extends ConsumerState<HouseholdHubScreen>
    with OnScreen {
  /// The calendar button: the shared calendars tour starts there.
  final _calendarButtonKey = GlobalKey(debugLabel: 'hub-calendar-button');
  bool _isLoading = true;

  /// How tall the top bar must be for the household's name (see
  /// FittingTitle); null until the title has measured itself.
  double? _titleBarHeight;
  Object? _error;
  Group? _data;
  List<Group> _households = [];
  _HubSnapshot? _snapshot;
  User? _me;
  StreamSubscription<Group?>? _groupSub;
  StreamSubscription<(List<ActivityLogModel>, bool)>? _activitySub;
  StreamSubscription<SseEvent>? _liveSub;
  String? _resolvedGroupId;

  /// The home screen widget offer is considered once per visit to Home.
  bool _tourChecked = false;

  /// The repository behind the current household's feed, kept so a live
  /// event can refresh it in place (its watch repaints the feed).
  HubRepository? _hubRepo;

  @override
  void initState() {
    super.initState();
    // The pinwall section below connects the stream for this household;
    // Home only listens.
    _liveSub = ref.read(sseServiceProvider).events.listen(_onLiveEvent);
    Future.microtask(_resolveAndLoad);
  }

  @override
  void dispose() {
    _groupSub?.cancel();
    _activitySub?.cancel();
    _liveSub?.cancel();
    _feedLive.cancel();
    super.dispose();
  }

  /// The feed tells what the housemates do as they do it, and a join, a
  /// departure or a rename reaches the household list too. While another tab
  /// is open the feed only notes that it is behind ([_feedOwed]) and catches
  /// up in one request when Home shows again.
  void _onLiveEvent(SseEvent event) {
    final groupId = _resolvedGroupId;
    if (!mounted || groupId == null || event.groupId != groupId) return;
    if (event.changesMembers || event.type == 'group:updated') {
      unawaited(refreshCachedGroups(ref).then<void>((_) {},
          onError: (Object e, StackTrace st) => reportSilentFailure(e, st)));
    }
    if (!event.changesFeed) return;
    if (onScreen) {
      _feedLive.schedule(groupId);
    } else {
      _feedOwed = true;
    }
  }

  bool _feedOwed = false;
  late final CoalescedRefresh<String> _feedLive = CoalescedRefresh(
    (groupId) async {
      if (!mounted || groupId != _resolvedGroupId) return;
      await _hubRepo?.refresh(groupId, activityLimit: 10);
    },
    // Whoever is busy does several things in a row.
    window: const Duration(seconds: 1),
  );

  @override
  void cameOnScreen() {
    final groupId = _resolvedGroupId;
    if (_feedOwed && groupId != null) {
      _feedOwed = false;
      _feedLive.schedule(groupId);
    }
  }

  @override
  void didUpdateWidget(covariant HouseholdHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId) {
      _groupSub?.cancel();
      _groupSub = null;
      _activitySub?.cancel();
      _activitySub = null;
      _resolveAndLoad();
    }
  }

  Future<void> _resolveAndLoad() async {
    if (widget.groupId != null && widget.groupId!.isNotEmpty) {
      _resolvedGroupId = widget.groupId;
      unawaited(ref.read(currentGroupIdProvider.notifier).set(widget.groupId));
      unawaited(_loadData());
      return;
    }

    await ref.read(currentGroupIdProvider.notifier).ensureLoaded();
    final saved = ref.read(currentGroupIdProvider);
    if (saved != null) {
      try {
        final groups = await ref.read(cachedGroupsProvider.future);
        final gid = resolveActiveGroupId(groups, saved);
        if (!mounted) return;
        if (isValidGroupId(gid)) {
          _resolvedGroupId = gid;
          if (gid != saved) {
            unawaited(ref.read(currentGroupIdProvider.notifier).set(gid));
          }
          unawaited(_loadData());
          return;
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _error = e;
          });
        }
        return;
      }
    }

    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      final gid =
          resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
      if (!mounted) return;
      if (isValidGroupId(gid)) {
        _resolvedGroupId = gid;
        unawaited(ref.read(currentGroupIdProvider.notifier).set(gid));
        unawaited(_loadData());
      } else {
        // The cache says no household, but the cache can be behind: an
        // invite accepted a moment ago, a household created on another
        // device. Ask the server once before concluding there is nothing
        // here, or a brand-new member is bounced into the setup flow for the
        // very household they just joined.
        final fresh = await _refetchGroups() ?? groups;
        final freshGid =
            resolveActiveGroupId(fresh, ref.read(currentGroupIdProvider));
        if (!mounted) return;
        if (isValidGroupId(freshGid)) {
          _resolvedGroupId = freshGid;
          unawaited(ref.read(currentGroupIdProvider.notifier).set(freshGid));
          unawaited(_loadData());
          return;
        }
        // No household on this account. The board setup flow owns that state;
        // an empty hub behind dead tabs would only restate it with less help.
        // The skeleton stays up for the frame or two the redirect takes.
        _resolvedGroupId = null;
        _households = fresh;
        context.goNamed('onboarding');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e;
        });
      }
    }
  }

  /// A network refresh of the household list, or null when it could not be
  /// done (offline, or a test harness without a repository behind the cache).
  Future<List<Group>?> _refetchGroups() async {
    try {
      await refreshCachedGroups(ref);
      return await ref.read(cachedGroupsProvider.future);
    } catch (_) {
      return null;
    }
  }

  Future<void> _switchGroup(String newGroupId) async {
    unawaited(ref.read(currentGroupIdProvider.notifier).set(newGroupId));
    setState(() {
      _resolvedGroupId = newGroupId;
      _isLoading = true;
      _error = null;
    });
    unawaited(_groupSub?.cancel());
    _groupSub = null;
    unawaited(_activitySub?.cancel());
    _activitySub = null;
    unawaited(_loadData());
  }

  Future<void> _loadData() async {
    setState(() {
      // Pulling to refresh keeps the page; only a first load, another
      // household (_switchGroup) or a retry shows the skeleton.
      _isLoading = _isLoading || _snapshot == null || _error != null;
      _error = null;
    });
    try {
      final groupService = await ref.read(groupServiceProviderAsync.future);

      var households = <Group>[];
      try {
        households = await ref.read(cachedGroupsProvider.future);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }

      var activities = <ActivityLogModel>[];
      var activityError = false;
      User? me;

      final actF = ref.read(activityServiceProviderAsync.future);
      final authF = ref.read(authServiceProviderAsync.future);
      final homeF = ref.read(homeServiceProviderAsync.future);
      final recipeRepoF = ref.read(recipeRepositoryProvider.future);

      // Paint from the saved profile and refresh it in the background. Awaiting
      // `/auth/me` here held the cached hub behind a full connect timeout on
      // every offline launch.
      try {
        final auth = await authF;
        me = auth.cachedMe;
        unawaited(auth.getMe().then((fresh) {
          if (mounted) setState(() => _me = fresh);
        }).then<void>((_) {},
            onError: (Object e, StackTrace st) => reportSilentFailure(e, st)));
      } catch (_) {
        me = null;
      }

      final activityService = await actF;
      final homeService = await homeF;
      final recipeRepository = await recipeRepoF;

      final repo = HubRepository(
        db: ref.read(appDatabaseProvider),
        groups: groupService,
        activity: activityService,
        home: homeService,
        recipes: recipeRepository,
      );
      _hubRepo = repo;

      final cachedGroup = await repo.getGroupOnce(_resolvedGroupId!);
      final cachedActivities = await repo.getActivitiesOnce(_resolvedGroupId!);
      if (!mounted) return;
      // A household never opened on this device has no Home row yet, but the
      // household list does: that names the app bar, and every section below
      // paints from its own cache, so Home need not wait on the network
      // (offline, a whole connect timeout) to show them.
      final listedGroup =
          households.where((g) => g.id == _resolvedGroupId).firstOrNull;
      final hadCache = cachedGroup != null ||
          listedGroup != null ||
          cachedActivities.$1.isNotEmpty;
      setState(() {
        _data = cachedGroup ?? listedGroup;
        _households = households;
        _snapshot = _HubSnapshot(
          activities: cachedActivities.$1,
          activityError: cachedActivities.$2,
        );
        _me = me;
        _isLoading = !hadCache;
      });
      unawaited(
          ref.read(currentGroupIdProvider.notifier).set(_resolvedGroupId!));
      unawaited(_fetchUnsyncedListItems(_resolvedGroupId!));
      unawaited(_followListsLive(_resolvedGroupId!));

      await _groupSub?.cancel();
      _groupSub = repo.watchGroup(_resolvedGroupId!).listen((g) {
        if (!mounted || g == null) return;
        setState(() => _data = g);
      });

      await _activitySub?.cancel();
      _activitySub = repo.watchActivities(_resolvedGroupId!).listen((tuple) {
        if (!mounted) return;
        setState(() {
          _snapshot = _HubSnapshot(
            activities: tuple.$1,
            activityError: tuple.$2,
          );
        });
      });

      try {
        await repo.refresh(_resolvedGroupId!, activityLimit: 10);
        final tuple = await repo.getActivitiesOnce(_resolvedGroupId!);
        activities = tuple.$1;
        activityError = tuple.$2;
      } catch (e, st) {
        reportSilentFailure(e, st);
      }

      if (!mounted) return;
      setState(() {
        _data = _data;
        _snapshot = _snapshot ??
            _HubSnapshot(activities: activities, activityError: activityError);
        // `_me` may already hold the fresh profile from the background fetch.
        _me ??= me;
        _isLoading = false;
      });
      _maybeStartCalendarTour();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _isLoading = false;
      });
    }
  }

  /// Offers the shared calendars tour (its rules decide whether). Home with a
  /// loaded household means sign-up and the household setup are behind this
  /// person; the tour checks that nothing else is on top.
  void _maybeStartCalendarTour() {
    if (_tourChecked || _resolvedGroupId == null || _error != null) {
      return;
    }
    _tourChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(() async {
        // Not on the first day: a new person gets the one next step, not a
        // sales pitch for widgets or calendars as well.
        final now = DateTime.now();
        final firstVisit = await HomeFirstVisit.recordAndRead(now);
        if (!mounted || !HomeFirstVisit.promptsAllowed(firstVisit, now)) {
          return;
        }
        // The widget offer comes on a list visit now (D-79), not here.
        const shown = false;
        try {
          final groupId = _resolvedGroupId;
          final groups = await ref.read(cachedGroupsProvider.future);
          final group = groups.where((g) => g.id == groupId).firstOrNull;
          int? memberCount;
          if (groupId != null) {
            memberCount = ref.read(householdMemberCountProvider(groupId));
            // An older server sends no count: the roster answers instead.
            if (memberCount == null) {
              await ref
                  .read(boardMembersProvider(groupId).future)
                  .catchError((_) => const <GroupMemberProfile>[]);
              memberCount = ref.read(householdMemberCountProvider(groupId));
            }
          }
          if (!mounted) return;
          await maybeStartCalendarTour(
            context,
            ref,
            calendarButton: _calendarButtonKey,
            onboardingDone: true,
            otherPromoThisVisit: shown,
            memberCount: memberCount,
            householdSince: group?.createdAt,
          );
        } catch (e, st) {
          reportSilentFailure(e, st);
        }
      }());
    });
  }

  /// A housemate's new, renamed, archived or deleted list reaches Home's
  /// cards live (the pinwall section connects the stream for the household).
  Future<void> _followListsLive(String groupId) async {
    try {
      final repo = await ref.read(listRepositoryProvider.future);
      if (mounted) repo.attachSse(ref.read(sseServiceProvider), groupId);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Needs you counts unchecked items across lists from the local cache; a
  /// list nobody opened on this device only has its preview lines there.
  /// Fetch the rest once per session, behind the cached paint.
  Future<void> _fetchUnsyncedListItems(String groupId) async {
    try {
      final repo = await ref.read(listRepositoryProvider.future);
      await repo.fetchUnsyncedItems(groupId);
    } catch (_) {
      // Best effort: counts stay as cached until the next visit.
    }
  }

  Future<void> _onRefresh() async {
    ref.invalidate(cachedFinanceSummaryByGroupProvider(_resolvedGroupId!));
    ref.invalidate(cachedListsByGroupProvider(_resolvedGroupId!));
    ref.invalidate(cachedCurrentChoresByGroupProvider(_resolvedGroupId!));
    ref.invalidate(weekMealPlansSummaryProvider(_resolvedGroupId!));
    await _loadData();
    // Rebuild these providers only after the aggregate has written their
    // fresh cache rows, so pull-to-refresh does not race duplicate requests.
    ref.invalidate(pinwallPostsByGroupProvider(_resolvedGroupId!));
    ref.invalidate(todayMealPlansProvider(_resolvedGroupId!));

    try {
      final financeRepo = await ref.read(financeRepositoryProvider.future);
      await financeRepo.refreshGroup(_resolvedGroupId!, limit: 50, offset: 0);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    try {
      final listRepo = await ref.read(listRepositoryProvider.future);
      await listRepo.refreshLists(_resolvedGroupId!, limit: 50, offset: 0);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    try {
      final choreRepo = await ref.read(choreRepositoryProvider.future);
      await choreRepo.refreshCurrentChores(_resolvedGroupId!);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> _openHouseholdSwitcher(BuildContext context) async {
    // A touch (plan 072): the sheet does not wait on the haptic engine.
    MomentDirector.of(context).touch();
    // Open on the cached households at once; switching works entirely from
    // the cache. Awaiting a refresh first held the sheet behind a network
    // round-trip, and offline behind a whole connect timeout. The refresh
    // still runs and lands in the hub for the next open.
    var groups = _households;
    try {
      final cached = await ref.read(cachedGroupsProvider.future);
      if (cached.isNotEmpty) groups = cached;
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    if (mounted && groups != _households) {
      setState(() => _households = groups);
    }
    unawaited(() async {
      try {
        await refreshCachedGroups(ref);
        final fresh = await ref.read(cachedGroupsProvider.future);
        if (mounted) setState(() => _households = fresh);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }());
    if (!context.mounted) return;

    final hubContext = context;
    final rowStyle = Theme.of(hubContext).textTheme.bodyMedium;
    final iconColor =
        rowStyle?.color ?? Theme.of(hubContext).colorScheme.onSurface;

    late BuildContext sheetContext;

    Future<void> onCreateResult(Group? group) async {
      if (group == null || !mounted) return;
      try {
        await refreshCachedGroups(ref, ensure: group);
        final after = await ref.read(cachedGroupsProvider.future);
        if (!mounted) return;
        setState(() => _households = after);
        if (hubContext.mounted) unawaited(_switchGroup(group.id));
      } catch (_) {
        if (mounted) await _loadData();
      }
    }

    Future<void> onJoinResult(Group? group) async {
      if (group == null || !mounted) return;
      try {
        await refreshCachedGroups(ref, ensure: group);
        final after = await ref.read(cachedGroupsProvider.future);
        if (!mounted) return;
        setState(() => _households = after);
        if (hubContext.mounted) unawaited(_switchGroup(group.id));
      } catch (_) {
        if (mounted) await _loadData();
      }
    }

    await showAppBottomSheet<void>(
      context: hubContext,
      title: AppLocalizations.of(hubContext)!.hubHouseholdsSheetTitle,
      body: Builder(
        builder: (ctx) {
          sheetContext = ctx;
          final l10n = AppLocalizations.of(ctx)!;
          final displayGroups = groups.isNotEmpty
              ? groups
              : (_data != null ? <Group>[_data!] : const <Group>[]);

          Widget actionTile({
            required String iconName,
            required String label,
            required VoidCallback onTap,
          }) {
            return AppTap(
              label: label,
              onTap: onTap,
              ink: true,
              child: Container(
                constraints:
                    const BoxConstraints(minHeight: MitlistSpacing.space11),
                padding: const EdgeInsets.symmetric(
                  vertical: MitlistSpacing.sm,
                ),
                child: Row(
                  children: [
                    AppIcon(name: iconName, size: 22, color: iconColor),
                    const SizedBox(width: MitlistSpacing.md),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: rowStyle?.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (displayGroups.isNotEmpty) ...[
                for (final h in displayGroups)
                  Builder(builder: (context) {
                    final cs = Theme.of(context).colorScheme;
                    final accent = ListTileAccent.fromSeed(
                        h.id, Theme.of(context).brightness);
                    final isActive = h.id == _resolvedGroupId;
                    final initial = firstLetter(h.name);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: MitlistSpacing.xs),
                      child: Material(
                        color: isActive
                            ? cs.surfaceContainerHighest
                            : Colors.transparent,
                        borderRadius:
                            BorderRadius.circular(MitlistTheme.radiusMd),
                        child: AppTap(
                          ink: true,
                          label: [
                            l10n.hubSwitchToHousehold(h.name),
                            if (h.memberCount != null)
                              l10n.commonMember(h.memberCount!),
                          ].join(', '),
                          selected: isActive,
                          onTap: groups.length >= 2
                              ? () {
                                  Navigator.of(sheetContext).pop();
                                  if (isActive) return;
                                  MomentDirector.of(context).touch();
                                  _switchGroup(h.id);
                                }
                              : null,
                          inkRadius:
                              BorderRadius.circular(MitlistTheme.radiusMd),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: MitlistSpacing.sm,
                              horizontal: MitlistSpacing.sm,
                            ),
                            // Its name and size are in the label.
                            child: ExcludeSemantics(
                              child: Row(
                                children: [
                                  // Household initial chip, colour-seeded from
                                  // the id so each household reads distinctly.
                                  Container(
                                    width: 40,
                                    height: 40,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: accent.tileBackground,
                                      borderRadius: BorderRadius.circular(
                                          MitlistTheme.radiusSm),
                                      border: Border.all(color: accent.stripe),
                                    ),
                                    child: Text(
                                      initial,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            color: accent.titleColor,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: MitlistSpacing.md),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          h.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: rowStyle?.copyWith(
                                            fontWeight: isActive
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        if (h.memberCount != null)
                                          Text(
                                            l10n.commonMember(h.memberCount!),
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (isActive)
                                    AppIcon(
                                      name: 'check',
                                      size: 18,
                                      color:
                                          MitlistTones.of(context).primaryText,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                Divider(
                  height: MitlistSpacing.md,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ],
              actionTile(
                iconName: 'addHomeOutline',
                label: l10n.hubCreateHousehold,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  WidgetsBinding.instance.addPostFrameCallback((_) async {
                    if (!hubContext.mounted) return;
                    final created = await CreateHouseholdSheet.show(hubContext);
                    await onCreateResult(created);
                  });
                },
              ),
              actionTile(
                iconName: 'keyOutline',
                label: l10n.hubJoinHousehold,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  WidgetsBinding.instance.addPostFrameCallback((_) async {
                    if (!hubContext.mounted) return;
                    final joined = await JoinHouseholdSheet.show(hubContext);
                    await onJoinResult(joined);
                  });
                },
              ),
              actionTile(
                iconName: 'userPlus',
                label: l10n.hubInviteToHousehold,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  WidgetsBinding.instance.addPostFrameCallback((_) async {
                    if (!hubContext.mounted) return;
                    await InviteHouseholdSheet.show(
                      hubContext,
                      groupId: _resolvedGroupId!,
                    );
                  });
                },
              ),
              actionTile(
                iconName: 'cog6ToothOutline',
                label: l10n.hubHouseholdSettings,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  WidgetsBinding.instance.addPostFrameCallback((_) async {
                    if (!hubContext.mounted) return;
                    await GroupSettingsSheet.show(
                      hubContext,
                      groupId: _resolvedGroupId!,
                    );
                  });
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAppBarTitle(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = _data?.name ?? l10n.hubAppBarTitle;
    final titleTextStyle = Theme.of(context).appBarTheme.titleTextStyle ??
        Theme.of(context).textTheme.titleLarge;

    return Align(
      alignment: Alignment.centerLeft,
      child: AppTap(
        ink: true,
        label: l10n.hubHouseholdsCurrent(name),
        onTap: () => _openHouseholdSwitcher(context),
        inkRadius: BorderRadius.zero,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ExcludeSemantics(
                  child: FittingTitle(
                    name,
                    style: titleTextStyle,
                    onHeight: (height) {
                      final needed = height + 2 * MitlistSpacing.sm;
                      if (!mounted ||
                          (needed - (_titleBarHeight ?? 0)).abs() < 0.5) {
                        return;
                      }
                      setState(() => _titleBarHeight = needed);
                    },
                  ),
                ),
              ),
              const SizedBox(width: MitlistSpacing.xs),
              AppIcon(
                name: 'chevronDown',
                size: 24,
                color: titleTextStyle?.color ??
                    Theme.of(context).colorScheme.onSurface,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Other screens switch household by writing the provider and coming
    // here: the account page, the households list, a notification tap. This
    // screen lives in the shell's IndexedStack, so nothing rebuilds it for
    // that; it has to follow the provider itself or it keeps showing the
    // house it loaded first. Its own switcher goes through _switchGroup and
    // writes the same id, which this ignores as already current.
    ref.listen<String?>(currentGroupIdProvider, (previous, next) {
      if (next == null || next == previous) return;
      if (widget.groupId != null && widget.groupId!.isNotEmpty) return;
      if (_resolvedGroupId == null || next == _resolvedGroupId) return;
      unawaited(_switchGroup(next));
    });

    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      // Quick add offers what the quick start already asks for; a household
      // with nothing in it gets the one button there instead of two.
      floatingActionButton: _isLoading ||
              _error != null ||
              _resolvedGroupId == null ||
              ref.watch(householdInUseProvider(_resolvedGroupId!)) != true
          ? null
          : AppButton(
              size: AppButtonSize.lg,
              onPressed: () {
                final groupId = _resolvedGroupId;
                if (groupId == null) return;
                showQuickAddSheet(context, ref, groupId: groupId, me: _me);
              },
              icon: const AppIcon(name: 'plus'),
              text: l10n.hubQuickAdd,
              tooltip: l10n.hubQuickAdd,
            ),
      // The feed re-inks a merged guest's lines once (plan 072).
      body: ReInkHost(
        groupId: _resolvedGroupId,
        feature: RippleFeature.home,
        ready: !_isLoading,
        child: DismissKeyboardOnTap(child: _buildBody(l10n)),
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    return LayoutBuilder(
      builder: (context, constraints) => _buildPage(
        l10n,
        pinInBar: hubBarHoldsPinwall(
          context,
          _data?.name ?? l10n.hubAppBarTitle,
          Theme.of(context).appBarTheme.titleTextStyle ??
              Theme.of(context).textTheme.titleLarge,
          width: constraints.maxWidth,
        ),
      ),
    );
  }

  Widget _buildPage(AppLocalizations l10n, {required bool pinInBar}) {
    return _isLoading
        ? const HubSkeleton()
        : _error != null && _resolvedGroupId == null
            ? ScreenErrorShown(
                child: LoadErrorState(
                  title: l10n.hubLoadErrorTitle,
                  onRetry: () {
                    setState(() {
                      _isLoading = true;
                      _error = null;
                    });
                    _resolveAndLoad();
                  },
                ),
              )
            // No household: _resolveAndLoad already sent us to the board
            // setup flow; keep the skeleton up while the redirect lands.
            : _resolvedGroupId == null
                ? const HubSkeleton()
                : _error != null
                    ? ScreenErrorShown(
                        child: LoadErrorState(
                          title: l10n.hubLoadErrorTitle,
                          onRetry: _loadData,
                        ),
                      )
                    : AppRefresh(
                        onRefresh: _onRefresh,
                        child: CustomScrollView(
                          physics: AlwaysScrollableScrollPhysics(),
                          // The pinwall composer's return key inserts a
                          // newline, so iOS shows no "Done" and there is no
                          // hardware back to close the keyboard: dragging
                          // the hub is one of the two ways out (the other
                          // is a tap on empty space, see the body wrapper).
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [
                            SliverAppBar(
                              pinned: true,
                              elevation: 0,
                              backgroundColor:
                                  Theme.of(context).colorScheme.surface,
                              leading: null,
                              // A long name wraps (FittingTitle); the bar
                              // grows with it instead of cutting it.
                              toolbarHeight: math.max(
                                  kToolbarHeight, _titleBarHeight ?? 0),
                              title: _buildAppBarTitle(context),
                              actions: [
                                IconButton(
                                  key: _calendarButtonKey,
                                  tooltip: l10n.hubCalendarTooltip,
                                  icon: const AppIcon(name: 'calendarDays'),
                                  onPressed: () =>
                                      context.pushNamed('calendar'),
                                ),
                                // The way to the board whatever is on it:
                                // Home's notes only show once there is one.
                                // A name that needs the room keeps it, and
                                // the way in moves to the pinwall section.
                                if (pinInBar)
                                  IconButton(
                                    key: const ValueKey('hub-pinwall-button'),
                                    tooltip: l10n.pinwallBoardLabel,
                                    icon: const AppIcon(name: 'pushPinOutline'),
                                    onPressed: () {
                                      MomentDirector.of(context).touch();
                                      context.pushNamed('pinwallBoard');
                                    },
                                  ),
                                ...shellTrailingActions(context),
                                const SizedBox(width: MitlistSpacing.xs),
                              ],
                            ),
                            SliverPadding(
                              padding: const EdgeInsets.all(MitlistSpacing.md),
                              sliver: SliverList(
                                delegate: SliverChildListDelegate([
                                  // Someone said the reader moved out
                                  // (D-82): their answer comes first.
                                  MovedOutAskLine(groupId: _resolvedGroupId!),
                                  // A housemate's "That was me" (D-83).
                                  MemberClaimLine(groupId: _resolvedGroupId!),
                                  NeedsYouSection(
                                    groupId: _resolvedGroupId!,
                                    me: _me,
                                  ),
                                  // A guest in a shared household: one quiet
                                  // line to save the account (D-79).
                                  if (ref.watch(canSaveAccountProvider))
                                    SaveAccountLine(
                                      groupId: _resolvedGroupId!,
                                      inList: false,
                                      padding: const EdgeInsets.only(
                                          bottom: MitlistSpacing.md),
                                    ),
                                  PinwallSection(
                                    groupId: _resolvedGroupId!,
                                    me: _me,
                                    wayIn: !pinInBar,
                                  ),
                                  // An empty feed is one more section saying
                                  // "nothing yet"; it arrives with the first
                                  // thing that happens.
                                  if (_snapshot!.activities.isNotEmpty ||
                                      _snapshot!.activityError) ...[
                                    const SizedBox(height: MitlistSpacing.lg),
                                    ActivityWall(
                                      activities: _snapshot!.activities,
                                      activityError: _snapshot!.activityError,
                                      currentUserId: _me?.id,
                                      onSeeAll: () => context.pushNamed(
                                        'activityFeed',
                                        queryParameters: {
                                          'group': _resolvedGroupId!,
                                        },
                                        extra: _me?.id,
                                      ),
                                      // Already fetched for the notes'
                                      // authors.
                                      roster: [
                                        for (final m in ref
                                                .watch(boardMembersProvider(
                                                    _resolvedGroupId!))
                                                .valueOrNull ??
                                            const <GroupMemberProfile>[])
                                          m.userId,
                                      ],
                                      letters: badgeLetters({
                                        for (final m in ref
                                                .watch(boardMembersProvider(
                                                    _resolvedGroupId!))
                                                .valueOrNull ??
                                            const <GroupMemberProfile>[])
                                          m.userId: m.displayName,
                                      }),
                                      former: {
                                        for (final m in ref
                                                .watch(boardMembersProvider(
                                                    _resolvedGroupId!))
                                                .valueOrNull ??
                                            const <GroupMemberProfile>[])
                                          if (!m.isActive) m.userId,
                                      },
                                    ),
                                  ],
                                  // Clear the Quick add FAB so it never sits
                                  // on the last activity row.
                                  SizedBox(
                                    height:
                                        MitlistSpacing.fabClearanceOf(context),
                                  ),
                                ]),
                              ),
                            ),
                          ],
                        ),
                      );
  }
}

/// Whether Home's top bar can hold the pinwall button beside the household's
/// [name] on a page [width] wide: every word of it must still fit a line of the title at
/// [FittingTitle]'s smallest size, or the name would be cut inside a word
/// (a long German compound on a 360 dp phone). The bar is the screen less
/// what is not the title: its spacing on both sides, the chevron and its
/// gap, four buttons (calendar, pinwall, notifications, account) and the
/// end gap.
bool hubBarHoldsPinwall(
  BuildContext context,
  String name,
  TextStyle? style, {
  required double width,
}) {
  const chrome = 2 * NavigationToolbar.kMiddleSpacing +
      MitlistSpacing.xs +
      24 +
      4 * kMinInteractiveDimension +
      MitlistSpacing.xs;
  final room = width - chrome;
  final base = DefaultTextStyle.of(context).style.merge(style);
  final size =
      (base.fontSize ?? 22) * const FittingTitle('', style: null).minWordScale;
  // An app bar draws its title at no more than 1.34 times the text size.
  final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.34);
  final direction = Directionality.of(context);
  for (final word in name.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    final painter = TextPainter(
      text: TextSpan(text: word, style: base.copyWith(fontSize: size)),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final fits = painter.width <= room;
    painter.dispose();
    if (!fits) return false;
  }
  return true;
}
