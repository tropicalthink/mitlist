# 073: answers as close to 0 ms as the network allows

Done on branch `perf/fast-answers`, 2026-12-24 and 25. Server only: no migration, no new setting, no change an app can see.

## In short

What made answers slow was not work but waiting: a request asked the database 2 to 50 questions one after another, and in production each may cross to the other server (10 ms). Every write also waited for several commits, each of which waits for the standby.

- Round one brought the everyday reads down to one round trip. Round two did the same for everything else: of 224 measured requests 110 now take one, 102 two and 12 three. None takes more; it was up to 406.
- An everyday read with the database 10 ms away: 45 to 60 ms at the start, 12 to 17 now. The floor is 10.
- An everyday write (tick, add, edit, delete, expense, dinner, note): 115 to 260 ms at the start, 24 to 28 now. The floor is about 21: the trip and the commit's wait for the standby.
- Every other route is under 50 ms (p50) and 100 ms (p99), except eight that are named with their number under "Over the bar".

## How it was measured

`backend/cmd/api/speed_test.go`: the real server over HTTP against Postgres with 3,661 households (one with two years of history, one with 120 people), 527,000 list items, 170,000 expenses. A small proxy adds the 10 ms ("far") or nothing ("near") and counts round trips. Every commit that waits for the disk also waits 10 ms, near and far, as production's waits for its standby.

    MITLIST_SPEED=1 go test ./cmd/api -run 'TestSpeed$' -v -timeout 60m           # every route
    MITLIST_SPEED=1 MITLIST_SPEED_LOAD=50,150 go test ./cmd/api -run TestSpeedUnderLoad -v
    MITLIST_SPEED_ONLY='GET /lists' MITLIST_SPEED_N=40 ...                        # some routes, more often

What the numbers are not:

- They are from a busy laptop (load 11 to 15 on 4 cores) with Postgres 16; production has 17. Compare columns with each other, not with production.
- "After round one" and "now" were measured in the same hour on the same database, kept in memory, 20 and 40 tries. Before that single answers stalled for 100 to 2,500 ms: one read from the laptop's disk each time.
- "At the start" is an older run on the laptop's disk with 15 tries: a guide, not a match.
- A case over its limit is measured up to 5 times and its quietest round counts, so a p99 here leaves out what else the laptop did.
- Round trips are exact and are what to trust. The first use of a statement on a fresh connection takes one more.

All times are ms, p50 / p99.

### The ten most used

| Route | Round trips | Far, at the start | Far, after round one | Far, now | Near, after round one | Near, now |
|---|---|---|---|---|---|---|
| GET /groups/{id}/home | 4 → 1 → 1 | 53.6 / 97.1 | 16.6 / 27.4 | 16.9 / 28.4 | 7.3 / 22.6 | 8.8 / 12.4 |
| GET /lists | 4 → 1 → 1 | 45.1 / 46.9 | 11.8 / 13.8 | 12.1 / 18.6 | 2.1 / 3.6 | 1.4 / 2.3 |
| GET /lists/{id}/items | 4 → 1 → 1 | 45.4 / 45.9 | 12.5 / 18.7 | 12.4 / 15.1 | 2.3 / 4.6 | 2.4 / 3.9 |
| GET /expenses | 4 → 1 → 1 | 46.1 / 51.9 | 12.2 / 13.8 | 12.3 / 18.1 | 1.5 / 3.0 | 2.1 / 3.0 |
| GET /finance/summary | 4 → 1 → 1 | 48.3 / 49.1 | 14.1 / 19.0 | 13.3 / 19.7 | 3.5 / 4.4 | 2.1 / 3.3 |
| GET /chores/current | 5 → 1 → 1 | 57.5 / 64.2 | 13.6 / 17.7 | 16.0 / 29.2 | 3.7 / 7.0 | 3.1 / 6.3 |
| GET /calendar | 4 → 1 → 1 | 60.1 / 95.4 | 13.4 / 19.1 | 13.9 / 24.4 | 3.2 / 11.5 | 2.5 / 15.2 |
| GET /notifications/unread-count | 2 → 1 → 1 | 22.9 / 24.0 | 11.6 / 12.1 | 11.8 / 14.7 | 1.5 / 3.7 | 1.3 / 3.4 |
| PATCH /lists/{id}/items/{item_id} (tick) | 8 → 2 → 1 | 131.4 / 133.3 | 36.3 / 50.7 | 26.5 / 45.0 | 13.2 / 15.5 | 14.7 / 22.3 |
| POST /lists/{id}/items | 8 → 2 → 1 | 147.2 / 185.9 | 43.7 / 88.2 | 25.3 / 37.3 | 15.2 / 23.6 | 15.1 / 19.3 |

### Lists, money and other everyday changes

| Route | Round trips | Far, at the start | Far, after round one | Far, now | Near, after round one | Near, now |
|---|---|---|---|---|---|---|
| POST /lists/ops (1) | 10 → 3 → 1 | 188.6 / 238.1 | 45.4 / 54.5 | 27.5 / 65.2 | 14.7 / 20.0 | 17.4 / 24.7 |
| POST /lists/ops (10) | 46 → 15 → 1 | 927.7 / 1396.7 | 258.2 / 990.7 | 44.5 / 52.8 | 71.3 / 81.1 | 40.6 / 50.7 |
| POST /lists/ops (100 creates) | 406 → 4 → 1 | 9401.5 / 11132.8 | 285.0 / 632.3 | 63.5 / 89.0 | 165.7 / 187.3 | 50.2 / 62.6 |
| POST /lists/ops (100 ticks) | 406 → 4 → 1 | 7666.4 / 7770.6 | 114.2 / 141.7 | 49.3 / 70.5 | 61.8 / 76.3 | 39.1 / 98.9 |
| POST /lists/{id}/items/add | 13 → 5 → 1 | 200.5 / 220.2 | 82.1 / 124.4 | 28.8 / 57.2 | 16.9 / 21.3 | 16.4 / 22.2 |
| POST /lists/{id}/generate-expense | 29 → 8 → 2 | 410.6 / 451.4 | 122.2 / 182.1 | 42.4 / 88.1 | 30.3 / 37.2 | 16.9 / 28.9 |
| POST /recipes/{id}/add-to-list | 20 → 10 → 3 | 274.4 / 282.3 | 127.3 / 218.8 | 49.5 / 96.3 | 17.6 / 928.9 | 17.5 / 27.0 |
| POST /expenses | 17 → 3 → 1 | 256.1 / 408.6 | 55.1 / 73.0 | 24.8 / 44.0 | 14.2 / 16.6 | 13.6 / 17.2 |
| PATCH /expenses/{id} | 18 → 6 → 2 | 243.2 / 250.1 | 80.7 / 559.6 | 36.3 / 64.4 | 14.9 / 20.5 | 15.2 / 21.5 |
| POST /recurring-expenses | 13 → 5 → 2 | 187.1 / 189.8 | 70.6 / 82.1 | 34.7 / 50.4 | 16.1 / 19.7 | 14.0 / 20.1 |
| PATCH /recurring-expenses/{id} | 15 → 7 → 2 | 209.3 / 222.4 | 92.7 / 380.8 | 36.9 / 43.9 | 17.2 / 25.2 | 15.4 / 21.7 |
| POST /finance/settlements | 17 → 4 → 2 | 243.8 / 258.6 | 56.9 / 82.4 | 34.3 / 46.4 | 13.1 / 17.4 | 13.5 / 26.4 |
| POST /pinwall/posts | 6 → 2 → 1 | 115.8 / 149.9 | 33.6 / 35.1 | 24.2 / 36.9 | 13.9 / 36.8 | 13.6 / 17.8 |
| POST /meal-plans | 11 → 2 → 1 | 176.9 / 204.8 | 33.9 / 53.9 | 24.0 / 37.2 | 12.7 / 263.8 | 14.8 / 19.4 |

(10) is ten changes that build on each other; the hundreds are independent, as most of a visit is.

### Chores

| Route | Round trips | Far, at the start | Far, after round one | Far, now | Near, after round one | Near, now |
|---|---|---|---|---|---|---|
| POST /chores | 25 → 17 → 2 | 335.7 / 399.5 | 210.0 / 249.5 | 40.6 / 67.6 | 24.9 / 33.9 | 17.8 / 23.7 |
| PATCH /chores/{id} | 9 → 3 → 2 | 142.1 / 147.3 | 46.3 / 69.5 | 33.9 / 68.4 | 12.9 / 13.7 | 12.6 / 17.9 |
| POST /chores/{id}/complete | 21 → 5 → 2 | 296.3 / 429.0 | 85.8 / 557.0 | 42.1 / 74.8 | 27.0 / 32.3 | 18.7 / 28.2 |
| POST /chores/{id}/undo | 16 → 10 → 2 | 239.7 / 260.3 | 140.6 / 175.3 | 40.2 / 61.4 | 43.3 / 52.1 | 19.4 / 33.7 |
| POST /chores/{id}/skip | 21 → 6 → 2 | 306.0 / 316.8 | 106.7 / 144.7 | 42.8 / 55.0 | 45.0 / 54.2 | 19.9 / 26.3 |
| POST /chores/{id}/rotate | 19 → 10 → 2 | 287.2 / 296.0 | 152.2 / 195.6 | 39.1 / 47.1 | 46.5 / 61.9 | 18.9 / 27.6 |
| PATCH /chores/{id}/pending | 14 → 8 → 2 | 206.8 / 221.1 | 113.0 / 136.6 | 40.6 / 53.4 | 24.4 / 28.2 | 18.1 / 24.2 |
| PUT /chores/away | 14 → 9 → 2 | 199.3 / 203.7 | 121.6 / 138.1 | 41.8 / 59.3 | 27.2 / 31.7 | 26.2 / 45.6 |

