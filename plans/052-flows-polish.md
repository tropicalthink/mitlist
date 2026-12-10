# 052: UX flows polish

Pass over whole journeys after the calm redesign (plans/051, packages A to C), on branch `ux/052-flows` from `d420805c`. Each journey was walked in the code and in screenshots of the real app against fixtures recorded from the Go backend (a four-person household, an empty one, and an account with none). Storyboards, a before row over an after row per journey:

- `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/j1_first_run.png`
- `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/j2_list_to_money.png`
- `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/j3_chores.png`
- `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/j4_meals.png`
- `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/j5_pinwall.png`
- `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/j6_households_account.png`
- `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/j7_calendar.png`

The harness (fonts fixed for Inter, write fixtures, invite and settlement fixtures, scripted steps) is in `/tmp/claude-1000/s/338431829971/scratchpad/ux-052/tools/`, not committed. Frames where the harness, not the app, falls short: meal plan "Generate shopping list" shows an error because the fixture server has no answer for that write, and the household settings sheet never finishes loading its members, so the Leave step is not drawn.

Tap counts count taps from the screen the journey starts on, typing excluded.

## 1. First run

Steps: Welcome, Get started, sign up, verify, onboarding (Create a household, name it, invite or Later, pick what you use), Home. Invited person: open the link, preview ("Mira invited you to Lindenstraße 12, 4 people"), Create account to join or Sign in to join, Accept invite, Open the household.

| Job | Before | After |
| --- | --- | --- |
| Create a household from onboarding | 4 | 4 |
| Join from a link, signed in | 2 | 2 |
| Join another household from My households | 2 (an unlabelled QR icon) | 2 ("Join with code") |

Fixed:
- The name step's button said "Pin it to the board" and its hint "Write it on the note", with no board or note on screen. Now "Create household" and "You can change it later." The wait says "Opening your household…".
- "Join with code" on My households was a bare QR glyph floating over the list. It is a labelled button now.
- Sentence case for the titles that were still Title Case in English: My households, Shopping trip, Meal plan, Notification preferences, Sync status, Reset password, Change password, Open settings.
- Home's pinwall header read "Open board" in an empty household and "All notes" otherwise, and the empty card said "Open the board". One name now: "All notes", and the card says "Tap All notes to pin one."

Left for your call:
- Sign-up demands an uppercase letter, a digit and a special character (plans/051 finding 20). It is a backend rule in `backend/pkg/validation/`; a length rule would cost fewer sign-ups.
- Welcome, sign-up and the signed-out invite preview are still cork boards. D-20 says cork only on the pinwall board; plans/051 kept the welcome boards. Pick one.

## 2. Add to a list, shop, pay, settle

Steps: Lists, open a list, type in the add line (suggestions), or scan; Shopping trip, tick items, Finish trip; Add expense; Home or Money, Settle; the other side confirms or declines.

| Job | Before | After |
| --- | --- | --- |
| Log the trip's cost (priced items) | 4 and retype the amount: Finish, toast Add expense (opened the Money tab), Add expense, save | 3, prefilled: Finish, Add expense, save |
| Log the trip's cost (no prices, the usual case) | no offer: Money tab, Add expense, save (3) | Finish, Add expense, save (3), named after the list |
| Confirm a payment a housemate says they made | Money, Settlements, Confirm (3), and Home never showed it | Home, Confirm (1) |
| Settle what you owe | Home Settle, Confirm (2) | same |

Fixed:
- A finished trip always offers "Add expense". It opens the expense sheet with the trip's total (when items had prices) and the list's name, instead of pushing the Money tab. That push also put a second copy of the tab shell on screen; go_router asserted on a duplicate page key in debug builds.
- Home's Needs you shows "Jonas paid you €20.00, Confirm once it has arrived" with Confirm, and a green toast after. Decline stays on Money. Home now fetches settlements itself: before, they reached the device only when someone opened Money, so the row could never appear on a fresh start.
- The scan review button said "1 item" or "3 items add to list". It says "Add 3 items" or "Add 3 items to a list", in all five languages.
- Every remaining raw SnackBar in list detail (22), products (2), shopping places (2) and the shopping trip (3) goes through AppToast with the tone of what happened.
- Log out and Delete account blocked by unsynced changes said "Pending sync" in red. They now say what to do: "Some changes haven't synced yet. Go online, let them sync, then log out."

