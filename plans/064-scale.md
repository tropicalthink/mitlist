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
| Open the app and add one thing fast | AnyList, OurGroceries | AnyList "slow when loading large lists" | list detail with 300 lines: first frame read 8,382 rows of purchase history; 3,286 after F1 |
| See two years of money | Splitwise keeps edit history, restore | Tricount: expenses vanish and come back after a refresh, balance differs after reinstall | Money refresh clears every cached expense but the newest page; with the history cached one frame takes 2.7 s (F3) |
| Work offline a week, then sync | Tricount and Cozi queue offline edits | Splitwise and Tricount: duplicates after offline entry; Settle Up: "syncs 1 time in 50" | week offline = 540 queued ops; 214 requests and 32 s on a 150 ms link before F2, 84 and 12.6 s after; nothing lost or doubled |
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
| F1 | Household prior rebuilt from raw purchase rows on list open and after every tick | list open reads 8,382 rows, 123-187 ms SQL; prior rebuild 173 ms (159-250), 7,469 rows | rows ~ items, not purchases | done 399041b64: list open 3,286 rows, 77-82 ms SQL; prior rebuild 91 ms (79-126), 2,261 rows |
| F2 | Purchase uploads go one request per tick | week offline: 214 requests (200 purchase), 32.1 s on 150 ms | under 20 requests, under 4 s | done 12b7963bd: 84 requests (70 purchase uploads), 12.6 s. The rest is the server's cap of 250 bought-together links per upload: a trip's ticks name each other, so 30 ticks carry 435 links. Raising the cap needs an older-server fallback; not done |
| F3 | Money: one sliver group per day; refresh drops cached history | warm: max frame 2,708 ms, 3.6 s busy in 3 s, scroll p50 13 ms (small: 1 ms) | O(visible) frames; history kept offline | timeline done (see commit "perf(money)"): one lazy list, sticky day header drawn over it; first frame 24-45 ms with 800 expenses, builds 445 (same as a 1-expense household); scroll comparable (old 26-30 ms p50, new 36-38 ms under load 113, debug; old built every day at open, new builds rows as they arrive). History kept on refresh: fix/060-real-bugs 6a9031abf |
| F4 | Home cold start fetches every list's items | 27 requests, 15 of them GET /lists/:id/items | | measured, left: once per session, 3 at a time, after the first frame, and it is what makes Home's "items left" exact. Removing it needs open counts in GET /lists and a Drift column (schema bump), for 15 small requests a session. Not worth the churn now |
| F5 | Purchase revision COUNT over all purchases per suggestion read | 3 ms (3-8) per call at 8,000 purchases | index-only | measured, left: a covering index (group_id, canonical_item_id, purchased_at, id) takes it to 1.4 ms and the prior query from 36 to 31 ms; reads run on Drift's background isolate in the app, so no frame gains. Not worth a schema step |
| C1 | A create retried after its answer was lost changes its body when the person edits meanwhile (item linked by the resolver, list renamed, recipe edited before it synced). The API answers a reused key with another body with 409, so the change dead-letters and the item shows twice | repro: `two_phones_stress_test` 'a word linked after its add went out unanswered', list and recipe tests 'unanswered' | a retry sends the first body | fixed c353b7740 (see Correctness) |

Not a problem at two years (warm, debug): Lists overview first frame 21 ms, scroll p50 2 ms;
Calendar first frame 10 ms; list detail scroll p50 4 ms; pinwall cache read 6 ms for 400 notes;
tick 12 ms (18 statements); add 10 ms.

Screenshots (not committed), before and after the timeline change, light and dark, at the top,
mid-day and while the next day pushes the pinned header:
`/tmp/claude-1000/s/338431829971/scratchpad/perf-064-scale/money-{before,after}-{light,dark}-{top,mid-day,push}.png`.
They match pixel for pixel by eye.

## Server (perf/064-scale-server, cherry-picked here)

Harness: `backend/internal/api/handlers/scale_harness_test.go` (`MITLIST_SCALE=1`, subset with
`MITLIST_SCALE_ONLY`): one two-year household among 300 small ones, 21 endpoints through the real
handlers; p50/p95, statements, bytes, and the plan of each endpoint's slowest query. Median of 7,
old and new builds alternating, ada at load 70-115 (counts are firm, times rough).

