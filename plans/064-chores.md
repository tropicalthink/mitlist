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
| Plan + teardown | done | 6ddd74ec1 | this file |
| Chore catalog: room, rhythm, icon, supplies from a name (5 languages) | done | 67b4ec9db | gold set (111 rows): room 100%, rhythm 99%, 0/10 non-chores claimed; holdout (42 rows, written after the table, never tuned on): room 85.7%, rhythm 88.9%, icon 91.7%, 0/6 claimed. `test/utils/chore_catalog_gold_test.dart` |
| T3 icons on chore rows | done | b50999918 | 101/101 gold chore names get a specific icon (was 0) |
| T1 starter set | done | c0592340d, 8e4d7266f | 2 taps for 8 recurring chores in rooms (was ≈130 taps and keys for 10); `chore_starter_flow_test.dart` counts the taps |
| First turns shared out | done | 5db5bc03f | 6 chores set up together: 6/0/0 first turns before, 2/2/2 after (`chore_fair_turns_test.go`) |
| T2 credit the doer | done | 5db5bc03f, 711553f6c, 3df7beb0d | covered turn credited to the doer in the listing, details, least-done (service and job) and the ledger: 0% → 100% |
| Smart sheet: rhythm, zone, supplies from the name | done | 81eabb9bb, c389b9355 | "Clean the oven": 5 taps → 0 (Repeats, Monthly, More options, Zone, Kitchen), said as "From the name: Monthly · Kitchen"; unknown names fill nothing; a choice is never overwritten; corrections remembered per household on the phone; supplies one tap, never added unasked |
| How it splits on the tab | done | c2e772247 | newcomer steps 2 (⋮, How it splits) → 0 to see it, 1 to open it |
| German copy at 360 | done | 17ff5bf85 | starter title no longer cut off; "Jede Monat" → "Jeden Monat" |
| Away mode (D-54), server first | done | 04ec0bd34, bd1f8f7db, 08c4fda5b | 2-week holiday in a 3-person flat over 44 days (`choreschedule/away_simulation_test.go`): turns that went overdue 30 → 0, the traveller's turns overdue on return 0 → 0, gap between furthest ahead and furthest behind their share after the month 8.0 → 4.0 points, traveller's share of the week back 41% → 41% (fair: 33%; two round-robin chores come back to her first). DB tests in `chore_away_test.go`: turns in the holiday pass on with their day kept, rotations skip, reminders and the weekly summary leave the person out |
| Effort in the split (D-54) | done | 04ec0bd34, 08c4fda5b | split line in points ("Aylin 14 · Theo 9"), full split shows points and chores; "whoever has done least" picks by effort (Alice bathroom 3, Bob bins 1, Carol vacuum 2: next to Bob, was a three-way tie); sheet guesses effort from the name, 0 taps for a known chore |
| Catalog words (D-54) | done | c29542bcc | Mülleimer, Biomüll, Restmüll, compost, "put a wash on", dryer and more in 5 languages; gold 119 rows: room 100%, rhythm 99.1%; holdout (unchanged file): room 85.7% → 94.3%, rhythm 88.9% → 97.2%, icon 91.7% → 100%. Three of the fixed holdout rows were the misses named in call 6, so the holdout is no longer blind for them |

## Smart defaults (user note: the app works things out itself)

Every place a person chooses, types or sorts something the app could work out: a chore's room, how often it comes round, its icon, the supplies it uses, who starts the rotation. Done: icon, room and rhythm for the starter set, who starts. Next: the creation sheet prefills room and rhythm from the name as a visible suggestion and offers supplies as chips; a change is remembered per household.

## Discoverability (user note: features found only by poking around)

Walked as a newcomer on the Chores tab (counting from the tab):

