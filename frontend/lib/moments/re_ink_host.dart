import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/presence_provider.dart' show boardMembersProvider;
import '../providers/ripple_provider.dart';
import '../theme/animations.dart';
import '../utils/ripples.dart';
import 'moment.dart';
import 'moment_director.dart';
import 'pieces/re_ink.dart';

/// Plays "That was me" on one feature (plan 072, thread 9): the first time
/// the feature shows after a merge, the guest's marks under [child] cloud
/// into the person's ink, once ([MarksReInked]), then settle. One merge a
/// visit; the next waits for the next visit. Reduced motion has nothing to
/// show: the marks are already the person's, and the merge is told as seen.
///
/// [ready]: the feature's rows are on screen. Keeps a [ReInk] in the tree at
/// all times, so starting and ending a merge rebuilds no row's layout.
class ReInkHost extends ConsumerStatefulWidget {
  const ReInkHost({
    super.key,
    required this.groupId,
    required this.feature,
    required this.child,
    this.ready = true,
  });

  final String? groupId;
  final RippleFeature feature;
  final bool ready;
  final Widget child;

  @override
  ConsumerState<ReInkHost> createState() => _ReInkHostState();
}

class _ReInkHostState extends ConsumerState<ReInkHost>
    with TickerProviderStateMixin {
  SpringMotion? _motion;
  Ripple? _playing;
  List<String> _roster = const [];
  Timer? _hold;
  bool _looked = false;
  bool _wasVisible = true;
  MomentDirector? _director;

  @override
  void didUpdateWidget(ReInkHost old) {
    super.didUpdateWidget(old);
    if (old.groupId != widget.groupId) {
      _stop();
      _looked = false;
    }
  }

  Future<void> _play(String groupId, Ripple merge) async {
    List<String> roster;
    try {
      final members = await ref.read(boardMembersProvider(groupId).future);
      roster = [for (final m in members) m.userId];
    } catch (_) {
      // Colours not known: the merge waits for a later visit.
      _looked = false;
      return;
    }
    if (!mounted || groupId != widget.groupId) return;
    final director = _director = MomentDirector.of(context);
    final play = director.play(
      MarksReInked(merge.id, widget.feature.name),
      reduceMotion: !MitlistAnimations.enabled(context),
    );
    await ref
        .read(rippleLedgerProvider(groupId).notifier)
        .markSeen(widget.feature, [merge]);
    if (!play.motion || !mounted || groupId != widget.groupId) return;
    final motion = SpringMotion(vsync: this, spring: MitlistSprings.reInk);
    setState(() {
      _roster = roster;
      _playing = merge;
      _motion = motion;
    });
    director.motionStarted();
    // The guest's ink first, for a beat, so the change is seen happening.
    _hold = Timer(MitlistAnimations.reInkHold, () {
      if (!mounted || _motion != motion) return;
      motion.to(1).whenCompleteOrCancel(() {
        if (_motion == motion) _stop();
      });
    });
  }

  void _stop() {
    _hold?.cancel();
    _hold = null;
    final motion = _motion;
    if (motion == null) return;
    _director?.motionEnded();
    _motion = null;
    _playing = null;
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => motion.dispose());
  }

  @override
  void dispose() {
    _hold?.cancel();
    if (_motion != null) _director?.motionEnded();
    _motion?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groupId = widget.groupId;
    final visible = TickerMode.valuesOf(context).enabled;
    if (!visible && _wasVisible) {
      // Put away: showing it again is a new visit.
      _looked = false;
    }
    _wasVisible = visible;
    if (groupId != null && visible && widget.ready && !_looked) {
      final unseen = ref
          .watch(unseenRipplesProvider(
              (groupId: groupId, feature: widget.feature)))
          .valueOrNull;
      final merge = unseen
          ?.where((r) =>
              r.kind == RippleKind.merge &&
              r.personId != null &&
              r.otherId != null)
          .firstOrNull;
      if (merge != null) {
        _looked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_play(groupId, merge));
        });
      }
    }
    final playing = _playing;
    return ReInk(
      guestId: playing?.otherId,
      personId: playing?.personId,
      roster: _roster,
      progress: _motion ?? kAlwaysCompleteAnimation,
      child: widget.child,
    );
  }
}
