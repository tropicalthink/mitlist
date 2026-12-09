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
