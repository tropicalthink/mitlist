import 'dart:async';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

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
import '../../utils/join_names.dart';
import '../../utils/latest_request_guard.dart';
import '../../utils/notification_navigation.dart';
import '../../utils/notification_copy.dart';
import '../../providers/group_provider.dart';
import '../../theme/spacing.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/connection_trouble.dart';
import '../../widgets/spinner.dart';
import '../../widgets/app_refresh.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

/// A flattened feed row: a section header, or one row standing for one or
/// more notifications (a run of updates to the same list reads as one row).
class _FeedEntry {
  const _FeedEntry.header(this.header) : notifications = const [];
  const _FeedEntry.row(this.notifications) : header = null;
  final String? header;
  final List<NotificationModel> notifications;
}

/// Notifications that ask the reader to do something; they lead the inbox
/// while unread (plans/051).
bool _needsAction(NotificationModel n) =>
    !n.isRead && n.type == 'settlement_requested';

/// The id the server gives a notification that belongs to no household.
const _noHousehold = '00000000-0000-0000-0000-000000000000';

/// The list a list-update notification is about, or null for other kinds.
String? _listKey(NotificationModel n) {
  if (n.type != 'list_item_added' && n.type != 'list_items_added_digest') {
    return null;
  }
  final data = n.data;
  return data is Map ? data['id'] as String? : null;
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  static const int _pageLimit = 50;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _hasHousehold = true;
  bool _isMutating = false;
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
      setState(() {
        _hasHousehold = true;
        _items
          ..clear()
          ..addAll(data);
        // A full page from the server means more may follow, however many
        // of it a queued deletion hides.
        _hasMore = fetched.length == _pageLimit;
        _isLoading = false;
      });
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

  NotificationModel _asRead(NotificationModel n) => NotificationModel(
        id: n.id,
        userId: n.userId,
        groupId: n.groupId,
        type: n.type,
        title: n.title,
        body: n.body,
        data: n.data,
        isRead: true,
        readAt: DateTime.now(),
        createdAt: n.createdAt,
      );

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

  /// Inbox writes are queued (offline-first): the screen changes at once and
  /// the outbox delivers them, so a tap never fails for want of a network.
  Future<void> _markAllRead() async {
    if (_isMutating) return;
    _isMutating = true;
    final l10n = AppLocalizations.of(context)!;
    unawaited(Haptics.light());
    // Optimistic: dots clear immediately; a failed enqueue restores them.
    final before = List<NotificationModel>.from(_items);
    setState(() {
      for (var i = 0; i < _items.length; i++) {
        if (!_items[i].isRead) _items[i] = _asRead(_items[i]);
      }
    });
    try {
      final account = await ref.read(accountRepositoryProvider.future);
      await account.markAllNotificationsRead();
      ref.invalidate(unreadNotificationCountProvider);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(before);
        _error = l10n.notificationsFailedMarkAllRead;
      });
    } finally {
      _isMutating = false;
    }
  }

  Future<void> _markRead(NotificationModel n) async {
    if (n.isRead) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final account = await ref.read(accountRepositoryProvider.future);
      await account.markNotificationRead(n.id);
      if (!mounted) return;
      setState(() {
        final idx = _items.indexWhere((x) => x.id == n.id);
        if (idx >= 0) _items[idx] = _asRead(n);
      });
      ref.invalidate(unreadNotificationCountProvider);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = l10n.notificationsFailedMarkRead);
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
    unawaited(_markRead(n));

    if (n.data == null) return;
    final payload = _parsePayload(n.data);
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

  Map<String, dynamic>? _parsePayload(dynamic data) {
    if (data is Map<String, dynamic>) return Map<String, dynamic>.from(data);
    if (data is String) {
      try {
        return jsonDecode(data) as Map<String, dynamic>;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  String _sectionFor(DateTime t, AppLocalizations l10n) {
    t = t.toLocal();
    final diff = daysBetween(t, DateTime.now());
    if (diff <= 0) return l10n.notificationsSectionToday;
    if (diff == 1) return l10n.notificationsSectionYesterday;
    return l10n.notificationsSectionEarlier;
  }

  String _relativeTime(DateTime t, AppLocalizations l10n) {
    t = t.toLocal();
    final now = DateTime.now();
    final diff = now.difference(t);
    // Past a day, calendar days, as the Yesterday / Earlier headings count.
    final days = daysBetween(t, now);
    if (diff.inMinutes < 1) return l10n.notificationsTimeNow;
    if (diff.inHours < 1) return l10n.notificationsTimeMinutes(diff.inMinutes);
    if (diff.inDays < 1 || days < 1) {
      return l10n.notificationsTimeHours(diff.inHours);
    }
    if (days < 7) return l10n.notificationsTimeDays(days);
    return DateFormat.MMMd(l10n.localeName).format(t);
  }

  /// Unread notifications that need an answer first, under "Needs you";
  /// then the rest by day, with back-to-back updates to one list folded into
  /// a single row.
  List<_FeedEntry> _buildEntries(AppLocalizations l10n) {
    final entries = <_FeedEntry>[];
    // A household the person has left is no longer theirs to open: its
    // notifications leave the inbox (the server stops sending them too).
    final shown = _items.where((n) {
      final groupId = n.groupId;
      return groupId == null ||
          groupId.isEmpty ||
          groupId == _noHousehold ||
          _isYourHousehold(groupId);
    }).toList();
    final actionable = shown.where(_needsAction).toList();
    if (actionable.isNotEmpty) {
      entries.add(_FeedEntry.header(l10n.needsYouTitle));
      for (final n in actionable) {
        entries.add(_FeedEntry.row([n]));
      }
    }
    String? section;
    for (final n in shown) {
      if (_needsAction(n)) continue;
      final s = _sectionFor(n.createdAt, l10n);
      if (s != section) {
        section = s;
        entries.add(_FeedEntry.header(s));
      } else {
        final last = entries.last.notifications;
        final key = _listKey(n);
        if (key != null && last.isNotEmpty && _listKey(last.first) == key) {
          last.add(n);
          continue;
        }
      }
      entries.add(_FeedEntry.row([n]));
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final loadedUnreadCount = _items.where((n) => !n.isRead).length;
    final unreadCount =
        ref.watch(unreadNotificationCountProvider).valueOrNull ??
            loadedUnreadCount;

    return Scaffold(
      appBar: MitlistAppBar(
        showStandardActions: false,
        centerTitle: false,
        leading: IconButton(
          icon: const AppIcon(name: 'arrowLeft'),
          tooltip: l10n.commonBack,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          l10n.notificationsAppBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (unreadCount > 0)
            IconButton(
              key: const ValueKey('notifications-mark-all-read'),
              tooltip: l10n.notificationsMarkAllRead,
              onPressed: _isLoading ? null : _markAllRead,
              icon: const AppIcon(name: 'checkCircleOutline'),
            ),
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
                      (_) => const Padding(
                        padding: EdgeInsets.only(bottom: MitlistSpacing.sm),
                        child: _NotificationSkeleton(),
                      ),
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
          if (entry.header != null) {
            return Padding(
              padding: const EdgeInsets.only(
                top: MitlistSpacing.sm,
                bottom: MitlistSpacing.sm,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  entry.header!,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            );
          }
          final group = entry.notifications;
          final n = group.first;
          final text = resolveNotificationText(
            l10n: l10n,
            fallbackTitle: n.title,
            fallbackBody: n.body,
            data: n.data,
          );
          // A folded run of list updates says who added things.
          final actors = group.length < 2
              ? const <String>[]
              : {
                  for (final g in group)
                    if (g.data is Map &&
                        (g.data as Map)['actor_name'] is String)
                      (g.data as Map)['actor_name'] as String,
                }.toList();
          final body = actors.isEmpty ? text.body : joinNames(actors, l10n);
          final unread = group.any((g) => !g.isRead);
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
                  name: 'trashOutline',
                  color: Theme.of(context).colorScheme.onError,
                ),
              ),
            ),
            onDismissed: (_) => _dismiss(group),
            child: _NotificationTile(
              notification: n,
              title: text.title,
              body: body,
              count: group.length,
              unread: unread,
              timeLabel: _relativeTime(n.createdAt, l10n),
              semanticLabel: unread
                  ? l10n.notificationsUnreadLabel(text.title)
                  : text.title,
              onRemove: () => _dismiss(group),
              onTap: () {
                for (final g in group.skip(1)) {
                  unawaited(_markRead(g));
                }
                _handleNotificationTap(n);
              },
            ),
          );
        },
        childCount: entries.length,
      ),
    );
  }
}

