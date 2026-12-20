# 072: Delight, the house writes in ink

Status: decided 2026-12-20 ("delight it all": every call under "For the owner to decide" is yes; a housemate joining keeps its buzz, D-84). Building.

## Why

Mitlist works. Now it should feel like the household's own thing. Every app in this category feels like a ledger: rows, totals, toasts that say "Saved". Nobody loves a ledger. People love the note on the fridge: it has handwriting on it, it shows who crossed what off, it carries the house's history in coffee rings.

Today delight is accidental: 86 ad-hoc `Haptics.light` calls, 69 files that toast, a check that toggles like any checkbox. This plan replaces that with one system, so every moment in the app follows from the same few laws instead of being designed one by one.

## The idea

**Mitlist is the household's shared paper, and everyone writes on it in their own ink. It is kept by someone with the warmth of a grandma.**

Everything follows from taking that literally: an action is a mark, a mark has a maker, a maker has a hand, and paper remembers. And whoever keeps the paper notices, remembers what you like, takes care of things quietly, and never scolds.

## The eleven laws

### 1. Ink: every mark has a maker

- Each person has an ink: their member colour (`theme/member_colors.dart`, already stable per person and household).
- Each person has a hand: `InkHand.of(userId)`, derived from the id, so it is the same on every device without storing anything. It sets a tick's angle (within 6°), its overshoot, where the stroke tapers and how long it takes. Your ticks look like yours, Sam's look like Sam's. Nobody is told this; people notice it in the second week.
- Marks are drawn, not toggled: a tick is a pen stroke along a path, a strike-through runs left to right at the speed of a hand.
- A ticked line keeps its maker's ink, faint. After a shop the list shows who got what at a glance, without a single label.
- The ink is quiet: tinted at the strength of a pencil, never a filled colour block. Words stay `onSurface`. The one solid orange button stays the only loud thing on a screen.

### 2. Answer in proportion

What happened decides how big the answer is, never where it happened.

