import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';
import 'app_icon.dart';
import 'household_tab_title.dart';
import 'shell_trailing_actions.dart';
import 'fitting_title.dart';

/// A consistent, hub-style top app bar used across screens.
///
/// Intent:
/// - Flat (no elevation / no scrolled-under tint)
/// - Surface background (matches hub `SliverAppBar`)
/// - Consistent trailing spacing for action icons
/// - One way back: a page that can be left has a [MitlistBackButton] without
///   asking for it, and every title begins in the same place, left on every
///   platform
///
/// The bell and the profile ([shellTrailingActions]) stand on the tabs, after
/// their own [actions]; a page over them has only what is its own.
class MitlistAppBar extends StatelessWidget implements PreferredSizeWidget {
  const MitlistAppBar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    bool? showStandardActions,
    this.showHousehold = false,
  }) : showStandardActions = showStandardActions ?? showHousehold;

  final Widget title;

  /// The room of what stands before the title: a full touch target, no more,
  /// and the title right after it.
  static const double leadingWidth = MitlistSpacing.space11;

  /// For a tab: puts the active household's name under [title] for someone
  /// in two or more households (see [HouseholdTabTitle]).
  final bool showHousehold;

  /// In place of the way back a page that can be left has anyway.
  final Widget? leading;

  /// Screen-specific actions that appear before the shell standard ones.
  final List<Widget>? actions;
  final bool showStandardActions;

  factory MitlistAppBar.titleText(
    String title, {
    Key? key,
    Widget? leading,
    List<Widget>? actions,
    bool? showStandardActions,
    bool showHousehold = false,
  }) {
    return MitlistAppBar(
      key: key,
      // A long word steps down before it is cut ("Haushaltseinstellungen" at
      // large text).
      title: FittingTitle(title, style: null, maxLines: 1),
      leading: leading,
      actions: actions,
      showStandardActions: showStandardActions,
      showHousehold: showHousehold,
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final standardActions =
        showStandardActions ? shellTrailingActions(context) : const <Widget>[];

    final mergedActions = <Widget>[
      ...?actions,
      ...standardActions,
    ];

    final actionsWithPad = mergedActions.isEmpty
        ? null
        : <Widget>[
            ...mergedActions,
            const SizedBox(width: MitlistSpacing.xs),
          ];

    final leading = this.leading ??
        ((ModalRoute.canPopOf(context) ?? false)
            ? const MitlistBackButton()
            : null);

    return AppBar(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: scheme.surface,
      surfaceTintColor: scheme.surface,
      leading: leading,
      automaticallyImplyLeading: false,
      leadingWidth: leadingWidth,
      titleSpacing: leading == null ? null : 0,
      title: showHousehold ? HouseholdTabTitle(title: title) : title,
      centerTitle: false,
      actions: actionsWithPad,
    );
  }
}

/// The way back out of a page: an arrow, or a cross on a page that lies over
/// the others. [onPressed] when leaving is more than going back.
class MitlistBackButton extends StatelessWidget {
  const MitlistBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final route = ModalRoute.of(context);
    final over = route is PageRoute && route.fullscreenDialog;
    return Center(
      child: IconButton(
        icon: AppIcon(name: over ? 'xMark' : 'arrowLeft'),
        tooltip: over ? l10n.commonClose : l10n.commonBack,
        onPressed: onPressed ?? () => Navigator.maybePop(context),
      ),
    );
  }
}
