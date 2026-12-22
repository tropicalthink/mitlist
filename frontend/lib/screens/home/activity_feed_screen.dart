import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/activity_models.dart';
import '../../models/group_models.dart';
import '../../providers/activity_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../router.dart' show currentGroupIdProvider;
import '../../theme/spacing.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/hub/activity_wall.dart';
import '../../widgets/list_entrance.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/spinner.dart';

/// Lines per page of the whole feed.
const activityFeedPageSize = 30;

/// The household's whole feed, newest first, a page at a time (plans/069):
/// Home's "See all". Plain rows in one surface, the same rows as Home's.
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

  String? get _groupId => widget.groupId ?? ref.read(currentGroupIdProvider);

  @override
  void initState() {
    super.initState();
    _me = widget.currentUserId;
    if (_me == null) unawaited(_readMe());
    unawaited(_load());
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

  Future<void> _load() async {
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
      if (!mounted) return;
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

  /// Who no longer lives there: their lines keep their colour, faded.
  Set<String> _former = const {};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groupId = _groupId;
    final members = groupId == null
        ? const <GroupMemberProfile>[]
        : ref.watch(boardMembersProvider(groupId)).valueOrNull ??
            const <GroupMemberProfile>[];
    final roster = [for (final m in members) m.userId];
    _former = {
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
          : RefreshIndicator(
              onRefresh: _load,
              child: _body(context, l10n, roster),
            ),
    );
  }

  Widget _body(
      BuildContext context, AppLocalizations l10n, List<String> roster) {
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

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      itemCount: _events.length + 1,
      itemBuilder: (context, i) {
        if (i == _events.length) return _footer(context, l10n);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (i > 0) Divider(height: 1, color: colorScheme.outlineVariant),
            ListEntrance(
              index: i,
              child: ActivityRow(
                item: _events[i],
                currentUserId: _me,
                roster: roster,
                former: _former,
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
