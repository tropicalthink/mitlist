// Who else has the board open: the avatars and live dot in the top bar.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/group_models.dart';
import '../../providers/presence_provider.dart';
import '../../theme/animations.dart';
import '../../theme/colors.dart';
import '../../theme/member_colors.dart';
import '../../theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/member_names.dart';
import '../../utils/join_names.dart';

/// A live cluster of avatars for the household members currently viewing the
/// board, led by a dot that pulses when someone arrives or leaves.
class BoardPresenceBar extends ConsumerWidget {
  const BoardPresenceBar({
    super.key,
    required this.groupId,
    required this.meId,
    required this.dark,
  });

  final String groupId;
  final String? meId;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final present =
        ref.watch(presentMembersProvider((groupId: groupId, meId: meId)));
    if (present.isEmpty) return const SizedBox.shrink();
    final household = {
      for (final m in ref.watch(boardMembersProvider(groupId)).valueOrNull ??
          const <GroupMemberProfile>[])
        m.userId: m.displayName,
    };
    final letters = badgeLetters(household);

    const maxShown = 4;
    const size = 26.0;
    const overlap = 17.0;
    final shown = present.take(maxShown).toList();
    final extra = present.length - shown.length;
    final stackW =
        size + (shown.length - 1) * overlap + (extra > 0 ? overlap : 0);

    final bg = dark
        ? MitlistColors.neutral950.withValues(alpha: 0.72)
        : MitlistColors.pinwallBoardBorder.withValues(alpha: 0.78);

    final names = joinNames(
        present
            .map((m) => m.displayName.isEmpty ? '?' : m.displayName)
            .toList(),
        AppLocalizations.of(context)!);
    final who = Object.hashAll(present.map((m) => m.userId));

    return Semantics(
      label: AppLocalizations.of(context)!.pinwallPresenceHere(names),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(MitlistTheme.radiusFull),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _LiveDot(pulseKey: who),
            const SizedBox(width: 7),
            SizedBox(
              width: stackW,
              height: size,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < shown.length; i++)
                    Positioned(
                      left: i * overlap,
                      child: _InitialAvatar(
                        member: shown[i],
                        initials: letters[shown[i].userId] ??
                            memberInitials(shown[i].displayName),
                        roster: household.keys,
                        isMe: shown[i].userId == meId,
                        size: size,
                      ),
                    ),
                  if (extra > 0)
                    Positioned(
                      left: shown.length * overlap,
                      child: _MoreAvatar(extra: extra, size: size),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round initials avatar in the member's own colour ([MemberColors]).
class _InitialAvatar extends StatelessWidget {
  const _InitialAvatar({
    required this.member,
    required this.initials,
    required this.roster,
    required this.isMe,
    required this.size,
  });

  final GroupMemberProfile member;
  final String initials;
  final Iterable<String> roster;
  final bool isMe;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors =
        MemberColors.of(member.userId, Theme.of(context).brightness, roster);

    final avatar = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.background,
        shape: BoxShape.circle,
        border: Border.all(
          // Ring the viewer's own avatar so "you" reads at a glance.
          color: isMe
              ? MitlistColors.surfaceSoft
              : Colors.black.withValues(alpha: 0.25),
          width: isMe ? 2 : 1.5,
        ),
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: colors.foreground,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
    );

    if (member.displayName.isEmpty) return avatar;
    return Semantics(
      label: member.displayName,
      excludeSemantics: true,
      child: Tooltip(message: member.displayName, child: avatar),
    );
  }
}

/// The "+N" overflow chip when more members are present than fit the stack.
class _MoreAvatar extends StatelessWidget {
  const _MoreAvatar({required this.extra, required this.size});

  final int extra;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: MitlistColors.neutral800,
        shape: BoxShape.circle,
        border:
            Border.all(color: Colors.black.withValues(alpha: 0.25), width: 1.5),
      ),
      child: Text(
        '+$extra',
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.34,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
    );
  }
}

/// Small green dot, the board's "live" signal. Its halo pulses a few times
/// when the board opens and when who is here changes, then rests, so an open
/// board draws no frames of its own.
class _LiveDot extends StatefulWidget {
  const _LiveDot({required this.pulseKey});

  /// Changes whenever who is here changes.
  final Object pulseKey;

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  static const _pulses = 3;

  late final AnimationController _c;
  bool _pulsedOnOpen = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: MitlistAnimations.livePulse * _pulses,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pulsedOnOpen) return;
    _pulsedOnOpen = true;
    _pulse();
  }

  @override
  void didUpdateWidget(_LiveDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulseKey != widget.pulseKey) _pulse();
  }

  void _pulse() {
    if (MediaQuery.of(context).disableAnimations) return;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Online is the success colour.
    final green = Theme.of(context).colorScheme.tertiary;
    const core = 8.0;
    final dot = Container(
      width: core,
      height: core,
      decoration: BoxDecoration(color: green, shape: BoxShape.circle),
    );

    if (MediaQuery.of(context).disableAnimations) return dot;

    return RepaintBoundary(
      child: SizedBox(
        width: core + 10,
        height: core + 10,
        child: Center(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, child) {
              if (!_c.isAnimating) return child!;
              final t = Curves.easeOut.transform((_c.value * _pulses) % 1);
              return Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: (1 - t) * 0.55,
                    child: Container(
                      width: core + 10 * t,
                      height: core + 10 * t,
                      decoration:
                          BoxDecoration(color: green, shape: BoxShape.circle),
                    ),
                  ),
                  child!,
                ],
              );
            },
            child: dot,
          ),
        ),
      ),
    );
  }
}