Left for your call:
- Money rows cannot show "you owe 16.09": the expense list has no split data. The backend join is small, but the app reads expenses from its Drift cache, so the field also needs a schema bump, a migration and the row change. Not done.
- The settlement notification reads "says they paid you 20.00 EUR" (server template, no currency formatting).
- Names in Money and Needs you are full names ("Jonas Becker"); plans/051 asked for first names inside a household.

## 3. Chores

Steps: Chores, tick a chore (yours or someone else's), Undo; Skip or Move to tomorrow from a row; Add chore.

| Job | Before | After |
| --- | --- | --- |
| Complete a chore | 1, toast without the next turn | 1, "Water the plants done. Next: Theo, Dec 10" with Undo |
| Skip a turn | 3, no feedback | 3, "skipped. Next: Theo" with Undo |

Fixed: done, skip, move to tomorrow and Undo last all confirm and say where the turn went; Done recently shows the next person at once; pull to refresh no longer blanks the rows.

Left for your call: "Undo last" shows when there is nothing to undo; chore dates are formatted without the app's locale.

## 4. Meals to shopping list to cooking

Steps: Kitchen, Meal plan, Add meal; Generate shopping list; open a meal, Cook.

| Job | Before | After |
| --- | --- | --- |
| Remove a planned meal by mistake | 1, gone for good | 1, with Undo |
| Cook a planned meal at the planned servings | Cook, then adjust servings | Cook opens at the planned servings |
| Track costs after generating the list | pushed Money over the meal plan | goes to the Money tab |

Fixed: removing a meal is undoable; "Shopping list created with N items" is a success toast and "Nothing planned" is information; cook mode and Add to list start from the planned servings; leaving cook mode with a timer running asks first. Meal plan and recipe detail use AppToast throughout.

Left for your call: adding a meal is 4 taps (Add meal, slot, recipe, Confirm); dropping or inlining the servings step would make it 3.

## 5. Pinwall

Steps: Home, Quick add, Pin a note (or All notes, Add a note), text, reminder, photo, Pin it; housemates see it on Home and the board; the reminder fires.

| Job | Before | After |
| --- | --- | --- |
| Open the note a reminder is about | tap, All notes, scroll (3) | tap, lands on the note (1) |
| Delete a note older than Home's two | not possible | All notes, note, Delete note, Delete (4, confirmed) |

Fixed: reminder notifications, the inbox and the calendar open the board on that note (`/home/pinwall?note=`); picked photos show as thumbnails with Remove; reminder times follow the locale; Home notes open their editor like board notes; linking with nothing to link says so.

## 6. Switch household, leave, delete account

Steps: Home, tap the household name, pick one; My households; You, Household settings, Leave household, Leave; You, Delete account, Delete.

| Job | Before | After |
| --- | --- | --- |
| Switch household | 2 | 2 |
| Leave a household | 3, confirmed | same |
| Delete account | 2, confirmed | same; a blocked delete now says why |

Fixed: see "Join with code", the sync-blocked copy and the titles above. Leaving and deleting are confirmed and not undoable, which is right for actions the server cannot take back.

Left for your call: the household name still truncates on Home at 390 wide ("Lindenstraß…"), and Notifications' title truncates next to its "1 new" badge and Mark all read.

## 7. Calendar

Steps: Calendar (week), Share my calendar, Shared calendars, Calendars on this phone or Calendar link, who's around.

Fixed: paging to a week that is still loading showed "Nothing ahead"; it shows placeholders. Adding phone calendars confirms like the calendar link does. An expense event goes to the Money tab instead of pushing it.

## Cross-cutting

- Back and tabs: Home's activity rows, the calendar, the board's linked chips and Track costs pushed a tab route (`pushNamed('money')`) over the current branch, stacking a second shell. They go to the tab now; `test/structure/no_push_tab_roots_test.dart` keeps new sites out.
- AppToast: no raw `showSnackBar` is left in `frontend/lib/` outside `app_toast.dart`.
- Unused l10n keys removed: `choreSeeEveryonesChores`, `choreNothingOnYouDesc`, `pinwallOpenBoardBtn`.

## Verification

- Every behaviour change has a test that failed on `d420805c` and passes here (run on ada).
- Whole frontend: `dart format` clean, `dart analyze` 0 warnings, `flutter test` all passing on ada.
- Backend untouched.

## Polish round 2: the way into the app and the hub: welcome, sign in/up, invite preview and join, onboarding (move the remaining cork on welcome, sign-up and invite preview to calm per D-20), Home (incl. long household names cut off in the title; Home's pinwall preview: calm or cork, decide by D-20: cork only on the board itself), household switcher, You/settings and all its sub-pages, notifications inbox and preferences, widgets page

Every screen was rendered before and after (light, dark, 360 wide, German, text 1.3 and 2.0) from recorded fixtures.

Decided by D-20: Home's pinwall preview is calm. The cork stays on the board itself.

- Welcome: no cork. Wordmark, tagline and four plain rows (Lists, Money, Chores, Kitchen), each with one line on what it does. The buttons sit at the bottom.
- Invite preview: one highlight card in sentence case ("Mira invited you"). The code reads as one line, as it is typed, not as three chips.
- Sign in, sign up, verify, reset: one calm page (`screens/auth/auth_page.dart`) with a heading ("Welcome back", "Create your account"). The terms line is one sentence with two links. German reads "Durch die Kontoerstellung stimmst du unseren Nutzungsbedingungen und der Datenschutzerklärung zu."
- Tour and Premium: cork removed.
- Onboarding: the content starts at the top and every block shares one left edge. Area choices are full-width rows with a tick box (haptic on tap). The invite code is one line. Board sheets (`BoardPageSheet`, step bar, eyebrow) are plain.
- Disabled primary buttons read as off (grey fill, muted label) instead of faded orange (`AppButton`).
- Home title: the household name uses all the room before the actions. It used to cut off at a fixed width ("Lindenstraß…" now reads "Lindenstraße 12").
- Home pinwall preview: flat, square notes with no pins, tilt, frame or shadow. The empty and error states are plain bordered rows.
- Home activity: plain rows with dividers, not a second bordered box. "today" appears once per row. Relative days follow the app language (`relativeDay`: heute, gestern, vor 3 Tagen). Initials shrink at large text sizes instead of being cut off.
- Home quick start: the "Later" steps are full-width rows with chevrons, not a ragged wrap. The title can use two lines.
- Home loading: the skeleton has the same blocks as the page (Needs you, two notes, activity rows), with no orange slab.
- My households: Create and Join with code are rows under the list, not two floating buttons. The settings, bell and account icons are gone from this page, so its title fits. The empty state offers Join too.
- Household switcher: checked open in the harness. No change needed.
- You: initials avatar. Dropdown values are body size and muted. Open data has its own icon. Log out is a neutral outline button, not a pink slab.
- Notifications: the title has room. "Mark all read" is an icon button with a tooltip, and the "1 new" badge is gone. Errors say what to do ("Couldn't load your notifications. Check your connection and try again.") above a quieter Retry.
- Notification preferences: two groups, "How to reach you" (push, email) then "What to tell you about". Each event has its own icon. Labels and descriptions wrap instead of cutting off. A tap anywhere on the row toggles it.
- Widgets page: step numbers and the "Added" badge are plain tints, with green for added. The steps card is the page's one highlight.
- `needs_you_section.dart`: `_confirmPayment` moved into the State class (the analyzer flagged `setState` from an extension).

Before and after screenshots: `/tmp/claude-1000/s/338431829971/scratchpad/ux-p1/boards/` (side by side) and `after-sheets/` (all variants).

Left for your call:
- Notification text from the server still reads "20.00 EUR" (backend template, not locale formatted).
- At text size 2.0 the bottom nav labels truncate ("Cho…", "Mon…"). This is the shared shell.
- A very long household name still ends in "…" on Home at 390 wide, beside three actions. The full name is in the switcher.
- The cork widgets in `widgets/board/cork_board.dart` and `artifact_scraps.dart` are now unused outside the onboarding calm test. I did not delete them while other polish branches might use them.

Verification: new tests failed on the base and pass here (`test/utils/relative_day_test.dart`, `test/widgets/hub/activity_wall_test.dart`, the My households rows test in `frontend_flows_test.dart`). Whole frontend: `dart format` clean, `dart analyze` 0 warnings, `flutter test` passing on ada. Backend untouched.


## Polish round 2: lists and food: Lists overview, list detail (composer, suggestions, inline edit, edit bar, undo), shopping trip and finish, scanner and scan review, Kitchen/recipes, recipe detail and creation, cook mode, cookbooks, meal plan (adding a meal takes 4 taps today: get it to 2 if you can)

Branch `ux/053-p2`. Rendered light/dark, 390/360, German, text scale 1.3/2.0
against recorded fixtures; before/after sheets in the session scratchpad
(`ux-p2/ba_*.png`).

- **Meal plan: 2 taps.** Add meal opens the recipe picker titled with the
  day; picking a recipe adds it. The slot defaults to dinner (or the last free
  slot), with slot chips in the sheet when more than one is free; servings
  default to what the household usually plans. Servings and the recipe change
  from the meal's menu. Meal rows are plain (title, "Dinner · 4 servings");
  week label without the year; no bell/avatar on this sub-page. Tested.
- **Kitchen.** Plain recipe rows (photo only when there is one), Shared/Private
  filters and the "x shared · y private" line only when the kitchen holds both,
  plain quick-action tiles.
- **Recipe detail.** The black Shared pill and tag pills became one meta line;
  prep, cook and servings sit side by side; ingredients and steps are plain
  rows in body colour (no orange amounts, no boxes).
- **Cook mode.** Matching stepper icons, an inline amount reads "onion (1)"
  instead of an orange " · 1", the advance button says "Next step".
- **Cookbooks.** Plain rows on the list, detail and add-recipes screens
  (shared `PlainRow`, `lib/widgets/plain_row.dart`); "Shared" instead of a
  cut-off "Shared with Lindenstraße…"; Private is said, Shared is not repeated.
- **Scan review.** Plain rows with one confidence mark, sentence-case
  headings, a 44dp remove button, "Read as …", "Left out", and the list's name
  on a full-width button ("Add 5 items to Weekly groceries").
- **Shopping trip.** "Trip done, 2 items" / "Trip done, €2.49 in the basket";
  stamp "Done" in sentence case.
- **Lists overview.** Filter chips only for kinds the household has; no bar at
  all when every list is one kind (tested). Dark tiles are faint tints, not
  solid rust/green/brown.
- **Asked only when there is a choice.** The new-list sheet hides the household
  picker and the list page hides "Shared with …" for someone in one household
  (tested).
- **Recipe → list.** Ingredients go to the list used last time, else the
  fullest shopping list, not the first by name (tested).
- **Errors.** "This list didn't load" with Retry and Back (was Dismiss);
  kitchen/recipe/cook mode errors worded the same way; recipe photo copy says
  the text stays on the phone.

Left for later: the list error state shows the red refresh banner and the
error card together (shared banner); the trip's disabled Finish looks broken
(AppButton disabled style, round 1); the finish toast's check looks like a
checkbox (AppToast); AppChip has no button semantics.


## Polish round 2: Money (timeline, settlements, settle up, expense sheet, receipts, recurring; payment notification shows "20.00 EUR": format with the currency), Chores (list, detail, creation, stats, zones), Calendar and shared calendars, the Pinwall board itself (cork stays there), plus app-wide motion and haptics consistency (you own the motion/haptic tokens; the others ask you before changing them)

Audited every Money, Chores, Calendar and board screen, sheet and dialog in the empty, lived-in, loading, offline and error states, light and dark, at 390 and 360 wide, in German, and at text scale 1.3 and 2.0 (197 shots, before and after). Fixes went to the root: a shared widget or token wherever a flaw repeated.

**Formatting, app-wide**
- Money follows the app language. `IntlLocaleScope` (`widgets/intl_locale_scope.dart`, mounted in `app.dart`) keeps `Intl.defaultLocale` on the app's locale, and `formatCurrency` formats through `NumberFormat.currency`: German reads "56,85 €", English "€56.85", letter symbols get a space ("CHF 12.00", "Ft 900"). Dates use skeletons (`MMMMd`, `MMMd`) instead of English patterns, so every screen that formats a date without a locale now follows the app's language.
- The payment notification no longer says "20.00 EUR". The server formats settlement amounts with the symbol (`services/money_format.go`) and also sends `amount_minor` and `currency`; the app renders them in the reader's language (`utils/notification_copy.dart`) and repairs the old "20.00 EUR" strings already in inboxes.

**Money**
- Timeline: each day is a `SliverMainAxisGroup`, so a date header pins only while its day is on screen instead of stacking up. Rows show the payer's initials in their member colour (`widgets/member_badge.dart`, shared with the calendar), first names ("Paid by Jonas", "You paid"), and no "Other" category.
- Settlements tab: one plain surface of rows instead of boxed cards; sentences say who pays whom from the reader's side ("Jonas paid you", "You pay Aylin"); amounts in the text colour, not orange; the one highlighted card is the payment that needs your confirmation.
- Settle up dialog: the amount once, "You pay Aylin" under it, equal-height buttons that stack at large text (`widgets/app_button_pair.dart`). The balance header stacks its Settle up button under the amount at large text.
- Expense sheet: category and payer chips wrap instead of clipping off the edge; the currency selector shows only the code, so the amount field keeps its width at large text; the split no longer shows "Total —" before there is an amount. Expense detail: the amount is the largest thing on the sheet.
- Recurring: rows on one surface with the amount on the right and "Monthly · Next: Dec 15 · Mira" under the name; pause and delete moved behind one menu; empty state says what recurring is for and offers "Add recurring" (the FAB steps aside while it shows).
- One error design for Money, Recurring, Chores and Calendar (`widgets/load_error_state.dart`): what failed, a reason, Retry.

**Chores**
- No "Households" button while the list loads or fails; the add button shows only over a list.
- Hero: no boxed icon; "Nothing due right now · 6 of 8 open chores are yours" instead of "You're clear · Carrying 6 of 8".
- Rows: red only when overdue, the accent only when due today; your own rows read bold instead of all orange.
- Detail: the state is a quiet line under the name instead of a black pill; dates drop the year when it is this year; "Undo the last turn"; Skip and Move to tomorrow keep equal heights and stack at large text.
- Add chore: Who, Order and weekday chips wrap; at large text the row labels sit above their chips instead of breaking a word ("Orde/r"); Supplies is named once; the zones sheet lines up with its title.
- Toast and hint copy without long dashes.

**Calendar**
- Agenda starts today. Month cells lost their outlines (today alone is filled). Meals say "4 servings", not "4 ppl". Recurring amounts carry their currency. The Busy tag is a rounded chip.

**Board**
- The note editor's colours and sizes wrap, so the editor no longer overflows on a 360 phone; sizes are standard chips. The empty board invites a first note instead of sending people back to the hub.

**Motion and haptics**
- Haptic vocabulary (`utils/haptics.dart`): `selection` for choosing among options (calendar view and day, Me/Everyone, Money tabs, note colour and size), `light` for small actions, `medium` for weight, `success` now medium instead of heavy, `failure` a firm heavy impact instead of the system buzz. 21 call sites played a haptic right before a toast that plays its own; they no longer do, and `test/structure/one_haptic_per_toast_test.dart` keeps it that way.
- Motion tokens: `MitlistAnimations.fast` (200 ms) and `easeMove` for in-place changes (folds, resizes, scrolls into view). The expense and chore sheets, the settlements tab, the calendar and the board use tokens instead of hard-coded durations and curves.

Left for a later round: the fairness strip still reads as a progress bar when one person did everything; the "Add a note" pill floats over the board as before; empty and error states still sit in an outlined box (shared `AppEmptyState`).
