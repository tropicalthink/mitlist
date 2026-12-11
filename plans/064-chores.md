# 064 Chores: a household rhythm, second to none

Branch `feat/064-chores` from a2f1d41eb. Area: recurring chores, turns, rooms, supplies, reminders, completions, Needs you, the weekly summary. Goal: beat the leading chore apps for shared homes on outcomes, inside the calm direction (D-20).

## Teardown

Sources: store listings, release notes and reviews (App Store, Google Play, justuseapp, appgrooves), comparison blogs (several run by competitors, weighed accordingly), 2026-12-11. Competitors are named here only for the analysis; nothing in the app copies their names, look, art or wording.

What people love: effort-weighted chores so a bathroom counts for more than a wipe; rooms as the frame for chores; "need-based" chores that come back when due rather than on a calendar; a partner seeing what was done; a vacation mode; fewer, specific reminders.

What they complain about: heavy setup ("list every room and task first", defaults too aggressive); fairness counted by task count, or per household not per person; rotation that cannot cope with a person who skips or is away ("had to reset everything"); after a vacation every task is overdue at once; all-or-nothing notifications; ads and paywalls on basic features; failed saves offline; chore dates drifting a day.

| Job a household needs done | Best competitor today | mitlist today (code walked, a2f1d41eb) | Gap |
|---|---|---|---|
| Set up the home's chores fast | Room-based starter lists, still a lot of setup; defaults criticised as too frequent | Empty state offers 3 titles; each opens the full form and defaults to a one-off chore (`_Recurrence.none`), so a weekly chore needs the schedule fold opened. 10 recurring chores ≈ 130 taps and keystrokes | **Big.** No starter set, no rooms on first run, suggestions create one-offs |
| Know what's mine today | Today list per person | Hero "your turn" + Me/Everyone filter, cache-first, offline | Small |
| Done in one tap, with undo | One tap; some lack undo | One tap, settle animation, undo toast, offline outbox | None |
| See who did what | Per-household history; per-person rare | "Done recently" ledger (48 h) and a 30-day load sheet | **Bug:** a turn someone covers is shown as done by the person whose turn it was; "least done" rotation also counts the assignee, not the doer |
| Fair split everyone can see | Effort points 1-3; per-person leaderboard behind a paywall in one app; others count tasks | Load sheet counts completions, all weighted equal | Medium: no effort weight |
| Cover / swap a turn | Hand off in a tap in a few small apps; most lack it, users ask | Anyone can tick another's turn (credit wrong, above); the server can reassign a turn (`RescheduleChore` takes an assignee) but the app offers only "Move to tomorrow" | Medium: no "Take this turn" |
| Away / vacation | Whole-household pause in two apps; per-person away mode is a top request in the leading flatmate app, not shipped | None: turns keep landing on someone who is away | **Big** for shared homes |
| Reminders that respect people | All-or-nothing in the leading flatmate app | Per-household opt-out of chore-due pushes; one reminder per turn | Small |
| Overdue that doesn't shame | Dirt bars, red overdue counts | Calm due labels, "Move to tomorrow", skip with a reason | Small |
| Supplies to the shopping list | Separate apps for lists, or a plain shared list | Supplies on a chore, one tap to a list, offline | Ahead (unfair advantage) |
| The weekly picture | Streaks, coins, leaderboards | Weekly summary with completions per person and category | Small |
| Little delights | Room art, coins, decorations | Settle animation only; rows are text | Medium: no chore icons |

## Unfair advantages

One connected household system: supplies flow into the shared shopping list (with on-device grocery linking), chores live on the household calendar and Home's Needs you, the same member colours as Money, offline-first everywhere, self-hostable and private, no ads and no paywall on fairness. Single-purpose chore apps cannot send supplies to a real shopping list or see that someone is away from the calendar.

## Targets (measured, before → after)

| # | Target | Baseline | Goal |
|---|---|---|---|
| T1 | Taps and keystrokes to set up 10 recurring chores in rooms, rotating among everyone | ≈130 (3 suggestions × 5 taps + 7 typed chores × ~17) | ≤ 6 |
| T2 | Covered turns credited to the person who did them (ledger, rotation "least done") | 0 % | 100 % |
| T3 | Common chore names (gold set, 5 languages) shown with a specific icon | 0 % (no icons) | ≥ 90 % |
| T4 | New turns given to a member who is away | all of their share | 0 |

## Delight candidates, ranked by how often a person meets them

1. Chore icons on every row (queue, ledger, Needs you, detail): every visit.
2. The tick of finishing your turn: settle + one haptic already; the toast names who's next. Keep.
3. "Covered for Sam" credit: whenever someone helps out; it is the thank-you.
4. A quiet line when the whole house is on top of things this week (no overdue, everyone did a turn): weekly.
5. Streaks: dropped. Any streak breaks, and a broken streak shames; the weekly line says the same thing kindly.

## Build order

1. Starter set (T1): a full page from the empty state and the ⋮ menu; rooms with recommended chores, frequencies and icons, preselected; one solid "Add N chores"; created offline-first, rotating among everyone, room as zone.
2. Credit the doer (T2): server returns `completed_by` on assignments; least-done counts completions by doer; ledger reads "Alex · covered for Sam".
3. Chore icons (T3): on-device keyword table in 5 languages, room fallback.
4. Away mode (T4): per-member away dates; rotation skips them; their pending turns pass on.
5. Take this turn: detail sheet action for a housemate's turn.
6. Effort weight and the weekly line, if time allows.

## Scoreboard

| Item | State | Commit | Evidence |
|---|---|---|---|
| Plan + teardown | done | | this file |

## Calls for the user

(filled at the end)
