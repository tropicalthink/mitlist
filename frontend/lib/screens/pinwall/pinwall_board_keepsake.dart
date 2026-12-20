import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/memory/keepsakes.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/patina.dart' show patinaSeed;
import '../../moments/pieces/keepsake_note.dart';
import '../../providers/keepsake_provider.dart';
import '../../theme/animations.dart';
import 'pinwall_board_canvas.dart';

/// The keepsake pinned on the board (plan 072, tier 4), when the household
/// has one up: a note in the house's hand, pinned in the first time this
/// phone sees it and simply there after. Taken down with its own button.
class BoardKeepsake extends ConsumerStatefulWidget {
  const BoardKeepsake({super.key, required this.groupId, this.width});

  final String groupId;
  final double? width;

  @override
  ConsumerState<BoardKeepsake> createState() => _BoardKeepsakeState();
}

class _BoardKeepsakeState extends ConsumerState<BoardKeepsake> {
  /// Per keepsake: shown (and whether it pins in now), or held back this
  /// visit (the words budget said no).
  final Map<String, ({bool show, bool pinIn})> _decided = {};
  final Set<String> _deciding = {};

  Future<void> _decide(KeepsakeFact fact) async {
    if (!_deciding.add(fact.id)) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final key = keepsakeSeenKey(widget.groupId);
    final seen = prefs.getStringList(key) ?? const <String>[];
    if (seen.contains(fact.id)) {
      setState(() => _decided[fact.id] = (show: true, pinIn: false));
      return;
    }
    // The first sight is the moment: it shares the words budget.
    final play = MomentDirector.of(context).play(
      Keepsake(fact.id),
      reduceMotion: !MitlistAnimations.enabled(context),
    );
    if (!play.words) {
      setState(() => _decided[fact.id] = (show: false, pinIn: false));
      return;
    }
    unawaited(prefs.setStringList(key, [...seen, fact.id]));
    setState(() => _decided[fact.id] = (show: true, pinIn: play.motion));
  }

  Future<void> _takeDown(KeepsakeFact fact) async {
    MomentDirector.of(context).touch();
    setState(() => _decided[fact.id] = (show: false, pinIn: false));
    await takeDownKeepsake(widget.groupId, fact.id);
    if (mounted) ref.invalidate(boardKeepsakeProvider(widget.groupId));
  }

  @override
  Widget build(BuildContext context) {
    final fact = ref.watch(boardKeepsakeProvider(widget.groupId)).valueOrNull;
    if (fact == null) return const SizedBox.shrink();
    final decided = _decided[fact.id];
    if (decided == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_decide(fact));
      });
      return const SizedBox.shrink();
    }
    if (!decided.show) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final note = KeepsakeNote(
      key: ValueKey('keepsake-${fact.id}'),
      title: fact.title,
      text: switch (fact.kind) {
        KeepsakeKind.householdMonth => l10n.momentKeepsakeMonth,
        KeepsakeKind.householdYears => l10n.momentKeepsakeYears(fact.count),
        KeepsakeKind.recipeCooks => l10n.momentKeepsakeCooks(fact.count),
      },
      seed: patinaSeed(fact.id),
      width: widget.width,
      removeLabel: l10n.momentKeepsakeTakeDown,
      onRemove: () => _takeDown(fact),
    );
    return decided.pinIn ? BoardPinOnEntrance(child: note) : note;
  }
}