/// The icon for a notification type. Plates are one quiet colour: a row's
/// title says what it is, and the unread mark is the only accent.
String _typeIcon(String type) => switch (type) {
      'chore_due' || 'chore_due_day_of' => 'cleaningServices',
      'list_item_added' || 'list_items_added_digest' => 'shoppingCartOutline',
      'expense_created' ||
      'recurring_expense_created' ||
      'recurring_expense_paused' =>
        'banknotes',
      'settlement_requested' ||
      'settlement_confirmed' ||
      'settlement_declined' =>
        'receiptPercent',
      'meal_plan_changed' => 'restaurantOutline',
      'weekly_digest' => 'chartBar',
      'pinwall_reminder' => 'pushPinOutline',
      'list_reminder' => 'bellOutline',
      _ => 'bellOutline',
    };

/// One compact inbox row: type plate, title and time on the first line, one
/// line of detail under it, a hairline between rows.
class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.notification,
    required this.title,
    required this.body,
    required this.count,
    required this.unread,
    required this.timeLabel,
    required this.semanticLabel,
    required this.onRemove,
    required this.onTap,
  });

  final NotificationModel notification;
  final String title;
  final String body;

  /// How many notifications the row stands for.
  final int count;
  final bool unread;
  final String timeLabel;
  final String semanticLabel;

  /// What the swipe does, for a screen reader and the Delete key.
  final VoidCallback onRemove;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AppTap(
      label: [
        semanticLabel,
        if (count > 1) '$count',
        if (body.isNotEmpty) body,
        timeLabel,
      ].join(', '),
      onTap: onTap,
      onRemove: onRemove,
      ink: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              color: colorScheme.surfaceContainerHigh,
              alignment: Alignment.center,
              child: AppIcon(
                name: _typeIcon(n.type),
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm + MitlistSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight:
                                unread ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (count > 1) ...[
                        const SizedBox(width: MitlistSpacing.xs),
                        Text(
                          '$count',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(width: MitlistSpacing.sm),
                      Text(
                        timeLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (unread) ...[
                        const SizedBox(width: MitlistSpacing.sm),
                        // Square, not round: the app's hard-edged vocabulary.
                        Container(
                          width: 8,
                          height: 8,
                          color: colorScheme.primary,
                        ),
                      ],
                    ],
                  ),
                  if (body.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationSkeleton extends StatelessWidget {
  const _NotificationSkeleton();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      variant: AppCardVariant.outlined,
      padding: AppCardPadding.md,
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSkeleton(width: 40, height: 40),
          SizedBox(width: MitlistSpacing.sm + MitlistSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeleton(width: 160, height: 14),
                SizedBox(height: MitlistSpacing.sm),
                AppSkeleton(width: double.infinity, height: 28),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
