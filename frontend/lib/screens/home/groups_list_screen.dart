import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../theme/spacing.dart';
import '../../widgets/alert.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/load_error_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../models/group_models.dart';
import '../../providers/group_provider.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../l10n/app_localizations.dart';
import '../../sheets/create_household_sheet.dart';
import '../../sheets/join_household_sheet.dart';
import '../../widgets/spinner.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/link_row.dart';
import '../../widgets/row_group.dart';

class GroupsListScreen extends ConsumerStatefulWidget {
  const GroupsListScreen({super.key});

  @override
  ConsumerState<GroupsListScreen> createState() => _GroupsListScreenState();
}

class _GroupsListScreenState extends ConsumerState<GroupsListScreen> {
  static const int _pageLimit = 50;

  final ScrollController _scrollController = ScrollController();
  final List<Group> _groups = <Group>[];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadInitialGroups();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        !_isLoadingMore &&
        _hasMore &&
        _scrollController.position.extentAfter < 400) {
      _loadMoreGroups();
    }
  }

  Future<List<Group>> _fetchGroups({required int offset}) async {
    final groupService = await ref.read(groupServiceProviderAsync.future);
    final groups = await groupService.listGroups(
      limit: _pageLimit,
      offset: offset,
    );
    return groups;
  }

  Future<void> _loadInitialGroups() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _hasMore = true;
    });

    try {
      // The first page comes from the household cache (refreshed in the
      // background) so the list paints offline; further pages are rare
      // enough to stay on the network.
      final repo = await ref.read(groupRepositoryProvider.future);
      final groups = await repo.loadGroups(limit: _pageLimit);
      if (!mounted) return;
      setState(() {
        _groups
          ..clear()
          ..addAll(groups);
        _hasMore = groups.length == _pageLimit;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = AppLocalizations.of(context)!.groupsFailedLoad;
        _isLoading = false;
      });
    }
  }

  Future<void> _loadMoreGroups() async {
    if (_isLoadingMore || !_hasMore || _isLoading) return;

    setState(() {
      _isLoadingMore = true;
      _errorMessage = null;
    });

    try {
      final groups = await _fetchGroups(offset: _groups.length);
      if (!mounted) return;
      setState(() {
        _groups.addAll(groups);
        _hasMore = groups.length == _pageLimit;
        _isLoadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = AppLocalizations.of(context)!.groupsFailedMore;
        _isLoadingMore = false;
      });
    }
  }

  Future<void> _handleRefresh() {
    return _loadInitialGroups();
  }

  Future<void> _navigateToHub(String groupId) async {
    // Await the switch before navigating. `set` publishes the new id only
    // after persisting it, and the hub reads the provider once on entry — so
    // navigating first sends it to the *previous* household, which it then
    // writes back over this selection.
    await ref.read(currentGroupIdProvider.notifier).set(groupId);
    if (!mounted) return;
    context.goNamed('home');
  }

  Future<void> _openJoinSheet() async {
    // Joining opens the household's newest list on its own (D-79).
    await JoinHouseholdSheet.show(context);
  }

  Future<void> _openCreateSheet() async {
    final group = await CreateHouseholdSheet.show(context);
    if (group != null && mounted) {
      await _navigateToHub(group.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.myHouseholdsTitle,
      ),
      body: AppRefresh(
        onRefresh: _handleRefresh,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _groups.isEmpty) {
      return ListView.builder(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        itemCount: 4,
        itemBuilder: (_, __) => Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
          child: AppCard(
            variant: AppCardVariant.outlined,
            padding: AppCardPadding.md,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeleton(width: 160, height: 16),
                SizedBox(height: MitlistSpacing.sm),
                AppSkeleton(width: double.infinity, height: 40),
              ],
            ),
          ),
        ),
      );
    }

    if (_errorMessage != null && _groups.isEmpty) {
      return _buildError(() => _handleRefresh());
    }

    if (_groups.isEmpty) {
      return _buildEmpty();
    }

    return _buildList(_groups);
  }

  Widget _buildError(VoidCallback onRetry) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final l10n = AppLocalizations.of(context)!;
        final availableHeight = constraints.maxHeight;
        final contentHeight = availableHeight - (MitlistSpacing.md * 2);
        return ListView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(MitlistSpacing.md),
          children: [
            SizedBox(
              height: contentHeight.clamp(100.0, double.infinity),
              child: LoadErrorState(
                title: l10n.commonSomethingWentWrong,
                message: _errorMessage,
                onRetry: onRetry,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEmpty() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final l10n = AppLocalizations.of(context)!;
        return ListView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(MitlistSpacing.md),
          children: [
            SizedBox(
              height: constraints.maxHeight,
              child: Center(
                child: AppEmptyState(
                  title: l10n.groupsEmptyTitle,
                  description: l10n.groupsEmptyDesc,
                  action: AppButton(
                    text: l10n.groupsCreateHousehold,
                    onPressed: _openCreateSheet,
                  ),
                  secondaryAction: AppButton(
                    text: l10n.groupsJoinWithCode,
                    variant: AppButtonVariant.ghost,
                    color: AppButtonColor.neutral,
                    onPressed: _openJoinSheet,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildList(List<Group> groups) {
    final l10n = AppLocalizations.of(context)!;
    final sorted = [...groups]..sort((a, b) {
        final aIsPersonal = a.isPersonal == true;
        final bIsPersonal = b.isPersonal == true;
        if (aIsPersonal == bIsPersonal) return 0;
        return aIsPersonal ? -1 : 1;
      });

    return ListView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(MitlistSpacing.md),
      children: [
        RowGroup(
          children: [
            for (final group in sorted)
              LinkRow(
                icon: group.isPersonal == true ? 'userCircle' : 'home',
                label: group.name,
                value: switch (group.memberCount) {
                  final count? => l10n.commonMember(count),
                  null => null,
                },
                onTap: () => _navigateToHub(group.id),
              ),
          ],
        ),
        if (_errorMessage case final message?)
          AppAlert(type: AppAlertType.error, message: message)
        else if (_isLoadingMore)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(MitlistSpacing.md),
              child: AppSpinner.page(),
            ),
          ),
        const SizedBox(height: MitlistSpacing.lg),
        RowGroup(
          children: [
            LinkRow(
              icon: 'plus',
              label: l10n.groupsCreateHousehold,
              chevron: false,
              onTap: _openCreateSheet,
            ),
            LinkRow(
              icon: 'key',
              label: l10n.groupsJoinWithCode,
              chevron: false,
              onTap: _openJoinSheet,
            ),
          ],
        ),
      ],
    );
  }
}
