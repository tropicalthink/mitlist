// Plan 072: today's call sites outside lib/moments that still play a
// haptic directly or drive spatial motion with an easing curve, per file.
// test/structure/moments_haptics_test.dart holds each file to its count.
// The counts only go down: move a file's calls to the moment director
// (MomentDirector.of(context)) or a MitlistSprings spring and lower its
// number here (remove the line at zero). Lists, Home and the first launch
// are already through.

/// Direct Haptics.* calls.
const Map<String, int> allowedHaptics = {
  'lib/screens/auth/join_landing_screen.dart': 1,
  'lib/screens/auth/onboarding_screen.dart': 9,
  'lib/screens/calendar/calendar_screen.dart': 8,
  'lib/screens/chores/chores_screen.dart': 11,
  'lib/screens/meal_plans/meal_plan_screen.dart': 3,
  'lib/screens/money/expenses_screen.dart': 10,
  'lib/screens/money/month_spending_screen.dart': 2,
  'lib/screens/money/split_by_item_screen.dart': 1,
  'lib/screens/notifications/notifications_screen.dart': 2,
  'lib/screens/pinwall/pinwall_board_controller.dart': 1,
  'lib/screens/pinwall/pinwall_board_controls.dart': 1,
  'lib/screens/pinwall/pinwall_board_screen.dart': 2,
  'lib/screens/pinwall/pinwall_board_summary.dart': 3,
  'lib/screens/premium/premium_screen.dart': 1,
  'lib/screens/recipes/cook_mode_screen.dart': 2,
  'lib/screens/recipes/cookbook_add_recipes_screen.dart': 1,
  'lib/screens/recipes/recipe_creation_screen.dart': 3,
  'lib/screens/recipes/recipe_detail_screen.dart': 1,
  'lib/screens/recipes/recipes_screen.dart': 4,
  'lib/screens/scanner/invite_qr_scan_screen.dart': 1,
  'lib/screens/share_target_screen.dart': 1,
  'lib/sheets/accent_picker_sheet.dart': 1,
  'lib/sheets/app_areas_sheet.dart': 1,
  'lib/sheets/chore_creation_sheet.dart': 2,
  'lib/sheets/expense_creation_sheet.dart': 4,
  'lib/sheets/join_household_sheet.dart': 3,
  'lib/sheets/list_plan_review_sheet.dart': 1,
  'lib/sheets/pinwall_note_editor_sheet.dart': 7,
  'lib/widgets/app_toast.dart': 2,
  'lib/widgets/guest_continue_button.dart': 1,
  'lib/widgets/mitlist_bottom_nav.dart': 1,
  'lib/widgets/pinwall/pinwall_composer.dart': 4,
  'lib/widgets/pinwall/pinwall_note_card.dart': 1,
  'lib/widgets/pinwall/pinwall_stat_rows.dart': 1,
};

/// Easing curves driving something spatial.
const Map<String, int> allowedSpatialCurves = {
  'lib/screens/auth/onboarding_screen.dart': 2,
  'lib/screens/calendar/calendar_screen.dart': 1,
  'lib/screens/money/month_spending_screen.dart': 1,
  'lib/screens/money/widgets/expense_balance_card.dart': 1,
  'lib/screens/money/widgets/expense_settlements_body.dart': 1,
  'lib/screens/pinwall/pinwall_board_canvas.dart': 1,
  'lib/screens/pinwall/pinwall_board_presence.dart': 1,
  'lib/screens/pinwall/pinwall_board_screen.dart': 1,
  'lib/screens/premium/premium_screen.dart': 1,
  'lib/screens/recipes/cook_mode_screen.dart': 4,
  'lib/screens/recipes/recipe_creation_screen.dart': 2,
  'lib/sheets/chore_creation_sheet.dart': 6,
  'lib/sheets/expense_creation_sheet.dart': 5,
  'lib/sheets/invite_household_sheet.dart': 1,
  'lib/widgets/alert.dart': 1,
  'lib/widgets/app_input.dart': 1,
  'lib/widgets/grocery_suggestion_field.dart': 1,
  'lib/widgets/motion_size.dart': 1,
  'lib/widgets/password_strength_bar.dart': 2,
};
