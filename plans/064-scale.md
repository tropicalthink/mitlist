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

## Big houses and churn (D-55)

Two more households: a 40-person co-living house and a 120-person student hall, where people
join and leave every month (10 in, 8 out). Client harness: `test/perf/scale_houses_test.dart`
(4 / 40 / 120 members). Server harness and fixes: see the server part below.

Member limit (measured by reading the code): there is no hard cap. Billing only: more than
`FREE_MEMBER_LIMIT` (4) members needs one premium member; a self-host without billing has no
limit at all.

Lists of people (ada, debug widget test, first frame after the tap):

| 120 members | before | after |
|---|---|---|
| Expense sheet, unfold Paid by + split | 974 ms, 2,177 builds, 10.4 screens tall | 129 ms, 477 builds, 1.6 screens |
| Split in Exact amounts | 1,935 ms, 6,137 builds, 123 text fields | 154 ms, 671 builds, 11 text fields |
| 40 members, unfold | 365 ms, 4.1 screens | 124 ms, 1.6 screens |

From 12 active members (`HouseholdPeopleList`, `widgets/member_search.dart`), a list of people
shows the picked ones first and six in all, a search by the start of any name (accents folded)
and "Show all N". Used by the expense sheet's Paid by and split (plus Everyone / No one), the
chore who-picker and the household page (former members fold behind "Former members (N)" once
there are more than five). Who's around in the calendar lists the people who share and puts the
rest in one line. A household under 12 sees exactly what it saw before (tests hold it).

Screenshots (rendered on ada, not committed; in the dark ones the sheet sits on a transparent
capture with no bottom-sheet surface behind it, so some text is hard to read, the same before
and after): `/tmp/claude-1000/s/338431829971/scratchpad/perf-064-scale/houses-{before,after}-{light,dark}.png`.

Already fine at size (read, not changed): pinwall presence caps at 4 avatars and "+N"; Home
"Needs you" shows only the reader's rows (D-41); the activity feed is per event, not per person;
the invite page shows a few circles and "+N" (its screen-reader label still reads every name).

Churn bugs found and fixed (each test failed first):
- A new expense in any household someone had left was split with them by default (the roster
  lists former members for history). The server refuses a split naming a non-member, so the
  expense never saved. `expense_creation_sheet_test` "a new expense is not split with someone
  who has left".
- Who's around listed every former member as "Doesn't share a calendar", and a former member
  counted toward the share hint. `calendar_screen_test` "who's around leaves out someone who has
  left".

Checked and right already: a returning member reuses their membership row (`left_at` cleared,
`group_repo.go`), so the roster lists them once; an arrival is added to the open sheet's split
on a roster refresh and to new rotations; editing a chore that names a former member is not
refused (the server only checks people the edit adds).

Server (perf/064-houses-server, cherry-picked here: 3a2cd2853, ae3ba2c50, 93cd17ad5, 65a172b26,
65235417f). Harness: `backend/internal/api/handlers/scale_harness_test.go` with households of
43, 123 and 303 people and two years of arrivals and departures. Counts are exact; times are
from ada at load 46-115, so treat them as rough.

| POST /expenses split across everyone | 43 people | 123 people | 303 people |
|---|---|---|---|
| statements, before -> after | 98 -> 14 | 258 -> 14 | 618 -> 14 |
| p50 ms, before -> after | 113 -> 40 | 357 -> 197 | 265 -> 53 |

