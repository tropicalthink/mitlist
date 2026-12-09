import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../models/pinwall_models.dart';
import '../../providers/pinwall_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../repositories/pinwall_repository.dart';
import '../../screens/pinwall/pinwall_board_screen.dart';
import '../../sheets/pinwall_note_editor_sheet.dart';
import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/haptics.dart';
import '../app_button.dart';
import '../pinwall/pinwall_note_card.dart';

/// Column count and card width for the hub pinwall at [availableWidth].
///
/// The cards are sized so a whole number of columns exactly fills the row. A
/// fixed card width cannot do that: as soon as the viewport is narrower than
/// two cards plus spacing — which happens on ordinary phones once the system
/// display-size setting is raised — the wrap breaks to a single card per row
/// and leaves the rest of the row empty.
@visibleForTesting
({int columns, double cardWidth}) pinwallHubLayout(double availableWidth) {
  const spacing = MitlistSpacing.md;
  // Two per row on phones. Wider surfaces (tablets, landscape) take more
  // columns so notes keep a readable size instead of stretching.
  final columns = (availableWidth / 200).floor().clamp(2, 4);
  return (
    columns: columns,
    cardWidth: (availableWidth - spacing * (columns - 1)) / columns,
  );
}

class PinwallSection extends ConsumerStatefulWidget {
  const PinwallSection({super.key, required this.groupId, required this.me});

  final String groupId;
  final User? me;

  @override
  ConsumerState<PinwallSection> createState() => _PinwallSectionState();
}

class _PinwallSectionState extends ConsumerState<PinwallSection> {
  PinwallRepository? _repo;

