import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/group_models.dart';
import '../../models/notification_models.dart';
import '../../providers/account_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../router.dart' show currentGroupIdProvider;
import '../../widgets/app_toast.dart';
import '../../services/group_id_validator.dart';
import '../../services/notification_service.dart';
import '../../services/response_cache_interceptor.dart';
import '../../services/sse_service.dart';
import '../../utils/active_group_context.dart';
import '../../utils/calendar_days.dart';
import '../../utils/friendly_error.dart';
import '../../utils/haptics.dart';
import '../../utils/inbox_lines.dart';
import '../../utils/latest_request_guard.dart';
import '../../utils/notification_navigation.dart';
import '../../utils/notification_copy.dart';
import '../../providers/group_provider.dart';
import '../../theme/spacing.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/day_heading.dart';
import '../../widgets/hub/hub_skeleton.dart' show HubRowSkeleton;
import '../../l10n/app_localizations.dart';
import '../../utils/connection_trouble.dart';
import '../../utils/silent_failure.dart';
import '../../widgets/spinner.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/whole_words.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../models/finance_models.dart';
import '../../providers/finance_provider.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

/// The id the server gives a notification that belongs to no household.
const _noHousehold = '00000000-0000-0000-0000-000000000000';

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  static const int _pageLimit = 50;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _hasHousehold = true;

  /// What was unread when it came to this visit. Opening the inbox is reading
  /// it, so the bell is quiet again; the marks stay until the person leaves.
  final Set<String> _new = {};
  String? _error;
  final List<NotificationModel> _items = [];
  final ScrollController _scrollController = ScrollController();
  final LatestRequestGuard _loadGuard = LatestRequestGuard();
  final LatestRequestGuard _pageGuard = LatestRequestGuard();
  StreamSubscription<SseEvent>? _sseSub;

  /// Rows swiped away, kept off the server while their Undo is on screen.
  final Map<String, ({List<NotificationModel> rows, Timer timer})>
      _pendingDeletes = {};

  /// Read once so a swipe still pending when the screen closes is sent.
  late ProviderContainer _container;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Schedule _load after the first frame so inherited widgets (localizations)
    // are available. Calling AppLocalizations.of(context) inside initState
    // synchronously violates the inherited-widget dependency rule.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    // Leaving the inbox ends the Undo: what was swiped away goes now.
    for (final pending in _pendingDeletes.values.toList()) {
      pending.timer.cancel();
      unawaited(_sendDeletes(pending.rows));
    }
    _pendingDeletes.clear();
    _loadGuard.dispose();
    _pageGuard.dispose();
    _sseSub?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _ensureLiveUpdates(List<Group> groups) {
    if (_sseSub != null) return; // already wired
    final gid = resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    if (!isValidGroupId(gid)) return;
    final sse = ref.read(sseServiceProvider);
    sse.connect(gid!); // idempotent; no-op if already connected to this group
    _sseSub = sse.events.listen((event) {
      if (event.type == 'notification:created' || event.isResync) {
        _load(); // untrusted body: refetch our canonical feed
      }
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients ||
        _isLoadingMore ||
        !_hasMore ||
        _isLoading) {
      return;
    }
    if (_scrollController.position.extentAfter < 400) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    final request = _loadGuard.begin();
    _pageGuard.invalidate();
    final hadContent = _items.isNotEmpty;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isLoading = !hadContent;
      _isLoadingMore = false;
      _error = null;
      _hasMore = true;
    });

    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      if (groups.isEmpty) {
        setState(() {
          _hasHousehold = false;
          _items.clear();
          _isLoading = false;
        });
        return;
      }
      _ensureLiveUpdates(groups);
      final service = await ref.read(notificationServiceProviderAsync.future);
      if (!hadContent) unawaited(_paintSaved(service, request));
      // Offline this is the last page the server gave (the response cache);
      // reads and deletes still queued go back on top of it.
      final fetched =
          await service.listNotifications(limit: _pageLimit, offset: 0);
      final data = await _withPendingWrites(fetched);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      final seen = await _seenBefore(data);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      setState(() {
        _hasHousehold = true;
        _new.addAll([
          for (final n in data)
            if (!n.isRead && (seen == null || n.createdAt.isAfter(seen))) n.id,
        ]);
        _items
          ..clear()
          ..addAll(data);
        // A full page from the server means more may follow, however many
        // of it a queued deletion hides.
        _hasMore = fetched.length == _pageLimit;
        _isLoading = false;
      });
      if (data.any((n) => !n.isRead)) await _markAllRead(data.first.userId);
      ref.invalidate(unreadNotificationCountProvider);
    } catch (e) {
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      if (_items.isNotEmpty) {
        setState(() => _isLoading = false);
        // Offline, the inbox on screen is all there is; a refresh that could
        // not reach the server is not news.
        if (!isConnectionTrouble(e)) {
          AppToast.error(context, l10n.notificationsFailedLoad);
        }
      } else {
        setState(() {
          _error = l10n.notificationsFailedLoad;
          _isLoading = false;
        });
      }
    }
  }

  /// Paints the page saved from the last visit while the fresh one loads,
  /// unless the fresh one got there first.
  Future<void> _paintSaved(NotificationService service, int request) async {
    try {
      final savedPage = await ResponseCacheInterceptor.savedOnly(
        () => service.listNotifications(limit: _pageLimit, offset: 0),
      );
      final saved = await _withPendingWrites(savedPage);
      if (!mounted || !_loadGuard.isCurrent(request) || !_isLoading) return;
      if (saved.isEmpty) return;
      setState(() {
        _items
          ..clear()
          ..addAll(saved);
        _hasMore = savedPage.length == _pageLimit;
        _isLoading = false;
      });
    } catch (_) {
      // Nothing saved yet: the fresh page is all there is.
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore || _isLoading) return;
    final request = _pageGuard.begin();
    final cursor = _items.last;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isLoadingMore = true;
      _error = null;
    });

    try {
      final service = await ref.read(notificationServiceProviderAsync.future);
      final page = await service.listNotifications(
        limit: _pageLimit,
        beforeCreatedAt: cursor.createdAt,
        beforeId: cursor.id,
      );
      final data = await _withPendingWrites(page);
      if (!mounted || !_pageGuard.isCurrent(request)) return;
      setState(() {
        final existingIds = _items.map((item) => item.id).toSet();
        _items.addAll(data.where((item) => existingIds.add(item.id)));
        _hasMore = page.length == _pageLimit;
        _isLoadingMore = false;
      });
    } catch (e) {
      if (!mounted || !_pageGuard.isCurrent(request)) return;
      setState(() {
        _error = l10n.notificationsFailedLoadMore;
        _isLoadingMore = false;
      });
    }
  }

  /// [items] with reads and deletes still queued offline applied.
  Future<List<NotificationModel>> _withPendingWrites(
    List<NotificationModel> items,
  ) async {
    try {
      final account = await ref.read(accountRepositoryProvider.future);
      return await account.withPendingNotificationWrites(items);
    } catch (_) {
      return items;
    }
  }

  static String _seenPref(String userId) => 'inbox_seen_at:$userId';

  /// When the person last opened the inbox: a page saved before that still
  /// calls everything on it unread.
  Future<DateTime?> _seenBefore(List<NotificationModel> page) async {
    if (page.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    return DateTime.tryParse(
        prefs.getString(_seenPref(page.first.userId)) ?? '');
  }

  /// Queued (offline-first): the outbox delivers it.
  Future<void> _markAllRead(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _seenPref(userId), DateTime.now().toUtc().toIso8601String());
      final account = await _container.read(accountRepositoryProvider.future);
      await account.markAllNotificationsRead();
    } catch (e, st) {
      // They count as unread until the next visit.
      reportSilentFailure(e, st);
    }
  }

  /// A swipe takes the row away at once and says so with Undo; the delete
  /// goes to the server when the Undo is gone (or the inbox closes).
  void _dismiss(List<NotificationModel> rows) {
    final l10n = AppLocalizations.of(context)!;
    final removed = <(int, NotificationModel)>[];
    setState(() {
      for (final n in rows) {
        final i = _items.indexWhere((x) => x.id == n.id);
        if (i >= 0) removed.add((i, _items.removeAt(i)));
      }
    });
    if (removed.isEmpty) return;
    final key = rows.first.id;
    final timer = Timer(AppToast.undoDuration, () {
      _pendingDeletes.remove(key);
      unawaited(_sendDeletes(rows));
    });
    _pendingDeletes[key] = (rows: rows, timer: timer);
    AppToast.undo(
      context,
      message: l10n.notificationsRemoved,
      onUndo: () {
        timer.cancel();
        _pendingDeletes.remove(key);
        if (!mounted) return;
        setState(() {
          for (final (i, n) in removed.reversed) {
            _items.insert(i.clamp(0, _items.length), n);
          }
        });
      },
    );
  }

  /// Queues the deletes (offline-first). A failure brings the inbox back as
  /// the server has it.
  Future<void> _sendDeletes(List<NotificationModel> rows) async {
    try {
      final account = await _container.read(accountRepositoryProvider.future);
      for (final n in rows) {
        await account.deleteNotification(n.id, wasUnread: !n.isRead);
      }
      if (rows.any((n) => !n.isRead)) {
        _container.invalidate(unreadNotificationCountProvider);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() =>
          _error = friendlyErrorMessage(e, AppLocalizations.of(context)!));
      unawaited(_load());
    }
  }

  Future<void> _handleNotificationTap(NotificationModel n) async {
    unawaited(Haptics.light());
    final payload = notificationData(n);
    if (payload == null) return;
    if (n.groupId != null && !payload.containsKey('group_id')) {
      payload['group_id'] = n.groupId;
    }

    await navigateNotificationPayload(
      GoRouter.of(context),
      payload,
      preserveInbox: true,
      // Only into a household the person lives in: not one they left, nor
      // the no-household id of their own notifications.
      switchGroup: (groupId) async {
        if (groupId == _noHousehold || !_isYourHousehold(groupId)) return;
        await ref.read(currentGroupIdProvider.notifier).set(groupId);
      },
    );
  }

  /// Whether [groupId] is one of the person's households; true while they
  /// are not known yet.
  bool _isYourHousehold(String groupId) {
    final known = ref.read(cachedGroupsProvider).valueOrNull;
    return known == null || known.any((g) => g.id == groupId);
  }

  /// How long ago, for today's; older ones stand under their day.
  String? _time(DateTime t, AppLocalizations l10n) {
    final ago = DateTime.now().difference(t);
    if (daysBetween(t.toLocal(), DateTime.now()) > 0) return null;
    if (ago.inMinutes < 1) return l10n.notificationsTimeNow;
    if (ago.inHours < 1) return l10n.notificationsTimeMinutes(ago.inMinutes);
    return l10n.notificationsTimeHours(ago.inHours);
  }

  /// The inbox from top to bottom: payments that wait for an answer first,
  /// then everything else under its day.
  List<Object> _buildEntries(AppLocalizations l10n) {
    // A household the person has left is no longer theirs to open: its
    // notifications leave the inbox (the server stops sending them too).
    final shown = _items.where((n) {
      final groupId = n.groupId;
      return groupId == null ||
          groupId.isEmpty ||
          groupId == _noHousehold ||
          _isYourHousehold(groupId);
    });
    // A payment waits until it is answered, not until it was read. One the
    // device knows nothing about waits while its news is new.
    bool asks(NotificationModel n) {
      if (n.type != 'settlement_requested') return false;
      final payment = notificationData(n)?['id'];
      final answer = ref
          .watch(cachedSettlementsByGroupProvider(n.groupId ?? ''))
          .valueOrNull
          ?.where((s) => s.id == payment)
          .firstOrNull
          ?.status;
      return answer == null
          ? _new.contains(n.id)
          : answer == SettlementStatus.pending;
    }

    final entries = <Object>[];
    final asking = shown.where(asks).toList();
    if (asking.isNotEmpty) {
      entries
        ..add(ListHeading(l10n.needsYouTitle, first: true))
        ..addAll(asking.map(InboxLine.new));
    }
    DateTime? day;
    for (final line in inboxLines(shown.where((n) => !asks(n)))) {
      final at = line.newest.createdAt.toLocal();
      if (day == null || daysBetween(day, at) != 0) {
        day = at;
        entries.add(DayHeading(at, first: entries.isEmpty));
      }
      entries.add(line);
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.notificationsAppBarTitle,
        actions: [
          // What to be told about lives one tap from what was told.
          IconButton(
            tooltip: l10n.notifPrefAppBarTitle,
            onPressed: () => context.pushNamed('notificationPreferences'),
            icon: const AppIcon(name: 'cog6Tooth'),
          ),
        ],
      ),
      body: AppRefresh(
        onRefresh: _load,
        child: CustomScrollView(
          controller: _scrollController,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(MitlistSpacing.md),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (_isLoading)
                    ...List.generate(
                      5,
                      (_) => const HubRowSkeleton(),
                    ),
                  if (_error != null) ...[
                    AppAlert(type: AppAlertType.error, message: _error!),
                    const SizedBox(height: MitlistSpacing.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AppButton(
                        variant: AppButtonVariant.outline,
                        color: AppButtonColor.neutral,
                        text: l10n.commonRetry,
                        onPressed: _load,
                      ),
                    ),
                    const SizedBox(height: MitlistSpacing.md),
                  ],
                  if (!_hasHousehold)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: MitlistSpacing.xl),
                      child: AppEmptyState(
                        title: l10n.commonNoHousehold,
                        description: l10n.notificationsNoHouseholdDesc,
                        action: AppButton(
                          text: l10n.commonGoToHouseholds,
                          onPressed: () => context.goNamed('groupsList'),
                        ),
                      ),
                    )
                  else if (_items.isEmpty && _error == null && !_isLoading)
                    AppEmptyState(
                      title: l10n.notificationsNoNotifications,
                      description: l10n.notificationsNoNotificationsDesc,
                    ),
                ]),
              ),
            ),
            if (_hasHousehold && _items.isNotEmpty && !_isLoading)
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MitlistSpacing.md,
                ),
                sliver: _buildFeed(l10n),
              ),
            if (_isLoadingMore)
              const SliverPadding(
                padding: EdgeInsets.all(MitlistSpacing.md),
                sliver: SliverToBoxAdapter(
                  child: Center(child: AppSpinner.page()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeed(AppLocalizations l10n) {
    final entries = _buildEntries(l10n);
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final entry = entries[index];
          if (entry is! InboxLine) return entry as Widget;
          final n = entry.newest;
          final text = resolveNotificationText(
            l10n: l10n,
            fallbackTitle: n.title,
            fallbackBody: n.body,
            data: entry.data,
          );
          final unread = entry.of.any((n) => _new.contains(n.id));
          return Dismissible(
            key: ValueKey(n.id),
            direction: DismissDirection.endToStart,
            background: ExcludeSemantics(
              child: Container(
                alignment: Alignment.centerRight,
                padding:
                    const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                color: Theme.of(context).colorScheme.error,
                child: AppIcon(
                  name: 'trash',
                  color: Theme.of(context).colorScheme.onError,
                ),
              ),
            ),
            onDismissed: (_) => _dismiss(entry.of),
            child: _NotificationTile(
              icon: _typeIcon(n.type),
              title: text.title,
              body: text.body,
              unread: unread,
              time: _time(n.createdAt, l10n),
              semanticLabel: unread
                  ? l10n.notificationsUnreadLabel(text.title)
                  : text.title,
              onRemove: () => _dismiss(entry.of),
              onTap: () => _handleNotificationTap(n),
            ),
          );
        },
        childCount: entries.length,
      ),
    );
  }
}

