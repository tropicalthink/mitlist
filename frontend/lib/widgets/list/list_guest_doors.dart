import 'package:flutter/material.dart';

import '../../l10n/first_words.dart';
import '../../services/first_list_page.dart' show FirstListAct;
import '../../theme/spacing.dart';
import '../app_button.dart';
import '../mitlist_app_bar.dart';

/// "Invite code" and "Sign in" in a list's app bar, for a guest on their
/// own (D-79): the first launch's list and the real list that takes over
/// from it show them in the same place.
///
/// They sit beside the back arrow, the title and the menu. Where that leaves
/// the list's name too little room (a narrow screen, a long translation,
/// large text) they are not drawn over the title or the back arrow: [fit]
/// says so and the screen offers them in its menu instead.
class ListGuestDoors {
  const ListGuestDoors._();

  /// The room the list's name keeps, at most: about "Groceries" at the app
  /// bar's title size.
  static const _titleRoom = 120.0;

  /// Whether both doors fit in an app bar of a back arrow, [title], the
  /// doors, [otherActions] icon buttons and the menu. The list's undo arrow
  /// comes with the first line added: where it leaves the name too little
  /// room, "Invite code" makes way for it and waits in the menu
  /// ([buttons]' inviteGivesWay). Someone who writes a list of their own is
  /// past the moment of typing in a code.
  static bool fit(
    BuildContext context, {
    required String title,
    int otherActions = 0,
  }) {
    final l10n = firstWordsOf(context);
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double widthOf(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final label = theme.textTheme.labelLarge;
    double door(String text) {
      final width = widthOf(text, label) + 2 * MitlistSpacing.space2;
      return width < kMinInteractiveDimension
          ? kMinInteractiveDimension
          : width;
    }

    final titleStyle =
        theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge;
    final titleRoom = widthOf(title, titleStyle).clamp(0.0, _titleRoom) + 1;
    final taken = MitlistAppBar.leadingWidth + // back, the title right after it
        door(l10n.coldStartHaveInvite) +
        door(l10n.coldStartSignIn) +
        kMinInteractiveDimension * (otherActions + 1) + // the rest, the menu
        MitlistSpacing.xs; // the bar's end
    return MediaQuery.sizeOf(context).width - taken >= titleRoom;
  }

  /// The two buttons, keyed [keyPrefix]-invite and [keyPrefix]-sign-in.
  /// "Invite code" is left out while [inviteGivesWay] says so. [waiting]:
  /// the one that was pressed and cannot be answered yet.
  static List<Widget> buttons(
    FirstWords l10n, {
    required String keyPrefix,
    required VoidCallback onInvite,
    required VoidCallback onSignIn,
    Listenable? changes,
    bool Function()? inviteGivesWay,
    FirstListAct? waiting,
  }) =>
      [
        ListenableBuilder(
          listenable: changes ?? const AlwaysStoppedAnimation(0),
          builder: (context, _) => (inviteGivesWay?.call() ?? false)
              ? const SizedBox.shrink()
              : AppButton(
                  key: ValueKey('$keyPrefix-invite'),
                  text: l10n.coldStartHaveInvite,
                  variant: AppButtonVariant.ghost,
                  color: AppButtonColor.neutral,
                  size: AppButtonSize.xs,
                  isLoading: waiting == FirstListAct.invite,
                  onPressed: onInvite,
                ),
        ),
        AppButton(
          key: ValueKey('$keyPrefix-sign-in'),
          text: l10n.coldStartSignIn,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.neutral,
          size: AppButtonSize.xs,
          isLoading: waiting == FirstListAct.signIn,
          onPressed: onSignIn,
        ),
      ];
}
