// Who else has the board open: the avatars and live dot in the top bar.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/group_models.dart';
import '../../providers/presence_provider.dart';
import '../../theme/colors.dart';
import '../../theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/hub_helpers.dart';

/// A live cluster of avatars for the household members currently viewing the
/// board, led by a pulsing dot to signal it updates in real time.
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

    final names = present
        .map((m) => m.displayName.isEmpty ? '?' : m.displayName)
        .join(', ');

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
            const _LiveDot(),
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

/// A round initials avatar, tinted by a stable per-user color.
class _InitialAvatar extends StatelessWidget {
  const _InitialAvatar({
    required this.member,
    required this.isMe,
    required this.size,
  });

  final GroupMemberProfile member;
  final bool isMe;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = [
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
      scheme.error,
    ];
    final color = palette[member.userId.hashCode.abs() % palette.length];
    final initials =
        member.displayName.isEmpty ? '?' : avatarInitials(member.displayName);

    final avatar = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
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
          color: Colors.white,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w700,
          height: 1.0,
          shadows: const [
            Shadow(
                color: Colors.black26, blurRadius: 1, offset: Offset(0, 0.5)),
          ],
        ),
      ),
    );

    if (member.displayName.isEmpty) return avatar;
    return Tooltip(message: member.displayName, child: avatar);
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

/// Small green dot with a soft pulsing halo — the board's "live" signal.
class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    )..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF4ADE80);
    const core = 8.0;
    final dot = Container(
      width: core,
      height: core,
      decoration: const BoxDecoration(color: green, shape: BoxShape.circle),
    );

    if (MediaQuery.of(context).disableAnimations) return dot;

    return SizedBox(
      width: core + 10,
      height: core + 10,
      child: Center(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            final t = Curves.easeOut.transform(_c.value);
            return Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: (1 - t) * 0.55,
                  child: Container(
                    width: core + 10 * t,
                    height: core + 10 * t,
                    decoration: const BoxDecoration(
                        color: green, shape: BoxShape.circle),
                  ),
                ),
                child!,
              ],
            );
          },
          child: dot,
        ),
      ),
    );
  }
}