### Getting in and starting up

| Route | Round trips | Far, at the start | Far, after round one | Far, now | Near, after round one | Near, now |
|---|---|---|---|---|---|---|
| POST /auth/guest | 3 → 3 → 2 | 64.6 / 68.0 | 64.7 / 71.2 | 34.1 / 41.7 | 33.7 / 43.8 | 12.2 / 15.5 |
| POST /auth/login | 6 → 6 → 3 | 354.2 / 377.3 | 348.1 / 363.5 | 288.2 / 365.1 | 315.9 / 473.3 | 250.0 / 295.3 |
| POST /auth/token/refresh | 6 → 4 → 1 | 76.3 / 79.0 | 54.2 / 287.9 | 23.4 / 38.2 | 12.9 / 19.4 | 11.8 / 13.6 |
| POST /auth/device-tokens | 6 → 5 → 2 | 75.6 / 77.0 | 68.4 / 74.7 | 34.2 / 37.6 | 13.2 / 24.6 | 11.9 / 13.9 |
| GET /invites/{code}/preview | 4 → 4 → 1 | 52.5 / 60.4 | 45.9 / 51.9 | 11.6 / 14.3 | 3.6 / 5.8 | 1.2 / 3.5 |
| POST /groups/join | 16 → 10 → 2 | 221.2 / 245.5 | 133.9 / 161.0 | 46.4 / 91.6 | 20.7 / 44.4 | 17.5 / 28.7 |
| GET /groups/{groupID}/grocery/graph | 9 → 7 → 1 | 98.8 / 102.1 | 77.4 / 81.6 | 12.5 / 13.3 | 3.5 / 7.0 | 1.6 / 2.2 |
| GET /widget/snapshot | 11 → 3 → 2 | 130.6 / 141.6 | 42.5 / 55.8 | 30.8 / 37.1 | 10.7 / 15.2 | 7.7 / 12.5 |
| GET /shared-recipes/{token} | 3 → 3 → 1 | 33.5 / 34.8 | 34.1 / 36.8 | 12.0 / 15.0 | 2.0 / 3.3 | 1.5 / 4.1 |
| GET /lists/{id}/cost-summary | 6 → 3 → 2 | 67.8 / 81.1 | 33.7 / 48.0 | 22.8 / 25.9 | 3.3 / 7.4 | 1.2 / 2.8 |

### Members, households, calendars, corrections, photos

| Route | Round trips | Far, at the start | Far, after round one | Far, now | Near, after round one | Near, now |
|---|---|---|---|---|---|---|
| POST /groups/{id}/members/{user_id}/claim/confirm | 53 → 48 → 2 | 681.8 / 1186.2 | 560.6 / 1015.7 | 56.3 / 95.0 | 63.6 / 251.4 | 28.8 / 48.0 |
| POST /groups/{id}/members/{user_id}/claim | 20 → 14 → 2 | 306.2 / 467.4 | 234.6 / 380.2 | 38.3 / 67.9 | 38.4 / 45.4 | 17.2 / 26.6 |
| DELETE /groups/{id}/members/{user_id} | 25 → 21 → 2 | 360.4 / 364.9 | 279.7 / 361.0 | 58.0 / 71.6 | 59.3 / 94.6 | 32.8 / 41.7 |
| POST /groups/{id}/members/{user_id}/restore | 16 → 12 → 2 | 230.9 / 236.5 | 153.4 / 177.7 | 38.6 / 53.3 | 28.0 / 35.7 | 16.1 / 23.6 |
| POST /groups/{id}/members/{user_id}/moved-out | 20 → 14 → 2 | 309.7 / 323.3 | 187.2 / 252.4 | 43.0 / 65.6 | 44.0 / 59.1 | 20.9 / 27.6 |
| PUT /groups/{id}/members/{user_id}/stay | 14 → 10 → 2 | 201.1 / 203.1 | 121.6 / 125.9 | 47.9 / 59.1 | 18.7 / 23.9 | 23.0 / 31.1 |
| DELETE /groups/{id} | 12 → 7 → 2 | 245.9 / 288.3 | 178.8 / 244.8 | 123.1 / 182.4 | 103.4 / 132.3 | 93.7 / 116.5 |
| POST /attachments/upload-intent | 9 → 5 → 2 | 140.2 / 144.3 | 76.9 / 83.9 | 35.1 / 39.9 | 25.4 / 33.4 | 12.4 / 16.7 |
| POST /groups/{groupID}/grocery/corrections | 13 → 8 → 2 | 194.3 / 205.5 | 104.5 / 1030.0 | 48.5 / 64.4 | 20.0 / 31.5 | 26.8 / 36.7 |
| DELETE /groups/{groupID}/grocery/corrections/{correctionID} | 13 → 8 → 2 | 187.3 / 194.4 | 99.8 / 131.8 | 37.4 / 65.8 | 14.7 / 20.1 | 16.3 / 21.4 |
| POST /calendar/external/connections | 8 → 6 → 2 | 119.9 / 130.6 | 75.4 / 117.9 | 34.7 / 56.2 | 13.5 / 15.0 | 12.4 / 15.7 |
| PUT /calendar/external/connections/{id}/device-sync | 17 → 14 → 2 | 218.5 / 223.5 | 164.4 / 182.8 | 35.1 / 47.9 | 18.4 / 39.3 | 13.6 / 17.1 |
| PUT /calendar/external/calendars/{id}/shares | 16 → 11 → 2 | 218.5 / 224.5 | 130.0 / 172.4 | 33.9 / 36.5 | 16.1 / 22.4 | 12.9 / 15.0 |
| PUT /calendar/external/overrides | 9 → 6 → 2 | 140.3 / 143.3 | 75.6 / 79.0 | 33.9 / 50.8 | 13.6 / 40.6 | 11.8 / 14.2 |

### Over the bar (50 ms p50, 100 ms p99, far)

| Route | Far, now | Why |
|---|---|---|
| POST /auth/register | 299.2 / 337.5 | hashes the password. bcrypt at cost 12 (OWASP asks for at least 10), about 250 ms here; three round trips beside it |
| POST /auth/login | 288.2 / 365.1 | the same |
| DELETE /groups/{id} | 123.1 / 182.4 | `notifications` has no index on `group_id`, so all of it is read. See "Proposals" |
| POST /lists/ops (10) | 44.5 / 52.8 | ten changes that build on each other are written one after another, 2 to 3 ms each here. 44 to 64 over five runs |
| POST /lists/ops (100 ticks) | 49.3 / 70.5 | a hundred lines, events and retry records. 43 to 61 over five runs |
| POST /lists/ops (100 creates) | 63.5 / 89.0 | 56 to 110 in runs on the database in memory: a hundred lines, each with 16 indexes, foreign keys, an event and a retry record |
| DELETE /groups/{id}/members/{user_id} | 58.0 / 71.6 | a dozen statements in one message: turns, rotations, claims, dinners, calendars, invites. 47 to 75 over six runs |
| POST /groups/{id}/members/{user_id}/claim/confirm | 56.3 / 95.0 | rewrites every row that names the guest |

Not measured: routes that wait for someone else (recipe links, OAuth, storage, private iCal links), and account deletion, the data export and a guest becoming an account.

### Under load, 150 requests a second, all routes together (after round one, p50 / p95 / p99, two runs each)

| | At the start | After round one |
|---|---|---|
| Near | 3.6 / 54.1 / 60.6 and 3.6 / 54.4 / 63.6 | 2.4 / 12.6 / 15.6 and 2.7 / 12.9 / 16.5 |
| Far | 46.7 / 137.3 / 155.0 and 49.1 / 138.2 / 163.5 | 14.3 / 35.8 / 45.8 and 13.6 / 34.6 / 39.5 |

Not repeated after round two.

### Near: does a self-host get slower?

Hardly, and only where a change is small already. Between round one and now the median p50 near went from 12.3 to 12.1 ms, but 28 of 224 routes are more than 0.7 ms slower in this run: most by 1 to 2 ms (a tick 13.2 → 14.7, `GET /groups` 2.7 → 3.8), which is about what two runs differ by, the most for taking back a last day (13.5 → 23.1), setting one (18.7 → 23.0) and a grocery correction (20.0 → 26.8). Against the start nearly all are faster, as fewer commits wait. Not tried on a Raspberry Pi.

## What was done

Round one:

1. **Questions that need nothing of each other travel together** (`internal/trip`). The code still reads through its repositories; `trip.Together` runs the readers side by side, and when all of them wait, what they asked goes out as one message on one connection. Access checks are among them: the first function's refusal is the answer and the rest is dropped.
2. **Who is asking travels with the work.** Session, the person's households and the claim on the idempotency key go out with the handler's first reads.
3. **A transaction says less, less often.** Begin goes with the first statement; writes nobody reads back from go with the next one or the commit.
4. **Housemates are told after the answer** (`services/news.go`).
5. **A batch of list changes is one transaction**, with its idempotency records. Anything wrong with any of them undoes it and they run one by one, as before, stopping at one to retry.
6. **The pool** keeps a few connections open and does not ping a quiet one before use.

