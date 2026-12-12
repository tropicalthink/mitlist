# 067 The daily loop: Home, calendar, notifications, widgets

Branch `feat/067-daily-loop` from a2f1d41eb. Area: the surfaces a person meets every day. Goal: the best "what's going on at home today" in the category, under D-50 (calm, delightful, smart, connected). Lists, money, chores and meals own their tabs (feat/064-*); onboarding owns first run (feat/066).

## Teardown

Sources: store listings and reviews, vendor help pages and comparison posts for the leading family organisers, shared calendars, flatmate chore apps, task apps with a morning overview, and wall-display hubs (searched 2026-12-11). Treat vendor comparison posts with care; review complaints repeat across sources.

What people love: one shared calendar in member colours; a morning agenda (one organiser emails it free, task apps push a morning overview); a wall display that shows today's routines and the week's dinners; widgets that show today.

What they complain about: notifications that are all or nothing, or three per chore (upcoming, due, late); notifications that never arrive; "a reminder to clean on a day I have no time just adds stress"; blank or stale widgets; no view of only what is due now; month view and search behind a paywall.

| Job a household needs done | Best elsewhere | mitlist today (code walk at a2f1d41eb) | Gap |
|---|---|---|---|
| What is on me today | Today agenda per person; wall display routines | Needs you: my chores due today or late, what I owe, payments to confirm, a reminder later today, the busiest list, tonight's meal (`widgets/hub/needs_you_section.dart`) | Small. Fixed to the calendar day: at 21:00 it still shows today's dinner and nothing about tomorrow |
| Tomorrow, in the evening | Agenda email the next morning; nothing in the evening | Calendar tab, or Chores tab and scan dates | **Big**: 2 taps and reading; Home never looks ahead |
| Dinner tonight and what is still to buy | Week of dinners on a wall display; lists separate | Tonight row opens the meal plan; the list shows open items | Connected moment missing (no one links tonight's meal to the open list) |
| Bills coming up | Not in family organisers; bill-split apps remind of debts only | Repeating bills on the calendar and Money, Repeating | **Medium**: not on Home; 2 taps |
| Know without opening the app (push) | Morning overview push; agenda email | Chore reminder per turn at **09:00 server time (UTC)**: 04:00 in New York, 01:00 in Los Angeles. Weekly summary Monday 09:00 UTC. A repeating bill is written and pushed at the household's **midnight** (its next_due is local midnight, the job is hourly). Housemates' list, expense and meal bursts push whenever they happen, also at night (`jobs/runner.go`, `jobs/chore_reminder.go`, `jobs/recurring_expense.go`) | **Big** for every household outside UTC+0..+3, and at midnight for every household with a repeating bill. No quiet hours anywhere |
| Few, grouped notifications | Complaint: one per chore per stage | One per turn; list, expense and meal-plan bursts coalesce (10 min sliding, 30 min cap) | Small: three turns on one morning are three pushes |
| A weekly picture | Weekly agenda email | Push "Your household had 12 activities this week" | Content not worth a push (a count) |
| Who is around | Shared calendar, colour per member | Calendar: who's around card, housemates' shared calendars | Small; not on Home (meals agent uses it for servings) |
| Calendar at a glance | Colour-coded week and month; month view paid in one | Week and month, meals, chores, bills, reminders, housemates' events | Small; two sibling branches edit `calendar_screen.dart` now |
| Widgets | Widgets are a top complaint when stale or blank | Native list, chores, quick add, household; snapshot with tonight's meal and balance | Small |

### Unfair advantages here

One household system: the app knows tonight's meal, what is still on the list, whose turn it is, the bill due Friday and who is around. A morning reminder can say "Bins and Dishes" in one line because chores, turns and the household's clock live together; Home can say "2 still on Groceries" for tonight's lasagne because meals and lists are one database. Offline-first (Home paints from Drift), private and self-hostable (no notification leaves without a reason).

## Targets and baseline

| # | Target | How measured | Before | After |
|---|---|---|---|---|
| T1 | Pushes landing in the household's night (22:00-07:00 local) | `go test ./internal/jobs -run TestDailyLoopWeek -v` (8 zones, the real jobs hour by hour) | 108 of 264 (41%); 21 of 33 a week in New York, Los Angeles, Sao Paulo; 9 of 33 in Europe and Asia | 0 of 240 |
| T2 | Pushes a 3-person household receives in a typical week | same harness | 33 (11 a person) | 30 (10 a person); nothing dropped, the chore pushes are grouped |
| T3 | Daily questions Home answers with 0 taps (morning / evening) | `test/widgets/hub/needs_you_day_test.dart`, code walk | morning 3 of 6, evening 1 of 6 (at 20:30 Home still showed tonight's dinner) | morning 4 of 6, evening 4 of 6 |
| T4 | Bugs met | failing test first | 3 (UTC reminders, midnight bills, Home frozen at its first build time) | fixed |

Typical household (T2): 3 people, 6 weekly chore turns each split over 2 mornings for each person, housemates add to lists in 5 sittings a week and expenses in 3, one meal-planning sitting, rent monthly and one weekly repeating bill, the weekly summary.

Daily questions (T3): my chores today; dinner tonight; a reminder later today; bills due in the next days; tomorrow's chores (evening); tomorrow's dinner (evening).

## Build order

1. N1 Scheduled news on the household's clock: chore reminders the morning they are due at 09:00 local, one push per person listing the day's chores; the weekly summary Monday 09:00 local; a repeating bill written and pushed from 09:00 on its day, not at midnight.
2. N2 Quiet hours: housemates' list, expense and meal-plan digests that fall due between 22:00 and 07:00 household time wait for 07:00.
3. H1 Home looks ahead in the evening: from 18:00 Needs you adds tomorrow's chores and tomorrow's dinner once tonight's has passed.
4. H2 Bills due soon on Home: a repeating bill due in the next 3 days.
5. H3 Tonight's meal says what is still on the list.

## Scoreboard

| Item | State | Commits |
|---|---|---|
| N1 chore reminders, weekly summary, repeating bills on the household clock | landed | ad123e60e, 0e85fa932 |
| N2 quiet hours for housemates' digests | landed | 3c6731886 |
| Week harness (T1, T2) | landed | ca2c6223b |
| App reads the chores_today push | landed | 1047fc72e (i18n), 76e2b3f77 |
| H1 evening look-ahead; H2 bills due soon | landed | 4c9d7ab7e |
| H3 tonight's meal and what is still on the list | not started (round 2 ran out before it) | |

T3 questions: my chores today (yes before and after), dinner tonight (yes), a reminder later today (yes), bills in the next days (no, 2 taps; now yes), tomorrow's chores in the evening (no, Chores tab and reading dates; now yes), tomorrow's dinner in the evening (no, calendar or meal plan; now yes from 20:00). Still not on Home: who is home tonight, what is still to buy for tonight's meal.

Screenshots (not in the repo): `/tmp/claude-1000/s/338431829971/scratchpad/ux-067-daily/before/` and `.../after/`: `home_1_morning`, `home_2_evening`, `home_3_evening_de_360`, `home_4_evening_dark` (390 wide unless named).

Deploy: server only, no migration. Old apps read the grouped chore push from the server's title and body ("Your chores today", "Bins, Dishes"); a single chore keeps the old template.

Big households (D-55): Needs you stays capped at five rows (three chores) at any size, and the chore push is one per person whatever the house's size. Digests are the load that grows: each housemate's sitting pushes everyone else, so at 40 members with two sittings each a week a person would get about 78 list digests a week (model, not measured). See call 2.

## Round 2 (D-59)

The user took all five calls as recommended (D-59).

| Item | State | Commits |
|---|---|---|
| Drop "Chore due soon" from the app (server field kept) | landed | 8409a2ca1 (l10n), 786276f4b |
| Who is home tonight next to dinner on Home, with the meal planner's rule (`mealHome`, `utils/meal_home_line.dart`) | landed | a74336392, 621861a87 |
| Weekly summary says what got done and what is ahead (push, in-app, web push; five languages) | landed | a4dd736c7, 75993cc48 (l10n), a52dfef66 |
| Big houses: one list digest an hour, to followers | landed | 4eee1914d, a5b394876 (l10n), cfc9f70de |
| Quiet hours | unchanged, as decided | |

T5, list pushes a person receives in a week, 40-person house (four floors of ten with a floor list each, a shared Groceries for 28 and Supplies for 12, two daytime sittings a person; `go test ./internal/jobs -run TestBigHouseListWeek -v`, the real digest job minute by minute, "before" being the same job told the house has eight members): **before 78 a person (3,120 in all), after 21.9 (877)**, and nobody misses a sitting on a list they follow. Houses of eight or fewer are unchanged.

How: past eight members (`models.BigHouseholdMembers`) a list's due batches merge into one digest ("Sam and 2 others added 9 items to Groceries"), at most one an hour per list (`lists.digest_sent_at`), sent only to members who follow the list: they opened it or added to it (`list_notification_follows.opened_at`) unless they turned "Notify me" off, or turned it on themselves. Someone who added in that hour hears only of the others' additions. The app reports an open (`POST /lists/{id}/notifications/opened`, which answers the reader's setting) and shows "Notify me" in the list menu only in a big house; `PUT /lists/{id}/notifications/follow` changes it. Migration 000111.

The weekly push now reads, for example, "Last week: 6 chores done, 14 things bought, 1 meal on the plan. This week: Rent due Friday, Internet due today, 5 chores due, 4 meals planned." A week with nothing done and nothing ahead sends nothing. The email (for people who turned email on) carries the same title and body, as every notification email does (`deliverEmailAsync`); since the merge of wave B's notification contract the server writes the push and the email in the reader's language too (`notifcopy` template `weekly_week`, "Your week in <household>").

Screenshots (not in the repo): `/tmp/claude-1000/s/338431829971/scratchpad/ux-067-daily/after2/`: `home_5_whos_home`, `home_6_whos_home_de_360`, `home_7_whos_home_dark_40`, `weekly_1_en`, `weekly_2_de_360`, `weekly_3_dark`.

Deploy: server first (migration 000111; `other_actors` is a new copy param that older apps ignore, reading "Sam added 9 items"). An app without the opened call never follows by opening, only by adding, so in a big house its person hears less until they update.

## Round 3: tests that pass at any hour, and the wave-B merge

new-main-fr 383a7848f merged in (29f0dc3c2), keeping wave B's `RunAt` fix for the recurring and reminder job tests over this branch's. Merge fallout fixed: the weekly summary's import and test fake, the count-words test (eef285f37), the plural check for the several-people digest (a8cf13a55). The server's own words for the Monday push and big-house list digests (wave B's `notifcopy`): template `weekly_week` and the `other_actors` digest render in the reader's language on the locked phone, in the email and in the web push, under "Your week in <household>" (3bda67d35 l10n, f1d8c45b9), with contract vectors Go and the app both check.

Sweep for hour- and day-dependent backend tests, proven by running the suite on three clocks (scripts in the session scratchpad only, never committed):

| Clock | How | Result |
|---|---|---|
| real, 01:48-02:00 UTC (inside the 01:00-09:00 window that broke the six recurring tests) | plain `go test -p 1 ./...` | 36 of 36 packages ok |
| 2026-12-12 02:00 UTC | Go clock moved with an `-overlay` on `time.Now` (libfaketime cannot move Go), Postgres moved the same amount with libfaketime | the 35 packages without the DB-heavy handlers ok on the Go-only shift; handlers, jobs, repositories, cmd/api ok on the shared shift |
| 2026-12-11 23:30 UTC | same | same: all ok |

A Go-only shift fails about 10-27 handler tests whenever the Go and database clocks disagree (codes "expire", reminders not yet due): those are the two clocks disagreeing, not the hour, and all pass once Postgres runs on the same clock. No other test depends on the hour or day it runs; nothing new needed a clock.

## Calls for the user

1. **Drop the "Chore due soon" toggle.** The job now sends one push on the morning chores are due and never a day-before one, so that toggle (Notifications settings) does nothing. Recommendation: remove it from the app; keep the server field for older apps.
2. **Digests for big households.** Recommendation: past 8 members, one digest per list per hour across all housemates instead of one per housemate's sitting, and a per-list "Notify me" that defaults on only for lists the person has opened. Needs a measured week at 40 members first.
3. **Per-person quiet hours.** The night is the household's 22:00-07:00 today. Recommendation: wait; add a per-person setting only if night workers ask.
4. **The weekly summary's words.** It says "Your household had 12 activities this week", a count nobody acts on. Recommendation: say what got done and what is ahead (chores done, money spent, the bill due this week) or stop sending it; I lean to rewriting it.
5. **Who is home tonight on Home** (from shared calendars), next to the meal row. Recommendation: yes, after the meals agent's servings-from-who-is-home lands, so both read one rule.
