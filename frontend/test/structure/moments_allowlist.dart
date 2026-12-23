// Plan 072: today's call sites outside lib/moments that still play a
// haptic directly or drive spatial motion with an easing curve, per file.
// test/structure/moments_haptics_test.dart holds each file to its count.
// The counts only go down: move a file's calls to the moment director
// (MomentDirector.of(context)) or a MitlistSprings spring and lower its
// number here (remove the line at zero). Lists, Home, the first launch,
// Money, Chores, the Kitchen, the Calendar and the pinwall are already
// through.

/// Direct Haptics.* calls.
const Map<String, int> allowedHaptics = {
  'lib/screens/auth/join_landing_screen.dart': 1,
  'lib/screens/auth/onboarding_screen.dart': 9,
  'lib/screens/notifications/notifications_screen.dart': 2,
  'lib/screens/premium/premium_screen.dart': 1,
  'lib/screens/auth/link_scan_screen.dart': 1,
  'lib/screens/scanner/invite_qr_scan_screen.dart': 1,
  'lib/screens/share_target_screen.dart': 1,
  'lib/sheets/accent_picker_sheet.dart': 1,
  'lib/sheets/app_areas_sheet.dart': 1,
  'lib/sheets/join_household_sheet.dart': 3,
  'lib/widgets/app_toast.dart': 2,
  'lib/widgets/guest_continue_button.dart': 1,
  'lib/widgets/mitlist_bottom_nav.dart': 1,
};

/// Easing curves driving something spatial.
const Map<String, int> allowedSpatialCurves = {
  'lib/screens/auth/onboarding_screen.dart': 2,
  'lib/screens/money/month_spending_screen.dart': 1,
  'lib/screens/money/widgets/expense_settlements_body.dart': 1,
  'lib/screens/pinwall/pinwall_board_presence.dart': 1,
  'lib/screens/premium/premium_screen.dart': 1,
  'lib/sheets/chore_creation_sheet.dart': 6,
  'lib/sheets/expense_creation_sheet.dart': 5,
  'lib/sheets/invite_household_sheet.dart': 1,
  'lib/widgets/alert.dart': 1,
  'lib/widgets/app_input.dart': 1,
  'lib/widgets/grocery_suggestion_field.dart': 1,
  'lib/widgets/motion_size.dart': 1,
  'lib/widgets/password_strength_bar.dart': 2,
};