| Job | Where it lives | Steps for a newcomer | Verdict |
|---|---|---|---|
| Set up common chores | empty state button (new) | 1 | fixed |
| How the work splits | one line on the tab ("Last 30 days: Aylin 6 · Theo 3") | 0 to see, 1 to open (was 2 behind ⋮) | fixed |
| Zones | ⋮ menu → Manage zones; chips appear only once zones exist | 2 | starter set now creates them |
| Skip a turn / move to tomorrow | tap a row → detail sheet | 2 | fine: the row is the obvious tap |
| Add supplies to a list | tap a row → detail sheet; the row says "2 supplies" | 2 | fine |
| Rotation order | creation sheet → Who → Order (folded) | 3+ | rare; leave |
| Cover a housemate's turn | tick their row under Everyone | 1, but nothing said it counted for you | fixed: "You · for Aylin" |
| Weekly summary | You → Weekly summary | 2, outside Chores | to look at |

## Temporary members (D-62)

A guest for three weeks or a summer subletter gets a last day: they set it themselves, or an admin does (D-21). Built server first on the away-mode ledger and the one leave path:

- `PUT`/`DELETE /groups/{id}/members/{user_id}/stay`, migration 000115 (`group_memberships.leaves_on`, `leave_reminded_on`, plain SQL). Turns due after the last day pass on the moment it is set; the rotation counts them away from the next day, so nothing new lands on them.
- Job `member-stays` (hourly): 3 days before, in the household's morning, the member and the housemates the Money tab pairs them with hear "Settle up before you go" / "Settle up with Lea" once (nothing for an even balance); once the day is over in the household's zone the membership ends through `endMemberships`, so the balance stays and can be settled, open turns pass on, and whatever leaving lets go of (perf/064-scale's claims and dinners once it lands) is let go. A household is never emptied.
- App: household settings (own row "Staying until"; an admin taps a housemate's row, so 40 rows stay a plain list), "Lea leaves on Jan 10" on Chores and "… Settle up before they go" on Money for the next 14 days; several read "Leaving soon: three names, N more".

| | before | after |
|---|---|---|
| Steps to say a guest leaves on a date | none: someone had to remember to remove them that day | 3 (row, Pick a day, OK) |
| Turns given to someone after they left | kept piling until removal | 0 (passed on when the day is set; tested) |
| Housemates told before they go | never | a line on Chores and Money 14 days ahead, a reminder 3 days ahead when money is open |
| Balance after the stay ends | n/a | kept and settleable (tested) |

Screenshots: `before3/` (383a7848f) and `after3/` in the 064 scratchpad: Chores tab, household settings and the dialog, 390 wide en light and dark, 360 wide de.

## Evidence

Screenshots (390 wide en light/dark, 360 wide de), rendered on ada with a scratch harness that is not in the repo: `before/` at a2f1d41eb, `after/` at this branch, in the 064 scratchpad (empty state, list with icons and split line, Done recently, the sheet after typing "Clean the oven", the common-chores page).

## Calls for the user

1. **Away mode** (T4, built after D-54: self only, since it silences a person's reminders and moves their turns; D-21 lets anyone leave by themselves the same way). Asked for by flatmates of the leading app and not shipped there: per-person away dates; rotation skips them, their open turns pass on, no reminders. It needs a plain-SQL migration (a member's away range) and an app control, so it is a new feature area. Recommendation: yes, next, server first.
2. **Effort-weighted fairness** (built after D-54). The catalog already rates each chore's effort 1 to 3; "whoever has done it least" could count effort instead of turns. Changes what the split line and the load sheet mean. Recommendation: yes, after away mode, behind the same split line ("Aylin 14 points").
3. **Take this turn** (not built). Covering is now credited when you tick a housemate's turn, which covers most of it; an explicit hand-over before doing it needs the reschedule op to carry an assignee. Recommendation: wait for real use.
4. **Weekly summary under You.** Two steps away from Chores. Recommendation: leave until the summary itself is reworked; the split line now carries the everyday "how are we doing".
5. **Merge order with fix/060-real-bugs.** Both touch chores_screen.dart, chore_service.go and chore_repo.go (Heed T-25). Whoever lands second resolves; the changes here are small and local (CreateChore's start index, the least-done count, completed_by in two reads).
6. **Catalog holdout misses** (5 of 42): short German compound heads ("Mülleimer", "Biomüll"), "put a wash on", "hoovering upstairs", "Dusche entkalken". They fill in nothing or a near miss; the household's correction is then remembered. Recommendation: add words as households report them, keep the holdout untouched.