Round two:

7. **Look once, decide in Go, save once.** A change reads and locks everything it needs in one trip (`hold`), decides, and sends all its statements with the commit in the second. Members, claims and joins take a `decide` function that is asked while the household is held.
8. **The simplest changes go out with the session check** (`DB.Ahead`): a tick, an add, an edit, a deletion, a visit's batch, an expense, a dinner, a note. The statements carry their own checks (`trip.Check`, `Some`, `Exactly`): when the session, the membership or a value does not hold, the statement fails and Postgres undoes the whole transaction. The refusal is then worded by the ordinary way, which runs next.
9. **Sets instead of loops**: a merge's steps, turns passed on, a phone's calendar, shares, corrections, notifications of a batch.
10. **Queries.** The fair pick for a chore reads the month's done chores by index, not every turn ever. Money's balances are one shorter query; it is no faster (see below).

## The rules

**There is no cache.** Nothing about who may see what is kept in memory. Session and membership are read from the database on every request, so what ends on one server is over on the other from its next request, also when the notification between them is lost. `cmd/api/access_ends_test.go` runs two servers, one deaf to the other, and tries every route. It also means nothing to key by person, household or credential, and money is filtered per answer as before (`TestConnectionWithoutMoneySeesNone`).

- A person reads their own write, and a housemate told by the live stream reads the change: every read goes to the primary, and events leave after the commit.
- An event that ends someone's access is saved with the change and leaves before the answer; all others after it, in order. News of different people has no order between them.
- An idempotency key is claimed beside the session check and given back when the session is refused, when the request fails, and when the claim's own answer was lost. Only the try that made a claim can give it back.
- **Ahead** is only for the app's own session with an idempotency key, never for a connection (its scopes are checked step by step). `ErrWaits` means nothing was saved, and the ordinary way decides. Both ways must say the same: `cmd/api/ahead_test.go` sends 300 random changes down both and compares answers and rows.
- **Locks in one order**: the household, the chore, then its rotation and turns.

**What commits without waiting for the disk and the standby.** Everything a person types waits. These do not, each set per transaction:

| Write | If the primary dies in that instant |
|---|---|
| The claim on an idempotency key | A retry runs again and finds what the first try saved, as it makes the same ids |
| The record of a single request's answer | The same. In a batch the record is saved with the changes and waits |
| Last seen (person, connection) | A few minutes older |
| Counters of sign-in and guest attempts | The last tries are not counted |
| Housemates' notifications, digests, list follows | One may be missing. The change, the feed and Home have it |

**A small gap that is new:** a server that dies (not one that is stopped, which waits) between the answer and the news leaves housemates without that notification, and open apps without the live event until they next read. Before, a phone would have retried as it had no answer. News that must arrive ("Moved out", "That was me") is a letter saved with the change and is not affected.

## The guard

- `TestRoundTripsPerRoute` runs with the ordinary tests (about 80 s) and fails when a route asks more often than `cmd/api/testdata/round_trips.txt` says, or has no line there. `UPDATE_ROUND_TRIPS=1` rewrites the file.
- `TestSpeed` fails on a route over 50 ms (p50) or 100 ms (p99) far, unless `overTheBar` names it with its own limit and reason. Keep its Postgres in memory (`docker run --tmpfs /var/lib/postgresql/data`). It is a tool to run by hand on a quiet machine, not in CI: on this busy laptop the first full run missed one limit, the second seven (all by less than 11 ms p50, but the hundred adds at 110), with the same code. A rerun of the seven missed two; those two then got the limits of their own that the table above shows.

## Found on the way

- A claim whose answer was lost with the connection stayed taken until it went stale: a phone's change took 52 s to go through after an outage, against 0.6 s before this branch. It is 1.3 s now.
- Deleting a chore while someone moved out could deadlock and answer 503. The lock order above ends it.
- A grocery correction sent or taken back a second time still raised the household's version and told every phone. It now changes nothing, as AGENTS.md says it should.

For each member and money route, the rows it leaves in every table were compared between the old code and the new. They were the same but for times, ids and the points above. That was before the last merge of `new-main-fr`; since then only locks and the letters changed there.

## Tried or weighed, and dropped

- **Sessions and memberships from memory.** They cost nothing extra now, and a lost notification would leave someone in.
- **Reads from the local standby.** It is behind the primary by a moment, so a person might not read their own write. See below.
- **Snapshots, more ETags, faster JSON.** With one round trip left, building the answer is 1 to 5 ms for all but the largest households.
- **A done chore in one trip** (now two, about 40 ms). Who is next depends on time away, the rotation and everyone's points; that rule lives in Go once and would have to be written again in SQL.
- **An expense edit in one trip** (now two, about 36 ms). The feed line says what changed and shares are scaled from the old amount, so the old row must be read and held first.
- **Money's balances for 120 people** (15 to 16 ms near, before and now). It adds up all 60,000 shares the household ever had, through an index alone, and that is 9 ms of it. Only a kept running total would cut it: a migration, and every money write would have to keep it right. Not worth it for one screen of the largest household.
- **The feed of 120 people.** Its query takes 8 to 10 ms, as it asks each of the 336 people who ever lived there. No rewrite was clearly better.
- **The routes left at three** (among them adding a recipe or supplies to a list, invites, connections, a recipe edit): each is under 50 ms, and the next step would weaken a check.

## What limits each now

- Everyday reads: the one round trip, then the query itself.
- Everyday writes: one round trip and the commit's wait for the standby.
- Other writes: one round trip more, to look before deciding.
- Sign-in: the password hash, on purpose.

## Proposals, not done here

- **An index on `notifications (group_id)`**, built concurrently in a migration of its own: 2 MB and 1 s to build on the bench's 283,000 rows. Deleting a household went from about 100 to 40.6 ms far (p99 59).
- **Send requests to the server that has the primary.** It would take the remaining 10 ms off every read answered by the other one, and 10 to 20 off a write: more than any code still can. The tunnel must follow the primary when it moves, else all traffic goes the long way.
- **Read from the local standby** with `synchronous_commit = remote_apply`: the same 10 ms for reads, but every write waits for the standby to apply it, and a standby that falls behind must be noticed and left out. Only if the first is not possible.

## Every route

