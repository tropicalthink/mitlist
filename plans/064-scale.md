# 064: Speed and reliability at scale

Goal: a household two years into mitlist (thousands of list items and purchases, hundreds of
expenses, a long pinwall, several households per person, slow phones, bad networks) finds the
app instant and never loses or duplicates anything. Branch `perf/064-scale` (app) and
`perf/064-scale-server` (server, own agent). Measured on ada; every number names its harness.

## What people meet in this category (teardown)

Sources: app store reviews, vendor forums and help pages, third-party reviews, gathered 2026-12-11
(search summaries, many reviews years old; Reddit searches returned nothing).

| Household job | Best competitor and how | What people complain about | mitlist today (measured below) |
|---|---|---|---|
| Two people edit one list in a shop | OurGroceries: near-instant sync, praised | Bring!: items added on one phone never show on the other, "log out or reinstall"; Keep and FamilyWall: items reappear | SSE with gap replay (058); list ops batched; two-phone stress below: no loss, no doubles |
| Open the app and add one thing fast | AnyList, OurGroceries | AnyList "slow when loading large lists" | list detail with 300 lines: first frame reads 8,382 rows of purchase history (F1) |
| See two years of money | Splitwise keeps edit history, restore | Tricount: expenses vanish and come back after a refresh, balance differs after reinstall | Money refresh clears every cached expense but the newest page; with the history cached one frame takes 2.7 s (F3) |
| Work offline a week, then sync | Tricount and Cozi queue offline edits | Splitwise and Tricount: duplicates after offline entry; Settle Up: "syncs 1 time in 50" | week offline = 540 queued ops; 214 requests, 32 s on a 150 ms link; nothing lost or doubled (F2) |
| Years of done items | To Do and Keep slow down past ~1,000 to 7,000 completed items | "unusable until completed tasks are moved out" | ticked items stay in Drift; reads stay indexed (scale_db_test) |
| Background freshness | TimeTree, Cozi polling | minutes of lag, stale widgets | SSE live, widgets pushed (047) |

Top complaints across the category, ranked: (1) a change never reaches the other phone and the
fix is a reinstall; (2) items or expenses vanish or deleted ones come back; (3) duplicates after
offline use or a retry; (4) long history makes the app slow; (5) background lag. mitlist's
unfair advantage: one offline-first household system with an idempotent outbox, SSE gap replay and
on-device intelligence, so (1) to (3) are structural, not features; this pass holds (2) to (4)
at two years of data.

## Harness (rerun: `flutter test test/perf/scale_*`)

- `test/perf/scale/two_year_household.dart`: the fixture. One deterministic description, written
  as the phone's Drift database (`seed`, 13.5k rows: 15 lists, a 300-line weekly shop, 8,000
  purchases, 1,500 bought-together pairs, 800 expenses with splits, 400 pinwall notes, 260 household
  canonicals) and as the server (`ScaleServer`, paged like the real API).
- `scale_db_test.dart`: hot local reads and writes, median of 9, statements, rows.
- `scale_screens_test.dart`: Home, Lists, list detail, Money, Calendar opened cold on the saved
  copy with the server 300 ms away; small household, then two years twice (the first two-year open
  compiles row code in the debug JIT). Frame times are debug-build wall time per 16 ms pump: compare
  runs, not phones. Rows and statements do not depend on load.
- `scale_drain_test.dart`: a week offline (7 shops: 105 adds, 200 ticks, 35 renames) then the
  drain on a 150 ms link (fake clock); asserts every add once and every tick on the server.
- ada load during runs: 34 to 38 on 16 cores; times are noisy, counts are not.

## Scoreboard

| # | Finding | Baseline | Target | Status |
|---|---|---|---|---|
| F1 | Household prior rebuilt from raw purchase rows on list open and after every tick | list open reads 8,382 rows, 123-187 ms SQL; prior rebuild 173 ms (159-250), 7,469 rows | rows ~ items, not purchases | measuring |
| F2 | Purchase uploads go one request per tick | week offline: 214 requests (200 purchase), 32.1 s on 150 ms | under 20 requests, under 4 s | open |
| F3 | Money: one sliver group per day; refresh drops cached history | warm: max frame 2,708 ms, 3.6 s busy in 3 s, scroll p50 13 ms (small: 1 ms) | O(visible) frames; history kept offline | open, T-23 posted |
| F4 | Home cold start fetches every list's items | 27 requests, 15 of them GET /lists/:id/items | | open |
| F5 | Purchase revision COUNT over all purchases per suggestion read | 3 ms (3-8) per call at 8,000 purchases | index-only | open |

Not a problem at two years (warm, debug): Lists overview first frame 21 ms, scroll p50 2 ms;
Calendar first frame 10 ms; list detail scroll p50 4 ms; pinwall cache read 6 ms for 400 notes;
tick 12 ms (18 statements); add 10 ms.