| endpoint | p50/p95 ms before | after | statements |
|---|---|---|---|
| POST /lists/ops, 100 ops | 4201 / 5649 | 2785 / 3183 | 802 -> 404 |
| GET /widget/snapshot | 41 / 51 | 42 / 51 | 26 |
| GET /groups/{id}/home | 21 / 29 | 22 / 37 | 6 |
| GET /calendar, 366 days | 14 / 21 | 13 / 18 | 10 |
| GET /lists/{id}/items, 300 live of 5,160 | 4.5 / 7.2 | 6.6 / 7.7 | 4 |
| GET /expenses, offset 700 | 4.6 / 9.0 | 5.6 / 6.9 | 4 |

Reads were already fast at two years and are byte-identical. Fixed: offset pages over expenses,
settlements, recurring expenses, recipes and chore turns repeated and skipped rows that tie on the
sort key (6 repeats per endpoint before, 0 after; `TestOffsetPages_TiesComeOnce`); a list ops batch
writes its events once and reads each list and item once; a server no longer reads back its own
SSE events; held events go out even if an op panics. Left: list ops still pay about 4 commits per
op (idempotency guard twice, the write, the digest), deep expense offsets sort the whole history
(keyset paging needs the app). No migration, no API change, no deploy order.

## Correctness under stress

`test/offline/two_phones_stress_test.dart`: two phones, one list, one server that answers each
op once per idempotency key like the API's middleware (a retry gets the first answer; the same key
with another body gets 409). 8 seeds of 90 random steps each: adds, ticks, amount changes, the
resolver linking a word after its add, drains and refreshes on a random link (good, no route, a
lost reply the server applied, a hang, 40% drops). Then both phones on a good network until
nothing is queued. Holds: every add on the server once, every tick ticked, both phones show
exactly the server's rows, nothing left queued, no key reused with another body. 3 to 18 lost-reply
replays per seed. Before the C1 fix the targeted case failed: the item showed twice on the phone
and its create stayed failed.

C1, the rule: an op that may have reached the server (it has been attempted) keeps its body. The
resolver's link stays on the phone (`updatePendingListItemCanonicalId`); a list rename waits for
the create's own follow-up update (already there for a rename made while the create was in
flight); a recipe edit queues as an update, and the recipe reads its queued create with the edits
behind it applied, so the screen shows the edit at once. Cost: an edit made after a failed offline
attempt goes out as a second request instead of folding into the create.

## Delight and smart features at scale (from the user's notes)

- Small animations and icons other agents add (item icons on add, category chips) must hold
  60 fps on the two-year fixture. Check: `scale_screens_test` list detail and Money frame stats
  before and after their change; list detail scroll p50 4 ms and Lists 2 ms today (debug).
- Smart features, measured (`test/perf/scale_smart_test.dart`: the 222 English gold words with
  the real catalog and embedder, wired as in the app, debug on ada): two years vs an empty
  household, resolve median 22 vs 20 ms (p95 37 vs 33), suggest 24 vs 23 ms, each keystroke 20 vs
  19 ms (p95 35 vs 34). History does not slow them. The one cost that grows with history is the
  prior's revision check (COUNT and MAX over purchases): 2.5 ms per call at 8,000 purchases
  against 0.2 ms empty, run on Drift's background isolate in the app. A covering index halves it;
  left for a schema step that has other reasons. The prior's SQL reads one row per item (F1); the
  embedder runs on a worker isolate (055). A new on-device model call goes through an isolate and
  is measured with this harness.
- Discoverability (the shopping trip being hidden): no action here unless a change costs frames.

## Calls for the user

- Raise the server's per-upload cap on bought-together links (250) so a week offline uploads in
  ~10 requests instead of 84. Needs a server change first and an older-server fallback in the
  app. Recommendation: later, with the next server release.
- Money opening refetches up to 500 expenses each visit (fix/060-real-bugs caaa4b433, for
  correctness). At two years that is 500 rows with splits per open. A server delta (changed since
  a cursor, plus deleted ids) would make it O(changes). Recommendation: yes, next server release.
