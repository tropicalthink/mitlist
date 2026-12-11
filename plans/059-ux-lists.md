# 059 UX: lists, the trip and Home (calm, quick, alive)

Branch `ux/059-lists-home` from 872fbb48a. Lenses, in order: a newcomer's first session (creating a household alone, joining one that has content), then overwhelm (what competes for attention), then motion. Subtract before adding.

## Findings, ranked

1. **Home on day one offers more than a newcomer can use.** Creator: a checklist with a counter, a 5-segment progress bar, a solid button, a "Later" label and 3 more rows, an empty pinwall box, then the widget promo sheet over all of it. Joiner: Needs you rows plus tiles repeating them, an expanded checklist with a second solid button next to Quick add, and the widget promo, followed later in the session by the calendar tour. Fixed.
2. **List detail stacks bars above the first item.** These are the app bar, a 6px progress stripe, a reminder banner row when one is set, and then the add line. The menu has 8 entries (9 with a reminder), and some repeat other controls: Rename does what tapping the title does, Uncheck all does what unticking does, and Cost summary shows even with no prices. A search mode duplicates what the add line already shows. Once something changes, undo and redo arrows squeeze the list name. Fixed.
3. **Removing a line is silent.** A swipe sits next to tap-to-edit and gives no toast. The only way back was an arrow most people won't read as "put Basil back". Fixed: every removal says "Basil removed" with Undo. A tick into a folded Checked off section also says so, because the line leaves the view.
4. **The trip's finish is loud.** It shows a rotated "Done" stamp with a 4px border, an offset shadow, a grey scrim and an easeOutBack bounce. A heavy haptic fires on top of the toast's own haptic. All of that goes against D-20. Fixed: the ticked lines collapse away in place (instantly with reduced motion) and one toast confirms.
5. **Running low competes with the list.** A "You might also need" heading and up to 3 guessed lines sit under the household's own list. Fixed: one folded row, "2 things running low". A new household has no purchase history, so it sees nothing.
6. **The empty Lists screen has a menu with 7 entries** before any list exists. Fixed: no menu until there is a list.
7. **Haptics were bypassed.** Raw `HapticFeedback` calls sat outside `utils/haptics.dart`. Fixed, and `test/structure/haptics_vocabulary_test.dart` keeps it that way.
8. **List lines jumped instead of moving.** A ticked line folded away and reappeared in Checked off with no motion. A line added to a long list landed below the fold, out of sight. Tapping an "on the list" match only showed a toast. The last tick showed a bold panel with an outline button. Fixed: a ticked line folds away and grows open in Checked off. A new line grows open where it lands, and the list scrolls to it when it is below the fold. An "on the list" match scrolls to its line and washes it in the accent for 0.9 s, with no toast. The last tick fades in a quiet "All done" line (green check, ghost "Clear checked"). These use the shared motion tokens; with reduced motion, lines appear at once and the wash comes and goes without fading. A row keeps one key while its id moves from pending to local to the server's (`ListDetailController.rowKeyFor`), so it is not rebuilt mid-animation.

## Counts per screen, before and after

| Screen | Before | After |
|---|---|---|
| Home, creator, first visit | Checklist with 12 elements and 5 actions (title, "1 of 5", collapse, 5-segment bar, body, solid button, "Later", 3 rows), pinwall header, "All notes" and an empty box (3), widget promo sheet (1 prompt) | Checklist with 5 elements and 3 actions (title, collapse, body, solid button, "Other ways to start"); no pinwall section; no prompt on day one |
| Home, joiner, first visit | Needs you rows plus 3 tiles that repeat them, expanded checklist with a 2nd solid button, widget promo, then the calendar tour (2 prompts) | Needs you rows only; checklist folded to one line once the household is in use; no prompt on day one |
| Lists, empty | Options menu (7 entries), empty state with a button and 3 suggestions | Empty state only |
| List detail at rest | Bars above item 1: 3 (4 with a reminder). App bar controls: back, title, search, menu (4; 6 after a change). Menu: 8 entries (9). Running low: heading and 3 lines | Bars above item 1: 2. App bar controls: back, title with "6 of 14", menu (3; 4 after a change, plus a bell with a reminder). Menu: 5 entries (6). Running low: 1 folded row |
| Trip finish | Stamp, scrim, bounce, 2 haptics, toast | Lines fold away, 1 toast |

Screenshots (not in the repo): `/tmp/claude-1000/s/338431829971/scratchpad/ux-059/lists/before/` and `.../after/`, with the same file names.

## What changed (commits)

- `078592f9f` feat(trip): finishing folds the ticked lines away instead of a stamp
- `ae33a9971` feat(home): a calmer first Home (needs the strings in the next commit to build)
- `09aae1c82` feat(lists): fewer bars and choices on a list
- (next) feat(lists): lines arrive where the person is looking

The day-one gate (`services/home_first_visit.dart`) holds Home's prompts until the calendar day after the first Home visit. The shared once-per-session `PromptBudget` (branch `ux/059-motion-entry`) holds them for the session in which a person signs up, sets up or joins a household, and it allows one prompt per session after that. The two fit together: the gate also covers a newcomer who reopens the app on day one.

## Calls for the user

1. **Redo.** The arrow is gone from the screen, but the controller and `ListUndoStack` still carry redo. Recommendation: remove redo from the stack in a follow-up, which also removes the "redo queues the create again" path in the outbox journal.
2. **The undo arrow.** The toasts cover removals and ticks that leave the view, but not edits, Check all or Clear. Recommendation: keep the arrow, shown only after a change, until those also say "… · Undo".
3. **List filter for long lists.** Search mode is removed. Tapping an "on the list" match in the add line now scrolls to that line and highlights it. Recommendation: add a filter only if lists of 40+ items turn out to be common. No data here shows that they are.
4. **First-time drag hint.** It needs a new `AppPrompt` kind in the shared budget, which is on another branch. Recommendation: skip it. Swipe-to-remove now explains itself through the toast, and a hint is one more thing on the first visit.
5. **Needs you tiles and the joiner checklist.** They are cut back, not removed. Recommendation: remove the tiles entirely (rows say the same thing), and keep the folded joiner checklist for one more release to see whether it is opened.
