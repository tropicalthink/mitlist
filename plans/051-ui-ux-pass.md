# 051: UI/UX pass

Audit, 2026-12-09, at `740e999b`. No product code changed.

## How this was judged

The app ran in widget tests against fixtures recorded from the real Go backend at this commit. A seed script created a four-person household (Mira, Jonas, Aylin, Theo) with 5 lists (20, 7, 4, 9 and 16 items, some ticked), 8 chores, 12 expenses, a pending settlement, 6 recipes, a week of dinners and 6 pinwall notes. A second account had an empty household and a third had none. Every main screen rendered at 390x844 and 360x640, light and dark, English and German, with real fonts, plus loading, error and offline states and the main sheets. 107 screenshots are in `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/`, contact sheets in `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/sheets/`. The harness and seed script are in `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit-tools/` (not committed).

Labels: **seen** means visible in a screenshot. **code** means read in the source. **inferred** means a judgment not directly proven. A cold in-memory cache was used, so error and offline shots show the no-cache case, which is rarer than the warm-cache case.

## Verdict: the five things that hold the app back

1. **The most common job is the hardest to reach.** Adding to a shopping list happens on the list's last line, below every open item. A 20-item list needs a scroll before you can type. Every line is two rows tall because it repeats "Aylin Demir added this", so about 12 items fit on a phone screen.
2. **The primary action often looks disabled.** "Mark done", "Confirm" (settlement) and other success buttons render in greige (#988F80) with white text, while "Cancel" and "Decline" stay bright. People read grey as "you can't press this".
3. **Floating buttons cover the content they belong to.** Quick add, New list, Add chore, Add expense and Add recipe sit over list rows, empty-state buttons and settlement text on every tab, worst at 360x640 and in German.
4. **Screens default to the wrong view and bury what's due.** Chores opens on "Me (0)" with a full-screen "Nothing on you" card while the house has 8 chores. The meal plan opens on last Sunday with 21 "Add meal" rows. Home asks a four-person household to "Invite someone". A failed money load says "All square, $0.00".
5. **The design language fights legibility.** Uppercase buttons, Space Grotesk with wide tracking for body text, JetBrains Mono for names and numbers, a 2px box around almost everything and decorative cork boards make dense screens noisy and long words truncate ("Lindenstra...", "Weekly groc...", "Mittagesse n").

## Findings, ranked by impact on daily use

Size: S is under a day, M is a few days, L is a week or more.

### 1. List detail: the add line is at the bottom of the list (seen, code)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_list_groceries.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_list_scrolled.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/tall_list_groceries.png`.
- Problem: `ListAddLine` is "the list's last line" (`list_composer_bar.dart`). With 15 open items the first screen has no way to add. The onboarding tour (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/signedout_tour.png`) shows an always-visible "Add something..." field, so the app promises a composer the real list hides.
- Change: pin the composer above the bottom edge (and above the keyboard while typing), always visible, with suggestions opening upward. Keep the last-line affordance as a secondary entry. Typing and Return should keep focus for the next item (already true).
- Size: M. Files: `frontend/lib/screens/lists/list_detail_screen.dart`, `frontend/lib/widgets/list/list_composer_bar.dart`.

### 2. List lines are two rows tall because of attribution (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_list_groceries.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/de_list_groceries.png`.
- Problem: almost every item carries "Jonas Becker added this" (German: "Von Jonas Becker eingetragen"). In a shared grocery list who added the milk rarely matters; it halves density and pushes the note and amount into the same grey line. Amounts ("2 l", "500 g") sit under the name instead of next to it.
- Change: one row per item by default: amount as a leading muted token ("2 l Oat milk"), note as a second line only when present, attribution only on recently added items from someone else (for example "new, Jonas") or in the edit accessory. Target 16+ items per 844px screen.
- Size: S to M. Files: `frontend/lib/widgets/list/list_item_line.dart`.

### 3. Success buttons render grey and look disabled (seen, code)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_chore_detail.png` ("MARK DONE"), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_settlements.png` ("CONFIRM"), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_settle_from_home.png` ("CONFIRM" next to an orange "CANCEL").
- Problem: `AppButtonColor.success` maps to `colorScheme.tertiary`, which is `neutral500` (#988F80) in both themes (`app_button.dart` line 70, `theme.dart` lines 39 and 258). White on #988F80 is about 3.2:1, under WCAG AA for 14px text. The negative action is the most colourful thing in the dialog.
- Change: map success to `success600` (or simply primary) and make Cancel a ghost button. Audit every `AppButtonColor.success` call site.
- Size: S. Files: `frontend/lib/widgets/app_button.dart`, `frontend/lib/theme/theme.dart`.

### 4. Extended FABs cover content on every tab (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_home.png` (Quick add over the pinwall composer), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_lists.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_chores.png` (over "Theo Laurent's turn"), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_settlements.png` (over "Record this settlement after the payment is made"), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/de_chores.png` ("AUFGABE HINZUFÜGEN" hides the empty state's "ALLE AUFGABEN" button), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/de_lists.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/small_recipes.png`.
- Problem: wide uppercase extended FABs (about half the screen width) with no bottom padding added to the scroll views under them.
- Change: add FAB clearance to every scroll view, collapse the FAB to an icon on scroll, and drop it where the screen already has a create button (the chores and lists empty states). On Home, Quick add duplicates the "Needs you" buttons and the inline pinwall composer; consider moving Quick add into the bottom bar as a centre action instead.
- Size: M. Files: `frontend/lib/screens/home/household_hub_screen.dart`, `frontend/lib/screens/lists/lists_screen.dart`, `frontend/lib/screens/chores/chores_screen.dart`, `frontend/lib/screens/money/expenses_screen.dart`, `frontend/lib/screens/recipes/recipes_screen.dart`.

### 5. Chores opens on an empty "Me" view (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_chores.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_chores_everyone.png`.
- Problem: with 8 chores in the house the tab opens on "Me (0)" and a card filling most of the screen says "Nothing on you right now" plus a button to see everyone's chores. Completing someone else's chore, swapping turns or seeing what's overdue all need a tap first.
- Change: open on "Everyone" when "Me" is empty, or merge them: my chores first, then "Rest of the house" below. Replace the giant empty card with a one-line "Nothing on you" row.
- Size: S. Files: `frontend/lib/screens/chores/chores_screen.dart`.

### 6. Chore rows and detail read like code (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_chores_everyone.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_chore_detail.png`.
- Problem: each row stacks three lines of glyph-coded metadata ("Daily ■ Aylin Demir's turn → Theo Laurent ▢ kitchen") plus initials and a date. The detail sheet shows names and dates in JetBrains Mono in a bordered key-value table; "Move to tomorrow" is cut off below the fold, and "Mark done" is the grey button from finding 3.
- Change: row = name, then one line "Aylin · due Thu" (overdue in the error colour). Next-up and zone go to the detail. Detail sheet: a big "Mark done" first, then "Skip" and "Move to tomorrow" side by side, then details in the body font. Use first names inside a household.
- Size: M. Files: `frontend/lib/screens/chores/chores_screen.dart`, `frontend/lib/sheets/chore_detail_sheet.dart`.

### 7. Money timeline is one boxed card per expense (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_money.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_add_expense_tall.png`.
- Problem: each expense is a 2px-bordered card under its own date header, so about 3.5 expenses fit on a screen. The balance card is a narrow centred box and has no "Settle up" action; settling lives on a second tab whose suggested-payment card is mostly whitespace.
- Change: a flat list grouped by day (date header, then rows: payer initials, description, amount, "you owe 16.09" line). Balance header full width with a "Settle up" button that opens the record-settlement dialog preselected. This is where Splitwise is the right reference, not an anti-reference.
- Size: M. Files: `frontend/lib/screens/money/expenses_screen.dart`, `frontend/lib/screens/money/widgets/`.

### 8. A failed money load claims "All square, $0.00" (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/error_money.png`.
- Problem: with no cache and a server error, the balance card says "All square. No one needs to pay anyone right now. $0.00", in dollars for a euro household, directly above "Couldn't load expenses". That is wrong information about money.
- Change: show the balance card's skeleton or an explicit "Balance unavailable" until a summary has loaded once; never fall back to a default currency.
- Size: S. Files: `frontend/lib/screens/money/expenses_controller.dart`, `frontend/lib/screens/money/expenses_screen.dart`.

### 9. Home asks a four-person household to invite someone (seen, code)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_home.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/tall_home.png`.
- Problem: the "Get the house going, 4 of 5 done" checklist stays open with a large "Invite someone" button. The step is done when `group.memberCount > 1` (`onboarding_card.dart` line 84), but `GET /groups` at this commit sends no `member_count`, so the count defaults to 1. The same checklist pushes Pinwall and Activity below the fold.
- Change: send `member_count` from the groups endpoint (or read the members list), and retire the checklist once the household is in use.
- Size: S. Files: `frontend/lib/widgets/hub/onboarding_card.dart`, the group list handler under `backend/internal/api/handlers/group.go`.

### 10. Pinwall notes on Home show "Member" instead of a name (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/tall_home.png`.
- Problem: notes by Jonas, Aylin and Theo read "Member · today"; only Mira's read "You". The activity feed on the same screen names everyone. Cause not traced (inferred: the note author lookup misses the members the activity feed uses).
- Change: resolve authors from the same member source as the activity feed; show first names.
- Size: S. Files: `frontend/lib/widgets/hub/pinwall_section.dart`, `frontend/lib/widgets/pinwall/`.

### 11. Meal plan opens on the past and shows 21 empty slots (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_meal_plan.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/de_meal_plan.png`.
- Problem: the week starts on last Sunday, each day shows Breakfast, Lunch and Dinner rows with "Add meal" even when the household only plans dinners, so tonight's meal is three screens down. In German the slot labels break mid-word ("Mittagesse / n", "Abendesse / n") and the week header stays English ("Dec 6, 2026").
- Change: start at today, show only planned meals plus one "Add" per day, and let the household pick which slots it plans. Give the slot label a flexible width and format dates with the locale.
- Size: M. Files: `frontend/lib/screens/meal_plans/meal_plan_screen.dart`.

### 12. Dates and names are not localized or personal (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/de_money.png` ("December 7" under German UI), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/de_meal_plan.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_chores_everyone.png`.
- Problem: some date headers bypass the locale. Full names ("Aylin Demir") appear everywhere inside a household where first names are the norm.
- Change: route every date through `DateFormat` with the active locale; show first names, falling back to the full name only when two members share one.
- Size: S. Files: `frontend/lib/screens/money/expense_format.dart`, `frontend/lib/screens/meal_plans/meal_plan_screen.dart`, a shared member-name helper.

### 13. Titles truncate on the most important screens (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_home.png` ("Lindenstra..."), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_list_party.png` ("Party on Saturd..."), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_notifications.png` ("Notificat..."), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_groups.png` ("My Househ..."), `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/de_home.png` ("Lindens...").
- Problem: a 28px Space Grotesk title shares the bar with three or four icons (calendar, bell, avatar, overflow). The household name on Home is cut at "Lindenstra" at 390 width.
- Change: smaller title (20 to 22px) or a two-line large title that collapses on scroll; move the bell and avatar out of every tab's bar (see finding 15).
- Size: S. Files: `frontend/lib/widgets/mitlist_app_bar.dart`, `frontend/lib/widgets/shell_trailing_actions.dart`.

### 14. List cards truncate their own counts (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_lists.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/dark_lists.png`.
- Problem: card footers read "15 ...", "4 I...", "7 I..." next to a cart icon, a plus and a menu. Three icon-only controls per card, and the one number that matters is cut.
- Change: footer = "15 to buy" in full; keep one "+" (add to this list) and move the rest into a long-press menu.
- Size: S. Files: `frontend/lib/screens/lists/lists_screen.dart`.

### 15. Navigation splits the app into tab and non-tab worlds (seen, code)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_home.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_calendar.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_you_tall.png`.
- Problem: five tabs (Home, Chores, Kitchen, Money, Lists) with Lists last, although it is the most frequent job. "Kitchen" and "Lists" use near-identical list icons (`queueList`, `listBullet`). Calendar and You are full-screen routes outside the shell, reached from small top-bar icons, so the bottom bar disappears there. The bell and avatar repeat on every tab.
- Change: order tabs by frequency (Home, Lists, Chores, Money, Kitchen), give Kitchen a utensils icon, and move Calendar into Home (a "This week" strip) or into the tab set in place of a less-used tab. Keep one avatar entry on Home only.
- Size: M. Files: `frontend/lib/router.dart` (`BottomNavScaffold`), `frontend/lib/widgets/mitlist_bottom_nav.dart`, `frontend/lib/widgets/icons.dart`.

### 16. First run greets a solo household with a calendar-sharing tour (seen, code)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/firstrun_home.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/firstrun_lived_home.png`.
- Problem: the first Home visit of someone alone in a new household dims the screen with "New: see when everyone's around. Open the calendar." There is no "everyone" yet; the useful next step (invite, create the first list) is under the overlay.
- Change: hold the calendar tour until the household has at least two members and has been used for a few days.
- Size: S. Files: `frontend/lib/services/calendar_tour.dart`.

### 17. Notifications are one large card each and not grouped (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_notifications.png`.
- Problem: three "Hardware store updated" cards in a row, each about 130px tall, and the one that needs action ("Settlement to confirm") sits last with no inline Confirm.
- Change: compact rows, group repeated list updates ("Theo, Aylin and Jonas added 3 items to Hardware store"), put actionable items first with their action inline.
- Size: M. Files: `frontend/lib/screens/notifications/notifications_screen.dart`.

### 18. The list item edit accessory overflows (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_list_inline_edit.png`.
- Problem: the pinned row shows a stepper, a tag icon, a "$" icon, a truncated note chip ("the gree...") and a camera, with more controls cut off at the right edge. Two icons have no visible meaning.
- Change: two rows: amount stepper and unit on top, then labelled chips (Price, Note, Photo, Delete) that wrap.
- Size: S. Files: `frontend/lib/widgets/list/list_item_edit_accessory.dart`.

### 19. You mixes settings with developer and data tools (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_you_tall.png`.
- Problem: 25 rows in one scroll, including "Improve offline handwriting OCR", "Export OCR training data", three expense export formats and a calendar export. Household management (members, invite, leave) is not here at all; it lives behind the household name on Home.
- Change: group as Household, Preferences, Data, About. Move OCR training behind an "Advanced" row or a debug flag, merge the expense exports into one "Export" sheet, and add the household section.
- Size: S to M. Files: `frontend/lib/screens/you/account_screen.dart`.

### 20. Dialogs and small copy (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_settle_from_home.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/signedout_login.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/signedout_signup.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/tall_recipe_detail.png`.
- Problems: dialog titles are forced uppercase ("RECORD SETTLEMENT", `app_dialog.dart` line 100) and end with "Press back to close", which a touch user cannot act on. The login password hint is a row of dots that reads as a prefilled password. Sign-up demands an uppercase letter, a digit and a special character, which costs sign-ups and buys little over a length rule. Recipe detail puts Delete in the app bar next to Share, one mis-tap from data loss, and shows an "Updated" row nobody needs.
- Change: sentence-case titles, drop "Press back to close", use "Password" as the hint, require length only (12+, checked against a breached list server-side if wanted), move Delete into the overflow menu with a confirm.
- Size: S each. Files: `frontend/lib/widgets/app_dialog.dart`, `frontend/lib/screens/auth/login_screen.dart`, `frontend/lib/widgets/password_requirements.dart` with the backend rule in `backend/pkg/validation/`, `frontend/lib/screens/recipes/recipe_detail_screen.dart`.

### 21. Pinwall board is hard to read on a phone (seen)
- Screens: `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_open_board.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/tall_home.png`.
- Problem: the board opens zoomed out with notes cut at the screen edges; rotated notes in small type on cork. On Home the inline board plus composer takes a full screen of height for six short notes.
- Change: default to a readable zoom with notes laid out in a column on phones (keep the free board on tablets), and show the two newest notes on Home with "All notes".
- Size: M. Files: `frontend/lib/screens/pinwall/pinwall_board_screen.dart`, `frontend/lib/widgets/hub/pinwall_section.dart`.

### Smaller notes
- Error states repeat themselves: a red "Couldn't refresh, tap to retry" banner above a card saying the same thing (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/error_lists.png`). Error Home drops the app bar entirely (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/error_home.png`). Pick one.
- The onboarding "Have an invite code?" placeholder looks like a real code ("SUNNY-TACO-X7WM2K9PQ6R8S", `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/nogroup_onboarding.png`). Use "e.g. SUNNY-TACO-..." in a muted style.
- The Kitchen header tiles truncate their subtitles ("Group your r...", "7 meals this ...", `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_recipes.png`).
- Dark list cards use fully saturated rust and teal fills (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/dark_lists.png`); tone them down to tinted surfaces.
- The list menu puts "Uncheck all", "Clear list" and "Delete" in one flat list (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_list_menu.png`); separate destructive items.
- Money expenses seeded with free-text categories ("Groceries") all render as "Other" (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_money.png`). Inferred harmless (the app sends its own category keys), but an import or API client gets no category at all.

### Tap counts for common jobs (code and seen)

| Job | Today | Proposed |
| --- | --- | --- |
| Add an item to the groceries list | Lists tab, card "+" (2 taps), or open list then scroll to the end | Lists tab, open list, type (composer always visible) |
| Tick an item | open list, tap box | same |
| Add an expense | Money tab, Add expense, amount, description, save (4 taps + typing) | same, plus Home "Settle up" and Quick add kept |
| Complete someone's chore | Chores tab, "Everyone", tap row, Mark done (4) | Chores tab, tap box (2) |
| Settle what you owe | Home "Settle", Confirm (2), but Confirm looks disabled | same with a coloured Confirm |
| Switch household | tap household name on Home, pick (2) | same |

## The design system and PRODUCT.md, critiqued

Keep:
- **The warm palette and one strong orange.** It is distinctive and the light theme is pleasant. Keep orange for the one primary action per screen.
- **The 8-point spacing scale and the tokens.** They are sound; most problems are in how components use them.
- **"What's due, clearly" and "short sessions, reliable state"** in PRODUCT.md. They are the right principles; the app breaks them (findings 1, 5, 11), the principles are fine.
- **Space Grotesk for headings.** It carries the brand.

Change:
- **Uppercase buttons (`AppButton._displayText`) and uppercase dialog titles.** Uppercase lowers word-shape recognition, widens labels by about 15% (the German FABs show the cost) and makes every button shout, so nothing is primary. Use sentence case everywhere. This also removes the test trap noted in memory.
- **Space Grotesk for body text.** Its wide letterforms plus 0.25 to 0.5 letter-spacing make lists and German strings long and cause most of the truncation in finding 13. Use a neutral text face for body and list items (Inter, or the platform font) with 0 tracking, and keep Space Grotesk for titles and numbers.
- **JetBrains Mono for values.** Mono suits amounts in columns. It does not suit names, dates and labels ("Whose turn: Aylin Demir", "Dec 16, 2026"). Restrict mono to tabular money.
- **"2px outlines on everything."** When every card, chip, field and button has the same 2px black border and offset shadow, borders stop meaning "this is a thing you can act on". Lists of rows (expenses, chores, notifications, ingredients) should be flat rows separated by hairlines inside one surface; keep the 2px border and shadow for primary buttons and one hero card per screen.
- **Square corners as a rule.** The app already breaks it: filter chips, segment buttons, toggles and the bottom-nav selection are rounded (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_lists.png`, `/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/lived_money.png`). Pick one rule. Proposal: square containers, fully rounded chips and toggles, which is what the app already does in practice.
- **`success` as taupe.** `tertiary` should not double as the success colour (finding 3).
- **Material Icons as "placeholders".** `AppIcon` says SVGs would replace them; that never happened, and Kitchen and Lists share near-identical icons. Either commit to a curated icon set (Phosphor or Lucide fit the brand) or keep Material and fix the duplicates.
- **"Warmth without decoration" versus the cork board.** PRODUCT.md rejects decoration, yet the welcome, sign-in, onboarding and pinwall are skeuomorphic cork with tape, pins and rotated notes. On the welcome and onboarding screens it works as personality. On the pinwall it hurts reading (finding 21). Rewrite the principle honestly: "decoration only where people are not reading or acting", which keeps the welcome boards and flattens the working pinwall on phones.
- **Splitwise as an anti-reference.** PRODUCT.md names "Splitwise's softness" as something to avoid. For the money screen Splitwise's information density and its "settle up" placement are the benchmark mitlist falls short of. Keep the anti-reference for its look, add it as a reference for money structure.
- **"One primary action per screen."** A good rule the app does not follow: Home shows Settle, Open, Open, Invite someone, Pin it and Quick add at once. Make it testable: one solid orange button per screen, everything else outline or ghost.
- **The sheet-versus-page threshold (more than 3 sections or 6 fields means a page).** Keep it, but count what is visible: the expense sheet passes because it folds options (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_add_expense_tall.png`), while the chore detail sheet has 4 sections and 3 actions and its last action is cut off (`/tmp/claude-1000/s/338431829971/scratchpad/ux-audit/act_chore_detail.png`). Add "no action below the fold in a sheet" as a second rule.
- **Missing from PRODUCT.md:** content density targets (items per screen for lists, chores, expenses), a naming rule (first names inside a household), a localization rule (every date through the locale, layouts checked at 360 wide in German), and FAB rules (clearance, collapse on scroll, never over an empty state's button).

## Work packages

Three packages, grouped by code area so two agents never touch the same files. Lists and grocery screens go last because other agents are changing list sync and grocery code now.

### Package A: design system and shell (first)
Findings 3, 4 (clearance and collapse behaviour in a shared FAB widget), 12, 13, 15, 20 (dialog and button parts), plus the design-system changes: sentence-case `AppButton` and `showAppDialog`, body text face and tracking, mono limited to money, success colour, chip and corner rule, icon duplicates, tab order and icons.
Files: `frontend/lib/theme/`, `frontend/lib/widgets/app_button.dart`, `app_dialog.dart`, `mitlist_app_bar.dart`, `shell_trailing_actions.dart`, `mitlist_bottom_nav.dart`, `icons.dart`, `frontend/lib/router.dart` (`BottomNavScaffold`), a date and member-name helper, `AGENTS.md` and `PRODUCT.md` design sections. Size: L. Expect many test-finder updates (uppercase labels).

### Package B: Home, Chores, Money, Kitchen, notifications, You, onboarding
Findings 5, 6, 7, 8, 9, 10, 11, 16, 17, 19, 21 and the recipe and sign-up parts of 20.
Files: `frontend/lib/screens/home/`, `frontend/lib/widgets/hub/`, `frontend/lib/screens/chores/`, `frontend/lib/sheets/chore_detail_sheet.dart`, `frontend/lib/screens/money/`, `frontend/lib/screens/meal_plans/`, `frontend/lib/screens/recipes/recipe_detail_screen.dart`, `frontend/lib/screens/notifications/`, `frontend/lib/screens/you/account_screen.dart`, `frontend/lib/services/calendar_tour.dart`, `frontend/lib/screens/pinwall/`, `frontend/lib/screens/auth/`, and the group list handler for `member_count`. Size: L. Can start after Package A's button and dialog changes land, or in parallel if it avoids those widgets.

### Package C: lists and shopping (last)
Findings 1, 2, 14, 18 and the list menu note.
Files: `frontend/lib/screens/lists/`, `frontend/lib/widgets/list/`, `frontend/lib/screens/shopping/`. Size: M to L. Start after the list-sync and grocery agents (areas 3, 4, 7, 15) have merged, and rerun the screenshot harness on the result.
