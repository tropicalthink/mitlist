# 074 · Lean: as many people as possible on as little machine as possible

Status: done on perf/lean (2026-12-25). Follows 073, which made fewer
questions wait; this one is about what each request, each open app and each
row costs.

## Headline

One core and 512 MB for the API, one core and 1 GB for Postgres, a commit that
waits 10 ms as production's does, 3,300 households with two years behind them:

| | before | after |
|---|---|---|
| people at once with p99 under 100 ms | 2,000 | 3,000 (2,500 when they all arrive at once) |
| a day (the model below) | 96,000 | 144,000 (120,000) |
| what happens past it | the server is killed for memory and everyone is out | answers get slower: Postgres's core is full |
| memory per open app | 90 kB | 18 kB |
| API memory with 2,000 at once | 269 MB | 64 MB |
| 1,000 open apps doing nothing: statements a minute | 4,440 | 64 |
| their CPU, API and Postgres | 22.6 ms/s | 7.2 ms/s |
| disk for a busy household of four, a year | 2.5 MB | 2.2 MB |

What is only a laptop's number: people, milliseconds, cores. The laptop had
other work beside it (load 8 to 18), so trust the ratio. What holds anywhere:
statements, commits, bytes, kB per open app.

The day is a model, not measured people: four opens a day of three minutes,
the busiest hour 2.5 times the average, one phone in three with widgets, and
the requests the app's code sends (`cmd/api/crowd_test.go`, top).

| at once | p99 before | p99 after | Postgres core | API MB |
|---|---|---|---|---|
| 1,000 | 38 ms | 20 ms | 0.41 → 0.28 | 155 → 45 |
| 1,500 | 36 | 19 | 0.55 → 0.37 | 216 → 53 |
| 2,000 | 75 | 23 | 0.73 → 0.51 | 269 → 64 |
| 2,500 | 189 | 88 | 0.85 → 0.66 | 364 → 75 |
| 3,000 | killed | 70 | · → 0.76 | · → 79 |
| 3,500 | | 282 | 0.95 | 91 |

Started straight at 2,500 the old server is killed (`oom`, exit 137) and the
new one answers with p99 109 ms; at 3,000 with 228 ms.

CPU of one everyday request, API / Postgres, in ms:

| | before | after |
|---|---|---|
| GET /groups | 0.40 / 0.96 | 0.34 / 0.43 |
| GET /groups/{id}/home | 1.12 / 5.10 | 1.05 / 4.05 |
| GET /chores/current | 0.64 / 1.48 | 0.58 / 0.98 |
| GET /finance/summary | 0.47 / 1.61 | 0.34 / 0.88 |
| GET /widget/snapshot | 1.51 / 5.60 | 1.26 / 2.85 |
| GET /lists/{id}/items | 0.67 / 0.52 | 0.59 / 0.38 |
| POST an item | 0.73 / 2.44 | 0.66 / 1.77 |
| POST /lists/ops, 8 changes | 2.12 / 7.69 | 2.06 / 5.90 |
| POST /expenses | 1.05 / 4.46 | 0.89 / 2.56 |
| a tick | 0.63 / 1.32 | 0.60 / 1.34 to 1.55 (no gain to show) |

**The two servers** (a guess from the ratios; their cores were not measured and
do other work): if Postgres gets two cores, 3,000 to 6,000 people at once,
150,000 to 290,000 a day by the model. The API needs about one core and
100 MB for that. Every question goes to the primary; the standby answers none.

## Run it again

```
scripts/people.sh                          the ramp
MITLIST_PEOPLE=2000,3000 scripts/people.sh these many at once
MITLIST_PEOPLE_COST=400 scripts/people.sh  CPU, WAL and bytes per request
MITLIST_PEOPLE_IDLE=1 scripts/people.sh    nobody, and 1,000 open apps
scripts/people.sh stop                     removes the database
```

`MITLIST_PEOPLE_API` runs another build's binary, `PEOPLE_SQL` tries an index
or a setting, `MITLIST_PEOPLE_ENV` an API setting. The cost run weighs CPU
against a fixed piece of work, because a busy laptop is up to twice as slow.
The bench speaks to the API directly, not through nginx.

## What was done

1. **An open app** kept what serving a request takes: 45 kB of buffers,
   contexts and a deep goroutine, and asked Postgres for its household's
   presence by itself. The stream now takes its connection out of net/http
   (`sse.Stream`) and one statement a turn shares the presence of all
   households. Access is still checked on every turn.
