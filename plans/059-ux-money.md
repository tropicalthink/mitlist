# 059: Money, Chores, Calendar, Kitchen: first use and overwhelm

Goal: a newcomer's first session in Money, Chores, Calendar and the Kitchen
shows the one thing to do next, and a lived-in screen shows less at once.
People find the app overwhelming, so this round subtracts before it adds:
no new motion on something that should go.

How this was judged: the code of each screen, walked in two first sessions,
(a) someone who creates a household alone and (b) someone who joins by invite
into a household that already has content, then daily use. Counts below are
counted from the code (the elements each state builds), not from a device.
The shell (bottom nav, bell, account) belongs to the shell and is not
counted. Ranked by how often a person hits it, then how much it hurts.

## Findings, ranked

### 1. Money before the first expense offers three ways in (fixed)
A new household's Money tab showed the receipt camera and Recurring in the
app bar next to the empty state's "Add first expense". Recurring has nothing
to repeat yet; the camera is a second door to the same first step.
Now the camera, Recurring and the floating add button arrive with the first
expense (the same rule the floating button already followed).

### 2. Money had two solid orange buttons (fixed)
With a payment to make, "Settle up" (solid) sat above "Add expense" (solid),
and "1 suggested payment to settle up" under the amount repeated the button.
Settle up is now outline and the line shows only when there is no Settle up
button. PRODUCT.md's one-solid-button rule now holds here.

### 3. Chores stacked five lines of status over the queue (fixed)
Hero (headline, share line, "Nothing overdue in the house"), then the
fairness row ("How it splits · 2 done, last 30 days" and a share sentence),
then the Me/Everyone chips. A joiner reads all of it before the first chore,
and most of it is about other people's history.
Now: the hero's two lines; the house line only when something is overdue
(a quiet house needs no announcement); the split is one tap away, on the
hero and in the options menu. The fairness row and its share sentence are
gone (the split sheet already lists each person's count).

### 4. Chores before the first chore: eight things to tap (fixed)
An options menu (Manage zones, before there is anything to file), "Add a
chore" and six suggestion chips. Now one button and three suggestions; the
menu arrives with the first chore.

### 5. Kitchen: four rows of tools over two recipes (fixed)
Cookbooks and Meal plan tiles, search, a filter/sort row, a tag row and a
"3 recipes · 2 shared · 1 private" line all showed for a kitchen of one or
two recipes. Search, filters, tags and the Cookbooks tile now arrive at
seven recipes (or while a filter is on, so it can be cleared, or once a
cookbook exists); the count shows only when a search or filter narrows the
list ("1 of 8 recipes").

### 6. Calendar asks a household of one to share its calendar (fixed)
"Share your calendar" showed to someone alone in their household, where no
one could see it. It now waits for a housemate (the calendar tour already
did). It is still a prompt: once the shared once-per-session prompt budget
(built by the motion/entry work) lands, the hint and the tour should both
draw from it. Not wired here: there is no budget on this branch yet.

### 7. Not fixed, ranked (later rounds or the user's call)
- Chores: the zone chips are a second filter row under Me/Everyone. Fold them
  into one "Zone" chip that opens a picker.
- Chores: "Done recently" opens expanded; for a joiner it is a list of other
  people's past work above the fold. Start it folded to its one-line header.
- Money, Settlements tab: a joiner with nothing owed still gets a second tab
  of other people's suggested payments. Show the tab only when the reader is
  part of a payment, or fold it into the balance line.
- Calendar: Week, Month and Agenda overlap on a phone. Two views would do.
- Calendar: a swipe or chevron changes the week with no sense of direction
  (content swaps in place). Worth a short directional entrance once the
  motion tokens settle; left alone this round (subtract first).
- Money delete: a confirm dialog and no undo. Fine for money; leave.
- Meal plan: not touched; another workstream is editing meal_plan_screen.dart.

## Overwhelm counts, before and after

| Screen and state | Before | After |
| --- | --- | --- |
| Money, new household (no expense) | 3 actions (camera, Recurring, Add first expense) | 1 action |
| Money, joiner with a payment to make | 2 solid buttons, 3 lines under the title | 1 solid button, 2 lines |
| Chores, new household | 8 tappable (menu, button, 6 ideas) | 4 (button, 3 ideas) |
| Chores, lived-in, nothing overdue | 5 text lines + 2 rows of controls above the queue | 2 text lines + 1 row |
| Kitchen, 1 to 6 recipes | 2 tiles, search, filter row, tag row, count line | 1 tile (Meal plan) |
| Kitchen, 7+ recipes, no filter | as above | no count line |
| Calendar, household of one | view tabs, share hint (2 buttons), week header | view tabs, week header |

## Prompts on first use in these areas

| Prompt | Before | After |
| --- | --- | --- |
| Calendar share hint | any household where I do not share | only with a housemate, never with the tour |
| Calendar tour | waits for a housemate and a 3-day-old household | unchanged |
| Money, Chores, Kitchen | none | none |

## Design system and PRODUCT.md

- "One solid orange button per screen" is a rule with no check. A widget
  test per screen does it now for Money; a structure test that counts solid
  `AppButton`s per screen would keep every screen honest.
- PRODUCT.md has no rule for when a tool appears. Proposed principle: "A
  screen grows with its content: search, filters, history and secondary
  views appear once there is enough to need them, never on first use."
- The empty-state pattern (title, text, button, chips) invites stacking
  suggestions under the button. Three at most.
