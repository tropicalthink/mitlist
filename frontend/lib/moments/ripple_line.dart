import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/ripple_provider.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../utils/ripples.dart';
import '../widgets/list/list_quiet_line.dart';
import 'moment.dart';
import 'moment_director.dart';

/// What a feature says about one ripple: its words, or that it says
/// nothing because the change no longer holds there ([drop]: told as
/// nothing, never again). A feature that cannot say it yet answers null
/// and the ripple waits for a later visit.
@immutable
class RippleWords {
  const RippleWords(this.text);

  final String? text;

  static const drop = RippleWords(null);
}

/// One household change told on a feature's screen (plan 072, law 9): the
/// oldest ripple the feature can put in its own words ([wordsFor]), once,
/// the first time the screen shows after it. One a visit; the rest wait.
/// Ripples share the moments' words budget, so on a day that has said
/// enough this one waits too. No haptic: nobody's hand made it here.
///
/// Hiding the screen (a shell tab keeps its state while another is open)
/// puts the line away, showing it again is a new visit.
class RippleLine extends ConsumerStatefulWidget {
  const RippleLine({
    super.key,
    required this.groupId,
    required this.feature,
    required this.ready,
    required this.wordsFor,
    this.icon = 'userGroup',
    this.onTold,
    this.padding = const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
  });

  /// Room around the line: by default the page's side margin, for a line
  /// placed straight in a screen's scroll view.
  final EdgeInsetsGeometry padding;

  final String? groupId;
  final RippleFeature feature;

  /// The screen has what [wordsFor] reads (its data loaded).
  final bool ready;
  final RippleWords? Function(Ripple ripple) wordsFor;
  final String icon;

  /// The ripple shown now, or null once it is put away: a screen hides its
  /// own line that would say the same thing.
  final ValueChanged<Ripple?>? onTold;

  @override
  ConsumerState<RippleLine> createState() => _RippleLineState();
}

class _RippleLineState extends ConsumerState<RippleLine> {
  ({Ripple ripple, String text})? _told;
  bool _looked = false;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (_visible && !visible) _putAway();
    _visible = visible;
  }

  @override
  void didUpdateWidget(RippleLine old) {
    super.didUpdateWidget(old);
    if (old.groupId != widget.groupId) _putAway();
  }

  void _putAway() {
    _looked = false;
    if (_told == null) return;
    _told = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onTold?.call(null);
    });
  }

  Future<void> _look(String groupId, List<Ripple> unseen) async {
    final drops = <Ripple>[];
    ({Ripple ripple, String text})? pick;
    for (final ripple in unseen) {
      final words = widget.wordsFor(ripple);
      if (words == null) continue;
      final text = words.text;
      if (text == null) {
        drops.add(ripple);
        continue;
      }
      pick = (ripple: ripple, text: text);
      break;
    }
    final ledger = ref.read(rippleLedgerProvider(groupId).notifier);
    if (drops.isNotEmpty) await ledger.markSeen(widget.feature, drops);
    if (pick == null || !mounted || !_visible) return;
    final play = MomentDirector.of(context).play(
      RippleTold(pick.ripple.id, widget.feature.name),
      reduceMotion: !MitlistAnimations.enabled(context),
    );
    if (!play.words) return;
    setState(() => _told = pick);
    widget.onTold?.call(pick.ripple);
    await ledger.markSeen(widget.feature, [pick.ripple]);
  }

  void _dismiss() {
    MomentDirector.of(context).touch();
    setState(() => _told = null);
    widget.onTold?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final groupId = widget.groupId;
    if (groupId != null && _visible && widget.ready) {
      final unseen = ref
          .watch(unseenRipplesProvider(
              (groupId: groupId, feature: widget.feature)))
          .valueOrNull;
      if (!_looked && widget.ready && unseen != null && unseen.isNotEmpty) {
        _looked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_look(groupId, unseen));
        });
      }
    }
    final told = _told;
    return QuietLineSlot(
      child: told == null
          ? null
          : Padding(
              padding: widget.padding,
              child: ListQuietLine(
                key: ValueKey('ripple-${told.ripple.id}'),
                text: told.text,
                icon: widget.icon,
                inList: false,
                onDismiss: _dismiss,
              ),
            ),
    );
  }
}