2. **Plans.** Over all routes Postgres spent 9.6 s planning beside 16.8 s
   running: statements it thinks a little cheaper with their values it plans
   anew every time. The pool keeps one plan per statement
   (`plan_cache_mode=force_generic_plan`): 1.1 s. All 1,222 statements the tests and
   the code hold were explained that way on the big database: one was worse,
   the dinners let go when someone leaves (3 blocks → 4,114), and it was
   rewritten.
3. **The household's time zone** was an SQL function planned at every call,
   and called once per row where dates are compared. It is written out
   (`householdtime.SQL`, held to the function by a test).
4. **Indexes nothing reads**: fourteen on list items, shares, notifications and
   expenses (000155 to 000159; one comes back as a partial one). The write of
   a ticked line goes from 1,184 to 669 bytes of WAL, of an added one from
   1,034 to 511. The whole request saves less: the retry record and the live
   event weigh more than the line. 72 MB of 600 on the seeded database.
   "People and numbers" had begun to count items by who added them; it now
   finds them through the person's households.
5. **Garbage**: compressors are kept and small answers sent as they are,
   error reporting costs nothing where it is off, a list's rows are read into
   one place, connection gauges are read when scraped, and a sign-out no
   longer holds a lock while it writes.
6. **A rush**: passwords are worked on at half the cores, the rest wait their
   turn, so a hundred sign-ins do not stop everyone's lists.
7. **Pushes**: who has a device is asked once for all recipients.
8. **The box**: Go keeps itself to 70 % of its container's memory. nginx in the
   one image stopped at 1,024 connections a core, 512 open apps on a one-core
   machine; it now holds 4,096 open apps with two workers, however many cores
   there are (8.4 MB → 5.3 MB on twelve). The entrypoint no longer wakes every
   five seconds to see whether nginx lives.

Held by tests: `TestAnOpenAppCostsLittleMemory`, `TestGarbagePerRequest`,
`TestAStatementIsPlannedOnce`, `TestPresenceOfEveryHouseholdIsOneStatement`,
`TestHouseholdZoneIsTheSameWrittenOutAsInTheFunction`, `TestPasswordsTakeTurns`.
Every route was timed against the old build, twice in turns: the sum of all
p50s is 14 % lower (1,547 → 1,333 ms), 113 of 224 routes are at least 15 %
quicker, and the ones that looked slower were not when timed again. The round
trip guard is unchanged.

## Tried and dropped

- `GOGC=200`: 6 % less CPU in the API for half again its heap. Postgres gives
  out first, so it buys nobody anything.
- A pool sized by cores: no difference measured.
- gzip level 5: half again the time of level 3 for 4 % smaller answers.
- fillfactor for in-place updates of list items, not tried: a tick changes
  `checked_at`, which an index the feed reads holds, so Postgres cannot do it
  in place whatever room a page has.

## Proposals, for a person to decide

- `wal_compression = lz4` in Postgres: 20 % less written and sent to the
  standby for a tick, 16 % for an expense, nothing for a visit's batch. A
  small gain, one line of configuration, no restart.
- **flaresolverr** beside production uses 308 MB idle, more than twelve times
  the API and nginx together (21 to 25 MB).
- **Two cores for Postgres** before anything else when it gets busy: it is
  what gives out first, and the API then needs 0.6 of a core.

## Left

- Home's feed is the dearest statement (12 % of Postgres under load, 713
  blocks): each of its kinds reads 51 rows and joins names to all of them
  before most are thrown away.
- The app: live events about a list carry only ids, so every housemate's open
  app reads the list and all lists again after each tick; 15 of the 27
  requests of an opening are one list's items each. Sending the line in the
  event, and one request for all lists' items, would save more than anything
  left on the server.
- `frontend/nginx` keeps no connections to the API for `/healthz`,
  `/readyz` and the invite page.
- `activity_logs` is written by nothing any more (6 MB seeded).
- Smaller indexes that others cover: `chore_assignments.user_id`,
  `group_memberships.group_id`, `settlements.group_id`,
  `item_aliases (group_id, alias_text)`, `meal_plans (group_id, date)`: not
  proved one by one.

## Deploying

Migrations 000155 to 000159 must be the last of what is waiting:
golang-migrate never goes back for a lower number. It happened here: a
database at 159 answered "no startup migrations to apply" with 139 to 150
missing. So branches that hold 000142 to 000154 come first, or take numbers
from 000160. Old and new servers run on either schema; the indexes are
dropped with a lock that gives up after two seconds and is tried again every
five, so nobody waits longer than that. Not during the nightly backup: it
holds the tables, and lists would pause for two seconds in every seven until
it ends. Rehearsed with the version before (`internal/faults`): migrating
under load beside a long read (slowest answer 16 ms), old and new servers side
by side, the old one on the migrated database, and the way back.