  @override
  void initState() {
    super.initState();
    // Open the realtime stream for the household so pins from flatmates land
    // live on the hub wall (and, by extension, the full-screen board).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The roster names the notes' authors. A failed fetch (offline with
      // nothing saved yet) would otherwise stick for the whole session;
      // coming back to Home asks again.
      final roster = boardMembersProvider(widget.groupId);
      if (ref.read(roster).hasError) ref.invalidate(roster);
      final repo = await ref.read(pinwallRepositoryProvider.future);
      if (!mounted) return;
      _repo = repo;
      repo.attachSse(ref.read(sseServiceProvider), widget.groupId);
    });
  }

  @override
  void didUpdateWidget(covariant PinwallSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The hub keeps this widget across a household switch, so the realtime
    // stream has to move with it or the wall keeps listening to the old house.
    if (oldWidget.groupId != widget.groupId) {
      final repo = _repo;
      if (repo != null) {
        repo.detachSse();
        repo.attachSse(ref.read(sseServiceProvider), widget.groupId);
      }
    }
  }

  @override
  void dispose() {
    _repo?.detachSse();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final boardBg =
        dark ? MitlistColors.pinwallBoardDark : MitlistColors.pinwallBoard;
    final boardBorder = dark
        ? MitlistColors.pinwallBoardBorderDark
        : MitlistColors.pinwallBoardBorder;
    final boardShadow =
        MitlistColors.neutral950.withValues(alpha: dark ? 0.38 : 0.16);

    // Home previews the newest notes; the board holds them all. Notes are
    // pinned from Quick add or the board, so Home carries no composer.
    final posts = ref.watch(pinwallPostsByGroupProvider(widget.groupId));
    final hasPosts = posts.valueOrNull?.isNotEmpty ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child:
                    Text(l10n.pinwallBoardLabel, style: textTheme.titleMedium),
              ),
              AppButton(
                text:
                    hasPosts ? l10n.pinwallAllNotes : l10n.pinwallOpenBoardBtn,
                semanticLabel: l10n.pinwallOpenBoard,
                variant: AppButtonVariant.ghost,
                size: AppButtonSize.sm,
                onPressed: () {
                  Haptics.light();
                  PinwallBoardScreen.show(
                    context,
                    groupId: widget.groupId,
                    me: widget.me,
                    // Still loading (or failed): open on an empty board; it
                    // follows the same provider and fills in when the posts
                    // arrive.
                    posts: posts.valueOrNull ?? const [],
                  );
                },
              ),
            ],
          ),
        ),
        Hero(
          tag: 'pinwall_board_${widget.groupId}',
          flightShuttleBuilder: (ctx, anim, dir, fromCtx, toCtx) {
            return AnimatedBuilder(
              animation: anim,
              builder: (_, __) => Container(
                decoration: BoxDecoration(
                  color: boardBg,
                  borderRadius: BorderRadius.circular(
                    MitlistTheme.radiusLg * (1 - anim.value),
                  ),
                  border: Border.all(color: boardBorder, width: 2),
                ),
              ),
            );
          },
          child: Container(
            padding: const EdgeInsets.all(MitlistSpacing.sm),
            decoration: BoxDecoration(
              color: boardBg,
              borderRadius: BorderRadius.circular(MitlistTheme.radiusLg),
              border: Border.all(color: boardBorder, width: 2),
              boxShadow: [
                BoxShadow(
                  color: boardShadow,
                  blurRadius: 10,
                  offset: const Offset(4, 5),
                ),
              ],
            ),
            child: RepaintBoundary(
              child: _PinwallPostsList(
                groupId: widget.groupId,
                me: widget.me,
                boardBorder: boardBorder,
                dark: dark,
                textTheme: textTheme,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// How many notes Home shows before the rest is left to the board.
@visibleForTesting
const int kPinwallHubMaxNotes = 2;

/// The [limit] most recently created posts, newest first. The cache is
/// normally already newest-first (server order plus offline creates at the
/// front), but the hub should not depend on that.
@visibleForTesting
List<PinwallPost> latestPinwallPosts(List<PinwallPost> rows, int limit) {
  final sorted = List<PinwallPost>.of(rows)
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return sorted.take(limit).toList();
}

class _PinwallPostsList extends ConsumerWidget {
  const _PinwallPostsList({
    required this.groupId,
    required this.me,
    required this.boardBorder,
    required this.dark,
    required this.textTheme,
  });

  final String groupId;
  final User? me;
  final Color boardBorder;
  final bool dark;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final posts = ref.watch(pinwallPostsByGroupProvider(groupId));

    return posts.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => Container(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        decoration: BoxDecoration(
          color: dark
              ? MitlistColors.pinwallNoteErrorDark
              : MitlistColors.noteYellow,
          borderRadius: BorderRadius.circular(MitlistTheme.radiusLg),
          border: Border.all(color: boardBorder, width: 1.5),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded,
                color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(
              child: Text(
                l10n.pinwallCouldNotLoad,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall,
              ),
            ),
            AppButton(
              text: l10n.commonRetry,
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              onPressed: () =>
                  ref.invalidate(pinwallPostsByGroupProvider(groupId)),
            ),
          ],
        ),
      ),
      data: (rows) {
        if (rows.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.md),
            child: Text(
              l10n.pinwallHubEmptyIntro,
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(
                color: dark
                    ? MitlistColors.pinwallNoteTextDark
                    : MitlistColors.pinwallNoteTextLight,
              ),
            ),
          );
        }
        // Home is a preview, not the whole board: the newest two notes, so
        // a busy household doesn't push the rest of Home off the bottom. The
        // full set lives on the board ("All notes").
        final show = latestPinwallPosts(rows, kPinwallHubMaxNotes);
        return LayoutBuilder(
          builder: (context, constraints) {
            final layout = pinwallHubLayout(constraints.maxWidth);

            return Wrap(
              spacing: MitlistSpacing.md,
              runSpacing: MitlistSpacing.lg,
              children: [
                for (var i = 0; i < show.length; i++)
                  PinwallNoteCard(
                    variant: PinwallNoteCardVariant.hub,
                    index: i,
                    groupId: groupId,
                    me: me,
                    post: show[i],
                    width: layout.cardWidth,
                    onOpenLinkedEntity: (ctx) =>
                        _navigateToLinkedEntity(ctx, show[i]),
                    onEdit: () => showPinwallNoteEditorSheet(
                      context,
                      groupId: groupId,
                      post: show[i],
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

void _navigateToLinkedEntity(BuildContext context, PinwallPost post) {
  final type = post.linkedEntityType;
  final id = post.linkedEntityId;
  if (type == null) return;
  switch (type) {
    case 'list':
      if (id != null && id.isNotEmpty) {
        context.go('/lists/$id');
      } else {
        context.go('/lists');
      }
    case 'chore':
      // Chores live in a shell tab branch; go() switches to the tab.
      context.go('/chores');
    case 'expense':
      // Money lives in a shell tab branch; go() switches to the tab.
      context.go('/money');
  }
}
