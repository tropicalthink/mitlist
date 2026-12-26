import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/activity_models.dart';
import '../../models/group_models.dart';
import '../../providers/activity_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../router.dart' show currentGroupIdProvider;
import '../../services/sse_service.dart' show SseEvent;
import '../../theme/spacing.dart';
import '../../utils/activity_lines.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/live_events.dart';
import '../../utils/member_names.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/day_heading.dart';
import '../../widgets/hub/activity_wall.dart';
import '../../widgets/list_entrance.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/spinner.dart';
import '../../widgets/app_refresh.dart';

/// Lines per page of the whole feed.
const activityFeedPageSize = 30;

/// The household's whole feed, newest first, a page at a time (plans/069):
/// Home's "See all". The same rows as Home's, under the day they happened.
class ActivityFeedScreen extends ConsumerStatefulWidget {
  const ActivityFeedScreen({super.key, this.groupId, this.currentUserId});

  /// The household; the active one when not given.
  final String? groupId;

  /// The reader, so their own lines say "You"; read from the saved profile
  /// when not given.
  final String? currentUserId;

  @override
  ConsumerState<ActivityFeedScreen> createState() => _ActivityFeedScreenState();
}

class _ActivityFeedScreenState extends ConsumerState<ActivityFeedScreen> {
  final _events = <ActivityLogModel>[];
  String? _next;

  /// Goes up with every refresh: a page asked for before one is not added
  /// after it, or the lines between them would be missing.
  int _generation = 0;
  bool _loading = true;
  bool _failed = false;
  bool _loadingMore = false;
  bool _moreFailed = false;
  String? _me;

  StreamSubscription<SseEvent>? _liveSub;
  late final CoalescedRefresh<int> _live =
      CoalescedRefresh(_loadNews, window: const Duration(seconds: 1));

  String? get _groupId => widget.groupId ?? ref.read(currentGroupIdProvider);

  @override
  void initState() {
    super.initState();
    _me = widget.currentUserId;
    if (_me == null) unawaited(_readMe());
    unawaited(_load());
    _liveSub = ref.read(sseServiceProvider).events.listen((event) {
      if (event.groupId == _groupId && event.changesFeed) _live.schedule(0);
    });
  }

  @override
  void dispose() {
    unawaited(_liveSub?.cancel());
    _live.cancel();
    super.dispose();
  }

  /// What just happened joins the top of the feed. Not once older pages are
  /// loaded: starting over would drop what the person is reading.
  Future<void> _loadNews(int _) async {
    if (!mounted || _loading || _events.length > activityFeedPageSize) return;
    await _load(quiet: true);
  }

  Future<void> _readMe() async {
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final me = auth.cachedMe?.id;
      if (mounted && me != null) setState(() => _me = me);
    } catch (_) {
      // Lines read with names instead of "You".
    }
  }

  Future<void> _load({bool quiet = false}) async {
    final groupId = _groupId;
    if (groupId == null) {
      setState(() {
        _loading = false;
        _failed = true;
      });
      return;
    }
    try {
      final service = await ref.read(activityServiceProviderAsync.future);
      final page =
          await service.listActivityPage(groupId, limit: activityFeedPageSize);
      if (!mounted) return;
      _generation++;
      setState(() {
        _loadingMore = false;
        _events
          ..clear()
          ..addAll(page.events);
        _next = page.nextBefore;
        _loading = false;
        _failed = false;
        _moreFailed = false;
      });
    } catch (_) {
      if (!mounted || quiet) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    final groupId = _groupId;
    final before = _next;
    if (_loadingMore || before == null || groupId == null) return;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final service = await ref.read(activityServiceProviderAsync.future);
      final page = await service.listActivityPage(groupId,
          limit: activityFeedPageSize, before: before);
      if (!mounted || generation != _generation) return;
      final seen = {for (final e in _events) '${e.action}/${e.id}'};
      setState(() {
        _events.addAll(
            page.events.where((e) => !seen.contains('${e.action}/${e.id}')));
        _next = page.nextBefore;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groupId = _groupId;
    final members = groupId == null
        ? const <GroupMemberProfile>[]
        : ref.watch(boardMembersProvider(groupId)).valueOrNull ??
            const <GroupMemberProfile>[];
    final names =
        shortMemberNames({for (final m in members) m.userId: m.displayName});
    final former = {
      for (final m in members)
        if (!m.isActive) m.userId,
    };

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.hubActivityTitle,
        showStandardActions: false,
      ),
      body: _loading
          ? const Center(child: AppSpinner())
          : AppRefresh(
              onRefresh: _load,
              child: _body(context, l10n, names, former),
            ),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n,
      Map<String, String> names, Set<String> former) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    const padding = EdgeInsets.all(MitlistSpacing.md);

    if (_events.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: [
          if (_failed)
            AppAlert(type: AppAlertType.error, message: l10n.hubActivityError)
          else
            Text(
              l10n.hubActivityEmpty,
              style: textTheme.bodyMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
        ],
      );
    }

    final lines = activityLines(_events);
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      itemCount: lines.length + 1,
      itemBuilder: (context, i) {
        if (i == lines.length) return _footer(context, l10n);
        final line = lines[i];
        final newDay = i == 0 || lines[i - 1].day != line.day;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay)
              DayHeading(line.day, first: i == 0)
            else if (line.first)
              Divider(height: 1, color: colorScheme.outlineVariant),
            ListEntrance(
              index: i,
              child: ActivityRow(
                line,
                currentUserId: _me,
                names: names,
                former: former,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _footer(BuildContext context, AppLocalizations l10n) {
    if (_moreFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.md),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.activityFeedLoadMoreError,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            AppButton(
              text: l10n.commonRetry,
              variant: AppButtonVariant.outline,
              size: AppButtonSize.sm,
              onPressed: _loadMore,
            ),
          ],
        ),
      );
    }
    if (_next != null) {
      // Reaching the end asks for the next page.
      if (!_loadingMore) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_loadMore());
        });
      }
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: MitlistSpacing.md),
        child: Center(child: AppSpinner(size: AppSpinnerSize.sm)),
      );
    }
    return const SizedBox(height: MitlistSpacing.lg);
  }
}
