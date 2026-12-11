# 061: second UX pass, pinwall and notifications

Branch `ux/061-pinwall` from `ccdec1962`. Driver: the app feels
overwhelming, worst on first use. Direction: calm (D-20, plans/051).
Screenshots (not in the repo), rendered on ada with real fonts:
`/tmp/claude-1000/s/338431829971/scratchpad/ux-061/pinwall/{before,after}/`.

## Walked

First use alone (empty household, first note), joining a lived-in
household (notes with reminders, links, photos), daily use (Home, board,
editor, a reminder push opening the board, the inbox), mistakes (deleting
a note, swiping a notification away), slow network (photo on a note pinned
offline), German at 360 wide, dark mode.

## Findings, ranked

1. **Bug: the board showed a reminder that already went out as still to
   come.** Home said "Reminded", the board "Reminder". Fixed, one
   `reminderRow` for both.
2. **Bug: the inbox showed raw type names** ("weekly_digest",
   "household_renamed") as the line under a title with no body. Fixed: the
   title stands alone.
3. **Bug: a swiped notification was deleted silently, for good.** Now
   "Notification removed" with Undo; the delete is sent when the toast is
   gone or the inbox closes. One haptic (the toast's).
4. **Linking a note was two sheets and a dead end.** Step one offered
   chore / list / expense even when the household had none ("Nothing to
   link"); step two was up to 50 outline buttons, titled "chore auswählen"
   in German. Now one sheet of plain rows from the cached household data,
   only the sections that have something, in the reader's language; the
   link button is hidden when there is nothing to link.
5. **Home showed an empty pinwall to a household in use**: a heading,
   "All notes" to an empty board and a box explaining notes. Now the
   section arrives with the first note.
6. **Each Home note carried a "..." menu** (Edit repeated the tap, Delete
   repeated the editor, Add photo was the one thing it added). Menu gone;
   Add photo moves into the editor, so board notes get it too, and a photo
   added to a note pinned offline uploads behind it instead of failing.
7. **The editor offered Size on a phone**, where every note is full width.
   Size shows only on the free board (tablet).
8. **Preferences were ~38 things to read per household**: 9 switches each
   with an icon and a line restating the label. Icons gone, lines kept
   only where the label does not say what it covers (email, money,
   reminders). With push and email off, the "what" switches wait.
9. **Two You rows for notifications** (inbox, preferences). One row; the
   preferences are a gear in the inbox app bar.
10. **Inbox type plates in seven hues** competed with the unread mark. One
    quiet plate; the unread mark is the only accent.
11. **A reminder opened the board but did not say which note.** The note
    wears the list's accent wash for a moment (reduced motion: no fade).
    Phone column only; the free board centres the note.
12. Composer chrome: a pushpin and an offset shadow on a sheet (decoration
    belongs on the board only). Removed; plain bordered field.
13. Delete confirmation: "Delete pin" and two sentences. Now "Delete note",
    "Everyone in the household stops seeing it."

## Counts, before -> after

| Screen | Before | After |
|---|---|---|
| Home, in use, no notes | 3 (heading, All notes, empty box) | 0 |
| Home note card | 5 (text, link, reminder, footer, menu) | 4 |
| Composer, nothing to link | 7 (field, reminder, link, photo, Pin it, pushpin, shadow) | 4 |
| Link a note | 2 sheets; 3 type buttons, then up to 50 buttons | 1 sheet, plain rows, only non-empty sections |
| Note editor, phone | 12 (text, 6 colours, Size + 3 chips, Save, Delete) | 11 (text, 6 colours, Add photo, Save, Delete) and the Home menu's 3 actions folded in |
| Delete confirmation | title + 2 sentences | title + 1 sentence |
| Inbox | 7 plate colours, raw type names, silent swipe | 1 plate colour, titles only, undoable swipe, gear |
| Preferences, one household | ~38 (9 x icon, label, line, switch + 2 headings) | 23 (9 labels, 9 switches, 3 lines, 2 headings); 6 with push and email off |
| You, notifications | 2 rows | 1 row |

## Calls for the person (with a recommendation)

- **Editing a reminder after the note exists.** The update endpoint does
  not take `remind_at`, so the editor cannot change one. Recommend a small
  follow-up (server first, then the editor's reminder row).
- **Email notifications on a self-host without mail.** The switch shows
  and does nothing. Recommend the server report whether mail is
  configured and the app hide the switch when it is not.
- **The "Pinwall" chip on the phone board.** It repeats where you are.
  Recommend removing it; kept for now.
- **Quick reminder presets** (tonight, tomorrow morning) in the composer.
  Recommend yes, later: it adds a control, so only with usage data.
- **German preferences title truncates at 360** ("Benachrichtigungseins...").
  Recommend a shorter German title; left as is because "Benachrichtigungen"
  alone would collide with the inbox title and the gear's tooltip.
