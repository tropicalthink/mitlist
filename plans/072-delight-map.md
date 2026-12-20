# 072 map: where every moment goes

Companion to plans/072-delight.md. Made 2026-12-20 by three read-only passes over `frontend/lib` (one per area), then spot-checked. Line numbers are from new-main-fr at 72655e1c5 and will drift; search for the function named beside each.

## What the map says, in short

- **Size:** about 335 rows across 3 areas: every tick, add, save, payment, chore, cook, note and housemate event, with today's feedback and its tier.
- **Most of today's feedback is the ledger the plan wants gone.** About 70 success toasts say what the screen already shows ("Saved", "Added", "N added"); they become the moment on the thing itself, or go. Every error toast and every Undo toast stays: they are function.
- **Haptics are mostly Touch already.** Of 124 direct calls, nearly all become tier 0 selection behind the director; about a dozen become the Done haptic on the motion's contact frame.

## Found while mapping (checked in the code)

These are wrong today, whatever happens to plan 072:

1. **A housemate joining buzzes your phone** (`widgets/list/list_household_lines.dart:400`). Owner, 2026-12-20: keep it; it is the one exception to "only your own hand buzzes".
2. **`Haptics.success()` is the same as `Haptics.medium()`** (`utils/haptics.dart:25,28`, both `mediumImpact`): success has no feel of its own.
3. **Double haptics on one act:** approving a payment (`screens/money/expenses_screen.dart:426` then `:435`), undo/redo (`list_detail_screen.dart:1259` plus the toast's own), clearing a reminder (`:1557` plus its toast), opening then switching households (`household_hub_screen.dart:467`, `:601`).
4. **Silent successes:** deleting an expense, deleting a chore (on Chores and from a calendar day), Check all, clearing ticked items, finishing cook mode's last step, posting a pinwall note.
5. **A housemate's tick is invisible:** only their adds grow in (`_noticeHousemateAdds`); a tick, an edit or a cleared list from someone else just changes.
6. **Whole-screen rebuilds for one row:** a row flash (`list_detail_screen.dart:1066`), every tick on the shopping trip (`shopping_trip_screen.dart:562`), a chore settling (`chores_screen.dart:1051`). These are the first perf work of phase 0: a moment must never cost a screen rebuild.
7. **Tier mismatches:** marking a meal cooked uses the selection haptic (`meal_plan_screen.dart:760`); the chore detail haptic fires after its network fetch (`chores_screen.dart:885`), so it lands late.
8. **Two answers to one act:** "Fill empty dinners" shows a sheet and an undo toast (`meal_plan_screen.dart:~532`).
9. **A failed cook record is swallowed** (`cook_mode_screen.dart`, `catch (_) {}` near the finish): the person is told nothing.
10. The balance count-up uses a curve (`expense_balance_card.dart:99`): the first `RollingFigure` to replace.

Corrected from the passes: pinwall live updates do exist (`repositories/pinwall_repository.dart` handles `pinwall:post_*`); the pass on Kitchen and Pinwall only looked in the screens. `AnimatedCheckToggle` plays no haptic.

## For the owner

- Words: each area's rows propose lines in the grandma voice. They are drafts; the final wording is written per language in phase 1 of each area.

---

## Lists and Home

Base for every path: `/home/whtvrboo/Desktop/dev/mitlist/frontend/lib/`. Area covers `screens/lists`, `widgets/list`, `screens/home`, `widgets/hub`, `screens/auth/cold_start_screen.dart`, `screens/shopping`, and `screens/scanner`. Tiers follow plan 072 (0 Touch, 1 Done, 2 Closed, 3 Together, 4 Keepsake). Line numbers come from grep and short reads; the names of Drift columns and providers marked "unverified" were not opened.

### Moments
| Where (file:line) | Action / event | Today | Tier · moment · piece | Words | Risk |
|---|---|---|---|---|---|
| `screens/lists/list_detail_controller.dart:940-994` `toggleItem`, called from `list_detail_screen.dart:904` | Tick a line | Checkbox flips via `AnimatedCheckToggle` (`widgets/animated_check_toggle.dart:28-36`); settle timer `:950-959`; `Haptics.light` at `list_detail_screen.dart:912` only when no undo toast | 1 Done · ink tick on the row, then settle · InkStroke + SettleMove | None (line settles); undo toast keeps "Checked {name}" | One ticker per row; `_notify()` rebuilds the screen; scope the stroke to the one row with a RepaintBoundary |
| `list_detail_controller.dart:1019-1039` `_setAllChecked`, `list_detail_screen.dart:929` `_completeAll` | Check all (menu) | Nothing: no haptic, no toast, rows fold silently | 2 Closed (when open count reaches 0) · one ink line under the list · ClosingLine | "That's the lot. {n} things, nothing left." | Many rows change in one write; one moment, not N strokes |
| `list_detail_controller.dart:1041-1045` `_noteTicked`, `:1812` reorder | Ticks recorded for the shop | Stored in `_tickedAt`, not shown | none (feeds the Closed line's "who got what") | n/a | Keep it a plain map |
| `list_all_done_panel.dart:34-104`, mounted at `list_detail_screen.dart:2057-2067` | Last open item ticked | Panel fades in (`TweenAnimationBuilder`, medium) with "Clear checked" and "Split this shop?" | 2 Closed · ink line drawn under the whole list · ClosingLine (panel becomes its surface) | "That's the lot. {n} things." (split offer keeps its own button) | Fade is cheap; keep only one Closed per list visit |
| `list_detail_screen.dart:944-1023` `_addItem` (`:965` haptic) | Type + enter | Haptic, row grows in (`_entering` → `ListLineMotion`, `list_line_motion.dart:56-107`), scroll-to (`_reveal`), composer clears | 1 Done · the line flies from the composer to its place (SettleMove) · picture lands a beat later | None | Keep `_reveal` off the screen-level setState; flight must not relayout the list |
| `list_detail_screen.dart:1028-1056` `_addSeveral` | Paste or dictate several items | Info toast "{n} items added" (`:1046`) while the lines are already visible | 1 Done burst → one moment (tempo collapse) · drop the toast | Drop (repeats the screen) | Fires per name; coalesce to one moment |
| `list_detail_screen.dart:529-538` `_addStaple` (haptic `:536`), `widgets/list/staple_chips.dart:98-102` | Tap staple chip | Haptic + chip fade-in (`fast`, easeEnter) | 1 Done · SettleMove of the chip's line into the list · InkStroke on the new line | None | Double haptic if an info toast also shows (see Haptics table) |
| `list_detail_screen.dart:1147-1170` `_addRestockSuggestion` (haptic `:1163`) | Tap a running-low suggestion | Haptic + grow-in + possible info toast | 1 Done · same flight as add · ink on the line | None | `setState` at `:1159` rebuilds the screen |
| `widgets/list/running_low_lines.dart:127-157` | Running-low line leaves on dismiss | `easeMove` slide, fast | 0 Touch · keep the slide, use SettleMove | None | Animates per row on each rebuild |
| `list_detail_screen.dart:1062-1076` `_reveal(flash)`, `:1066` `setState(_flashId)` | New or found line flashes for 900 ms | Whole-screen setState | 1 Done · the flash becomes the ink-dry effect on that row only | None | `setState` on the whole screen is the main cost; move to a per-row notifier |
| `list_detail_screen.dart:1135-1145` `_reportAddOutcome` | Add a line already on the list | Info toast "already on the list" (`:1144`) | Keep the toast (warning about a no-op) | Keep: "Milk is on the list already." | Low |
| `list_detail_screen.dart:1173-1216` `_clearItems` | Clear checked or clear all (dialog `:1179`) | Dialog for clear-all only; no toast on success; error toast `:1211` | 2 Closed · for clear-checked: the rows fall away with a ClosingLine · for clear-all: keep the dialog | "Cleared. The rest is still here." | Removing many rows at once: one moment |
| `list_detail_screen.dart:1218-1252` `_deleteItem` / `_offerUndo` | Swipe delete | Undo toast (`AppToast.undo`, `:1244`) with "Removed {name}" | Keep the undo toast; no moment | Keep | Undo must still work; no haptic from call site |
| `list_detail_screen.dart:1256-1300` `_undoOrRedo` (haptic `:1259`) | App-bar undo / redo | Haptic + success toast (`:1286`) | 1 Done · undo plays the same moment backwards (law 4) · drop the haptic | "Restored {n} items." (keep) | Double haptic |
| `list_detail_screen.dart:1388-1425` `_generateExpense` | "Split this shop?" / generate | Success toasts `:1398`, `:1413`, `:1418` | 2 Closed · ClosingLine with the amount and names; keep the action | "Split {total} between {names}." | Low |
| `list_detail_screen.dart:1509-1529` `_pickReminder` | Set a list reminder | Success toast with formatted time (`:1521`) | 0 Touch: keep toast, no moment | Keep | none |
| `list_detail_screen.dart:1533-1550` `_toggleNotify` | "Notify me" switch | Info toast (`:1541`) | 0 Touch: keep | Keep | none |
| `list_detail_screen.dart:1552-1567` `_clearReminder` (haptic `:1557`) | Clear reminder | Haptic + info toast (`:1560`) | 0 Touch: drop the call-site haptic (toast plays its own) | Keep | Double haptic |
| `list_detail_screen.dart:1677-1685` `_onReorder` → `list_detail_controller.dart:1811-1812` (haptic) | Drag a line | Haptic in the controller; no visual beyond the drag | 1 Done · SettleMove on drop, haptic on contact | None | The reorder writes N positions; one moment |
| `widgets/list/list_household_lines.dart:381-408` `_onMemberJoined` (haptic `:400`) | Housemate joins (SSE `member:joined`) | Haptic, refresh, badge grows in | 3 Together + First · their ink arrives in the roster (InkArrival) · no haptic (someone else's hand) | "{Name} is in. Coffee is on the list." | Remove the haptic; `boardMembersProvider` invalidate runs once per join |
| `list_household_lines.dart:356` `AppToast.info` "Just me" | "Just me" | Toast + mark done | Keep | Keep | none |
| `providers` / `repositories/list_repository.dart:3442-3500` `_handleSseEvent` (`list:item_updated`, `list:item_deleted`, `list:items_cleared`, `list:items_reordered`) | Housemate ticks or edits (not adds) | Silent refetch; the row just changes | 3 Together · their ink draws the stroke on the row, first name beside it for a moment (no haptic) | "Sam got the milk." | Burst: coalesce in the director; `_noticeHousemateAdds` (`list_detail_screen.dart:441-454`) runs on every notify, O(n) |
| `list_detail_screen.dart:441-456` `_noticeHousemateAdds` | Housemate adds | Grow-in only | 3 Together · InkArrival for adds | "{Name} added {item}." | Runs on every notify; keep it cheap |
| `screens/shopping/shopping_trip_screen.dart:550-590` `_toggleItem` (haptic `:561`, setState `:562`) | Tick on the trip | Haptic, whole-screen setState, error toast `:587` | 1 Done · InkStroke in the person's ink · per-row notifier | None | setState rebuilds the trip per tick |
| `shopping_trip_screen.dart:596-637` `_finishTrip` (toast `:621`) | Trip finished | Success toast with total and "Add expense" action | 2 Closed · ClosingLine with total, keep the action button | "That's the shop. {n} things, {total}." | Fold (`_leaving`) runs with setState |
| `shopping_trip_screen.dart:666-670` `_createList` (haptic `:667`) | Create list from empty trip | Haptic | 0 Touch · selection | none | none |
| `screens/auth/cold_start_screen.dart:132-137` `_addLines` (haptic `:134`) | Add a line (first run) | Haptic, `_keepLines` writes | 1 Done · the line flies to the list (SettleMove) · First line: "Your first line." once | "Your first one is on." (first only) | `_keepLines` writes per add; keep it off the frame |
| `cold_start_screen.dart:271-296` `_syncToList` | Lines written to the real list | Invisible | none (background) | none | Writes queue on `_writes` |
| `cold_start_screen.dart:308-311` `_back` (haptic `:309`) | Back arrow held | Selection haptic | 0 Touch · keep | none | none |
| `cold_start_screen.dart:313-316` `_checkAll` | Check all (menu) | No haptic, no feedback | 2 Closed · the check-all ink line | "Ticked. Nothing left to do." | none |
| `cold_start_screen.dart:318-330` `_clear` | Clear list | No feedback | 0 Touch (no moment; a clear is a removal) | none | none |
| `screens/home/household_hub_screen.dart:128-136` `_onLiveEvent` | Member joined, left, removed; SSE resync | Refresh of groups and hub repo; no visible cue | 3 Together + First · a new feed line, InkArrival in the header | "{Name} moved in." | Refresh runs on every event; coalesce |
| `household_hub_screen.dart:465-467` `_openHouseholdSwitcher` (haptic `:467`) | Open household switcher | Light haptic | 0 Touch · selection | none | none |
| `household_hub_screen.dart:597-603` household row tap (haptic `:601`) | Switch household | Selection haptic | 0 Touch · keep | none | none |
| `widgets/hub/needs_you_section.dart:537-560` `_complete` chore (toast `:547`, errors `:554`, `:560`) | Complete a chore from Home | Undo toast "Done: {chore}" | 1 Done · the card row settles in the chore's own ink; "Next: {name}, {day}" once the next turn is known · keep the Undo toast | "Next: Mira, Thursday." | Row lives in a sliver list; keep it per-row |
| `needs_you_section.dart:569-600` `_settle` (haptic `:574`, toast `:597`) | Record a settlement | Haptic before the dialog; success toast | 1 Done · RollingFigure of the balance; toast dropped if the row settles | "{Name} is square." | none |
| `needs_you_section.dart:609-625` `_confirmPayment` (toast `:619`) | Confirm a payment someone made | Success toast with name and amount | 1 Done on own tap (their ink stays); drop the toast · a 3 Together line when a payment to you arrives | "Sam paid you €20." | none |
| `needs_you_section.dart:698` row tap (haptic) | Tap a Home row | Light haptic | 0 Touch · keep | none | none |
| `needs_you_section.dart:761-773` `_ZeroState` | Nothing needs you | Static text | 2 Closed · reassurance line (once per visit) | "Everything is handled to Sunday." | Derive from real data only |
| `widgets/hub/pinwall_section.dart:129` `Haptics.light();` (no `unawaited`) | Open the pinwall board | Haptic | 0 Touch · keep, add `unawaited` | none | none |
| `screens/scanner/scan_review_screen.dart:431-447` (`AppToast.error`, `success` `:442`, `info` `:444`, `:447`) | Add scanned items to a list | Toasts "{n} added", "{n} already on the list" | 2 Closed · ClosingLine "Nine things went on Groceries." · the already-on-list words stay as a quiet line | "Nine things went on Groceries." | Per-item flight: one moment, not N |
| `screens/scanner/invite_qr_scan_screen.dart:52` `Haptics.success()` | QR invite read | Success haptic, pop | 3 Together · keep the success haptic (own act) | none | none |
| `screens/scanner/live_smart_capture_screen.dart:160` (sample throttle 450 ms), `:281`, `:454` | Live capture found lines | AnimatedSwitcher and AnimatedContainer | 1 Done · a found-line ink mark (only when a line is confirmed) | none | Per-frame camera work; no moment per sample |
| `widgets/list/list_scan_launcher.dart:78`, `screens/scanner/document_photo_reader.dart:81` | Scan failed | Error toast | Keep (error) | Keep | none |
| `widgets/hub/quick_add_sheet.dart:33` | Open quick add | Light haptic | 0 Touch · selection | none | none |
| `screens/lists/lists_screen.dart:423`, `:435`, `:444`, `:529`, `:1490` | Suggested list, chip, tap | Light haptics | 0 Touch · keep | none | none |
| `lists_screen.dart:1184` `_showActions` | Long-press card | Medium haptic | 0 Touch · lighten to selection | none | none |
| `lists_screen.dart:892`, `:926` `ListEntrance` | Lists enter on screen | Staggered entrance | Keep (motion, not a moment) | none | Stagger over 500-line lists |
| `widgets/list/list_item_edit_accessory.dart:147`, `:171` | Amount stepper | Light haptics | 0 Touch · selection | none | none |

### Haptics and toasts today
Haptics and toasts are listed with line numbers. "Becomes": keep = keep as is, tier = kept at that tier, drop = removed, moment = replaced by a moment.

| file:line | call | becomes |
|---|---|---|
| `screens/lists/list_detail_screen.dart:536` | Haptics.light (staple) | tier 1 Done (keep one haptic per add) |
| `list_detail_screen.dart:912` | Haptics.light (tick) | tier 1 Done (InkStroke contact) |
| `list_detail_screen.dart:965` | Haptics.light (add) | tier 1 Done (flight contact) |
| `list_detail_screen.dart:1163` | Haptics.light (restock add) | tier 1 Done; drop if the info toast also shows |
| `list_detail_screen.dart:1259` | Haptics.light (undo/redo) | drop: the undo moment plays its own |
| `list_detail_screen.dart:1557` | Haptics.light (clear reminder) | drop: toast at `:1560` plays its own |
| `list_detail_controller.dart:1812` | Haptics.light (reorder) | tier 1 Done (on drop) |
| `list_item_edit_accessory.dart:147`, `:171` | Haptics.light (stepper) | tier 0 selection |
| `lists_screen.dart:423`, `:435`, `:444`, `:529`, `:1490` | Haptics.light | tier 0 keep |
| `lists_screen.dart:1184` | Haptics.medium | tier 0 selection |
| `list_household_lines.dart:400` | Haptics.light (housemate joined) | drop (someone else's hand) |
| `shopping_trip_screen.dart:561` | Haptics.light (tick) | tier 1 Done |
| `shopping_trip_screen.dart:667` | Haptics.light (create list) | tier 0 keep |
| `cold_start_screen.dart:134` | Haptics.light (add line) | tier 1 Done |
| `cold_start_screen.dart:309` | Haptics.selection (back) | tier 0 keep |
| `household_hub_screen.dart:467` | Haptics.light (switcher) | tier 0 selection |
| `household_hub_screen.dart:601` | Haptics.selection (switch household) | tier 0 keep |
| `needs_you_section.dart:574`, `:698` | Haptics.light | tier 0 keep |
| `widgets/hub/quick_add_sheet.dart:33` | Haptics.light | tier 0 keep |
| `widgets/hub/pinwall_section.dart:129` | Haptics.light (no unawaited) | tier 0 keep; add unawaited |
| `screens/scanner/invite_qr_scan_screen.dart:52` | Haptics.success | tier 3 keep |
| `list_detail_screen.dart:1046` | AppToast.info "{n} items added" | drop (lines visible) |
| `list_detail_screen.dart:1144` | AppToast.info "already on the list" | keep |
| `list_detail_screen.dart:1244` | AppToast.undo (delete) | keep |
| `list_detail_screen.dart:1286` | AppToast.success (undo restored) | keep (words), drop call-site haptic |
| `list_detail_screen.dart:1398`, `:1413`, `:1418` | AppToast.success (expense generated) | tier 2 Closed (ClosingLine), keep action |
| `list_detail_screen.dart:1521` | AppToast.success (reminder saved) | keep |
| `list_detail_screen.dart:1541` | AppToast.info (notify me) | keep |
| `list_detail_screen.dart:1560` | AppToast.info (reminder cleared) | keep |
| `list_detail_screen.dart:541`, `:686`, `:771`, `:874`, `:893`, `:923`, `:937`, `:1021`, `:1053`, `:1211`, `:1231`, `:1294`, `:1423`, `:1525`, `:1563`, `:1601`, `:1641`, `:1672`, `:1683`, `:1693`, `:2552`, `:2566` | AppToast.error | keep (errors are not moments) |
| `list_detail_screen.dart:1279` | AppToast.info (undo) | keep |
| `list_detail_screen.dart:1548` | AppToast.error (notify) | keep |
| `widgets/list/list_household_lines.dart:356` | AppToast.info ("Just me") | keep |
| `widgets/list/list_household_lines.dart:469` | AppToast.info (push prompt denied) | keep |
| `shopping_trip_screen.dart:270`, `:587` | AppToast.error | keep |
| `shopping_trip_screen.dart:621` | AppToast.success (trip done, with action) | tier 2 Closed (ClosingLine) |
| `needs_you_section.dart:547` | AppToast.undo (chore done) | tier 1 Done, keep undo |
| `needs_you_section.dart:554`, `:560`, `:599`, `:622` | AppToast.error / success | keep errors; drop success `:599` if the row settles |
| `needs_you_section.dart:597`, `:619` | AppToast.success (settlement recorded, paid you) | tier 1 Done / tier 3 Together |
| `widgets/hub/hub_create_actions.dart:69` | AppToast.error | keep |
| `screens/scanner/scan_review_screen.dart:431`, `:442`, `:444`, `:447` | AppToast.error / success / info | tier 2 Closed for success; keep error and "already" info |
| `scanner/document_photo_reader.dart:81`, `widgets/list/list_scan_launcher.dart:78` | AppToast.error | keep |

### Memory and firsts
| Line | Data source | Rule for truth |
|---|---|---|
| "Mira's first tick" (First) | `ListItemsTable` (`storage/app_database.dart:36`, checked-by column unverified; server `checked_by` per migration 000119) | Earliest checked row for that person in that household; never repeated (store the fact of having shown it, per household) |
| "Back after three weeks" (Memory, on add) | `PurchaseHistoryTable` (`storage/app_database.dart:373`), read by `getGroupPurchaseHistory` (`:2651`) | Same canonical item bought before, gap ≥ 21 days, household-scoped; say nothing when unsure |
| "The usual Tuesday shop" (Memory, on a new list) | `PurchaseHistoryTable` (`:373`) plus `ListItemsTable` (`:36`) | Last week's same-weekday shop matches the new list above a threshold; nothing otherwise |
| "Milk's on its way home" / "Sam's covered" (Together/Done words) | live `list:item_updated` payload and `ListItemsTable` | Only when the person is named by the server event; never a count against someone |
| "Cooked for the 5th time" / "First time anyone made this here" | Recipes table (`storage/app_database.dart:153`); cook history is server-side (`recipe_cooks`, migration 000112), so Drift may lack it (unverified) | Count the household's cooks only; first cook needs the cooks source |
| "Dinners planned to Sunday" (Closed) | `mealsOnDayProvider` (`providers/home_day_provider.dart:17`) | Every dinner from today to Sunday has a recipe or leftovers entry |
| "Everything is handled to Sunday" (Closed, Home) | `needsYou` data (chores, settlements; provider names unverified) | Zero open rows in the Needs-you card |
| "You and Sam are even" (Closed) | Balance providers (finance, names unverified) | Balance exactly zero for the pair |
| "One month in {street}" / keepsake dates | `cachedGroupsProvider` (household created date, unverified field) | Date from the household's own row; once a week per household |
| "Alex is in" (First join) | `boardMembersProvider` (`list_household_lines.dart:401`), server `first_joined_at` (migration 000116) | Member's first join day equals the event; never a rejoin |
| List patina (crease on a list used every week) | Widget-promo visit counter (`noteListVisitAndMaybeOfferWidgets`, pref; unverified key) | Count visits per week; no count shown to the person |

### Gaps
- Check all (`list_detail_controller.dart:1019`, `list_detail_screen.dart:929`) and cold-start check all (`cold_start_screen.dart:313`) give no haptic and no words.
- Clear checked (`list_detail_screen.dart:1173`) gives no success feedback; the rows just vanish.
- A housemate's tick (SSE `list:item_updated`) is silent; only adds grow in (`_noticeHousemateAdds`). Ticks by others have no moment at all.
- Haptic on someone else's join (`list_household_lines.dart:400`) conflicts with the plan's "a housemate's tick never buzzes your phone".
- Double haptics per the design rule (a toast plays its own): `list_detail_screen.dart:1259` with the toast at `:1286`; `:1557` with the toast at `:1560`; `:536` and `:1163` when `_reportAddOutcome` shows an info toast. Confirm whether `test/structure/one_haptic_per_toast_test.dart` covers these call sites.
- `list_detail_screen.dart:1066` flashes a row with a whole-screen setState; `shopping_trip_screen.dart:562` does the same on every tick.
- `_noticeHousemateAdds` (`list_detail_screen.dart:441`) runs on every controller notify and rebuilds a row set of size N; a burst from SSE multiplies it.
- SSE coalescing is per list (`list_repository.dart:143-149`); a burst across lists has no director window yet.
- Cold start `_syncToList` (`cold_start_screen.dart:271`) writes silently; a failed write only falls back to the list's own add line.
- `pinwall_section.dart:129` calls `Haptics.light()` without `unawaited`, unlike every other call site.

---

## Money

### Moments
| Where (file:line) | Action / event | Today | Tier · moment · piece | Words | Risk |
|---|---|---|---|---|---|
| sheets/expense_creation_sheet.dart:1606 | Expense saved (new) | AppToast.success "added", sheet pops | 1 Done · RollingFigure (amount rolls into balance) + SettleMove (row flies to its date) | "Added. Sam's share is €12." | Row flight must not run in a list rebuild; the balance rolls after `load()` (expenses_screen.dart:391) |
| sheets/expense_creation_sheet.dart:1404 | Expense edit saved | Toast "edit saved" | 1 Done · RollingFigure on the changed amount only | "Saved." | Keep the rolled amount on the row, not a toast |
| sheets/expense_creation_sheet.dart:1508 | Repeating expense saved | Toast | 1 Done · SettleMove of the rule into the repeating row | "Repeats monthly from 3 May." | Repeating count row (expenses_screen.dart:202) rebuilds the whole header; keep it a single row update |
| sheets/expense_creation_sheet.dart:1196 | "Make it repeat" accepted | Toast | 1 Done · InkStroke on the rule's line | "Repeats monthly from 3 May." | None |
| sheets/expense_creation_sheet.dart:1062 | Split-by-item applied | Light haptic | 0 Touch · selection | none | Keep the haptic only if it is a commit, not per chip |
| sheets/expense_creation_sheet.dart:1276 | Blocked submit, reveal split problem | Medium haptic, scrolls | 0 Touch · a failure-grade haptic, no words; the reason line already shows | none | None |
| screens/money/expenses_screen.dart:415 | Settlement sent (payer side) | Toast "recorded" | 1 Done · SettleMove of the suggestion row to "Waiting for Sam" | "Sent to Sam. They'll confirm it." | Suggestion rows must not all animate at once |
| screens/money/expenses_screen.dart:426, 435 | Approve incoming payment | Light haptic, then success haptic (two) | 1 Done · RollingFigure of the balance + InkStroke confirm mark on the settlement row | "Confirmed. €20 from Sam." | Two haptics today: merge into one |
| screens/money/expenses_screen.dart:439-446 | Cancel settlement | Light haptic; error toast on fail only | 1 Done · SettleMove back (undo of the sent moment) | "Taken back." | None |
| screens/money/expenses_screen.dart:395-421 | Record settlement (confirm dialog) | Dialog, then toast | 1 Done · as 415 | as 415 | Dialog is the moment's prelude; keep it |
| screens/money/expenses_screen.dart:318-349 | Delete expense (confirmed) | Dialog; no success feedback; error toast only | 1 Done · SettleMove out + Strike; the feed line already says it | "Taken off. It stays in the feed." | Gap: silent success today |
| screens/money/widgets/expense_balance_card.dart:96-110 | Balance changes (any) | TweenAnimationBuilder count-up, `easeMove` curve | 1 Done · RollingFigure (spring per digit, replaces the count-up and curve) | none | Only the Text rebuilds, not the card; keep it off the row tree |
| screens/money/widgets/expense_balance_card.dart (balance == 0) | Balance reaches zero | Nothing special | 2 Closed · ClosingLine + InkArrival of both inks meeting in the bar | "You and Sam are even." | Must fire only on the transition from non-zero in this visit (see memory) |
| screens/money/expenses_controller.dart:348-363 | SSE `settlement:*` / `expense:*` / resync from a housemate | Schedules refetch only; no moment | 3 Together · InkArrival on the new settlement row, with first name | "Sam paid you €20." | Events carry ids only, so the moment needs the diff (before/after settlement status). Coalesce bursts: one arrival per refresh |
| screens/money/widgets/expense_timeline_body.dart:216 | New expense row enters timeline | ListEntrance (stagger) | keep as-is; becomes SettleMove when it is the user's own add | none | Per-row widget in a paged list; do not add a ticker per row |
| screens/money/expenses_screen.dart:257, 291, 366, 379, 159, 197 | Open detail, balance explainer, add, scan, month row, repeating row | Light haptic each | 0 Touch · tier haptic only, moved behind the director | none | 197: haptic fires before a screen push, fine |
| screens/money/expenses_screen.dart:359 | Money tab change | Selection haptic | 0 Touch · selection | none | None |
| screens/money/former_household_money_screen.dart:142, 145, 165 | Settle in a former household | Toast success / error | 1 Done for success (as 415); errors keep toast | as 415 | Duplicates expenses_screen's path: share one moment call |
| screens/money/month_spending_screen.dart:145, 243 | Month category tap | Selection haptic | 0 Touch | none | None |
| screens/money/split_by_item_screen.dart:137 | Split line toggled | Selection haptic | 0 Touch | none | Per tap; fine |
| sheets/expense_creation_sheet.dart:1213 | Dismiss repeat offer | Light haptic | 0 Touch | none | None |
| sheets/expense_creation_sheet.dart:1979 | Scan receipt instead | Light haptic | 0 Touch | none | None |

### Haptics and toasts today
| file:line | call | becomes |
|---|---|---|
| screens/money/expenses_screen.dart:159, 197, 257, 291, 366, 379 | Haptics.light (open, month row, scan, add) | kept (tier 0) |
| screens/money/expenses_screen.dart:346 | AppToast.error delete fail | kept (error) |
| screens/money/expenses_screen.dart:359 | Haptics.selection tab | kept (tier 0) |
| screens/money/expenses_screen.dart:362-363 | prefs write | n/a |
| screens/money/expenses_screen.dart:415 | AppToast.success settlement recorded | replaced by moment (SettleMove, "Sent to Sam…") |
| screens/money/expenses_screen.dart:419 | AppToast.error settlement failed | kept (error) |
| screens/money/expenses_screen.dart:426 | Haptics.light before respond | removed (duplicate of 435) |
| screens/money/expenses_screen.dart:431 | AppToast.error respond fail | kept (error) |
| screens/money/expenses_screen.dart:435 | Haptics.success approve | replaced by moment (tier 1) |
| screens/money/expenses_screen.dart:439 | Haptics.light cancel | kept (tier 0), or folded into the moment |
| screens/money/expenses_screen.dart:446 | AppToast.error cancel fail | kept (error) |
| screens/money/former_household_money_screen.dart:142 | AppToast.success | replaced by moment (shared with 415) |
| screens/money/former_household_money_screen.dart:145, 165 | AppToast.error | kept (error) |
| screens/money/month_spending_screen.dart:145, 243 | Haptics.selection | kept (tier 0) |
| screens/money/split_by_item_screen.dart:137 | Haptics.selection | kept (tier 0) |
| screens/money/receipt_scan.dart:81, 83 | AppToast.info no total / check total | kept (help text) |
| screens/money/recurring_expenses_screen.dart:218, 229, 244, 261 | AppToast.error | kept (error) |
| screens/money/widgets/expense_balance_card.dart | none (count-up only) | becomes RollingFigure |
| sheets/expense_creation_sheet.dart:1062 | Haptics.light split applied | kept (tier 0) |
| sheets/expense_creation_sheet.dart:1196 | AppToast.success repeat offer | replaced by moment (InkStroke on rule line) |
| sheets/expense_creation_sheet.dart:1204 | AppToast.error | kept (error) |
| sheets/expense_creation_sheet.dart:1213 | Haptics.light dismiss repeat | kept (tier 0) |
| sheets/expense_creation_sheet.dart:1276 | Haptics.medium reveal split problem | kept (tier 0, or failure haptic) |
| sheets/expense_creation_sheet.dart:1404 | AppToast.success edit saved | replaced by moment (RollingFigure) |
| sheets/expense_creation_sheet.dart:1408 | AppToast.error | kept (error) |
| sheets/expense_creation_sheet.dart:1464, 1567 | AppToast.info join first | kept (help) |
| sheets/expense_creation_sheet.dart:1508 | AppToast.success recurring saved | replaced by moment (SettleMove) |
| sheets/expense_creation_sheet.dart:1517 | AppToast.error | kept (error) |
| sheets/expense_creation_sheet.dart:1606 | AppToast.success expense added | replaced by moment (tier 1) |
| sheets/expense_creation_sheet.dart:1610 | AppToast.error | kept (error) |
| sheets/expense_creation_sheet.dart:1979 | Haptics.light scan | kept (tier 0) |
| sheets/expense_detail_sheet.dart:169, 210, 303 | AppToast.error | kept (error) |

## Chores

### Moments
| Where (file:line) | Action / event | Today | Tier · moment · piece | Words | Risk |
|---|---|---|---|---|---|
| screens/chores/chores_screen.dart:1037-1081 (`_toggleComplete`) | Tick a chore done | Settle animation (`_settlingIds`, setState on whole screen at 1051); undo toast at 1068; no success haptic in the body | 1 Done · InkStroke in the person's hand on the row's checkbox + SettleMove to "Done recently"; the undo toast stays (it carries Undo) | "Done. Next: Mira, Thursday." | `setState` at 1051 rebuilds the whole screen; move the stroke to the row only |
| screens/chores/chores_screen.dart:1951 (`SettleCollapse`) | Row leaves the queue | Per-row collapse via `onCollapsed` | 1 Done · SettleMove (the existing collapse, retargeted to a spring) | none | Per-row in a SliverList; no ticker left alive after |
| screens/chores/chores_screen.dart:2795 (`AnimatedCheckToggle`, in `_ChoreItem` 2721) | The check itself | Neutral checkbox animation (haptic not verified here) | 1 Done · InkStroke replaces the grey check (in the person's ink) | none | Stroke path cached per hand, not rebuilt per row |
| screens/chores/chores_screen.dart:1138-1148 (`_undoComplete`) | Undo a completion | Light haptic, row restored with no motion | 1 Done (reverse) · InkStroke erased, SettleMove back | none | Plan law 4: undo plays the moment backwards |
| screens/chores/chores_screen.dart:1157-1184 (`_skipChore`) | Skip a turn | Undo toast "skipped, next…"; no success haptic | 1 Done · SettleMove to next person's slot | "Skipped. Mira has it next." | Never scold: no "missed" wording |
| screens/chores/chores_screen.dart:1302-1322 (`_rescheduleTomorrow`) | Move to tomorrow | Success toast; no success haptic | 1 Done · the due label rolls to "Tomorrow" on the row | "Moved to tomorrow." (or no words, the row shows it) | Row text only, no list relayout |
| screens/chores/chores_screen.dart:1327-1342 (`_undoLastExecution`) | Undo skip or completion from detail sheet | Success toast only if `announce` | 1 Done (reverse) | "Back on the rota." | Toast repeats screen unless the detail sheet is the only place |
| screens/chores/chores_screen.dart:1347-1364 (`_deleteChore`) | Delete chore | Row leaves; no success feedback | 1 Done · SettleMove out | "Taken off the rota." | Gap: silent success today |
| screens/chores/chores_screen.dart:2688-2712 (`_LedgerLanding`) | A chore lands in the ledger | TweenAnimationBuilder, `easeEnter` highlight fading | 1 Done · InkArrival-style landing on the ledger row (spring) | none | Keep `child` passed through, so the row is not rebuilt each tick |
| screens/chores/chores_screen.dart:197-215, 1019-1031 (SSE + quiet refresh) | Housemate's `chore:completed`/`skipped`/`rescheduled`, or `group:updated` | `_applyCurrentChores` repaints; no moment | 3 Together · InkArrival on the row, with first name; "Sam's covered." when they took your turn (`completed_by`) | "Sam's covered." | Diff old vs new `completed` state in `_applyCurrentChores`, not the event; bulk sync lands silently (Together rule) |
| chore_repository.dart:1589-1600 (`_handleSseEvent`) | `chore:*` types | Schedules a refresh | no moment here; the diff is in the screen | none | Events are coalesced by `_sseRefreshes` already |
| screens/chores/chores_screen.dart:1951-1966 (list build) | Rows scroll / rebuild | ListEntrance and SettleCollapse per row | none new | none | Never play a moment on scroll (plan law 7) |
| screens/chores/chores_screen.dart:2176-2200 (`_TurnHero`) | Tap the "your turn" hero | Opens load sheet (light at 774) | 0 Touch | none | None |
| screens/chores/chores_screen.dart:1962 | Long-press a chore | Medium haptic, then edit sheet | 0 Touch | none | Two feedbacks on one press in the editor |
| screens/chores/chores_screen.dart:1989-1993 (`_DoneRecentlyHeader`) | Expand "Done recently" | No haptic | 0 Touch · selection | none | None |
| screens/chores/chores_screen.dart:600-610 (tab intro add) | Add first chores from the intro line | Success toast | 1 Done · InkStroke per new row, once | "Dishes added. Sam's first." | Burst (several chores) = one moment |
| screens/chores/chores_screen.dart:1293 (supplies to list) | Supplies added to list | Success toast | 1 Done · SettleMove of the items into the list (cross-screen) | "Supplies on the list." | Cross-tab: needs the list to be visible |
| screens/chores/chores_screen.dart:734, 754 (away saved / ended) | Away dates saved or ended | Success toasts | 1 Done · InkStroke on the away line | "Away Tue to Thu. Your turns go to Mira." / "Back. Your turns are yours again." | Replace the `_AwayLine` (2469) text, not a toast |
| sheets/chore_creation_sheet.dart:524 | Chore added | Success toast, sheet pops | 1 Done · InkStroke on the new row after the list reloads | "Added. Mira's first." (when someone else) | Toast fires before pop (line 522 comment); keep Undo-free |
| sheets/chore_creation_sheet.dart:569 | Chore edit saved | Success toast | 1 Done · InkStroke on the row | "Saved." | None |
| sheets/chore_creation_sheet.dart:424 | Zone chip chosen | Light haptic | 0 Touch | none | None |
| sheets/chore_creation_sheet.dart:435 | Zone removed | Medium haptic before dialog | 0 Touch | none | None |
| screens/chores/chore_starter_screen.dart:101 | Starter plan added | Success toast "N chores added" | 2 Closed · ClosingLine: "Seven chores on the rota. Mira starts." | as shown | Once per plan, not per chore |
| screens/chores/chores_screen.dart:885 | Open chore detail | Light haptic after the awaited fetches | 0 Touch, move before the fetch | none | Haptic lands late today (after async load) |

Notes: `chore_detail_sheet.dart` has no Haptics or AppToast calls; its buttons (`onMarkDone` 347, skip 362, reschedule 371, undo 520, delete 675) rely on the screen. Chores' "Everything done this week" (plan) has no hook yet.

### Haptics and toasts today
| file:line | call | becomes |
|---|---|---|
| screens/chores/chores_screen.dart:458 | Haptics.light add chore | kept (tier 0) |
| :600 | AppToast.success tab intro chores | replaced by moment (tier 1 ink) |
| :613 | AppToast.error | kept (error) |
| :734 | AppToast.success away saved | replaced by moment (InkStroke on away line) |
| :739, 759 | AppToast.info offline | kept (help) |
| :741, 761 | AppToast.error | kept (error) |
| :754 | AppToast.success away ended | replaced by moment |
| :774 | Haptics.light load sheet | kept (tier 0) |
| :885 | Haptics.light open detail | kept (tier 0), move before the fetch |
| :979 | Haptics.failure subtask delete | kept (error) |
| :1068 | AppToast.undo complete | kept (carries Undo); words become "Done. Next: …" |
| :1076 | Haptics.failure complete fail | kept (error) |
| :1140 | Haptics.light undo | kept (tier 0), or folded into the reverse moment |
| :1170 | AppToast.undo skipped | kept (carries Undo); words become grandma line |
| :1179 | Haptics.failure skip fail | kept (error) |
| :1293 | AppToast.success supplies | replaced by moment (cross-screen) |
| :1314 | AppToast.success moved to tomorrow | removed (the row shows the new date) |
| :1317 | Haptics.failure reschedule | kept (error) |
| :1334 | AppToast.success undone | removed or replaced by reverse moment |
| :1358 | Haptics.failure delete | kept (error) |
| :1367 | AppToast.error | kept (error) |
| :1405 | Haptics.selection filter | kept (tier 0) |
| :1962 | Haptics.medium long-press | kept (tier 0) |
| sheets/chore_creation_sheet.dart:369, 529, 573 | AppToast.error | kept (error) |
| :424 | Haptics.light zone chosen | kept (tier 0) |
| :435 | Haptics.medium zone remove | kept (tier 0) |
| :480 | AppToast.info join first | kept (help) |
| :524 | AppToast.success chore added | replaced by moment (tier 1) |
| :569 | AppToast.success edit saved | replaced by moment (tier 1) |
| screens/chores/chore_starter_screen.dart:101 | AppToast.success starter | replaced by moment (tier 2) |
| :106 | AppToast.error | kept (error) |

## Calendar

### Moments
| Where (file:line) | Action / event | Today | Tier · moment · piece | Words | Risk |
|---|---|---|---|---|---|
| screens/calendar/calendar_screen.dart:465, 474 | Next / previous week or month | Light haptic | 0 Touch | none | Week list rebuilds; no moment |
| screens/calendar/calendar_screen.dart:483 | Go to today | Light haptic | 0 Touch | none | None |
| screens/calendar/calendar_screen.dart:496 | Switch view (week/month) | Selection haptic | 0 Touch | none | None |
| screens/calendar/calendar_screen.dart:523 | Select a day | Selection haptic | 0 Touch | none | Scroll-to-day runs in a post-frame callback; no moment during scroll |
| screens/calendar/calendar_screen.dart:1175 | Open day menu | Light haptic | 0 Touch | none | None |
| screens/calendar/calendar_screen.dart:1274 | Empty calendar: add chore | Light haptic, opens sheet | 0 Touch | none | Sheet then adds; the chore's own moment is in chore_creation_sheet |
| screens/calendar/calendar_screen.dart:1518-1534 (delete chore from day) | Delete chore | Error toast only; `invalidate(calendarEventsProvider)` | 1 Done · SettleMove out of the day card | "Taken off the rota." | Gap: silent success |
| screens/calendar/calendar_screen.dart:405; providers/calendar_provider.dart:33-36, 77-80, 88-92 | SSE `calendar:external_changed`, resync, chore:* | Refetch | 3 Together · InkArrival on the day card for a housemate's shared event, only with a title | "Sam's in until six." (only where shared) | Month view has many cells: one arrival, never per cell |
| screens/calendar/calendar_screen.dart:436-440 (`_dismissShareHint`) | Dismiss share hint | No haptic | 0 Touch | none | None |
| screens/calendar/calendar_screen.dart:442-445 | Open Shared calendars | Light haptic | 0 Touch | none | None |
| screens/calendar/calendar_screen.dart:378-385 | Error snack from provider | Post-frame toast | kept (error) | none | None |

### Haptics and toasts today
| file:line | call | becomes |
|---|---|---|
| screens/calendar/calendar_screen.dart:384 | AppToast.error (provider error) | kept (error) |
| :443 | Haptics.light shared calendars | kept (tier 0) |
| :465, 474 | Haptics.light week/month nav | kept (tier 0) |
| :483 | Haptics.light today | kept (tier 0) |
| :496 | Haptics.selection view mode | kept (tier 0) |
| :523 | Haptics.selection select day | kept (tier 0) |
| :1175 | Haptics.light day menu | kept (tier 0) |
| :1274 | Haptics.light add chore | kept (tier 0) |
| :1531 | AppToast.error delete chore | kept (error) |

## Memory and firsts
| Line | Data source | Rule for truth |
|---|---|---|
| "Sam paid you €20." (Together) | Settlements via `expenses_controller.dart` (`_refreshSettlements`); SSE `settlement:confirmed` | Only when a settlement that was pending on this screen is now confirmed and the user is the payee; never on first load |
| "You and Sam are even." (Closed) | `expenses_controller.balance` (confirmed-only math, per AGENTS.md settlement rules) | Balance was non-zero earlier in this visit and is exactly 0 now, splits known, nothing queued |
| "First shared expense in this house." (First) | Drift `expenses_table` (has `splits_json`, `created_by`, schema v23) | Group has exactly one expense with more than one split, and the list is not paged (`hasMore` false) |
| "Mira's first chore." (First) | Chore completion history from the chore cache / `completed_by` on `/chores/current` | That person has no earlier completion in the household, and the full history is loaded; otherwise nothing |
| "Sam's covered." (Together) | `/chores/current` `completed_by` (differs from assignee) | Turn completed by someone other than the assignee, arriving from a housemate in this session |
| "Same split as last time." (Memory) | `utils/expense_history_guess.dart` (household's newest expense with same description) | The guess the sheet already shows; same function, no new rule |
| "Repeats monthly from 3 May." (Memory) | Recurring expenses list (`recurringExpenses` count in expenses_screen.dart:146-156) | The rule exists and its first due date is computed by the server or the same helper |
| "Everything done this week." (Closed) | Current chores for the week (`chores_screen.dart` load + `choreTurns`) | No open turns due this week, the week loaded fully, and it is before 22:00 household time |
| Patina on a chore or list (not a line) | Completion count per chore (not verified in the local cache) | Needs a count; skip until the count exists locally |

## Gaps
- Silent success (no feedback at all): delete expense (expenses_screen.dart:318-349), delete chore (chores_screen.dart:1347-1364), delete chore from calendar day (calendar_screen.dart:1518-1534), skip and reschedule success haptics (chores_screen.dart:1157-1322 have no success haptic).
- Double haptic on approve: light at expenses_screen.dart:426 then success at 435.
- `_toggleComplete` success path (chores_screen.dart:1037-1081) has no haptic in its body; the tick haptic, if any, comes from `AnimatedCheckToggle` (widgets, not inspected). Verify before deciding the Done haptic.
- Haptic after async work: chore detail open fires its light haptic at chores_screen.dart:885, after the awaited fetches, so it lands late.
- `setState` at chores_screen.dart:1051 rebuilds the whole chores screen for one settling row.
- Balance count-up uses `MitlistAnimations.easeMove` (expense_balance_card.dart:99), a curve; per plan law 5 it becomes a spring.
- `_LedgerLanding` (chores_screen.dart:2688) and `_TurnHero` tap paths use curves and fixed durations; they become springs.
- No "even" state: balance zero shows nothing special (expense_balance_card.dart).
- Settlement sent shows a toast, but the suggestion row stays until the next load; no pending state on the row.
- Calendar delete path invalidates the whole `calendarEventsProvider` family (calendar_screen.dart:1528), refetching every visible range instead of the one day.
- Not verified: the Drift table name for chores (the cache), and whether `AnimatedCheckToggle` plays a haptic.

---

## Kitchen, Pinwall, Household and app-wide (files under /home/whtvrboo/Desktop/dev/mitlist/frontend/lib)

Coverage note: I read the call sites by grep and short excerpts, not every line. Cook-mode finish, the pinwall composer save and the pinwall live-update path are not fully verified; those rows say so.

### Moments
| Where (file:line) | Action / event | Today | Tier · moment · piece | Words | Risk |
|---|---|---|---|---|---|
| screens/meal_plans/meal_plan_screen.dart:755-775 `_toggleCooked` | Mark or unmark a planned meal cooked | selection haptic (760), icon swap, no words, invalidates `householdCooksProvider` | 1 Done · cooked mark stamped in own ink · InkStroke on the check | none | Invalidating the whole cooks list on each tap; keep the change local to the row |
| screens/meal_plans/meal_plan_screen.dart:177-186 `_listenLive` | SSE `meal_plan:*` (or resync) from a housemate | debounced reload via `_live.schedule` | 3 Together · a housemate's dinner arrives · InkArrival on the day card | "Sam planned Thursday's dinner" | Full reload per event; keep the debounce so a burst is one moment |
| screens/meal_plans/meal_plan_screen.dart:~532 `_fillDinners` | "Fill empty dinners" | AppToast.undo "filled dinners" plus `_showFilled` sheet (two feedbacks) | 2 Closed · every dinner planned · ClosingLine on the week | "Dinners planned to Sunday." | Fires once per run; the sheet and toast must not both show |
| screens/meal_plans/meal_plan_screen.dart:660 `_remove` | Remove a planned meal | AppToast.undo "removed" | Keep undo (function); no words added | existing | Low |
| screens/meal_plans/meal_plan_screen.dart:801 `_changeServings` | "Make it N" | Haptics.light when `to` is set | 0 Touch · selection · press state | none | Low |
| screens/meal_plans/meal_plan_screen.dart:905 | "Shop for this week" added | AppToast.success | 2 Closed · list got the week · ClosingLine + Open action | "Added 9 to Groceries." | Low |
| screens/meal_plans/meal_plan_screen.dart:1751 `_createRecipe` | Add a meal from the picker | Haptics.light | 0 Touch · selection | none | Low |
| screens/meal_plans/meal_plan_screen.dart:1540 | "Cooked" IconButton (tooltip, 44 dp) | same as row 1 | 1 Done (see row 1) | none | Keep the 44 dp target |
| screens/recipes/cook_mode_screen.dart:415 `_advanceStep` | Next step in cook mode | Haptics.light, no words | 1 Done · step ticked in own ink · InkStroke on the step | none | Runs per step; keep it on the step row only, not the whole page |
| screens/recipes/cook_mode_screen.dart:~296-305 `_finishTimers` | Timer runs out, app in background | Haptics.success (buzz or alarm) | 1 Done · chip turns done, director haptic | none | Timer bursts: one moment per tick (already grouped) |
| screens/recipes/cook_mode_screen.dart:311 `_fireTimerComplete` | Timer runs out, app in front | AppToast.success naming the step | Remove toast: the chip shows it (repeats the screen) | the step name stays on the chip | Low |
| screens/recipes/cook_mode_screen.dart:~1580-1592 | Cook recorded at finish | AppToast.undo "Cooked", silent catch on failure | 2 Closed · cooked for the Nth time · ClosingLine + Memory line | "Cooked for the 5th time." (memory) | Memory needs a truthful count (see Memory table) |
| screens/recipes/cook_mode_screen.dart (last step) | Last step finished (`_currentStepIndex = _steps.length`) | no haptic, no words on that branch | 2 Closed (the finish) | "Cooked. Written in the book." | Gap: finish has no feedback of its own |
| screens/recipes/recipes_screen.dart:205, 213, 224, 232 | Add recipe, open recipe, cookbooks, meal plan | Haptics.light on each navigation | 0 Touch · selection (or none; the page change is the feedback) | none | Low |
| screens/recipes/recipe_detail_screen.dart:306-309 `_addToList` | Add recipe to list | Haptics.light | 0 Touch · selection | none | Low |
| screens/recipes/recipe_creation_screen.dart:395, 616, 683, 887 | Recipe created, edited, photo read | AppToast.success | 1 Done · recipe written in ink (kept on create; navigates away) | "Written down." | Words on every save; keep one |
| screens/recipes/recipe_creation_screen.dart:788, 831, 1115 | Chip, picker, step taps | selection / light | 0 Touch | none | Low |
| screens/recipes/cookbook_add_recipes_screen.dart:173 | Recipes added to a cookbook | AppToast.success "N added" | 1 Done · count rolls · ClosingLine optional | "Added 3 to Sunday suppers." | Low |
| screens/recipes/shared_recipe_screen.dart:121 | Shared recipe saved | AppToast.success | 1 Done · ink line | "Saved to your recipes." | Low |
| widgets/recipe_import_queue_listener.dart:23, 87, 89 | Background recipe import finished | AppToast success/info | 3 Together · "Sam's recipe is ready" (only if another person sent it) | name only | Must not fire for own imports in the background |
| screens/home/household_hub_screen.dart:467 | Open household switcher | Haptics.light | 0 Touch · selection | none | Double buzz with row 601 in one flow |
| screens/home/household_hub_screen.dart:601 | Switch household | Haptics.selection | 0 Touch · selection | none | Keep |
| widgets/hub/pinwall_section.dart:129 | "All notes" | Haptics.light | 0 Touch · selection | none | Low |
| widgets/pinwall/pinwall_composer.dart:101, 145, 216, 245 | Reminder, link, photo, picker opens | Haptics.light | 0 Touch · selection | none | Low |
| widgets/pinwall/pinwall_composer.dart (save) | Note posted | No success haptic or toast in the grep (not verified) | 1 Done · the note drops onto the board (SettleMove) | "Pinned." | Gap: no feedback found on post |
| widgets/pinwall/pinwall_note_card.dart:146 | Tap a note | Haptics.light | 0 Touch · selection | none | Keep |
| widgets/pinwall/pinwall_stat_rows.dart:63 | Stat row tap | Haptics.light | 0 Touch · selection | none | Low |
| screens/pinwall/pinwall_board_controller.dart:218 `lift` | Pick up a note to drag | Haptics.light | 0 Touch · selection on lift; the drop is the Done | none | Drag updates must not rebuild the canvas; haptic only on lift |
| screens/pinwall/pinwall_board_screen.dart:293, 355 | Compose note, edit note | Haptics.light | 0 Touch · selection | none | Low |
| screens/pinwall/pinwall_board_screen.dart:~300-330 drop | Note dropped in a new place | no haptic in grep (the save path, not verified) | 1 Done · SettleMove into place, ink in member colour | none | Position saves on drop only, never per frame |
| screens/pinwall/pinwall_board_controls.dart:149 | Close board | Haptics.light | 0 Touch · selection | none | Low |
| screens/pinwall/pinwall_board_summary.dart:330, 380, 393 | Summary tile taps | Haptics.light | 0 Touch · selection | none | Low |
| screens/pinwall (board, all) | A housemate's note or move arrives live | No SSE listener found in screens/pinwall or widgets/pinwall (not verified where it is consumed) | 3 Together · InkArrival on the note | "Sam pinned this." | Must not run per pointer move during a drag |
| screens/pinwall (keepsake) | Anniversary or first note | nothing | 4 Keepsake · KeepsakeNote, board only, one a week | one line, house hand | Memory must be true (see table) |
| screens/you/household_settings_screen.dart, sheets/group_settings_sheet.dart:216-1215 | Save name, timezone, member restore, leave, delete, sections, claims | about 25 AppToast.success/error and one undo | Mostly 1 Done or 3 Together; see table | "Saved" toasts become ink lines or go | Low, but toast bursts when a form saves several fields |
| sheets/group_settings_sheet.dart:409 | Remove member (undo) | AppToast.undo | Keep undo | existing | Low |
| sheets/group_settings_sheet.dart:430 | Member restored | AppToast.success | 3 Together · their ink returns to the roster | "Sam is back." | Low |
| sheets/group_settings_sheet.dart:1176 `_claimMember` | "That was me" sent | AppToast.success (pair vs asked) | 2 Closed (pair) or 1 Done (asked) · ink line | pair date line kept | Low |
| sheets/group_settings_sheet.dart:1199 `_reviewClaim` | Claim merged | AppToast.success | 2 Closed · "That was me" re-ink, ink flows (the merge seen) | "Sam's marks are yours now." | Re-ink animates across history: keep it off the list's scroll path |
| sheets/group_settings_sheet.dart:1215 | Claim taken back | AppToast.success | 1 Done · ink line | existing | Low |
| sheets/that_was_me_sheet.dart:118 | Claim refused | AppToast.error | keep (function) | existing | Low |
| widgets/member_claim_line.dart:85 | Claim answered on Home | AppToast.success | 2 Closed or 3 Together (housemate's answer) | existing | Low |
| widgets/moved_out_ask_line.dart:93 | "Moved out" answered | AppToast.success | keep; words only | existing | Low |
| widgets/list/list_household_lines.dart:385-400 | SSE `member:joined` | Haptics.light (400) plus refetch | 3 Together + First · InkArrival of the new ink, no haptic (not your hand) | "Alex joined." | Haptic here is wrong: a housemate's arrival must not buzz you |
| screens/you/account_screen.dart (about 20 toasts) | Account actions | AppToast success/error/info; no haptics | Keep errors; success copy becomes ink or stays | JSON copied kept (1500) | Long screen; toasts only |
| screens/you/shared_calendars_screen.dart (311-752, about 11) | Connect, share, sync | AppToast | Keep errors; "synced" toasts become Done | e.g. "Synced" | Sync-too-soon (577) stays info |
| screens/you/feature_board_*.dart:107, 126, 139, 166 | Feature requests | AppToast | keep (function) | existing | Low |
| screens/you/home_assistant_connections_screen.dart:56, 327 | Revoked, token copied | AppToast | keep copy feedback | existing | Low |
| screens/you/widgets_screen.dart:57 | Widget pin | AppToast.info | keep | existing | Low |
| widgets/mitlist_bottom_nav.dart:78 | Tab change | Haptics.selection, then onTap | 0 Touch · selection | none | Unverified whether a re-tap of the active tab is filtered (lines 72-80 not read) |
| widgets/offline_banner.dart:26, 52-84 | Sync bar appears | no haptic; 1 s settle | no moment (it speaks only when wrong) | existing | Keep: never celebrate a sync |
| providers and screens: chores_screen.dart:211, calendar_screen.dart:405 | SSE `group:updated` or resync | refetch only | no moment; refetch keeps quiet | none | Refetch bursts: one per event |

### Haptics and toasts today
| file:line | call | becomes |
|---|---|---|
| utils/haptics.dart:36-60 | Vocabulary: selection, light, medium, success, failure | Tier haptics behind the director; `success()` is mediumImpact, same as `medium()` (no separate feel) |
| widgets/app_toast.dart:138-142 | AppToast plays light on success, failure on error | Moved to the director; success toasts that lose their moment lose the buzz |
| widgets/mitlist_bottom_nav.dart:78 | selection | kept (tier 0) |
| screens/home/household_hub_screen.dart:467 | light | selection (tier 0) |
| screens/home/household_hub_screen.dart:601 | selection | kept (tier 0) |
| screens/meal_plans/meal_plan_screen.dart:760 | selection on cooked toggle | becomes tier 1 Done (not selection) |
| screens/meal_plans/meal_plan_screen.dart:801, 1751 | light | selection (tier 0) |
| screens/recipes/recipes_screen.dart:205, 213, 224, 232 | light | selection or removed (page change is the feedback) |
| screens/recipes/recipe_detail_screen.dart:309 | light | selection |
| screens/recipes/recipe_creation_screen.dart:788, 1115 | selection | kept |
| screens/recipes/recipe_creation_screen.dart:831 | light | selection |
| screens/recipes/cookbook_add_recipes_screen.dart:152 | light | selection |
| screens/recipes/cook_mode_screen.dart:304 | success (timer, background) | kept: director tier 1 |
| screens/recipes/cook_mode_screen.dart:415 | light (step) | tier 1 Done, InkStroke on the step |
| widgets/hub/needs_you_section.dart:574, 698 | light | kept (tier 0 or 1 for a settlement) |
| widgets/hub/quick_add_sheet.dart:33 | light | selection |
| widgets/hub/pinwall_section.dart:129 | light | selection |
| widgets/list/list_household_lines.dart:400 | light on housemate joined | removed: a housemate's arrival never buzzes you |
| widgets/list/list_item_edit_accessory.dart:147, 171 | light | out of scope (list area) |
| screens/pinwall/pinwall_board_controller.dart:218 | light on lift | selection |
| screens/pinwall/pinwall_board_screen.dart:293, 355 | light | selection |
| screens/pinwall/pinwall_board_controls.dart:149 | light | selection |
| screens/pinwall/pinwall_board_summary.dart:330, 380, 393 | light | selection |
| widgets/pinwall/pinwall_composer.dart:101, 145, 216, 245 | light | selection |
| widgets/pinwall/pinwall_note_card.dart:146 | light | selection |
| widgets/pinwall/pinwall_stat_rows.dart:63 | light | selection |
| widgets/guest_continue_button.dart:53 | light | selection |
| AppToast success (all sites, e.g. sheets/group_settings_sheet.dart:270, 309, 367, 459, 478, 578, 637, 682, 1176, 1199, 1215) | AppToast.success | Done: ink line or removed when the screen already shows it |
| AppToast error (all sites, e.g. sheets/group_settings_sheet.dart:216, 283, 313, 371, 416, 463, 483, 590, 643, 687; sheets/that_was_me_sheet.dart:118; screens/recipes/recipe_creation_screen.dart:431, 434, 452, 458, 465, 621, 687; screens/meal_plans/meal_plan_screen.dart:541, 572, 632, 669, 698, 744, 820, 857, 929) | AppToast.error | kept (function, failure haptic) |
| AppToast undo (sheets/group_settings_sheet.dart:409; screens/meal_plans/meal_plan_screen.dart:532, 660; screens/recipes/cook_mode_screen.dart:1589; widgets/hub/needs_you_section.dart:547) | AppToast.undo | kept (undo is a function); success buzz on undo toast removed if it is a moment |
| screens/recipes/cook_mode_screen.dart:311 | AppToast.success timer done | removed (the chip shows it) |
| screens/meal_plans/meal_plan_screen.dart:894-905 and 893, 923 | AppToast info and success | success becomes Closed; info kept |
| widgets/hub/needs_you_section.dart:597, 619 | AppToast success (settlement recorded, paid you) | Together for "paid you" (their ink) |

### Memory and firsts
| Line | Data source | Rule for truth |
|---|---|---|
| "First time anyone made this here." (First) | `householdCooksProvider(groupId)` (screens/meal_plans/meal_plan_screen.dart:~447; server `recipe_cooks`, migration 000112) | Default window is one year back. Only true when the cooks list covers all time, or the server's `cook_count` for the asked household is 1 after the record. Else say nothing |
| "Cooked for the 5th time." (Memory) | `cook_count` on recipe reads (`GET /recipes?group_id=`), with `householdCooksProvider` as the offline fallback | Use the server count once synced; offline count is local and may lag. Must match the household's recipe rows |
| "Dinners planned to Sunday." (Closed) | `meal_plan_provider.dart` (local meal plan rows, Drift-backed through the repository) | Every dinner slot from today to Sunday holds a meal. Leftovers and eating out count as planned (their own kind). Queued-unsynced meals count, since they exist on the device |
| "The house favourite" (patina, grandma) | Highest `cook_count` among the household's recipes (recipe reads) | Only for the asked household; ties say nothing |
| "Sam's first dinner planned" (First) | Meal plan rows; the owner field is not verified | Needs a verified author column; otherwise say nothing |
| Member's first ink (First, Together) | `boardMembersProvider`; members' `first_joined_at` (GET /groups/{id}/members, migration 000116) | True only when `first_joined_at` is that person's first join. A rejoin keeps the first day (`context: "rejoined"` on `member_joined`) and must not show First |
| "One month in Linden Street." (Keepsake) | Earliest `first_joined_at` among the household's members, current and former | Household creation date is not verified in the members list; say nothing if the earliest join is unknown |
| "A year of dinners: 212." (Keepsake) | Cooks in the last 365 days (`recipe_cooks`, `since=` one year) | Needs `since` covering the full year; a partial year says nothing |
| "100 shops together." (Keepsake) | Feed kind `list_item_checked` (`include=` on `/activity`), or local list rows with `checked_at` (not verified in Drift) | Paginate the full count; a partial page says nothing |
| "Your first note on the board." (First) | Pinwall posts for the household (provider not read) | Only when the posts list is complete, not the first page |

### Gaps
- Cook mode finish (`cook_mode_screen.dart`, last step sets `_currentStepIndex = _steps.length`): no haptic or words on the branch. The only cue is the recording undo toast at ~1589, and a failed record is swallowed silently (`catch (_) {}`).
- `meal_plan_screen.dart:~532`: "Fill empty dinners" gives two feedbacks (the `_showFilled` sheet and the undo toast) for one act.
- `meal_plan_screen.dart:760`: a Done action (cooked) uses `Haptics.selection`, a tier mismatch.
- `utils/haptics.dart`: `success()` is `mediumImpact`, the same as `medium()`, so success has no feel of its own.
- `widgets/app_toast.dart:138-142`: every success toast buzzes light, so a burst of confirmations buzzes each time.
- `widgets/list/list_household_lines.dart:400`: a housemate's `member:joined` buzzes this phone. It should not.
- `screens/home/household_hub_screen.dart:467` and `:601`: opening the switcher and then switching gives two buzzes in one flow.
- Pinwall: no live-update (SSE) listener found in `screens/pinwall` or `widgets/pinwall`, and the composer shows no success feedback on post. Both are unverified; the rest of the pinwall path was not read.
- `sheets/group_settings_sheet.dart`: about 25 "Saved" or success toasts on one sheet, the ledger feel the plan wants gone. Lines 367, 459, 478, 578, 590, 637 and 643 were not read, so their words are unknown.
- Meal plan SSE (`meal_plan_screen.dart:177-186`) reloads the screen for any `meal_plan:*` event with no per-event handling, so a housemate's change has no arrival cue.
- Not read in full: `screens/you/account_screen.dart` and `screens/you/shared_calendars_screen.dart` toast bodies (listed by line only), `widgets/mitlist_bottom_nav.dart` lines 72-80 (re-tap behaviour), `screens/pinwall/pinwall_board_screen.dart` drop path, and the cook-mode finish branch.
