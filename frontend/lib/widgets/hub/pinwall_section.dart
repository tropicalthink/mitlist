import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../models/group_models.dart';
import '../../models/pinwall_models.dart';
import '../../providers/pinwall_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../repositories/pinwall_repository.dart';
import '../../screens/pinwall/pinwall_board_screen.dart';
import '../../sheets/pinwall_note_editor_sheet.dart';
import '../../theme/spacing.dart';
import '../../moments/ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/ink_arrival.dart';
import '../../moments/pieces/settle_move.dart';
import '../../theme/animations.dart';
import '../app_button.dart';
import '../app_icon.dart';
import '../app_tap.dart';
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
  const PinwallSection({
    super.key,
    required this.groupId,
    required this.me,
    this.wayIn = false,
  });

  final String groupId;
  final User? me;

  /// Home's top bar has no room for its pinwall button (a long household
  /// name): with no notes yet, the section is one quiet row to the board.
  final bool wayIn;

  @override
  ConsumerState<PinwallSection> createState() => _PinwallSectionState();
}

class _PinwallSectionState extends ConsumerState<PinwallSection> {
  PinwallRepository? _repo;

  /// The notes seen so far; null until the first list (what was already
  /// there is not news).
  Set<String>? _seen;

  /// Notes pinned on this phone while Home shows: each drops onto the wall
  /// with its words, if the director gave any (plan 072).
  final Map<String, String?> _pinned = {};

  /// A note pinned on this phone just now (Quick add): it lands here, unless
  /// a board is open over Home, where it lands instead.
  void _notice(List<PinwallPost> rows) {
    final ids = {for (final p in rows) p.id};
    final seen = _seen;
    _seen = ids;
    if (seen == null) return;
    final meId = widget.me?.id;
    if (meId == null || ref.read(pinwallBoardsOpenProvider).any) return;
    for (final p in rows) {
      if (seen.contains(p.id) ||
          p.userId != meId ||
          !p.id.startsWith('local-')) {
        continue;
      }
      final play = MomentDirector.of(context).play(
        NotePinned(p.id),
        reduceMotion: !MitlistAnimations.enabled(context),
      );
      _pinned[p.id] =
          play.words ? AppLocalizations.of(context)!.momentPinned : null;
    }
  }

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
      // Another household's notes are not news.
      _seen = null;
      _pinned.clear();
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

  void _openBoard() {
    MomentDirector.of(context).touch();
    PinwallBoardScreen.show(
      context,
      groupId: widget.groupId,
      me: widget.me,
      // Still loading (or failed): open on an empty board; it follows the
      // same provider and fills in when the posts arrive.
      posts:
          ref.read(pinwallPostsByGroupProvider(widget.groupId)).valueOrNull ??
              const [],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    // Home previews the newest notes; the board holds them all. Notes are
    // pinned from Quick add or the board, so Home carries no composer.
    final posts = ref.watch(pinwallPostsByGroupProvider(widget.groupId));
    ref.listen<AsyncValue<List<PinwallPost>>>(
      pinwallPostsByGroupProvider(widget.groupId),
      (_, next) => next.whenData(_notice),
    );
    if (_seen == null) {
      if (posts.valueOrNull case final rows?) {
        _seen = {for (final p in rows) p.id};
      }
    }

    // Home shows the pinwall once there is a note on it. Before that an
    // empty box would only say where notes go; the first one is pinned from
    // Quick add, and the section arrives with it.
    if (!posts.hasError && (posts.valueOrNull?.isEmpty ?? true)) {
      return widget.wayIn
          ? _WayIn(onOpen: _openBoard)
          : const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(l10n.pinwallBoardLabel,
                      style: textTheme.titleMedium),
                ),
              ),
              // Flexible shares the row with the title, so the button is
              // pushed to the end rather than left mid-row.
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  // Its word ends on the section's edge, as in the feed.
                  child: Transform.translate(
                    offset: const Offset(MitlistSpacing.space3, 0),
                    child: AppButton(
                      text: l10n.pinwallAllNotes,
                      semanticLabel: l10n.pinwallOpenBoard,
                      variant: AppButtonVariant.ghost,
                      size: AppButtonSize.sm,
                      onPressed: _openBoard,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        RepaintBoundary(
          child: _PinwallPostsList(
            groupId: widget.groupId,
            me: widget.me,
            dark: dark,
            textTheme: textTheme,
            pinned: _pinned,
          ),
        ),
      ],
    );
  }
}

/// The pinwall's name as one quiet row to the board, for a Home whose top
/// bar gave its pinwall button's room to the household's name.
class _WayIn extends StatelessWidget {
  const _WayIn({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: AppTap(
        label: l10n.pinwallOpenBoard,
        key: const ValueKey('hub-pinwall-row'),
        onTap: onOpen,
        ink: true,
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(minHeight: kMinInteractiveDimension),
          child: Row(
            children: [
              AppIcon(name: 'pushPinOutline', color: muted),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: Text(
                  l10n.pinwallBoardLabel,
                  style: theme.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              AppIcon(name: 'chevronRight', color: muted),
            ],
          ),
        ),
      ),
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

class _PinwallPostsList extends ConsumerStatefulWidget {
  const _PinwallPostsList({
    required this.groupId,
    required this.me,
    required this.dark,
    required this.textTheme,
    required this.pinned,
  });

  final String groupId;
  final User? me;
  final bool dark;
  final TextTheme textTheme;

  /// Notes pinned on this phone while Home shows, with their words.
  final Map<String, String?> pinned;

  @override
  ConsumerState<_PinwallPostsList> createState() => _PinwallPostsListState();
}

class _PinwallPostsListState extends ConsumerState<_PinwallPostsList> {
  String get groupId => widget.groupId;
  User? get me => widget.me;
  TextTheme get textTheme => widget.textTheme;

  Widget _landing(PinwallPost post, Widget card) {
    final pinned = widget.pinned;
    if (!pinned.containsKey(post.id)) return card;
    final words = pinned[post.id];
    final theme = Theme.of(context);
    final meId = me?.id ?? post.userId;
    final roster = [
      for (final m in ref.read(boardMembersProvider(groupId)).valueOrNull ??
          const <GroupMemberProfile>[])
        m.userId,
    ];
    Widget landing = SettleMove(
      key: ValueKey('pinned-${post.id}'),
      grow: false,
      by: const Offset(0, -MitlistSpacing.lg),
      fadeIn: true,
      onSettled: () => MomentDirector.of(context).contact(),
      child: card,
    );
    if (words != null) {
      landing = InkArrival(
        name: words,
        ink: InkColor.of(
          meId,
          theme.brightness,
          roster: roster,
          surface: theme.colorScheme.surface,
        ),
        show: true,
        announcement: words,
        alignment: AlignmentDirectional.bottomEnd,
        child: landing,
      );
    }
    // Kept with its note when a newer one takes its place on Home, or it
    // would drop and say its words again.
    return KeyedSubtree(key: ValueKey('landing-${post.id}'), child: landing);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final posts = ref.watch(pinwallPostsByGroupProvider(groupId));

    return posts.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => Container(
        padding: const EdgeInsets.fromLTRB(
          MitlistSpacing.md,
          MitlistSpacing.xs,
          MitlistSpacing.xs,
          MitlistSpacing.xs,
        ),
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          children: [
            AppIcon(
              name: 'exclamationTriangle',
              size: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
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
                  _landing(
                    show[i],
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
      context.goNamed('chores', queryParameters: {
        if (id != null && id.isNotEmpty) 'item': id,
      });
    case 'expense':
      // Money lives in a shell tab branch; go() switches to the tab.
      context.go('/money');
  }
}