Every other endpoint measured stays at 2-10 statements and under 10 ms p50 at every size: home,
activity, settlements, chores, calendar, weekly summary, invites, lists, notifications. Three
grow with the house: finance summary (48 ms and 261 KB at 303 people), widget snapshot
(43 ms at 303 people) and the balance totals query (41 ms at 303 people; it reads former
members' splits too).

Notifications per person per week: 23 / 62 / 149 before, 13 / 34 / 78 after. An expense now
notifies only the people in it (migration 000110, `recipient_ids` on the digest row). The largest
source left is list visits, which still go to everyone.

SSE: each write sends one frame to every open stream. Presence is the cost that grows fastest:
every app open or close sends the whole online list to everyone (3.6 MB at 303 people),
growing with the square of the people online. Not changed: a compatible fix needs a new frame
type that older apps would have to learn.

Churn on the server (tests in `household_churn_test.go`, the first two failed first):
- Someone who left kept their claims on list items and stayed the cook of future dinners. Every
  way of leaving now lets go of both (`releaseFormerMembersHolds`, called by `endMemberships`).
  Migration 000109 cleans up people who left before.
- Already right, now tested: a leaver's debt stays on the balances and can be settled, turns pass
  on, arrivals join the rotation, and a returning member comes back cleanly.
- Left open: a repeating expense pauses when one of its people leaves, and arrivals are never
  added to it; the feed has no "left" event; rejoining resets `joined_at`.

Deploy note: migrations 000109 and 000110 are plain SQL (D-38). 000107 and 000108 are taken by
the chores agent's uncommitted work. golang-migrate never runs a version below the one the
database is at, so 000107 and 000108 must reach production before or together with
000109 and 000110, or be renumbered above them.

## Sections: floors and kitchens (D-62 item 5)

A hall of 120 shares a building, not a fridge. People live by floor or kitchen: they shop for
their kitchen, clean their floor, split their kitchen's milk. Search and folding (D-55) make a
big household's lists of people bearable; sections make the household itself the right size.

What a section is: a named part of the household ("Kitchen 2", "Floor 3"). A member is in none,
one or several. Nothing is private: everyone can still open everything. A section only decides
what comes first and what a new thing defaults to.

What it scopes, and how:

| Area | With sections | Without (and for anyone in none) |
|---|---|---|
| Lists | A list may belong to a section. The Lists tab shows your sections' lists first, then the whole household's, then other sections' folded under "Other sections (N)". A new list defaults to your section when you are in exactly one. | As today. |
| Chore rotations | A chore may belong to a section: its turns go round that section's members only (away, effort and temporary stays still apply). | As today: everyone. |
| Splits | The expense sheet's people get a "My section" chip next to Everyone and No one; a new expense in a big household starts split with your section when you are in exactly one. The server needs nothing: a split names its people. | As today. |
| Notifications | Follow what the thing already does: list pushes go to the people who use the list (D-62), chore pushes to the turn's holder, expense pushes to the people in it. A section list's first users are its section. No section-wide broadcast is added. | As today. |
| Home | "Needs you" is already personal (D-41). The feed stays the household's; a later step may show your section's first. | As today. |

Invisible for small houses: sections show only in a big household (12 or more people,
`kBigHouseholdMembers`), and a smaller one never asks the server about them. A household that
shrinks below 12 keeps its sections on the server and sees household-wide lists again. A big
household with no sections sees only the Sections card in settings. An older app ignores them.

Who may change them: an admin creates, renames and deletes sections and places people; any member
may join or leave a section themselves (calm: nobody waits for an admin to say "I live on floor
3"). Leaving the household does not delete the rows: a section's members are read through active
memberships, so a former member drops out on their own and someone who comes back is back in
their kitchen.

Server (backward-compatible, plain SQL, D-38):
- Migration: `household_sections (id, group_id, name, created_at)`, unique name per household;
  `household_section_members (section_id, user_id)`; nullable `lists.section_id` referencing a
  section, `ON DELETE SET NULL`, so deleting a section makes its lists household-wide again.
  Chores get their column with rotations by section (not built).
- `GET /groups/{id}/sections` lists them with their active members; `POST`, `PATCH`, `DELETE
  /groups/{id}/sections[/{sid}]` (admin); `PUT /groups/{id}/sections/{sid}/members` (admin,
  replaces) and `POST`/`DELETE /groups/{id}/sections/{sid}/members/me` (anyone, themselves).
- `PUT /lists/{id}/section` places a list (a section of the list's household, else 400); `GET
  /groups/{id}/sections` returns each section's `list_ids`, so list routes stay unchanged. Chores
  would take it with rotations by section; not built.
- `/oauth/providers` says `sections: true`, so the app offers them only on a server that has
  them.

Order: server first (tables, routes, lists), then the app (settings card, list grouping and
default, the split chip), then chore rotations with the chores agent, whose rotation code
(away, effort, stays) is on feat/064-chores.

## D-62 work, landed on perf/064-scale

Measured on ada with the houses harness unless marked otherwise.

| Change | Before | After | Commit |
|---|---|---|---|
| Presence, bytes to all streams per close/open, 40 people | 78 KB | 8 KB | 2dcf8208d |
| Presence, 120 people | 607 KB | 23 KB | 2dcf8208d |
| Presence, 303 people (close / open) | 3,599,840 / 3,623,577 B | 57,078 / 57,267 B | 2dcf8208d |
| Purchase upload, bought-together links per request | 250 | 2,000 (server says `purchase_peer_links`) | f2fe343b7 |
| Opening Money with nothing changed | full answer (finance summary 261 KB at 303 people) | 304, headers only (inferred, not timed) | dcb1edb7e |

- The app asks for presence deltas (`presence=delta`, d2e46b750) and keeps the full set; an older
  server keeps sending full lists. The server sends the full set on connect and every 12
  keep-alives, so a missed frame heals.
- The feed says who left (`member_left`, asked for with `include=member_left`, never on Home) and
  who came back (`context: rejoined`); a rejoin keeps its first join day (000116, 5d8a00724).
- A quiet note in household settings above 300 people, no cap (58a9a3de3).
- A week offline: `RecordPurchases` is four set-based statements however many items. The request
  count at 540 ops with the bigger cap was not re-measured; about 9 uploads is inferred from 70
  uploads at 250 links.
- Sections: server beefed2a9 (000117), settings and split chip 5910cf112, lists c62b557ef.
  Chore rotations by section are not built and have no column yet; they are offered to the
  chores agent (Heed T-38), who would add `chores.section_id` with them.

## Calls for the user

- Money "what changed": shipped as a 304 when nothing changed. A true delta (changed since a
  cursor, plus deleted ids) would also make a visit after one new expense cheap. Recommendation:
  only if a big household reports slow Money visits; the 304 covers the common case.
- Chore rotations by section (a rotation among the chore's section). Recommendation: yes, by the
  chores agent, who owns rotations.
- A section's own notifications (a list push only to the section). D-62 already sends list
  pushes only to people who use the list, which covers most of it. Recommendation: not now.
- Roles beyond admin (a floor lead who can change their floor's section). Recommendation: not
  now; anyone joins or leaves a section themselves, an admin does the rest.
- A member cap: none, a quiet note above about 300 (D-62, done).