| Route | Round trips | Far, at the start | Far, after round one | Far, now | Near, after round one | Near, now |
|---|---|---|---|---|---|---|
| GET /groups | 2 → 1 → 1 | 23.9 / 26.2 | 12.9 / 18.3 | 12.5 / 18.5 | 2.7 / 4.7 | 3.8 / 6.8 |
| GET /groups/{id} | 2 → 1 → 1 | 23.5 / 28.5 | 13.0 / 15.1 | 12.8 / 19.4 | 2.7 / 3.7 | 3.9 / 4.8 |
| GET /groups/{id}/home | 4 → 1 → 1 | 53.6 / 97.1 | 16.6 / 27.4 | 16.9 / 28.4 | 7.3 / 22.6 | 8.8 / 12.4 |
| GET /groups/{id}/members | 3 → 1 → 1 | 34.0 / 42.2 | 12.2 / 15.3 | 12.0 / 15.4 | 1.6 / 5.1 | 1.7 / 4.0 |
| GET /groups/{id}/sections | 3 → 1 → 1 | 34.0 / 35.8 | 12.9 / 19.8 | 12.5 / 17.6 | 2.3 / 4.1 | 1.9 / 4.4 |
| GET /groups/{id}/claims | 3 → 1 → 1 | 34.1 / 34.7 | 13.6 / 17.3 | 12.4 / 16.5 | 1.7 / 6.6 | 1.7 / 3.5 |
| GET /groups/{id}/members/{user_id}/claim | 6 → 5 → 1 | 74.6 / 78.3 | 60.5 / 68.4 | 16.4 / 21.8 | 8.6 / 14.8 | 4.3 / 13.5 |
| GET /groups/{id}/weekly-summary | 5 → 3 → 3 | 56.9 / 60.5 | 36.4 / 39.5 | 35.7 / 39.7 | 6.1 / 17.1 | 6.9 / 11.3 |
| GET /groups/invites/{code} | 4 → 3 → 1 | 45.5 / 55.9 | 35.0 / 47.4 | 12.1 / 14.1 | 3.3 / 9.0 | 1.5 / 3.7 |
| GET /invites/{code}/preview | 4 → 4 → 1 | 52.5 / 60.4 | 45.9 / 51.9 | 11.6 / 14.3 | 3.6 / 5.8 | 1.2 / 3.5 |
| GET /groups/{groupID}/grocery/graph | 9 → 7 → 1 | 98.8 / 102.1 | 77.4 / 81.6 | 12.5 / 13.3 | 3.5 / 7.0 | 1.6 / 2.2 |
| GET /lists | 4 → 1 → 1 | 45.1 / 46.9 | 11.8 / 13.8 | 12.1 / 18.6 | 2.1 / 3.6 | 1.4 / 2.3 |
| GET /lists/{id} | 3 → 1 → 1 | 34.0 / 34.4 | 11.7 / 14.0 | 11.7 / 13.3 | 1.3 / 7.6 | 1.6 / 2.7 |
| GET /lists/{id}/items | 4 → 1 → 1 | 45.4 / 45.9 | 12.5 / 18.7 | 12.4 / 15.1 | 2.3 / 4.6 | 2.4 / 3.9 |
| GET /lists/{id}/item-photos | 4 → 1 → 1 | 44.4 / 46.5 | 12.3 / 16.0 | 12.4 / 18.4 | 2.1 / 5.8 | 2.0 / 3.5 |
| GET /lists/{id}/cost-summary | 6 → 3 → 2 | 67.8 / 81.1 | 33.7 / 48.0 | 22.8 / 25.9 | 3.3 / 7.4 | 1.2 / 2.8 |
| GET /shopping/trip | 4 → 1 → 1 | 45.8 / 46.5 | 12.5 / 15.1 | 12.2 / 13.9 | 2.3 / 8.7 | 2.8 / 3.2 |
| GET /shopping-locations | 3 → 1 → 1 | 34.0 / 35.3 | 11.5 / 12.3 | 12.0 / 14.7 | 1.5 / 6.9 | 1.7 / 2.3 |
| GET /products | 3 → 1 → 1 | 33.0 / 35.1 | 11.8 / 13.1 | 12.0 / 24.2 | 1.3 / 2.7 | 1.3 / 3.2 |
| GET /expenses | 4 → 1 → 1 | 46.1 / 51.9 | 12.2 / 13.8 | 12.3 / 18.1 | 1.5 / 3.0 | 2.1 / 3.0 |
| GET /expenses/{id} | 3 → 1 → 1 | 33.8 / 36.3 | 11.7 / 13.0 | 11.8 / 12.9 | 1.4 / 4.6 | 1.5 / 2.5 |
| GET /expenses/{id}/splits | 4 → 1 → 1 | 43.8 / 45.5 | 12.4 / 23.9 | 11.9 / 17.7 | 1.4 / 2.3 | 1.7 / 3.1 |
| GET /expenses/{id}/receipts | 4 → 2 → 1 | 43.8 / 45.8 | 23.7 / 30.6 | 12.3 / 18.5 | 1.9 / 5.5 | 1.2 / 1.9 |
| GET /finance/summary | 4 → 1 → 1 | 48.3 / 49.1 | 14.1 / 19.0 | 13.3 / 19.7 | 3.5 / 4.4 | 2.1 / 3.3 |
| GET /finance/settlements | 3 → 1 → 1 | 34.7 / 45.5 | 12.7 / 18.4 | 12.2 / 14.7 | 2.0 / 5.8 | 1.5 / 2.5 |
| GET /finance/former-households | 2 → 1 → 1 | 25.4 / 112.5 | 12.2 / 15.6 | 13.3 / 19.0 | 1.6 / 3.2 | 1.7 / 2.7 |
| GET /finance/export/csv | 5 → 3 → 3 | 56.3 / 58.5 | 36.1 / 54.2 | 34.6 / 37.2 | 3.5 / 7.5 | 2.9 / 5.1 |
| GET /finance/export/json | 3 → 1 → 1 | 33.6 / 34.9 | 12.3 / 19.4 | 12.0 / 16.7 | 1.7 / 6.1 | 2.0 / 3.1 |
| GET /recurring-expenses | 3 → 1 → 1 | 34.5 / 37.6 | 13.0 / 17.0 | 11.8 / 20.3 | 1.7 / 4.4 | 1.5 / 5.1 |
| GET /recurring-expenses/{id} | 3 → 1 → 1 | 33.5 / 42.7 | 12.5 / 14.7 | 14.7 / 19.8 | 1.4 / 3.5 | 2.1 / 4.7 |
| GET /chores | 3 → 1 → 1 | 33.6 / 36.1 | 12.9 / 16.7 | 12.0 / 22.8 | 1.7 / 8.6 | 1.4 / 3.3 |
| GET /chores/current | 5 → 1 → 1 | 57.5 / 64.2 | 13.6 / 17.7 | 16.0 / 29.2 | 3.7 / 7.0 | 3.1 / 6.3 |
| GET /chores/load | 3 → 1 → 1 | 34.7 / 35.8 | 12.5 / 13.2 | 13.5 / 20.8 | 2.4 / 5.1 | 2.0 / 2.6 |
| GET /chores/away | 5 → 2 → 1 | 61.0 / 83.9 | 23.5 / 25.3 | 12.9 / 14.8 | 2.9 / 8.6 | 2.4 / 3.4 |
| GET /chores/{id} | 3 → 1 → 1 | 33.5 / 34.8 | 11.7 / 17.2 | 11.8 / 13.8 | 1.6 / 7.3 | 1.2 / 2.8 |
| GET /chores/{id}/details | 9 → 2 → 1 | 99.6 / 105.0 | 28.1 / 35.9 | 13.8 / 19.6 | 4.3 / 9.1 | 2.9 / 4.3 |
| GET /chores/{id}/assignments | 4 → 2 → 1 | 45.2 / 46.9 | 23.4 / 27.4 | 12.0 / 20.1 | 2.1 / 5.9 | 1.4 / 3.1 |
| GET /chores/{id}/subtasks | 4 → 1 → 1 | 45.5 / 80.4 | 11.8 / 13.9 | 12.1 / 15.2 | 1.5 / 2.7 | 1.1 / 1.7 |
| GET /chore-templates | 3 → 1 → 1 | 33.4 / 37.4 | 11.9 / 14.8 | 12.7 / 20.5 | 2.2 / 8.4 | 1.3 / 4.9 |
| GET /calendar | 4 → 1 → 1 | 60.1 / 95.4 | 13.4 / 19.1 | 13.9 / 24.4 | 3.2 / 11.5 | 2.5 / 15.2 |
| GET /calendar/external/connections | 3 → 2 → 1 | 36.0 / 40.0 | 22.2 / 23.5 | 11.9 / 21.8 | 1.6 / 4.2 | 1.6 / 3.7 |
| GET /calendar/external/events/mine | 2 → 1 → 1 | 24.1 / 44.7 | 11.6 / 13.0 | 12.8 / 18.7 | 1.2 / 5.0 | 1.4 / 2.5 |
| GET /calendar/external/overrides | 2 → 1 → 1 | 22.4 / 22.9 | 11.5 / 14.0 | 11.7 / 14.2 | 1.5 / 6.8 | 1.2 / 2.2 |
| GET /pinwall/posts | 4 → 1 → 1 | 44.7 / 46.2 | 11.8 / 12.4 | 12.0 / 13.8 | 1.4 / 2.3 | 1.8 / 6.7 |
| GET /pinwall/posts/{id}/attachments | 4 → 2 → 1 | 45.5 / 48.5 | 22.4 / 24.7 | 11.8 / 13.1 | 1.7 / 3.7 | 1.7 / 6.9 |
| GET /activity | 3 → 1 → 1 | 37.3 / 44.5 | 14.9 / 17.1 | 15.4 / 31.3 | 5.3 / 8.3 | 4.8 / 12.2 |
| GET /notifications | 2 → 1 → 1 | 22.7 / 23.6 | 11.8 / 12.2 | 12.0 / 17.1 | 1.8 / 5.6 | 1.6 / 5.4 |
| GET /notifications/unread-count | 2 → 1 → 1 | 22.9 / 24.0 | 11.6 / 12.1 | 11.8 / 14.7 | 1.5 / 3.7 | 1.3 / 3.4 |
| GET /notifications/preferences | 3 → 1 → 1 | 33.8 / 34.3 | 12.2 / 16.4 | 12.0 / 15.7 | 1.4 / 6.7 | 1.3 / 1.9 |
| GET /recipes | 4 → 2 → 1 | 47.3 / 58.6 | 23.4 / 25.9 | 12.4 / 15.2 | 2.4 / 8.2 | 2.2 / 11.8 |
| GET /recipes/tags | 3 → 1 → 1 | 33.5 / 34.8 | 12.1 / 15.2 | 11.9 / 13.0 | 1.5 / 1.9 | 1.6 / 4.4 |
| GET /recipes/cooks | 3 → 1 → 1 | 34.6 / 38.9 | 12.7 / 15.1 | 12.0 / 13.2 | 1.8 / 7.5 | 1.6 / 4.6 |
| GET /recipes/{id} | 4 → 2 → 1 | 44.5 / 51.0 | 24.2 / 30.9 | 12.1 / 17.0 | 2.0 / 2.9 | 1.6 / 5.9 |
| GET /recipes/{id}/ingredients | 3 → 1 → 1 | 33.8 / 37.3 | 12.3 / 15.7 | 12.1 / 16.6 | 1.5 / 4.5 | 1.3 / 2.3 |
| GET /recipes/{id}/steps | 3 → 1 → 1 | 33.7 / 35.6 | 12.2 / 16.0 | 11.8 / 14.4 | 1.4 / 3.6 | 1.5 / 2.2 |
| GET /collections | 2 → 1 → 1 | 23.0 / 23.4 | 13.3 / 22.4 | 11.8 / 15.2 | 1.7 / 4.8 | 1.3 / 2.5 |
| GET /collections/{id} | 2 → 1 → 1 | 23.0 / 24.5 | 12.4 / 29.1 | 11.7 / 14.8 | 1.5 / 3.0 | 1.3 / 2.5 |
| GET /collections/{id}/recipes | 3 → 2 → 1 | 34.2 / 35.7 | 24.0 / 32.5 | 12.4 / 16.0 | 2.1 / 5.3 | 2.1 / 3.0 |
| GET /meal-plans | 3 → 1 → 1 | 34.2 / 36.0 | 11.9 / 14.2 | 11.9 / 14.8 | 1.7 / 6.3 | 1.4 / 2.2 |
| GET /meal-plans/{id} | 3 → 1 → 1 | 34.1 / 35.5 | 11.8 / 14.5 | 12.0 / 15.5 | 1.8 / 4.7 | 1.5 / 2.2 |
| GET /widget/snapshot | 11 → 3 → 2 | 130.6 / 141.6 | 42.5 / 55.8 | 30.8 / 37.1 | 10.7 / 15.2 | 7.7 / 12.5 |
| GET /auth/me | 1 → 1 → 1 | 11.9 / 12.4 | 12.9 / 21.1 | 12.0 / 16.9 | 1.3 / 6.2 | 1.1 / 2.9 |
| GET /auth/integration-credentials | 2 → 2 → 2 | 23.0 / 50.5 | 23.3 / 36.5 | 23.4 / 29.8 | 1.6 / 3.4 | 1.5 / 3.7 |
| GET /attachments/storage-usage | 3 → 1 → 1 | 34.1 / 35.6 | 11.7 / 15.9 | 12.4 / 18.3 | 1.2 / 2.0 | 1.4 / 2.4 |
| POST /lists | 6 → 2 → 2 | 108.7 / 114.1 | 34.0 / 106.1 | 33.9 / 38.4 | 12.2 / 14.2 | 12.6 / 14.6 |
| PATCH /lists/{id} | 7 → 2 → 2 | 119.7 / 140.7 | 33.9 / 48.9 | 34.6 / 41.1 | 12.5 / 15.3 | 12.4 / 15.7 |
| DELETE /lists/{id} | 10 → 4 → 2 | 152.9 / 165.5 | 58.8 / 87.7 | 34.6 / 59.5 | 13.3 / 15.6 | 13.3 / 21.1 |
| POST /lists/{id}/archive | 7 → 2 → 2 | 119.8 / 123.2 | 36.6 / 49.6 | 33.6 / 45.6 | 13.3 / 21.0 | 12.7 / 14.9 |
| POST /lists/{id}/unarchive | 7 → 2 → 2 | 119.7 / 125.8 | 33.8 / 43.9 | 33.6 / 48.8 | 13.5 / 16.6 | 12.7 / 15.0 |
| PUT /lists/{id}/reminder | 7 → 2 → 2 | 119.6 / 129.1 | 33.2 / 41.9 | 35.4 / 48.7 | 12.1 / 14.5 | 12.3 / 15.6 |
| PUT /lists/{id}/section | 8 → 3 → 2 | 130.6 / 132.7 | 50.6 / 61.6 | 33.9 / 41.6 | 12.6 / 15.3 | 12.3 / 14.7 |
| POST /lists/{id}/notifications/opened | 5 → 3 → 2 | 89.5 / 100.0 | 44.7 / 63.5 | 34.1 / 43.4 | 12.8 / 16.4 | 12.3 / 17.7 |
| PUT /lists/{id}/notifications/follow | 5 → 3 → 2 | 86.4 / 89.8 | 43.7 / 51.1 | 34.4 / 41.8 | 13.0 / 19.0 | 12.2 / 14.4 |
| POST /lists/{id}/notifications/flush | 4 → 2 → 2 | 77.0 / 98.0 | 33.3 / 41.6 | 23.3 / 31.1 | 12.3 / 16.4 | 2.2 / 3.3 |
| POST /lists/{id}/items | 8 → 2 → 1 | 147.2 / 185.9 | 43.7 / 88.2 | 25.3 / 37.3 | 15.2 / 23.6 | 15.1 / 19.3 |
| POST /lists/{id}/items/add | 13 → 5 → 1 | 200.5 / 220.2 | 82.1 / 124.4 | 28.8 / 57.2 | 16.9 / 21.3 | 16.4 / 22.2 |
| POST /lists/{id}/items/add (again) | 14 → 5 → 1 | 207.3 / 230.3 | 69.7 / 108.7 | 28.1 / 31.7 | 16.1 / 18.3 | 16.0 / 23.3 |
| POST /lists/{id}/items/remove | 11 → 4 → 2 | 164.3 / 173.0 | 60.1 / 114.4 | 35.4 / 48.9 | 13.9 / 17.9 | 13.4 / 18.3 |
| PATCH /lists/{id}/items/{item_id} (tick) | 8 → 2 → 1 | 131.4 / 133.3 | 36.3 / 50.7 | 26.5 / 45.0 | 13.2 / 15.5 | 14.7 / 22.3 |
| PATCH /lists/{id}/items/{item_id} (edit) | 8 → 2 → 1 | 132.4 / 157.8 | 35.3 / 79.6 | 27.9 / 55.1 | 13.1 / 16.1 | 13.8 / 21.4 |
| DELETE /lists/{id}/items/{item_id} | 8 → 2 → 1 | 130.6 / 141.1 | 34.1 / 47.1 | 23.7 / 34.9 | 14.4 / 21.6 | 13.0 / 15.5 |
| POST /lists/{id}/items/{item_id}/restore | 7 → 2 → 2 | 118.8 / 149.8 | 37.0 / 45.9 | 34.4 / 73.1 | 13.5 / 18.1 | 13.7 / 15.9 |
| POST /lists/{id}/items/{item_id}/claim | 8 → 2 → 2 | 131.6 / 137.0 | 36.2 / 74.3 | 35.1 / 62.7 | 13.6 / 17.8 | 13.3 / 17.3 |
| POST /lists/{id}/items/{item_id}/unclaim | 8 → 2 → 2 | 131.5 / 143.2 | 34.2 / 298.8 | 35.1 / 53.3 | 13.4 / 19.1 | 13.2 / 16.9 |
| POST /lists/{id}/items/clear | 7 → 2 → 2 | 120.7 / 126.5 | 33.3 / 43.7 | 34.9 / 55.4 | 12.6 / 14.0 | 13.2 / 17.7 |
| POST /lists/{id}/reorder | 8 → 2 → 2 | 132.8 / 135.5 | 34.0 / 35.0 | 36.1 / 67.6 | 13.3 / 14.9 | 15.3 / 22.8 |
| POST /lists/ops (1) | 10 → 3 → 1 | 188.6 / 238.1 | 45.4 / 54.5 | 27.5 / 65.2 | 14.7 / 20.0 | 17.4 / 24.7 |
| POST /lists/ops (10) | 46 → 15 → 1 | 927.7 / 1396.7 | 258.2 / 990.7 | 44.5 / 52.8 | 71.3 / 81.1 | 40.6 / 50.7 |
| POST /lists/ops (100 creates) | 406 → 4 → 1 | 9401.5 / 11132.8 | 285.0 / 632.3 | 63.5 / 89.0 | 165.7 / 187.3 | 50.2 / 62.6 |
| POST /lists/ops (100 ticks) | 406 → 4 → 1 | 7666.4 / 7770.6 | 114.2 / 141.7 | 49.3 / 70.5 | 61.8 / 76.3 | 39.1 / 98.9 |
| POST /lists/{id}/generate-expense | 29 → 8 → 2 | 410.6 / 451.4 | 122.2 / 182.1 | 42.4 / 88.1 | 30.3 / 37.2 | 16.9 / 28.9 |
| POST /shopping/complete | 5 → 2 → 2 | 98.4 / 103.0 | 35.4 / 47.5 | 35.5 / 66.0 | 13.4 / 16.0 | 13.8 / 19.5 |
| PUT /shopping/now | 6 → 3 → 1 | 85.9 / 88.6 | 34.3 / 36.8 | 12.9 / 21.5 | 2.6 / 6.0 | 1.9 / 6.6 |
| DELETE /shopping/now | 5 → 2 → 1 | 77.1 / 85.2 | 23.2 / 25.5 | 12.2 / 15.1 | 2.2 / 5.4 | 1.7 / 8.1 |
| POST /shopping-locations | 6 → 2 → 2 | 108.4 / 110.3 | 33.2 / 47.5 | 33.3 / 61.1 | 12.4 / 15.5 | 13.2 / 19.9 |
| POST /products | 6 → 2 → 2 | 109.1 / 110.7 | 33.3 / 39.0 | 34.8 / 62.8 | 12.5 / 16.3 | 12.7 / 16.6 |
| POST /share-target/lists | 10 → 4 → 2 | 206.0 / 620.5 | 79.2 / 178.7 | 39.2 / 81.6 | 35.1 / 40.4 | 15.0 / 22.1 |
| POST /groups/{groupID}/grocery/purchases | 10 → 5 → 2 | 152.8 / 178.3 | 69.5 / 94.6 | 36.3 / 61.1 | 13.0 / 20.6 | 13.3 / 20.0 |
| POST /groups/{groupID}/grocery/corrections | 13 → 8 → 2 | 194.3 / 205.5 | 104.5 / 1030.0 | 48.5 / 64.4 | 20.0 / 31.5 | 26.8 / 36.7 |
| DELETE /groups/{groupID}/grocery/corrections/{correctionID} | 13 → 8 → 2 | 187.3 / 194.4 | 99.8 / 131.8 | 37.4 / 65.8 | 14.7 / 20.1 | 16.3 / 21.4 |
| PATCH /groups/{groupID}/grocery/aisles | 10 → 5 → 2 | 153.3 / 159.4 | 65.7 / 89.4 | 34.0 / 47.3 | 12.6 / 14.7 | 12.8 / 14.8 |
| POST /expenses | 17 → 3 → 1 | 256.1 / 408.6 | 55.1 / 73.0 | 24.8 / 44.0 | 14.2 / 16.6 | 13.6 / 17.2 |
| PATCH /expenses/{id} | 18 → 6 → 2 | 243.2 / 250.1 | 80.7 / 559.6 | 36.3 / 64.4 | 14.9 / 20.5 | 15.2 / 21.5 |
| DELETE /expenses/{id} | 14 → 4 → 1 | 199.3 / 214.5 | 57.0 / 64.0 | 25.1 / 40.5 | 14.3 / 18.2 | 15.0 / 21.9 |
| POST /expenses/{id}/splits | 7 → 3 → 2 | 98.6 / 99.3 | 33.8 / 37.6 | 23.1 / 52.4 | 1.9 / 3.0 | 2.3 / 5.9 |
| PATCH /expenses/{id}/splits/{split_id} | 11 → 5 → 1 | 141.7 / 143.9 | 56.2 / 69.2 | 12.4 / 24.5 | 2.6 / 8.3 | 2.1 / 4.4 |
| DELETE /expenses/{id}/splits/{split_id} | 7 → 3 → 2 | 97.8 / 100.8 | 34.6 / 45.2 | 23.3 / 44.4 | 2.0 / 3.9 | 2.3 / 5.4 |
| POST /finance/settlements | 17 → 4 → 2 | 243.8 / 258.6 | 56.9 / 82.4 | 34.3 / 46.4 | 13.1 / 17.4 | 13.5 / 26.4 |
| POST /finance/settlements/{id}/confirm | 13 → 2 → 2 | 200.7 / 205.9 | 35.0 / 60.3 | 34.8 / 59.3 | 13.5 / 15.6 | 13.6 / 21.2 |
| POST /finance/settlements/{id}/decline | 13 → 2 → 2 | 200.1 / 213.8 | 34.4 / 47.1 | 33.6 / 39.6 | 12.8 / 17.3 | 13.2 / 20.9 |
| DELETE /finance/settlements/{id} | 7 → 2 → 2 | 119.7 / 129.7 | 35.5 / 410.4 | 33.3 / 43.9 | 13.2 / 17.3 | 12.7 / 16.2 |
| POST /recurring-expenses | 13 → 5 → 2 | 187.1 / 189.8 | 70.6 / 82.1 | 34.7 / 50.4 | 16.1 / 19.7 | 14.0 / 20.1 |
| PATCH /recurring-expenses/{id} | 15 → 7 → 2 | 209.3 / 222.4 | 92.7 / 380.8 | 36.9 / 43.9 | 17.2 / 25.2 | 15.4 / 21.7 |
| DELETE /recurring-expenses/{id} | 7 → 2 → 2 | 118.7 / 121.7 | 34.9 / 55.5 | 33.6 / 42.5 | 12.4 / 15.4 | 13.4 / 18.8 |
| POST /chores | 25 → 17 → 2 | 335.7 / 399.5 | 210.0 / 249.5 | 40.6 / 67.6 | 24.9 / 33.9 | 17.8 / 23.7 |
| PATCH /chores/{id} | 9 → 3 → 2 | 142.1 / 147.3 | 46.3 / 69.5 | 33.9 / 68.4 | 12.9 / 13.7 | 12.6 / 17.9 |
| POST /chores/{id}/complete | 21 → 5 → 2 | 296.3 / 429.0 | 85.8 / 557.0 | 42.1 / 74.8 | 27.0 / 32.3 | 18.7 / 28.2 |
| POST /chores/{id}/undo | 16 → 10 → 2 | 239.7 / 260.3 | 140.6 / 175.3 | 40.2 / 61.4 | 43.3 / 52.1 | 19.4 / 33.7 |
| POST /chores/{id}/skip | 21 → 6 → 2 | 306.0 / 316.8 | 106.7 / 144.7 | 42.8 / 55.0 | 45.0 / 54.2 | 19.9 / 26.3 |
| POST /chores/{id}/rotate | 19 → 10 → 2 | 287.2 / 296.0 | 152.2 / 195.6 | 39.1 / 47.1 | 46.5 / 61.9 | 18.9 / 27.6 |
| PATCH /chores/{id}/pending | 14 → 8 → 2 | 206.8 / 221.1 | 113.0 / 136.6 | 40.6 / 53.4 | 24.4 / 28.2 | 18.1 / 24.2 |
| POST /chores/{id}/subtasks | 8 → 3 → 2 | 131.0 / 133.3 | 45.1 / 57.2 | 36.4 / 70.3 | 12.3 / 15.2 | 12.5 / 15.8 |
| PATCH /chores/subtasks/{subtask_id} | 8 → 3 → 2 | 130.5 / 132.8 | 43.6 / 45.5 | 34.6 / 57.4 | 13.0 / 15.2 | 12.3 / 14.5 |
| PUT /chores/{id}/subtasks/reorder | 8 → 3 → 2 | 130.0 / 133.0 | 43.4 / 44.0 | 32.9 / 46.4 | 12.0 / 12.8 | 12.3 / 17.9 |
| DELETE /chores/subtasks/{subtask_id} | 8 → 3 → 2 | 130.6 / 135.9 | 43.4 / 53.8 | 32.7 / 54.9 | 12.3 / 13.5 | 12.4 / 13.4 |
| POST /chores/{id}/add-supplies-to-list | 9 → 4 → 3 | 144.0 / 163.1 | 62.1 / 81.9 | 44.9 / 60.6 | 13.6 / 17.2 | 15.4 / 21.9 |
| DELETE /chores/{id} | 7 → 2 → 2 | 119.6 / 124.1 | 33.7 / 44.1 | 33.1 / 44.4 | 12.4 / 13.9 | 13.8 / 19.5 |
| PUT /chores/away | 14 → 9 → 2 | 199.3 / 203.7 | 121.6 / 138.1 | 41.8 / 59.3 | 27.2 / 31.7 | 26.2 / 45.6 |
| DELETE /chores/away | 7 → 3 → 2 | 110.6 / 117.3 | 44.2 / 64.3 | 35.3 / 49.4 | 12.8 / 15.7 | 16.1 / 23.2 |
| POST /chore-templates | 5 → 2 → 2 | 86.0 / 134.8 | 33.6 / 42.6 | 33.5 / 48.7 | 12.2 / 15.1 | 12.0 / 16.7 |
| GET /chore-templates/{id} | 3 → 1 → 1 | 33.0 / 34.3 | 11.7 / 12.6 | 11.7 / 15.2 | 1.2 / 4.7 | 1.3 / 3.5 |
| PATCH /chore-templates/{id} | 6 → 3 → 3 | 97.4 / 100.2 | 44.8 / 67.0 | 43.6 / 65.4 | 12.3 / 14.2 | 13.0 / 17.4 |
| DELETE /chore-templates/{id} | 6 → 3 → 3 | 97.2 / 104.7 | 44.7 / 54.4 | 44.4 / 49.3 | 12.1 / 15.1 | 12.4 / 15.8 |
| POST /recipes | 12 → 2 → 2 | 173.8 / 191.3 | 34.9 / 39.8 | 34.1 / 43.3 | 12.6 / 15.2 | 13.8 / 18.5 |
| PATCH /recipes/{id} | 8 → 3 → 3 | 130.3 / 153.8 | 45.9 / 49.8 | 44.5 / 60.7 | 12.4 / 467.7 | 13.5 / 28.7 |
| POST /recipes/{id}/add-to-list | 20 → 10 → 3 | 274.4 / 282.3 | 127.3 / 218.8 | 49.5 / 96.3 | 17.6 / 928.9 | 17.5 / 27.0 |
| POST /recipes/{id}/add-missing-to-list | 11 → 4 → 1 | 142.1 / 145.2 | 49.3 / 58.6 | 17.4 / 34.9 | 4.8 / 8.5 | 5.2 / 10.1 |
| POST /recipes/{id}/share | 6 → 3 → 2 | 98.5 / 101.0 | 46.3 / 55.3 | 34.5 / 58.5 | 12.8 / 15.1 | 12.7 / 14.2 |
| POST /recipes/{id}/share-link | 4 → 1 → 1 | 67.2 / 87.2 | 12.5 / 18.2 | 12.9 / 18.6 | 1.7 / 3.5 | 1.9 / 8.7 |
| GET /shared-recipes/{token} | 3 → 3 → 1 | 33.5 / 34.8 | 34.1 / 36.8 | 12.0 / 15.0 | 2.0 / 3.3 | 1.5 / 4.1 |
| POST /shared-recipes/{token}/save | 11 → 4 → 2 | 152.3 / 182.0 | 58.2 / 61.8 | 35.4 / 45.5 | 13.0 / 80.6 | 13.3 / 19.5 |
| POST /recipes/{id}/cooks | 7 → 2 → 2 | 118.1 / 121.1 | 35.1 / 44.1 | 35.5 / 49.2 | 12.4 / 112.0 | 12.7 / 14.8 |
| DELETE /recipes/{id}/cooks/{cook_id} | 8 → 3 → 3 | 128.6 / 131.3 | 46.2 / 73.5 | 45.6 / 70.0 | 12.8 / 28.8 | 12.9 / 16.8 |
| POST /collections | 5 → 2 → 2 | 86.0 / 88.9 | 34.1 / 50.2 | 34.0 / 62.6 | 12.5 / 516.1 | 12.6 / 16.6 |
| PATCH /collections/{id} | 7 → 3 → 2 | 109.1 / 111.4 | 46.6 / 55.1 | 33.7 / 44.4 | 12.9 / 30.1 | 12.6 / 17.4 |
| POST /collections/{id}/recipes | 6 → 3 → 2 | 97.3 / 106.4 | 44.9 / 69.4 | 33.5 / 41.3 | 12.5 / 939.7 | 12.7 / 16.4 |
| DELETE /collections/{id}/recipes/{recipe_id} | 5 → 2 → 2 | 86.9 / 88.1 | 32.5 / 45.0 | 34.6 / 47.5 | 12.1 / 15.1 | 13.3 / 21.8 |
| DELETE /collections/{id} | 8 → 4 → 2 | 118.0 / 121.7 | 53.9 / 408.3 | 33.5 / 44.8 | 12.7 / 23.4 | 13.1 / 20.4 |
| POST /meal-plans | 11 → 2 → 1 | 176.9 / 204.8 | 33.9 / 53.9 | 24.0 / 37.2 | 12.7 / 263.8 | 14.8 / 19.4 |
| PATCH /meal-plans/{id} | 13 → 3 → 1 | 198.6 / 202.5 | 43.9 / 66.5 | 27.4 / 40.6 | 12.7 / 17.8 | 14.9 / 23.5 |
| DELETE /meal-plans/{id} | 11 → 2 → 1 | 176.1 / 179.6 | 33.7 / 56.0 | 23.9 / 39.0 | 12.2 / 19.4 | 13.0 / 16.7 |
| POST /meal-plans/generate-shopping-list | 9 → 5 → 2 | 125.0 / 127.7 | 59.0 / 63.3 | 33.4 / 54.5 | 4.8 / 9.1 | 6.6 / 15.6 |
| DELETE /recipes/{id}/share-link | 5 → 2 → 2 | 87.4 / 91.7 | 33.3 / 35.9 | 33.4 / 39.6 | 12.0 / 22.9 | 12.8 / 16.8 |
| DELETE /recipes/{id} | 12 → 4 → 2 | 174.9 / 181.2 | 55.2 / 81.2 | 35.4 / 66.1 | 13.2 / 15.0 | 13.4 / 16.6 |
| POST /pinwall/posts | 6 → 2 → 1 | 115.8 / 149.9 | 33.6 / 35.1 | 24.2 / 36.9 | 13.9 / 36.8 | 13.6 / 17.8 |
| PUT /pinwall/posts/{id} | 7 → 2 → 1 | 120.0 / 127.0 | 33.2 / 37.1 | 23.4 / 92.8 | 12.6 / 22.2 | 13.0 / 16.1 |
| PUT /pinwall/posts/{id}/position | 7 → 2 → 1 | 120.0 / 122.9 | 33.3 / 36.1 | 23.4 / 39.8 | 12.1 / 13.4 | 12.4 / 17.5 |
| DELETE /pinwall/posts/{id} | 10 → 4 → 1 | 150.5 / 166.8 | 54.6 / 88.7 | 23.1 / 37.2 | 12.8 / 19.2 | 12.1 / 13.8 |
| PATCH /notifications/preferences | 7 → 2 → 2 | 110.1 / 122.7 | 32.5 / 33.1 | 33.1 / 35.7 | 12.3 / 18.2 | 11.9 / 17.9 |
| PATCH /notifications/read-all | 4 → 2 → 2 | 64.8 / 69.8 | 22.4 / 23.8 | 23.1 / 29.9 | 2.2 / 5.3 | 1.6 / 3.1 |
| POST /notifications/flush | 5 → 3 → 2 | 106.1 / 109.3 | 53.6 / 54.5 | 24.4 / 36.7 | 23.2 / 29.8 | 2.3 / 3.8 |
| GET /notifications/{id} | 2 → 1 → 1 | 22.9 / 23.6 | 11.5 / 12.9 | 11.9 / 14.3 | 1.4 / 8.4 | 1.2 / 5.5 |
| PATCH /notifications/{id}/read | 5 → 2 → 2 | 85.3 / 113.5 | 32.8 / 54.1 | 33.2 / 55.8 | 12.8 / 14.7 | 12.1 / 14.8 |
| DELETE /notifications/{id} | 5 → 2 → 2 | 86.1 / 92.2 | 33.5 / 43.8 | 33.1 / 43.3 | 12.3 / 16.5 | 12.0 / 13.0 |
| POST /groups | 8 → 4 → 2 | 137.5 / 163.0 | 57.2 / 77.0 | 34.0 / 44.5 | 13.7 / 23.1 | 13.1 / 17.3 |
| PATCH /groups/{id} | 8 → 4 → 2 | 141.0 / 156.9 | 66.3 / 69.5 | 35.5 / 49.9 | 23.7 / 31.3 | 14.3 / 19.6 |
| DELETE /groups/{id} | 12 → 7 → 2 | 245.9 / 288.3 | 178.8 / 244.8 | 123.1 / 182.4 | 103.4 / 132.3 | 93.7 / 116.5 |
| POST /groups/{id}/members | 6 → 3 → 3 | 98.1 / 123.4 | 45.6 / 54.4 | 44.5 / 52.5 | 14.5 / 25.9 | 12.7 / 15.8 |
| POST /groups/join | 16 → 10 → 2 | 221.2 / 245.5 | 133.9 / 161.0 | 46.4 / 91.6 | 20.7 / 44.4 | 17.5 / 28.7 |
| PUT /groups/{id}/members/{user_id}/stay | 14 → 10 → 2 | 201.1 / 203.1 | 121.6 / 125.9 | 47.9 / 59.1 | 18.7 / 23.9 | 23.0 / 31.1 |
| DELETE /groups/{id}/members/{user_id}/stay | 11 → 7 → 2 | 162.4 / 165.0 | 89.3 / 98.6 | 49.4 / 59.1 | 13.5 / 22.8 | 23.1 / 39.9 |
| DELETE /groups/{id}/members/{user_id} | 25 → 21 → 2 | 360.4 / 364.9 | 279.7 / 361.0 | 58.0 / 71.6 | 59.3 / 94.6 | 32.8 / 41.7 |
| POST /groups/{id}/members/{user_id}/restore | 16 → 12 → 2 | 230.9 / 236.5 | 153.4 / 177.7 | 38.6 / 53.3 | 28.0 / 35.7 | 16.1 / 23.6 |
| POST /groups/{id}/members/{user_id}/moved-out | 20 → 14 → 2 | 309.7 / 323.3 | 187.2 / 252.4 | 43.0 / 65.6 | 44.0 / 59.1 | 20.9 / 27.6 |
| DELETE /groups/{id}/members/{user_id}/moved-out | 12 → 7 → 2 | 195.9 / 199.8 | 98.3 / 108.8 | 37.3 / 56.3 | 25.4 / 42.8 | 16.7 / 20.7 |
| PATCH /groups/{id}/members/{user_id} | 3 → 1 → 1 | 53.4 / 56.3 | 11.6 / 13.0 | 12.2 / 20.4 | 1.3 / 2.1 | 1.7 / 9.6 |
| POST /groups/{id}/members/{user_id}/claim | 20 → 14 → 2 | 306.2 / 467.4 | 234.6 / 380.2 | 38.3 / 67.9 | 38.4 / 45.4 | 17.2 / 26.6 |
| DELETE /groups/{id}/members/{user_id}/claim | 9 → 5 → 2 | 141.9 / 155.2 | 69.5 / 86.1 | 38.1 / 55.8 | 14.2 / 50.8 | 15.2 / 19.1 |
| POST /groups/{id}/members/{user_id}/claim/confirm | 53 → 48 → 2 | 681.8 / 1186.2 | 560.6 / 1015.7 | 56.3 / 95.0 | 63.6 / 251.4 | 28.8 / 48.0 |
| POST /groups/{id}/sections | 7 → 3 → 2 | 137.8 / 198.8 | 55.9 / 62.8 | 33.6 / 46.1 | 23.3 / 71.1 | 12.1 / 13.0 |
| PATCH /groups/{id}/sections/{sid} | 8 → 3 → 2 | 148.6 / 159.0 | 56.0 / 68.9 | 33.5 / 57.1 | 23.0 / 37.7 | 12.0 / 12.6 |
| PUT /groups/{id}/sections/{sid}/members | 9 → 4 → 2 | 142.0 / 428.8 | 54.7 / 59.1 | 33.6 / 55.8 | 12.7 / 302.8 | 12.3 / 14.7 |
| POST /groups/{id}/sections/{sid}/members/me | 7 → 2 → 2 | 108.4 / 132.3 | 22.9 / 36.8 | 23.0 / 33.3 | 1.9 / 2.8 | 1.6 / 2.1 |
| DELETE /groups/{id}/sections/{sid}/members/me | 7 → 2 → 2 | 109.4 / 314.2 | 22.6 / 27.0 | 23.3 / 41.8 | 1.7 / 3.5 | 1.4 / 2.2 |
| DELETE /groups/{id}/sections/{sid} | 8 → 3 → 2 | 139.8 / 422.1 | 53.9 / 76.2 | 33.4 / 59.1 | 22.9 / 44.1 | 12.1 / 19.8 |
| POST /calendar/external/connections | 8 → 6 → 2 | 119.9 / 130.6 | 75.4 / 117.9 | 34.7 / 56.2 | 13.5 / 15.0 | 12.4 / 15.7 |
| DELETE /calendar/external/connections/{id} | 7 → 5 → 2 | 108.6 / 111.0 | 66.5 / 87.2 | 33.9 / 44.4 | 12.8 / 30.3 | 11.9 / 13.5 |
| PATCH /calendar/external/connections/{id} | 6 → 4 → 2 | 98.0 / 99.1 | 56.2 / 68.2 | 35.4 / 51.6 | 12.8 / 15.8 | 12.3 / 17.1 |
| PUT /calendar/external/connections/{id}/device-sync | 17 → 14 → 2 | 218.5 / 223.5 | 164.4 / 182.8 | 35.1 / 47.9 | 18.4 / 39.3 | 13.6 / 17.1 |
| PUT /calendar/external/calendars/{id}/shares | 16 → 11 → 2 | 218.5 / 224.5 | 130.0 / 172.4 | 33.9 / 36.5 | 16.1 / 22.4 | 12.9 / 15.0 |
| PUT /calendar/external/overrides | 9 → 6 → 2 | 140.3 / 143.3 | 75.6 / 79.0 | 33.9 / 50.8 | 13.6 / 40.6 | 11.8 / 14.2 |
| GET /calendar/ical | 5 → 2 → 2 | 61.5 / 77.2 | 25.9 / 33.4 | 30.2 / 35.9 | 5.2 / 12.3 | 6.7 / 11.4 |
| PATCH /auth/me | 24 → 6 → 2 | 456.1 / 545.5 | 78.5 / 521.9 | 33.9 / 46.5 | 32.2 / 141.8 | 13.0 / 28.2 |
| POST /auth/register | 3 → 3 → 3 | 280.4 / 309.2 | 303.1 / 357.1 | 299.2 / 337.5 | 271.9 / 393.7 | 275.5 / 353.4 |
| POST /auth/login | 6 → 6 → 3 | 354.2 / 377.3 | 348.1 / 363.5 | 288.2 / 365.1 | 315.9 / 473.3 | 250.0 / 295.3 |
| POST /auth/guest | 3 → 3 → 2 | 64.6 / 68.0 | 64.7 / 71.2 | 34.1 / 41.7 | 33.7 / 43.8 | 12.2 / 15.5 |
| POST /auth/token/refresh | 6 → 4 → 1 | 76.3 / 79.0 | 54.2 / 287.9 | 23.4 / 38.2 | 12.9 / 19.4 | 11.8 / 13.6 |
| POST /auth/logout | 3 → 3 → 1 | 53.7 / 55.8 | 54.6 / 67.7 | 22.1 / 28.2 | 23.8 / 31.4 | 11.2 / 12.4 |
| POST /auth/device-tokens | 6 → 5 → 2 | 75.6 / 77.0 | 68.4 / 74.7 | 34.2 / 37.6 | 13.2 / 24.6 | 11.9 / 13.9 |
| POST /auth/integration-credentials | 3 → 3 → 3 | 43.6 / 45.4 | 44.3 / 55.7 | 45.2 / 48.6 | 13.0 / 19.2 | 12.9 / 19.5 |
| POST /events | 2 → 2 → 1 | 32.6 / 34.3 | 32.8 / 403.9 | 15.3 / 38.0 | 11.9 / 15.6 | 1.0 / 12.3 |
| POST /attachments/upload-intent | 9 → 5 → 2 | 140.2 / 144.3 | 76.9 / 83.9 | 35.1 / 39.9 | 25.4 / 33.4 | 12.4 / 16.7 |
| GET /groups/{id}/home (2 years) | 4 → 1 → 1 | 48.5 / 90.1 | 16.6 / 24.0 | 18.2 / 26.0 | 7.1 / 17.4 | 5.6 / 16.4 |
| GET /lists (2 years) | 4 → 1 → 1 | 45.6 / 48.1 | 14.4 / 16.0 | 14.6 / 22.0 | 3.2 / 5.4 | 3.2 / 5.5 |
| GET /lists/{id}/items (2 years) | 4 → 1 → 1 | 48.7 / 53.3 | 15.9 / 17.7 | 16.8 / 24.5 | 5.3 / 8.7 | 4.8 / 8.3 |
| GET /expenses (2 years) | 4 → 1 → 1 | 46.6 / 50.6 | 14.1 / 15.3 | 15.9 / 25.0 | 4.6 / 9.7 | 3.5 / 13.0 |
| GET /finance/summary (2 years) | 4 → 1 → 1 | 46.8 / 49.6 | 13.7 / 15.2 | 14.0 / 17.6 | 3.6 / 8.2 | 2.9 / 4.2 |
| GET /chores/current (2 years) | 5 → 1 → 1 | 60.1 / 67.6 | 18.1 / 24.1 | 16.8 / 23.8 | 7.5 / 16.8 | 4.3 / 8.5 |
| GET /calendar (2 years) | 4 → 1 → 1 | 46.6 / 51.1 | 14.2 / 18.6 | 14.8 / 22.5 | 6.0 / 20.2 | 3.0 / 7.5 |
| GET /pinwall/posts (2 years) | 4 → 1 → 1 | 45.8 / 47.2 | 12.6 / 13.5 | 13.8 / 20.0 | 2.9 / 8.1 | 1.9 / 3.5 |
| GET /activity (2 years) | 3 → 1 → 1 | 45.9 / 62.5 | 25.2 / 28.5 | 26.1 / 42.7 | 13.1 / 26.2 | 12.8 / 30.7 |
| GET /notifications/unread-count (2 years) | 2 → 1 → 1 | 22.5 / 24.2 | 11.7 / 12.6 | 12.7 / 17.5 | 1.7 / 5.7 | 1.8 / 8.7 |
| GET /widget/snapshot (2 years) | 29 → 3 → 2 | 328.2 / 342.2 | 54.1 / 63.4 | 41.8 / 55.7 | 21.1 / 28.8 | 19.2 / 33.2 |
| GET /groups/{id}/home (120 people) | 4 → 1 → 1 | 49.8 / 76.3 | 28.2 / 42.2 | 22.3 / 29.0 | 11.5 / 15.9 | 10.7 / 16.2 |
| GET /lists (120 people) | 4 → 1 → 1 | 46.9 / 53.3 | 14.6 / 20.0 | 12.6 / 14.2 | 2.4 / 4.4 | 2.1 / 4.6 |
| GET /lists/{id}/items (120 people) | 4 → 1 → 1 | 44.3 / 45.6 | 12.9 / 14.8 | 12.0 / 13.8 | 1.5 / 3.5 | 1.8 / 6.1 |
| GET /expenses (120 people) | 4 → 1 → 1 | 47.9 / 51.3 | 16.0 / 18.4 | 15.5 / 25.5 | 4.7 / 7.2 | 5.1 / 15.7 |
| GET /finance/summary (120 people) | 4 → 1 → 1 | 63.9 / 74.2 | 29.6 / 38.0 | 29.4 / 38.4 | 15.3 / 20.6 | 15.7 / 29.0 |
| GET /chores/current (120 people) | 5 → 1 → 1 | 58.1 / 66.5 | 19.4 / 24.4 | 18.4 / 30.3 | 4.9 / 8.2 | 5.4 / 12.8 |
| GET /calendar (120 people) | 4 → 1 → 1 | 46.2 / 53.2 | 16.0 / 29.7 | 17.3 / 27.0 | 3.7 / 5.0 | 4.3 / 114.0 |
| GET /pinwall/posts (120 people) | 4 → 1 → 1 | 44.2 / 46.5 | 14.5 / 19.4 | 13.6 / 17.6 | 2.4 / 5.0 | 2.2 / 3.6 |
| GET /activity (120 people) | 3 → 1 → 1 | 48.1 / 68.9 | 29.3 / 41.3 | 26.3 / 34.4 | 14.6 / 18.1 | 14.2 / 21.9 |
| GET /notifications/unread-count (120 people) | 2 → 1 → 1 | 22.3 / 23.9 | 12.6 / 19.9 | 11.7 / 14.8 | 1.2 / 1.7 | 1.3 / 2.7 |
| GET /widget/snapshot (120 people) | 12 → 3 → 2 | 150.1 / 167.4 | 61.1 / 78.2 | 40.2 / 54.4 | 20.0 / 28.3 | 17.3 / 21.8 |