/// The icon for a notification type.
String _typeIcon(String type) => switch (type) {
      'chore_due' || 'chore_due_day_of' => 'cleaningServices',
      'list_item_added' || 'list_items_added_digest' => 'shoppingCart',
      'expense_created' ||
      'recurring_expense_created' ||
      'recurring_expense_paused' =>
        'receiptOutline',
      'settlement_requested' ||
      'settlement_confirmed' ||
      'settlement_declined' =>
        'banknotes',
      'meal_plan_changed' => 'restaurant',
      'weekly_digest' => 'chartBar',
      'pinwall_reminder' => 'pushPinOutline',
      _ => 'bell',
    };

/// One inbox row: what happened, in up to two lines, and one line of detail.
/// A round dot and heavier words mark what is new.
class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.icon,
    required this.title,
    required this.body,
    required this.unread,
    required this.time,
    required this.semanticLabel,
    required this.onRemove,
    required this.onTap,
  });

  final String icon;
  final String title;
  final String body;
  final bool unread;
  final String? time;
  final String semanticLabel;

  /// What the swipe does, for a screen reader and the Delete key.
  final VoidCallback onRemove;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return AppTap(
      label: [
        semanticLabel,
        if (body.isNotEmpty) body,
        if (time case final time?) time,
      ].join(', '),
      onTap: onTap,
      onRemove: onRemove,
      ink: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.space3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(
              name: icon,
              size: MitlistSpacing.space5,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: MitlistSpacing.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WholeWords(
                    title,
                    maxLines: InkStrikeText.linesFor(context),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: unread ? FontWeight.w600 : null,
                    ),
                  ),
                  if (body.isNotEmpty)
                    Text(
                      body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (time case final time?) ...[
              const SizedBox(width: MitlistSpacing.sm),
              Text(
                time,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            // Keeps its room, so the words of new and old rows end alike.
            Container(
              width: MitlistSpacing.sm,
              height: MitlistSpacing.sm,
              margin: const EdgeInsets.only(
                left: MitlistSpacing.sm,
                top: MitlistSpacing.space1 + 2,
              ),
              decoration: BoxDecoration(
                color: unread ? colorScheme.primary : null,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