| Tier | Earned by | Motion | Haptic | Words | People |
|---|---|---|---|---|---|
| 0 Touch | any press | press state in the same frame | selection | none | none |
| 1 Done | one thing finished (tick, add, chore, expense, payment) | the thing itself changes: drawn, settled, rolled | light | none: the screen shows it | the maker's ink |
| 2 Closed | a whole finished (list cleared, balance even, week's chores done, every dinner planned) | figures roll to their end; one ink line drawn under the whole | success | one line, past tense, real numbers | names who took part |
| 3 Together | someone else's mark reaching you | their ink arriving: the stroke draws as if written now | none: it was not your hand | their first name, for a moment | their ink |
| 4 Keepsake | rare household firsts and anniversaries | only on the pinwall board, a note in the house's hand | none | one line | the household |

Haptics belong to the person's own hand, with one exception: a housemate arriving (someone joining the household) keeps its one buzz (owner, 2026-12-20). A housemate's tick, add or payment never buzzes your phone.

### 3. The house remembers

Mitlist holds something no other app has: the shared history of one household. Moments use it, and only this household could get them.

- **Firsts** are derived from the data, never stored: the first tick by someone new ("Mira's first tick"), the first shared expense, the first cook of a recipe, the first dinner someone else planned. Because they come from the household's own rows, every phone and every housemate sees the same truth, and none repeats after a reinstall.
- **Returns and rhythm**, said about things, never people: "Back after three weeks" on an item; "Cooked for the 5th time" on a recipe; "The usual Tuesday shop" when a list matches last Tuesday's.
- **Keepsakes** on the pinwall board: "One month in Linden Street." "100 shops together." "A year of dinners: 212." They are notes the house finds, pinned in the house's hand, removable like any note.

What memory must never do:
- count against a person ("Sam hasn't done a chore in 12 days"), compare people, or rank them;
- say anything a housemate would not want said in front of the others;
- guess: when the data is unsure, it says nothing.

### 4. Tempo: match the person's pace

- The fifth tick in ten seconds draws in a third of the time of the first. A shopping sprint feels brisk; a slow Sunday edit feels full.
- A burst of marks (clearing a list, filling every dinner) becomes one moment, not twenty.
- Nothing ever waits for a moment: input is taken in the same frame, a new action interrupts any motion, and undo plays the same moment backwards.

### 5. Motion is physics, never a curve

The bar: someone sees a tick and says "woah". That comes from craft, not volume: motion that behaves like real things, at the screen's full refresh rate, answering the finger.

- **Springs for everything that moves.** Position, scale and rotation run on spring simulations (`MitlistSprings`: `ink`, `settle`, `snap`, `roll`, each a mass, stiffness and damping), never on a duration and an easing curve. A spring takes over the finger's velocity: a line flung away keeps its speed and settles; a motion interrupted mid-flight retargets from where it is, with the speed it had, instead of restarting. Durations and curves stay only for fades. A structure test fails on `Curves.ease*` and `Curves.linear` for anything spatial outside `theme/`.
- **A real pen.** The tick, the strike and the underline are drawn as variable-width strokes from a modelled pen: thick where the pen lands, thinning with speed, tapering as it lifts (the perfect-freehand approach), along the person's hand. Not a path animated by its length.
- **Wet ink, as a shader.** A fragment shader (`shaders/ink.frag`, Impeller and web CanvasKit both run it) gives a fresh mark a wet edge that bleeds a hair into the paper's grain and dries over 600 ms to the faint pencil strength. The paper has a grain, only visible where ink lies on it.
- **Ink that flows.** Two inks meeting on a balance at zero flow toward each other as one fluid (a metaball shader) and settle into the bar. "That was me" re-inks the history like a drop in water: the guest's colour clouds and clears into the person's.
- **Flight.** An added line flies from the add field to its place in the list on a spring arc, its picture landing a beat after its words. A ticked line slides to the ticked group with a hint of motion blur at speed. A figure rolls as an odometer, each digit on its own spring, blurred while it turns.
- **Haptics on the frame, not the tap.** A haptic fires when the motion makes contact (the pen lifting at the end of the tick, the odometer's last digit locking), not when the finger touches. On iOS the pen stroke is a Core Haptics pattern that runs along the stroke, a soft grain under the finger that ends in a tick. On Android 11+, composed primitives (`PRIMITIVE_LOW_TICK`, `PRIMITIVE_TICK`). Elsewhere, the plain tier haptic. Behind a native channel `me.mitlist/haptics`.
- **Full refresh rate.** Every moment holds 120 fps on a ProMotion iPhone and 60 fps on a three-year-old mid-range Android. Shaders are warmed at start, stroke paths are cached per hand, and the perf tests in `test/perf/` gain a frame budget for each piece.
- **Calm stays.** Woah is in how things move, never in how much moves: one thing moves at a time, nothing loops, nothing moves that the person or a housemate did not cause. Reduced motion shows every end state at once: the dried ink, the settled line, the final figure.

### 6. The warmth of a grandma

Not cute, not chatty, not "sweetie". The warmth of someone who has run a household for fifty years: she notices, she remembers, she sees that you did something for the others, she makes sure nobody goes without, and she never tells anyone off.

- **She notices what you did for others, not your score.** "Sam's covered." when you take a housemate's turn. "Milk's on its way home." for the people waiting on it when you tick it in the shop. Never "Good job", never a number about you.
- **She remembers what this house likes.** "The usual?" offering last Tuesday's shop. "Mira likes the oat one" under milk, when Mira always picks it. The recipe everyone cooks is "the house favourite".
- **She makes sure it's taken care of.** "Dinner's sorted to Sunday." "Everyone's square." "The bins are Mira's this week, she knows." Reassurance that something is handled, said once, at the moment it becomes true.
- **She never scolds.** Something overdue is "still waiting", never late or failed. A forgotten chore is offered to whoever is free, without naming who forgot. Money owed is "to settle", never "you owe" in red.
- **Things that are loved show it (patina).** A recipe card cooked often gets softer edges and a faint mark of use, like a card from her recipe box; the house favourite has a dog-ear. A list used every week keeps its crease. Nothing new looks worn; nothing used looks new.
- **Her hand is in the house's notes.** Keepsakes on the pinwall board are written in a handwriting face of their own, the only place it appears, like her note on the fridge.
- **Her timing is good.** Nothing late at night: after 22:00 in the household's time, Closed lines and memory lines wait for morning, motion stays, words go quiet.

Words: short, plain, past tense or present, first names, the house's own words for its things. Each language gets its own grandma, written by a native speaker, not translated: "Alles erledigt bis Sonntag", not a word-for-word copy.

### 7. Fast and useful first, beautiful second

Delight that costs a frame or a tap is a bug. These are gates, measured in CI and on real devices; a piece that misses one does not ship, however good it looks.

- **Input is never late.** A tap, a keystroke or a tick is applied in the frame it happens. The moment plays after, on top. Adding ten items fast takes exactly as long as today.
- **Frame budget.** Every moment holds 120 fps on a ProMotion iPhone and 60 fps on the slowest supported Android (a 2021 mid-range phone, the reference in `test/perf/`), with a list of 500 items open. Measured with frame timings in the perf tests and on the two devices, before and after each piece; worst frame, not average.
- **Nothing at rest.** When nothing is happening, nothing animates, no shader runs, no ticker is alive: zero cost idle, zero battery. Paper grain is a cached image, not a live shader. A drying ink mark stops costing anything the frame it is dry.
- **Start-up untouched.** The cold start (D-79) opens to a focused add line as fast as today: shaders compile after the first frame, when the screen is idle (like `ItemIcon.prepare()`), and a mark made before they are ready draws without the wet edge.
- **One thing at a time.** At most one shader and one spring group run at once; a burst (a list cleared, a sync bringing 40 changes) becomes one moment. Housemates' marks arriving in bulk land without motion.
- **Cheap where it must be.** Stroke paths are built once per hand and cached; rolling figures repaint only their digits; motion is drawn in paint and transform layers, never by rebuilding rows or relayout. A list scroll never plays a moment.
- **Graceful down.** Low-end or thermally throttled devices (a missed frame budget twice in a run), web on a weak machine, and battery saver all fall back to the plain version of each piece: the same end state, the same words, no shader.
- **Function wins every tie.** Words stay readable at every moment (contrast holds while ink is wet), touch targets do not move under a finger, nothing hides a button, screen readers hear the fact ("Milk ticked by Sam"), not the decoration, and every moment is skippable by just carrying on.
- **Size.** The whole system adds under 150 KB to the app (shaders, the handwriting face cut to the glyphs it needs) and nothing to the web app's first load.

### 8. Threads: one thing, many features

A household does not live in tabs. Thursday's curry is a dinner on the plan, six lines on Groceries, a shop, a receipt, an expense, two balances, a cook, and leftovers on Friday. Today each tab tells its own piece and nobody tells the story. Threads tell it.

**A thread is a real link between things in different features.** A moment may travel along a thread only where the link is stored, never guessed (law 3). Links that exist today:

| Link | Stored as |
|---|---|
| List items → the expense that charged them | `list_items.generated_expense_id` (000121) |
| A planned meal → its cook | `recipe_cooks.meal_plan_id` (000112) |
| Receipt lines → purchases and ticked items | `ReceiptPurchaseMatcher` (canonical ids, in one save) |
| A chore → its supplies | `chores.supplies` (by name) |
| A person → everything they touched | `added_by`, `checked_by`, `payer_id`, `completed_by`, `cook_user_id`, ... |

Links to build (phase 3), each a nullable column plus its feed and undo behaviour:
- **list item → the meal it is for** (`list_items.for_meal_plan_id`): today `planList` writes the dinner into the line's note, which nothing can follow.
- **list item → the chore it supplies** (`list_items.for_chore_id`): today supplies match by name only.

**The threads, and what each one says:**

1. **Dinner.** Plan → "Shop for this week" → lines carry a faint mark of their dinner ("for Thursday's curry", the recipe's picture at their end) → ticked in the shop → **the dinner card on the plan gets an ink check: "Everything for Thursday's curry is in."** → cooked → the recipe's patina deepens → next morning, on the plan: "Curry leftovers for lunch?" (once, only when the cook had more servings than people home).
2. **Shop.** List → trip → last tick → ClosingLine "All 14 got. You and Sam." → "Split this shop?" → expense → **the balance rolls on Money the next time it is opened, from where it was to where it is**, with the shop named under it: "+ Groceries, Tuesday".
3. **Receipt.** One photo becomes an expense, purchases and ticks: one moment, not three. "The receipt ticked 7 things on Groceries and split €42.80." The ticked lines on the list carry the receipt's ink, so a housemate sees why they were ticked.
4. **Settle.** A payment sent → their phone: "Sam paid you €20" → confirmed → both balances roll → at zero, the two inks meet (Closed) on both phones, each the next time Money is opened.
5. **Supplies.** A chore's supplies on the list → bought → the chore row: "Supplies are in." → done.
6. **Away.** Away saved → each turn it passes on lands on the housemate with "Sam's away, this one's yours till Thursday." → back: "Your turns are yours again."
7. **Someone new** (a ripple, see below). Join → Lists: their ink in the roster (with its buzz) → Chores: "Mira's on the rota from Monday." → Money: "Repeating bills include Mira from the next one." → Calendar: their colour on the who's-around card → a keepsake a month later.
8. **Someone leaving.** Last day set → Money: "To settle with Sam before Friday." (only if not even) → settled: inks meet → their turns pass on, said once on Chores → after they go, their ink stays on everything they did, faded, never removed: the house remembers them.
9. **"That was me".** The merge re-inks the guest's marks across every feature they touched, each feature playing it once on its next visit.

**Rules for threads:**
- **Said where the origin lives, once.** The end of a thread is told on the screen of the thing it started from (the dinner card, the chore row, the balance), the first time that screen is visible after it became true. If the person is looking at it, it plays live. Never a push, never a toast on another tab.
- **One next step, at most.** A Closed moment may offer the natural next step in another feature ("Split this shop?", "Leftovers for lunch?"). One, never two; it is part of the moment, not a prompt, so it takes no prompt-budget slot; a dismissed offer for a thing is never offered again for that thing.
- **The story collapses.** When several moments of one thread come true at once (the receipt case), only the last plays, carrying the whole: one line, one motion.
- **Truth over completeness.** A thread with a missing link stops where the link stops. An offline device plays what it knows and catches up silently.

### 9. Ripples: one household change, every feature

Some changes touch the whole house: someone joins, leaves, goes away, is merged, the household is renamed or changes currency or time zone. A ripple is told once in each feature it actually changes, in that feature's own words, the first time the person opens it after the change. Never in features it does not change, never twice. A small per-person ledger (`ripple_seen:<userId>:<groupId>`, the change's id per feature) makes "once" true across visits; the change ids come from `household_changes`, so every phone agrees what happened.

### 10. Intent: every moment earns its place

Nothing ships because it is pretty. Each moment in the catalogue has a card with four answers, and a moment that cannot fill one does not exist:

- **What changed?** The fact, in one line.
- **For whom?** The person who acted, the people it affects, or both. A moment shown to someone it does not concern is noise.
- **Why now?** Why this instant and this screen, rather than later or elsewhere.
- **What is next?** Nothing (most moments), or the one next step (threads).

When moments collide on one screen, one plays, in this order: an error, then Undo, then the person's own Done, then a thread's end, then a Closed line, then a housemate's arrival, then a ripple, then a memory line. The rest wait for the next visit or are dropped when they stop being true.

### 11. Nothing lost, nothing waits

The base layer of delight is the app never letting you down: every action answers in one frame, everything undoes, offline is identical. Moments play on the device's own write, so offline gets the same moment. A moment that cannot be true (the server refused, a conflict) is taken back in the same ink it was written in.

## Restraint (owner, 2026-12-20: "I don't want to overdo it")

Most of the delight is in how ordinary things move and feel, not in extra things appearing. The test: someone using mitlist every day for a month should notice that it feels good, and should not be able to list the moments.

- **Words are rare.** All lines that come from moments (Closed, thread ends, ripples, memory, firsts) share one budget: at most 3 per app run and 5 per day per person. A normal shop says one thing at the end, or nothing.
- **Motion stays on the thing.** Nothing new appears to move: the tick, the line, the figure move as they already would, only better. No extra sparkles, trails or overlays.
- **The loud effects are kept for rare moments.** Inks flowing together and re-inking are for a balance reaching zero and for a merge. Wet ink is a short dry on the mark itself, never a splash.
- **About things, not people.** Lines describe things and the household ("Everything for Thursday's curry is in"). Cut: noticing a person's habits ("Mira likes the oat one"), which can feel watched.
- **Cut from the first build:**
  - "Back after three weeks";
  - "The usual Tuesday shop";
  - creases on lists (patina stays for recipes only);
  - the late-night quiet rule's extra cases.

  Add any of them back only if the month test says the app feels too quiet.
- **Each area is reviewed by the owner before the next one starts.**

## Budgets

- A Closed line: once per thing per day.
- Memory lines (returns, rhythm): at most one per visit to a screen, at most three per app run.
- A Keepsake: at most one a week per household.
- A Closed or memory line never shows at the same time as a prompt from `promptBudgetProvider`; the prompt waits for the next visit.
- Reduced motion: every state change is instant; words and haptics stay.

## The moments, screen by screen (first catalogue)

**Lists**
- Typing "mil…": the milk drawing fades in at the front of the add line before you press enter (Done preview).
- Tick: the check is drawn in your hand and ink, the words take a faint ink strike, the line settles to the ticked group (Done).
- A housemate ticks while you look: their stroke draws itself on the line and their first name shows beside it for a moment (Together).
- The last open item ticked: an ink line is drawn under the list, then "All 14 done, between you and Sam." The split offer sits under it when items had prices (Closed).
- Someone new ticks for the first time: "Mira's first tick" in her ink, once ever (First).
- An item back after weeks: its line says "Back after three weeks" on add (Memory).

**Chores**
- Done: the turn is stamped in your ink, then the next person's colour slides into the slot: "Next: Mira, Thursday" (Done).
- Every chore of the week done: "Everything done this week." (Closed)

**Money**
- An expense saved: its amount rolls into the balance (Done).
- A balance reaching zero: it rolls to €0.00, the two people's inks meet in the bar, "You and Sam are even." (Closed)
- A payment to you confirmed by them: their ink, "Sam paid you €20" (Together).

**Kitchen and calendar**
- Cook mode finished: the recipe gets a dated cooked mark; "Cooked for the 5th time" (Done + Memory). First cook of a recipe: "First time anyone made this here." (First)
- Every dinner of the week planned: the week line fills, "Dinners planned to Sunday." (Closed)

**Household**
- Someone joins: their ink appears for the first time, drawn into the roster (Together + First).
- "That was me" merges: the guest's marks re-ink to the person's colour across the history they were in. The merge is seen happening (Closed).
- Keepsakes arrive on the pinwall board (Keepsake).

The map of every place (plans/072-delight-map.md, 2026-12-20) is the starting point; the catalogue (every action on every tab with its tier) is the first deliverable of phase 0 and lives next to the code as `lib/moments/catalogue.dart`, so a new action cannot ship without a tier.

## How it is built

- `lib/moments/`:
  - `moment.dart`: a sealed `Moment` type per kind, each declaring its tier, words and budget key.
  - `moment_director.dart`: a provider. `moments.play(moment)` checks the budgets, the tempo, reduced motion and prompts, plays the haptic, and answers whether to show words.
  - `ink.dart`: `InkHand.of(userId)` and `InkColor.of(userId, roster)`.
  - `memory/`: pure functions over local data (purchases, cooks, completions, joins) that return a memory line or nothing, each with a gold test of true and false cases.
- Six pieces, each with light, dark and reduced-motion tests:
  - `InkStroke` (tick, strike, underline: a path drawn over time in a hand)
  - `SettleMove` (a line gliding to its new place)
  - `RollingFigure` (money and counts, `MitlistTypography.money`)
  - `InkArrival` (a housemate's stroke arriving, with their name)
  - `ClosingLine` (the Closed line, built on `list_quiet_line.dart`)
  - `KeepsakeNote` (on the pinwall board)
- Tokens: `MitlistSprings` in `theme/animations.dart` (`ink`, `settle`, `snap`, `roll`), scaled by tempo and turned off by `MitlistAnimations.enabled`; shaders in `frontend/shaders/` (`ink.frag`, `inkflow.frag`, `paper.frag`), declared in `pubspec.yaml`, warmed at start.
- Native haptics: `me.mitlist/haptics` (Core Haptics patterns on iOS, composed primitives on Android 11+), with the tier haptic as the fallback.
- Haptics by tier only: the 124 direct `Haptics.*` calls move behind the director, and a structure test (like `one_haptic_per_toast_test.dart`) fails on a direct call outside `lib/moments/` and `utils/haptics.dart`. Toasts that only repeat what the screen already shows are removed.
- Words: `moment*` keys in all five languages. Past tense, first names, real numbers, no exclamation marks, no praise ("great", "nice", "well done"), nothing about a person that compares or counts against them.
- A Moments page in debug builds (`/you/moments`) plays every moment in every tier, light and dark, at normal speed, slow, sprint tempo and reduced motion: one place to review and tune.
- Cost: an ink stroke's path is built once per hand and cached; a tick stays within one frame's build on the list's perf test (`test/perf/`).

## Rollout

0. Foundation: catalogue, director, ink, springs, the pen model, the three shaders, native haptics, the six pieces, the debug page, haptics moved behind the director. The tick ships first inside this phase, as the proof. It must pass every gate in law 7 on both reference phones, and if it does not make people say woah, the system is wrong and gets fixed before anything else is built on it.
1. Lists.
2. Money and chores.
3. Kitchen, calendar, memory lines, keepsakes on the pinwall board, threads and ripples (with the two links to build).
4. Household: joins and the "That was me" re-ink.

Each phase is looked at on a phone and on the web, light and dark, German at 360 wide, before the next.

## Not doing

Sound, streaks, points, badges, leaderboards, confetti off the pinwall board, a mascot, pushes or emails for a moment, and anything that compares housemates.

## For the owner to decide

1. Ticks and strikes in each person's ink (faint), instead of today's neutral grey check.
5. Paper grain behind the lists (visible only under ink), and wet-ink drying on every fresh mark.
6. The grandma's voice: which lines it may say (the list in law 6), and a handwriting face only for keepsakes.
7. Patina on recipes and lists that are used often.
2. Memory lines on items and recipes ("Back after three weeks", "Cooked for the 5th time").
3. Keepsakes as notes on the pinwall board.
4. Removing toasts that only repeat what the screen already shows.
