import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../moments/moment_director.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../motion_size.dart';
import 'choices.dart';
import 'writing.dart';

/// A sheet that is written as sentences (a chore, the cleaning plan): what
/// can be said differently is a blank, pressed to open its choices, and they
/// always stand in the same place, right over the button.
mixin PressedBlanks<B extends Object, W extends StatefulWidget> on State<W> {
  /// The blank whose choices are open.
  B? open;

  final _tray = GlobalKey();
  final _blanks = <B, GlobalKey>{};

  /// The first frame has been shown: what comes from now on arrives.
  bool shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => shown = true);
  }

  /// Goes on [blank], so that it stays in sight while it is open.
  GlobalKey keyOf(B blank) => _blanks.putIfAbsent(blank, GlobalKey.new);

  /// Opens [blank], or closes it again. [opening] is what else changes with
  /// it; [typing] that somebody was writing until now.
  void toggle(B blank, {VoidCallback? opening, bool typing = false}) {
    final byKeys =
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    setState(() {
      open = open == blank ? null : blank;
      opening?.call();
    });
    MomentDirector.of(context).touch();
    if (typing) FocusManager.instance.primaryFocus?.unfocus();
    if (open == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || open != blank) return;
      bringIntoView(blank);
      final tray = _tray.currentContext;
      if (tray == null) return;
      // Whoever pressed with a key, or hears the page, goes on in the
      // choices; Escape brings them back.
      if (byKeys && !typing) {
        Focus.of(tray).traversalDescendants.firstOrNull?.requestFocus();
      }
      if (MediaQuery.accessibleNavigationOf(context)) {
        tray.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
      }
    });
  }

  /// What is being said differently stays in sight when its choices take the
  /// room under it.
  void bringIntoView(B blank) {
    Future<void> show() async {
      final at = _blanks[blank]?.currentContext;
      if (!mounted || at == null || !at.mounted) return;
      await Scrollable.ensureVisible(
        at,
        duration: MitlistAnimations.resolve(
            context, SpringCurve.settleTime(MitlistSprings.snap)),
        curve: const SpringCurve(MitlistSprings.snap),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }

    // Once the choices have all their room.
    final wait = MitlistAnimations.resolve(context, MitlistAnimations.fast);
    if (wait == Duration.zero) {
      unawaited(show());
    } else {
      unawaited(Future<void>.delayed(wait, show));
    }
  }

  /// Closes the choices; what was chosen stands in the sentence.
  void close([VoidCallback? closing]) {
    final blank = open;
    if (blank == null) return;
    setState(() {
      open = null;
      closing?.call();
    });
    if (MediaQuery.accessibleNavigationOf(context)) {
      _blanks[blank]
          ?.currentContext
          ?.findRenderObject()
          ?.sendSemanticsEvent(const FocusSemanticEvent());
    }
  }

  /// What can be chosen, and the button right under it: beside it where the
  /// keyboard of a phone on its side leaves no height for both. [state] says
  /// when the choices are others.
  Widget foot({
    required Object? state,
    required Widget choices,
    required Widget Function({required bool beside}) button,
  }) {
    final height = MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final beside = height < 320 && MediaQuery.sizeOf(context).width > 480;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Flexible(
          child: Flex(
            direction: beside ? Axis.horizontal : Axis.vertical,
            mainAxisSize: beside ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment:
                beside ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
            children: [
              Flexible(
                fit: beside ? FlexFit.tight : FlexFit.loose,
                child: SingleChildScrollView(
                  child: MotionSize(
                    child: KeyedSubtree(
                      key: ValueKey(state),
                      child: Arriving(
                        arrives: shown,
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          child: Semantics(
                            key: _tray,
                            container: true,
                            explicitChildNodes: true,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: MitlistSpacing.space3),
                              child: choices,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  beside ? MitlistSpacing.sm : MitlistSpacing.lg,
                  0,
                  MitlistSpacing.lg,
                  beside ? 0 : MitlistSpacing.lg,
                ),
                child: button(beside: beside),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Chips over the button, in as many lines as they need.
class ChipsOver extends StatelessWidget {
  const ChipsOver({super.key, required this.children});

  final List<Widget> children;

  /// How far what stands over the button is from the sheet's edges.
  static const side = EdgeInsets.symmetric(horizontal: MitlistSpacing.lg);

  @override
  Widget build(BuildContext context) => Padding(
        padding: side,
        child: Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: children,
        ),
      );
}

/// Choices over the button that say what they do, a line between them.
class RowsOver extends StatelessWidget {
  const RowsOver({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Padding(
        padding: ChipsOver.side,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const Divider(height: 1),
              row,
            ],
          ],
        ),
      );
}

/// The days of a week, to pick one or some of.
class DayRow extends StatelessWidget {
  const DayRow({super.key, required this.selected, required this.onTap});

  /// Of `DateTime.monday` to `sunday`.
  final bool Function(int day) selected;
  final ValueChanged<int> onTap;

  /// "Monday".
  static String name(AppLocalizations l10n, int day) =>
      // 1 January 2024 was a Monday.
      DateFormat.EEEE(l10n.localeName).format(DateTime(2024, 1, day));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final chips = [
      for (final (i, short) in [
        l10n.choreDayMon,
        l10n.choreDayTue,
        l10n.choreDayWed,
        l10n.choreDayThu,
        l10n.choreDayFri,
        l10n.choreDaySat,
        l10n.choreDaySun,
      ].indexed)
        DayChip(
          label: short,
          name: name(l10n, i + 1),
          selected: selected(i + 1),
          onTap: () => onTap(i + 1),
        ),
    ];
    return Padding(
      padding: ChipsOver.side,
      child: LayoutBuilder(
        builder: (context, room) {
          final each = room.maxWidth / 7;
          // The whole week in one line where a finger still fits each day.
          if (each < MitlistSpacing.space11 ||
              MediaQuery.textScalerOf(context).scale(10) > 12) {
            return Wrap(
              spacing: MitlistSpacing.sm,
              runSpacing: MitlistSpacing.sm,
              children: chips,
            );
          }
          return Row(
              children: [for (final chip in chips) Expanded(child: chip)]);
        },
      ),
    );
  }
}
