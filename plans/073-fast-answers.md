# 073: answers as close to 0 ms as the network allows

Done on branch `perf/fast-answers`, 2026-12-24. Server only: no migration, no new setting, no change an app can see.

## In short

What made answers slow was not work but waiting: a request asked the database 2 to 50 questions one after another, and in production each may cross to the other server (10 ms). Every write also waited for several commits, each of which waits for the standby.

- 70 of the 224 measured requests now take one round trip, among them the reads behind Home, Lists, Money, Chores and Calendar (it was 4 to 5); the recipe list takes 2.
- An everyday read with the database 10 ms away: 44 to 57 ms before, 12 to 16 ms now. The floor is 10.
- A tick or an add: 8 round trips and 4 to 5 commits before, 2 and 1 now.
- A full list visit (`POST /lists/ops`, 100 changes): 7.7 to 9.4 s before, 0.15 to 0.5 s now, with the database 10 ms away.

## How it was measured

`backend/cmd/api/speed_test.go`: the real server over HTTP against Postgres with 3,661 households (one with two years of history, one with 120 people), 527,000 list items, 170,000 expenses. A small proxy adds the 10 ms ("far") or nothing ("near") and counts round trips. Every commit that waits for the disk also waits 10 ms, near and far, as production's waits for its standby.

    MITLIST_SPEED=1 go test ./cmd/api -run 'TestSpeed$' -v -timeout 60m           # every route
    MITLIST_SPEED=1 MITLIST_SPEED_LOAD=50,150 go test ./cmd/api -run TestSpeedUnderLoad -v
    MITLIST_SPEED_ONLY='GET /lists' MITLIST_SPEED_N=40 ...                        # some routes, more often

What the numbers are not:

- They are from a laptop that was doing other things, with Postgres 16; production has 17. Compare before with now, not with production.
- With 15 tries a p99 is the slowest one. For writes it is mostly the laptop's disk: both columns have single answers of 200 to 2,000 ms.
- "Commits" and round trips are exact and are what to trust.

### The ten most used, ms (p50 / p99)

Reads: two runs of 40 of each build, taking turns (mean of the p50s, the worse p99). Writes: 15.

| Route | Round trips | Near, before | Near, now | Far, before | Far, now |
|---|---|---|---|---|---|
| GET /groups/{id}/home | 4 → 1 | 7.3 / 57.4 | 5.5 / 15.5 | 46.6 / 100.7 | 16.1 / 36.2 |
| GET /lists | 4 → 1 | 2.2 / 5.7 | 1.4 / 5.0 | 44.1 / 49.1 | 11.9 / 26.1 |
| GET /lists/{id}/items | 4 → 1 | 2.3 / 5.4 | 1.6 / 4.5 | 44.0 / 52.1 | 12.2 / 15.7 |
| GET /expenses | 4 → 1 | 2.2 / 9.7 | 1.4 / 4.6 | 43.8 / 45.9 | 12.7 / 18.5 |
| GET /finance/summary | 4 → 1 | 3.4 / 9.3 | 2.7 / 4.2 | 45.2 / 54.1 | 13.4 / 16.4 |
| GET /chores/current | 5 → 1 | 4.5 / 10.6 | 2.9 / 6.4 | 56.8 / 70.2 | 12.9 / 18.0 |
| GET /calendar | 4 → 1 | 5.3 / 23.7 | 2.5 / 7.3 | 46.3 / 104.2 | 12.9 / 18.9 |
| GET /notifications/unread-count | 2 → 1 | 1.6 / 3.0 | 1.4 / 3.3 | 22.2 / 27.6 | 12.0 / 21.1 |
| PATCH /lists/{id}/items/{item_id} (tick) | 8 → 2 | 45.4 / 61.0 | 18.8 / 29.9 | 131.4 / 133.3 | 35.6 / 56.3 |
| POST /lists/{id}/items | 8 → 2 | 69.3 / 89.5 | 17.7 / 190.1 | 147.2 / 185.9 | 37.3 / 60.1 |

### A list visit in one request

| Route | Round trips | Near, before | Near, now | Far, before | Far, now |
|---|---|---|---|---|---|
| POST /lists/ops (1) | 10 → 3 | 84.3 / 152.1 | 18.7 / 36.0 | 188.6 / 238.1 | 49.9 / 66.2 |
| POST /lists/ops (10) | 46 → 15 | 457.2 / 590.0 | 107.6 / 122.4 | 927.7 / 1396.7 | 263.2 / 367.9 |
| POST /lists/ops (100 creates) | 406 → 4 | 4834.5 / 5637.7 | 252.7 / 604.3 | 9401.5 / 11132.8 | 479.6 / 2178.9 |
| POST /lists/ops (100 ticks) | 406 → 4 | 3422.9 / 3455.1 | 82.0 / 99.8 | 7666.4 / 7770.6 | 151.3 / 438.0 |

(10) is the worst case, changes that build on each other; the others are independent, as most of a visit is.

### Under load, 150 requests a second, all routes together (p50 / p95 / p99, two runs each)

| | Before | Now |
|---|---|---|
| Near | 3.6 / 54.1 / 60.6 and 3.6 / 54.4 / 63.6 | 2.4 / 12.6 / 15.6 and 2.7 / 12.9 / 16.5 |
| Far | 46.7 / 137.3 / 155.0 and 49.1 / 138.2 / 163.5 | 14.3 / 35.8 / 45.8 and 13.6 / 34.6 / 39.5 |

An earlier run of the old build showed 4 to 8 s near. It was the first after a long pause, very likely on a cold database cache, and is not used: this table is from builds taking turns on a warm one.

### Near: does a self-host get slower?

No. Over the 90 reads, taking turns, the median p50 went from 1.8 to 1.4 ms; 49 are more than 0.3 ms faster, 4 more than 0.3 ms slower (GET /groups/{id}/members/{user_id}/claim 5.5 → 6.2; GET /chores/current (120 people) 4.8 → 5.2; GET /calendar (120 people) 3.6 → 4.0; GET /activity (120 people) 11.6 → 13.0), most of it within what one run differs from the next. The feed of the 120-person household was slower in both runs (11.6 and 12.2 before, 13.0 and 14.3 now), so that one is probably real; with the database 10 ms away it is still twice as fast. `GET /auth/me`, one question before and now, pays 0.1 to 0.4 ms for the machinery. Not tried on a Raspberry Pi.

## What was done

1. **Questions that need nothing of each other travel together** (`internal/trip`). The code still reads through its repositories; `trip.Together` runs the readers side by side, and when all of them wait, what they asked goes out as one message on one connection. Access checks are among them: the first function's refusal is the answer and the rest is dropped.
2. **Who is asking travels with the work.** Session, the person's households and the claim on the idempotency key go out with the handler's first reads. Until they are answered nothing is written and no byte leaves.
3. **A transaction says less, less often.** Begin goes with the first statement; writes nobody reads back from (`trip.Later`) go with the next statement or the commit; the last ones with the commit (`trip.Finish`).
4. **Housemates are told after the answer** (`services/news.go`): live events, notifications, digests.
5. **A batch of list changes is one transaction**, with its idempotency records. Anything wrong with any of them undoes it and they run one by one, as before.
6. **The pool** keeps a few connections open and does not ping a quiet one before use.

## The rules

**There is no cache.** Nothing about who may see what is kept in memory. Session and membership are read from the database on every request, so what ends on one server is over on the other from its next request, also when the notification between them is lost. `cmd/api/access_ends_test.go` runs two servers, one deaf to the other, and tries every route. It also means nothing to key by person, household or credential, and money is filtered per answer as before (`TestConnectionWithoutMoneySeesNone`, also after the person's own app has asked).

- A person reads their own write, and a housemate told by the live stream reads the change: every read goes to the primary, and events leave after the commit.
- An event that ends someone's access leaves before the answer; all others after it, in order. News of different people has no order between them.
- An idempotency key is claimed beside the session check and given back when the session is refused, when the request fails, and when the claim's own answer was lost. Only the try that made a claim can give it back.

**What commits without waiting for the disk and the standby.** Everything a person types waits. These do not, each set per transaction:

| Write | If the primary dies in that instant |
|---|---|
| The claim on an idempotency key | A retry runs again and finds what the first try saved, as it makes the same ids |
| The record of a single request's answer | The same. In a batch the record is saved with the changes and waits |
| Last seen (person, connection) | A few minutes older |
| Housemates' notifications, digests, list follows | One may be missing. The change, the feed and Home have it |

**A small gap that is new:** a server that dies (not one that is stopped, which waits) between the answer and the news leaves housemates without that notification, and open apps without the live event until they next read. Before, a phone would have retried as it had no answer.

## The guard

`TestRoundTripsPerRoute` runs with the ordinary tests (about 80 s) and fails when a route asks more often than `cmd/api/testdata/round_trips.txt` says, or has no line there. `UPDATE_ROUND_TRIPS=1` rewrites the file. The two requests of 100 changes have room for 2 more, as a slow machine cuts so long a message in parts.

## Found on the way

The fault harness showed that a claim whose answer was lost with the connection stayed taken until it went stale: a phone's change then took 52 s to go through after an outage, against 0.6 s before this branch. Fixed; it is 1.3 s now.

## Tried or weighed, and dropped

- **Sessions and memberships from memory.** With 1 and 2 above they cost nothing extra, and a lost notification would leave someone in.
- **Reads from the local standby.** It is behind the primary by a moment, so a person might not read their own write. See below.
- **Snapshots, more ETags, faster JSON.** With one round trip left, building the answer is 1 to 5 ms for all but the largest households.
- **Trips on rare routes.** Confirming "That was me" still takes 48 (53 before), as its merge steps run one by one; removing someone 21, a new chore 17, connecting a calendar 14. Seldom used, and each change there risks more than it gains.

## What limits each now

- Everyday reads: the one round trip, then the query itself (Home 5 ms, 10 for 120 people; Money's balances 14 ms for 120 people).
- Writes: one round trip for the reads, one for the write and its commit, the commit's wait for the standby.
- 100 adds: 1 to 2 ms each inside Postgres (16 indexes, the foreign keys, the next position).
- Sign-in: the password hash, on purpose (about 250 ms).

## Not done here: proposals for the infrastructure

- **Send requests to the server that has the primary.** It would take the remaining 10 ms off every read answered by the other one, and 10 to 20 off a write: more than any code still can. The tunnel must follow the primary when it moves, else all traffic goes the long way.
- **Read from the local standby** with `synchronous_commit = remote_apply`: the same 10 ms for reads, but every write waits for the standby to apply it, and a standby that falls behind must be noticed and left out. Only if the first is not possible.

## Every route, ms (p50 / p99, 15 tries)

| Route | Round trips | Near, before | Near, now | Far, before | Far, now |
|---|---|---|---|---|---|
| GET /groups | 2 → 1 | 2.3 / 4.5 | 3.4 / 14.1 | 23.9 / 26.2 | 14.1 / 17.4 |
| GET /groups/{id} | 2 → 1 | 3.6 / 4.2 | 2.4 / 8.6 | 23.5 / 28.5 | 13.0 / 16.0 |
| GET /groups/{id}/home | 4 → 1 | 12.1 / 25.0 | 5.6 / 15.2 | 53.6 / 97.1 | 17.7 / 27.6 |
| GET /groups/{id}/members | 3 → 1 | 1.9 / 2.8 | 2.4 / 7.2 | 34.0 / 42.2 | 12.1 / 13.7 |
| GET /groups/{id}/sections | 3 → 1 | 2.7 / 4.8 | 2.7 / 6.4 | 34.0 / 35.8 | 12.9 / 14.1 |
| GET /groups/{id}/claims | 3 → 1 | 1.7 / 6.3 | 2.6 / 6.4 | 34.1 / 34.7 | 12.7 / 14.6 |
| GET /groups/{id}/members/{user_id}/claim | 6 → 5 | 6.4 / 15.6 | 10.9 / 18.1 | 74.6 / 78.3 | 61.0 / 66.6 |
| GET /groups/{id}/weekly-summary | 5 → 3 | 3.2 / 6.1 | 6.2 / 15.5 | 56.9 / 60.5 | 35.9 / 39.8 |
| GET /groups/invites/{code} | 4 → 3 | 3.1 / 3.8 | 4.5 / 11.4 | 45.5 / 55.9 | 34.5 / 42.4 |
| GET /invites/{code}/preview | 4 → 4 | 2.3 / 6.3 | 2.8 / 4.3 | 52.5 / 60.4 | 45.4 / 54.8 |
| GET /groups/{groupID}/grocery/graph | 9 → 7 | 3.5 / 14.6 | 3.5 / 6.0 | 98.8 / 102.1 | 79.7 / 86.3 |
| GET /lists | 4 → 1 | 2.4 / 5.0 | 2.7 / 7.9 | 45.1 / 46.9 | 12.9 / 16.7 |
| GET /lists/{id} | 3 → 1 | 1.3 / 2.6 | 1.6 / 3.6 | 34.0 / 34.4 | 12.0 / 13.6 |
| GET /lists/{id}/items | 4 → 1 | 2.8 / 5.8 | 2.6 / 5.5 | 45.4 / 45.9 | 12.7 / 14.0 |
| GET /lists/{id}/item-photos | 4 → 1 | 1.7 / 4.5 | 2.3 / 5.5 | 44.4 / 46.5 | 12.0 / 16.1 |
| GET /lists/{id}/cost-summary | 6 → 3 | 2.5 / 8.0 | 1.8 / 12.8 | 67.8 / 81.1 | 34.2 / 37.6 |
| GET /shopping/trip | 4 → 1 | 3.3 / 4.3 | 2.8 / 6.1 | 45.8 / 46.5 | 13.0 / 14.3 |
| GET /shopping-locations | 3 → 1 | 1.6 / 3.3 | 1.6 / 5.4 | 34.0 / 35.3 | 12.0 / 13.8 |
| GET /products | 3 → 1 | 2.5 / 3.0 | 2.8 / 11.5 | 33.0 / 35.1 | 11.8 / 12.5 |
| GET /expenses | 4 → 1 | 2.9 / 3.6 | 2.5 / 6.6 | 46.1 / 51.9 | 12.7 / 14.1 |
| GET /expenses/{id} | 3 → 1 | 2.0 / 2.5 | 1.9 / 10.6 | 33.8 / 36.3 | 12.1 / 13.0 |
| GET /expenses/{id}/splits | 4 → 1 | 3.0 / 5.1 | 1.9 / 6.6 | 43.8 / 45.5 | 11.8 / 13.1 |
| GET /expenses/{id}/receipts | 4 → 2 | 1.6 / 7.1 | 1.9 / 6.1 | 43.8 / 45.8 | 23.0 / 24.4 |
| GET /finance/summary | 4 → 1 | 3.6 / 9.9 | 3.9 / 7.5 | 48.3 / 49.1 | 13.6 / 17.0 |
| GET /finance/settlements | 3 → 1 | 1.8 / 3.9 | 1.8 / 9.7 | 34.7 / 45.5 | 12.0 / 13.4 |
| GET /finance/former-households | 2 → 1 | 1.6 / 2.5 | 1.3 / 3.9 | 25.4 / 112.5 | 12.1 / 14.3 |
| GET /finance/export/csv | 5 → 3 | 3.5 / 3.9 | 2.9 / 4.7 | 56.3 / 58.5 | 36.3 / 41.3 |
| GET /finance/export/json | 3 → 1 | 2.2 / 3.4 | 2.0 / 5.1 | 33.6 / 34.9 | 11.9 / 13.8 |
| GET /recurring-expenses | 3 → 1 | 1.5 / 6.2 | 1.7 / 5.6 | 34.5 / 37.6 | 11.8 / 12.6 |
| GET /recurring-expenses/{id} | 3 → 1 | 1.3 / 3.2 | 1.6 / 6.1 | 33.5 / 42.7 | 11.9 / 12.6 |
| GET /chores | 3 → 1 | 1.5 / 2.7 | 1.3 / 1.6 | 33.6 / 36.1 | 12.3 / 13.8 |
| GET /chores/current | 5 → 1 | 5.7 / 12.4 | 5.9 / 18.1 | 57.5 / 64.2 | 13.5 / 16.3 |
| GET /chores/load | 3 → 1 | 1.3 / 2.6 | 2.1 / 4.1 | 34.7 / 35.8 | 11.8 / 12.7 |
| GET /chores/away | 5 → 2 | 5.0 / 7.6 | 3.2 / 9.1 | 61.0 / 83.9 | 23.9 / 26.1 |
| GET /chores/{id} | 3 → 1 | 1.7 / 5.2 | 2.1 / 7.3 | 33.5 / 34.8 | 11.8 / 14.7 |
| GET /chores/{id}/details | 9 → 2 | 4.6 / 12.8 | 4.6 / 10.6 | 99.6 / 105.0 | 24.6 / 28.8 |
| GET /chores/{id}/assignments | 4 → 2 | 2.3 / 6.4 | 2.1 / 6.0 | 45.2 / 46.9 | 22.8 / 26.8 |
| GET /chores/{id}/subtasks | 4 → 1 | 1.8 / 3.0 | 2.1 / 5.4 | 45.5 / 80.4 | 12.0 / 13.5 |
| GET /chore-templates | 3 → 1 | 1.5 / 3.3 | 1.8 / 4.8 | 33.4 / 37.4 | 11.9 / 16.0 |
| GET /calendar | 4 → 1 | 6.4 / 28.2 | 3.2 / 10.4 | 60.1 / 95.4 | 13.6 / 20.9 |
| GET /calendar/external/connections | 3 → 2 | 1.5 / 5.0 | 1.8 / 4.2 | 36.0 / 40.0 | 23.4 / 26.1 |
| GET /calendar/external/events/mine | 2 → 1 | 1.7 / 4.0 | 2.6 / 7.1 | 24.1 / 44.7 | 12.1 / 16.4 |
| GET /calendar/external/overrides | 2 → 1 | 1.2 / 9.6 | 1.5 / 3.8 | 22.4 / 22.9 | 12.2 / 13.9 |
| GET /pinwall/posts | 4 → 1 | 1.7 / 5.7 | 1.9 / 5.2 | 44.7 / 46.2 | 12.3 / 15.4 |
| GET /pinwall/posts/{id}/attachments | 4 → 2 | 2.0 / 4.3 | 3.4 / 5.1 | 45.5 / 48.5 | 23.0 / 28.0 |
| GET /activity | 3 → 1 | 4.9 / 20.8 | 5.5 / 10.4 | 37.3 / 44.5 | 16.1 / 18.7 |
| GET /notifications | 2 → 1 | 1.4 / 4.6 | 2.2 / 11.1 | 22.7 / 23.6 | 11.9 / 13.6 |
| GET /notifications/unread-count | 2 → 1 | 1.5 / 2.0 | 2.0 / 4.8 | 22.9 / 24.0 | 12.2 / 16.7 |
| GET /notifications/preferences | 3 → 1 | 1.4 / 4.5 | 3.0 / 7.1 | 33.8 / 34.3 | 11.9 / 14.7 |
| GET /recipes | 4 → 2 | 2.3 / 3.6 | 3.2 / 8.7 | 47.3 / 58.6 | 23.3 / 27.2 |
| GET /recipes/tags | 3 → 1 | 1.6 / 2.4 | 2.6 / 9.8 | 33.5 / 34.8 | 13.0 / 17.5 |
| GET /recipes/cooks | 3 → 1 | 1.8 / 4.0 | 2.8 / 11.8 | 34.6 / 38.9 | 12.8 / 16.3 |
| GET /recipes/{id} | 4 → 2 | 3.2 / 4.0 | 1.9 / 3.5 | 44.5 / 51.0 | 24.1 / 26.3 |
| GET /recipes/{id}/ingredients | 3 → 1 | 2.6 / 4.3 | 1.8 / 7.2 | 33.8 / 37.3 | 12.3 / 20.8 |
| GET /recipes/{id}/steps | 3 → 1 | 1.7 / 3.8 | 2.0 / 4.7 | 33.7 / 35.6 | 11.7 / 16.3 |
| GET /collections | 2 → 1 | 2.0 / 2.4 | 2.3 / 9.9 | 23.0 / 23.4 | 12.0 / 13.3 |
| GET /collections/{id} | 2 → 1 | 1.3 / 3.0 | 1.9 / 4.5 | 23.0 / 24.5 | 11.7 / 13.6 |
| GET /collections/{id}/recipes | 3 → 2 | 2.9 / 5.7 | 3.2 / 7.2 | 34.2 / 35.7 | 22.8 / 24.8 |
| GET /meal-plans | 3 → 1 | 1.3 / 2.5 | 1.6 / 9.6 | 34.2 / 36.0 | 11.9 / 12.4 |
| GET /meal-plans/{id} | 3 → 1 | 1.5 / 2.2 | 3.7 / 9.2 | 34.1 / 35.5 | 11.6 / 12.0 |
| GET /widget/snapshot | 11 → 3 | 17.1 / 26.5 | 8.9 / 16.5 | 130.6 / 141.6 | 39.4 / 41.7 |
| GET /auth/me | 1 → 1 | 0.7 / 1.0 | 1.6 / 4.8 | 11.9 / 12.4 | 11.5 / 12.2 |
| GET /auth/integration-credentials | 2 → 2 | 1.5 / 2.0 | 2.0 / 7.7 | 23.0 / 50.5 | 23.7 / 24.4 |
| GET /attachments/storage-usage | 3 → 1 | 2.3 / 4.3 | 2.1 / 6.2 | 34.1 / 35.6 | 11.4 / 14.1 |
| POST /lists | 6 → 2 | 46.3 / 752.2 | 16.7 / 24.9 | 108.7 / 114.1 | 33.7 / 38.3 |
| PATCH /lists/{id} | 7 → 2 | 46.3 / 116.6 | 12.8 / 22.9 | 119.7 / 140.7 | 34.1 / 39.9 |
| DELETE /lists/{id} | 10 → 4 | 48.9 / 66.5 | 17.6 / 25.8 | 152.9 / 165.5 | 56.9 / 98.1 |
| POST /lists/{id}/archive | 7 → 2 | 46.2 / 407.0 | 13.7 / 21.2 | 119.8 / 123.2 | 34.3 / 47.3 |
| POST /lists/{id}/unarchive | 7 → 2 | 45.7 / 54.7 | 14.0 / 17.7 | 119.7 / 125.8 | 35.0 / 54.4 |
| PUT /lists/{id}/reminder | 7 → 2 | 45.6 / 56.5 | 13.5 / 16.6 | 119.6 / 129.1 | 33.8 / 36.4 |
| PUT /lists/{id}/section | 8 → 3 | 45.7 / 60.8 | 13.1 / 17.5 | 130.6 / 132.7 | 46.6 / 58.0 |
| POST /lists/{id}/notifications/opened | 5 → 3 | 34.4 / 45.8 | 13.5 / 21.4 | 89.5 / 100.0 | 47.5 / 54.7 |
| PUT /lists/{id}/notifications/follow | 5 → 3 | 42.2 / 52.6 | 14.4 / 25.1 | 86.4 / 89.8 | 44.3 / 51.6 |
| POST /lists/{id}/notifications/flush | 4 → 2 | 33.9 / 43.4 | 13.4 / 21.0 | 77.0 / 98.0 | 35.1 / 40.3 |
| POST /lists/{id}/items | 8 → 2 | 69.3 / 89.5 | 17.7 / 190.1 | 147.2 / 185.9 | 37.3 / 60.1 |
| POST /lists/{id}/items/add | 13 → 5 | 77.0 / 95.6 | 22.4 / 44.5 | 200.5 / 220.2 | 71.8 / 90.4 |
| POST /lists/{id}/items/add (again) | 14 → 5 | 60.6 / 145.6 | 21.8 / 31.6 | 207.3 / 230.3 | 75.6 / 118.8 |
| POST /lists/{id}/items/remove | 11 → 4 | 45.4 / 69.3 | 19.6 / 32.5 | 164.3 / 173.0 | 57.5 / 68.1 |
| PATCH /lists/{id}/items/{item_id} (tick) | 8 → 2 | 45.4 / 61.0 | 18.8 / 29.9 | 131.4 / 133.3 | 35.6 / 56.3 |
| PATCH /lists/{id}/items/{item_id} (edit) | 8 → 2 | 48.2 / 55.8 | 14.7 / 22.1 | 132.4 / 157.8 | 34.9 / 46.6 |
| DELETE /lists/{id}/items/{item_id} | 8 → 2 | 47.1 / 60.4 | 14.4 / 26.6 | 130.6 / 141.1 | 35.5 / 48.7 |
| POST /lists/{id}/items/{item_id}/restore | 7 → 2 | 44.6 / 56.1 | 15.4 / 20.0 | 118.8 / 149.8 | 36.4 / 50.6 |
| POST /lists/{id}/items/{item_id}/claim | 8 → 2 | 48.0 / 336.4 | 17.4 / 21.7 | 131.6 / 137.0 | 36.8 / 55.1 |
| POST /lists/{id}/items/{item_id}/unclaim | 8 → 2 | 47.0 / 51.0 | 16.6 / 24.5 | 131.5 / 143.2 | 37.1 / 50.5 |
| POST /lists/{id}/items/clear | 7 → 2 | 46.1 / 63.3 | 15.4 / 21.2 | 120.7 / 126.5 | 35.3 / 49.3 |
| POST /lists/{id}/reorder | 8 → 2 | 49.4 / 66.0 | 15.5 / 19.4 | 132.8 / 135.5 | 36.7 / 41.8 |
| POST /lists/ops (1) | 10 → 3 | 84.3 / 152.1 | 18.7 / 36.0 | 188.6 / 238.1 | 49.9 / 66.2 |
| POST /lists/ops (10) | 46 → 15 | 457.2 / 590.0 | 107.6 / 122.4 | 927.7 / 1396.7 | 263.2 / 367.9 |
| POST /lists/ops (100 creates) | 406 → 4 | 4834.5 / 5637.7 | 252.7 / 604.3 | 9401.5 / 11132.8 | 479.6 / 2178.9 |
| POST /lists/ops (100 ticks) | 406 → 4 | 3422.9 / 3455.1 | 82.0 / 99.8 | 7666.4 / 7770.6 | 151.3 / 438.0 |
| POST /lists/{id}/generate-expense | 29 → 8 | 104.7 / 138.3 | 45.6 / 66.8 | 410.6 / 451.4 | 245.1 / 1080.2 |
| POST /shopping/complete | 5 → 2 | 46.6 / 50.0 | 15.0 / 19.1 | 98.4 / 103.0 | 37.4 / 55.2 |
| PUT /shopping/now | 6 → 3 | 23.1 / 25.7 | 3.5 / 6.5 | 85.9 / 88.6 | 35.3 / 41.1 |
| DELETE /shopping/now | 5 → 2 | 24.2 / 32.1 | 1.7 / 6.6 | 77.1 / 85.2 | 25.2 / 29.5 |
| POST /shopping-locations | 6 → 2 | 46.1 / 47.8 | 15.2 / 260.0 | 108.4 / 110.3 | 36.8 / 59.8 |
| POST /products | 6 → 2 | 46.1 / 48.0 | 16.2 / 40.0 | 109.1 / 110.7 | 35.9 / 49.8 |
| POST /share-target/lists | 10 → 4 | 104.9 / 293.2 | 43.4 / 55.5 | 206.0 / 620.5 | 85.1 / 893.3 |
| POST /groups/{groupID}/grocery/purchases | 10 → 5 | 46.9 / 69.9 | 16.9 / 25.6 | 152.8 / 178.3 | 77.0 / 447.3 |
| POST /groups/{groupID}/grocery/corrections | 13 → 8 | 52.8 / 63.0 | 25.6 / 35.9 | 194.3 / 205.5 | 116.9 / 129.8 |
| DELETE /groups/{groupID}/grocery/corrections/{correctionID} | 13 → 8 | 51.9 / 65.5 | 17.1 / 26.0 | 187.3 / 194.4 | 107.7 / 148.5 |
| PATCH /groups/{groupID}/grocery/aisles | 10 → 5 | 48.6 / 125.6 | 15.8 / 24.6 | 153.3 / 159.4 | 68.7 / 95.0 |
| POST /expenses | 17 → 3 | 75.4 / 99.8 | 33.9 / 95.6 | 256.1 / 408.6 | 64.0 / 858.1 |
| PATCH /expenses/{id} | 18 → 6 | 56.2 / 88.6 | 21.8 / 30.9 | 243.2 / 250.1 | 84.9 / 91.8 |
| DELETE /expenses/{id} | 14 → 4 | 51.6 / 62.6 | 22.5 / 29.6 | 199.3 / 214.5 | 59.9 / 107.9 |
| POST /expenses/{id}/splits | 7 → 3 | 25.5 / 27.8 | 3.9 / 9.4 | 98.6 / 99.3 | 35.4 / 37.6 |
| PATCH /expenses/{id}/splits/{split_id} | 11 → 5 | 25.3 / 28.1 | 6.2 / 9.1 | 141.7 / 143.9 | 57.3 / 63.2 |
| DELETE /expenses/{id}/splits/{split_id} | 7 → 3 | 24.7 / 26.8 | 3.6 / 23.7 | 97.8 / 100.8 | 35.7 / 52.2 |
| POST /finance/settlements | 17 → 4 | 61.5 / 93.7 | 19.2 / 35.5 | 243.8 / 258.6 | 60.9 / 86.4 |
| POST /finance/settlements/{id}/confirm | 13 → 2 | 66.3 / 73.6 | 15.3 / 30.2 | 200.7 / 205.9 | 37.0 / 63.6 |
| POST /finance/settlements/{id}/decline | 13 → 2 | 64.8 / 107.8 | 13.5 / 19.8 | 200.1 / 213.8 | 37.1 / 42.7 |
| DELETE /finance/settlements/{id} | 7 → 2 | 46.7 / 58.5 | 14.3 / 24.0 | 119.7 / 129.7 | 35.2 / 51.3 |
| POST /recurring-expenses | 13 → 5 | 50.3 / 196.0 | 17.1 / 23.1 | 187.1 / 189.8 | 69.8 / 77.4 |
| PATCH /recurring-expenses/{id} | 15 → 7 | 48.4 / 52.1 | 20.0 / 24.2 | 209.3 / 222.4 | 92.2 / 97.2 |
| DELETE /recurring-expenses/{id} | 7 → 2 | 44.7 / 47.5 | 12.8 / 15.3 | 118.7 / 121.7 | 33.8 / 57.1 |
| POST /chores | 25 → 17 | 65.2 / 80.3 | 24.9 / 50.6 | 335.7 / 399.5 | 215.2 / 242.6 |
| PATCH /chores/{id} | 9 → 3 | 47.7 / 49.9 | 13.5 / 17.5 | 142.1 / 147.3 | 47.0 / 90.1 |
| POST /chores/{id}/complete | 21 → 5 | 73.4 / 95.6 | 25.3 / 47.8 | 296.3 / 429.0 | 87.9 / 126.9 |
| POST /chores/{id}/undo | 16 → 10 | 70.2 / 112.2 | 37.9 / 42.9 | 239.7 / 260.3 | 151.5 / 318.7 |
| POST /chores/{id}/skip | 21 → 6 | 82.3 / 94.2 | 37.3 / 56.9 | 306.0 / 316.8 | 109.5 / 729.5 |
| POST /chores/{id}/rotate | 19 → 10 | 89.3 / 102.3 | 43.2 / 47.3 | 287.2 / 296.0 | 149.4 / 257.1 |
| PATCH /chores/{id}/pending | 14 → 8 | 57.2 / 64.9 | 29.0 / 39.5 | 206.8 / 221.1 | 115.2 / 132.0 |
| POST /chores/{id}/subtasks | 8 → 3 | 47.1 / 49.9 | 14.0 / 23.3 | 131.0 / 133.3 | 48.3 / 74.2 |
| PATCH /chores/subtasks/{subtask_id} | 8 → 3 | 46.9 / 50.7 | 14.3 / 18.5 | 130.5 / 132.8 | 45.6 / 72.6 |
| PUT /chores/{id}/subtasks/reorder | 8 → 3 | 46.0 / 48.2 | 13.3 / 17.8 | 130.0 / 133.0 | 45.5 / 64.2 |
| DELETE /chores/subtasks/{subtask_id} | 8 → 3 | 46.7 / 576.8 | 13.3 / 16.7 | 130.6 / 135.9 | 46.6 / 55.6 |
| POST /chores/{id}/add-supplies-to-list | 9 → 4 | 50.9 / 71.9 | 14.6 / 34.6 | 144.0 / 163.1 | 61.4 / 82.0 |
| DELETE /chores/{id} | 7 → 2 | 47.8 / 58.4 | 12.7 / 15.6 | 119.6 / 124.1 | 38.5 / 79.9 |
| PUT /chores/away | 14 → 9 | 49.2 / 53.5 | 30.6 / 36.4 | 199.3 / 203.7 | 124.6 / 205.8 |
| DELETE /chores/away | 7 → 3 | 35.4 / 37.6 | 13.8 / 17.3 | 110.6 / 117.3 | 47.0 / 49.3 |
| POST /chore-templates | 5 → 2 | 33.9 / 35.0 | 12.7 / 15.1 | 86.0 / 134.8 | 34.5 / 42.3 |
| GET /chore-templates/{id} | 3 → 1 | 1.7 / 2.1 | 1.3 / 3.0 | 33.0 / 34.3 | 11.9 / 13.5 |
| PATCH /chore-templates/{id} | 6 → 3 | 34.0 / 35.0 | 13.1 / 20.1 | 97.4 / 100.2 | 44.6 / 66.9 |
| DELETE /chore-templates/{id} | 6 → 3 | 34.4 / 36.3 | 12.1 / 14.5 | 97.2 / 104.7 | 44.2 / 55.9 |
| POST /recipes | 12 → 2 | 47.8 / 61.3 | 12.8 / 15.3 | 173.8 / 191.3 | 34.1 / 38.2 |
| PATCH /recipes/{id} | 8 → 3 | 46.4 / 49.4 | 12.8 / 16.6 | 130.3 / 153.8 | 45.1 / 48.7 |
| POST /recipes/{id}/add-to-list | 20 → 10 | 61.2 / 63.4 | 17.2 / 28.6 | 274.4 / 282.3 | 129.5 / 183.3 |
| POST /recipes/{id}/add-missing-to-list | 11 → 4 | 26.2 / 30.5 | 5.2 / 8.5 | 142.1 / 145.2 | 47.1 / 51.1 |
| POST /recipes/{id}/share | 6 → 3 | 33.6 / 45.2 | 14.8 / 22.6 | 98.5 / 101.0 | 44.3 / 59.7 |
| POST /recipes/{id}/share-link | 4 → 1 | 23.9 / 25.1 | 3.2 / 10.5 | 67.2 / 87.2 | 12.1 / 13.2 |
| GET /shared-recipes/{token} | 3 → 3 | 1.6 / 2.7 | 2.4 / 10.3 | 33.5 / 34.8 | 33.6 / 34.2 |
| POST /shared-recipes/{token}/save | 11 → 4 | 35.3 / 40.4 | 15.3 / 24.5 | 152.3 / 182.0 | 56.2 / 57.8 |
| POST /recipes/{id}/cooks | 7 → 2 | 45.6 / 62.2 | 13.4 / 20.4 | 118.1 / 121.1 | 35.2 / 46.1 |
| DELETE /recipes/{id}/cooks/{cook_id} | 8 → 3 | 44.9 / 46.8 | 13.8 / 19.1 | 128.6 / 131.3 | 45.4 / 69.0 |
| POST /collections | 5 → 2 | 33.9 / 38.5 | 12.3 / 15.6 | 86.0 / 88.9 | 34.0 / 36.7 |
| PATCH /collections/{id} | 7 → 3 | 34.3 / 36.8 | 12.8 / 14.3 | 109.1 / 111.4 | 44.3 / 46.2 |
| POST /collections/{id}/recipes | 6 → 3 | 34.1 / 38.1 | 13.0 / 43.7 | 97.3 / 106.4 | 45.2 / 69.7 |
| DELETE /collections/{id}/recipes/{recipe_id} | 5 → 2 | 33.6 / 34.6 | 12.8 / 15.5 | 86.9 / 88.1 | 34.3 / 45.2 |
| DELETE /collections/{id} | 8 → 4 | 33.8 / 37.4 | 13.1 / 14.3 | 118.0 / 121.7 | 55.0 / 77.5 |
| POST /meal-plans | 11 → 2 | 58.8 / 77.4 | 13.5 / 15.5 | 176.9 / 204.8 | 34.7 / 52.0 |
| PATCH /meal-plans/{id} | 13 → 3 | 62.0 / 76.0 | 14.1 / 16.4 | 198.6 / 202.5 | 45.7 / 68.1 |
| DELETE /meal-plans/{id} | 11 → 2 | 61.5 / 80.8 | 13.3 / 19.5 | 176.1 / 179.6 | 34.9 / 61.0 |
| POST /meal-plans/generate-shopping-list | 9 → 5 | 30.3 / 34.8 | 7.5 / 9.4 | 125.0 / 127.7 | 58.6 / 67.8 |
| DELETE /recipes/{id}/share-link | 5 → 2 | 34.0 / 35.4 | 13.0 / 20.1 | 87.4 / 91.7 | 33.2 / 34.4 |
| DELETE /recipes/{id} | 12 → 4 | 48.1 / 66.3 | 13.9 / 19.3 | 174.9 / 181.2 | 56.6 / 82.3 |
| POST /pinwall/posts | 6 → 2 | 49.0 / 82.0 | 15.6 / 26.1 | 115.8 / 149.9 | 35.9 / 59.8 |
| PUT /pinwall/posts/{id} | 7 → 2 | 46.9 / 198.7 | 13.2 / 19.4 | 120.0 / 127.0 | 33.9 / 63.8 |
| PUT /pinwall/posts/{id}/position | 7 → 2 | 44.3 / 47.5 | 13.2 / 17.2 | 120.0 / 122.9 | 33.2 / 35.4 |
| DELETE /pinwall/posts/{id} | 10 → 4 | 46.7 / 60.0 | 15.2 / 20.6 | 150.5 / 166.8 | 55.5 / 77.4 |
| PATCH /notifications/preferences | 7 → 2 | 33.6 / 37.2 | 12.7 / 18.4 | 110.1 / 122.7 | 33.8 / 34.6 |
| PATCH /notifications/read-all | 4 → 2 | 22.6 / 24.1 | 3.4 / 6.6 | 64.8 / 69.8 | 23.5 / 32.6 |
| POST /notifications/flush | 5 → 3 | 48.7 / 54.3 | 26.2 / 41.6 | 106.1 / 109.3 | 56.7 / 60.8 |
| GET /notifications/{id} | 2 → 1 | 1.9 / 2.9 | 2.0 / 4.2 | 22.9 / 23.6 | 11.9 / 12.2 |
| PATCH /notifications/{id}/read | 5 → 2 | 34.8 / 46.2 | 13.3 / 22.2 | 85.3 / 113.5 | 33.8 / 54.0 |
| DELETE /notifications/{id} | 5 → 2 | 34.9 / 38.5 | 12.6 / 15.5 | 86.1 / 92.2 | 33.8 / 44.0 |
| POST /groups | 8 → 4 | 47.6 / 58.3 | 14.9 / 25.1 | 137.5 / 163.0 | 57.0 / 81.2 |
| PATCH /groups/{id} | 8 → 4 | 57.1 / 59.7 | 26.0 / 31.0 | 141.0 / 156.9 | 68.2 / 80.9 |
| DELETE /groups/{id} | 12 → 7 | 130.5 / 159.3 | 105.6 / 137.9 | 245.9 / 288.3 | 177.7 / 213.2 |
| POST /groups/{id}/members | 6 → 3 | 36.4 / 469.2 | 15.0 / 33.3 | 98.1 / 123.4 | 44.2 / 45.5 |
| POST /groups/join | 16 → 10 | 54.5 / 64.8 | 25.6 / 28.4 | 221.2 / 245.5 | 127.5 / 145.8 |
| PUT /groups/{id}/members/{user_id}/stay | 14 → 10 | 49.0 / 55.9 | 19.2 / 27.9 | 201.1 / 203.1 | 122.9 / 125.8 |
| DELETE /groups/{id}/members/{user_id}/stay | 11 → 7 | 46.4 / 52.2 | 15.6 / 20.6 | 162.4 / 165.0 | 89.1 / 89.6 |
| DELETE /groups/{id}/members/{user_id} | 25 → 21 | 85.3 / 107.0 | 56.7 / 63.7 | 360.4 / 364.9 | 273.3 / 324.1 |
| POST /groups/{id}/members/{user_id}/restore | 16 → 12 | 62.2 / 72.1 | 28.8 / 35.8 | 230.9 / 236.5 | 157.3 / 178.7 |
| POST /groups/{id}/members/{user_id}/moved-out | 20 → 14 | 100.5 / 112.8 | 43.8 / 69.8 | 309.7 / 323.3 | 190.4 / 275.6 |
| DELETE /groups/{id}/members/{user_id}/moved-out | 12 → 7 | 70.6 / 81.2 | 26.5 / 31.3 | 195.9 / 199.8 | 100.0 / 110.8 |
| PATCH /groups/{id}/members/{user_id} | 3 → 1 | 24.0 / 36.4 | 1.7 / 5.0 | 53.4 / 56.3 | 11.9 / 14.3 |
| POST /groups/{id}/members/{user_id}/claim | 20 → 14 | 92.9 / 107.6 | 37.8 / 45.6 | 306.2 / 467.4 | 186.5 / 240.5 |
| DELETE /groups/{id}/members/{user_id}/claim | 9 → 5 | 45.4 / 50.2 | 13.1 / 16.5 | 141.9 / 155.2 | 65.9 / 77.6 |
| POST /groups/{id}/members/{user_id}/claim/confirm | 53 → 48 | 106.3 / 132.1 | 49.8 / 118.3 | 681.8 / 1186.2 | 561.9 / 1060.8 |
| POST /groups/{id}/sections | 7 → 3 | 57.1 / 62.2 | 22.6 / 28.2 | 137.8 / 198.8 | 55.8 / 65.3 |
| PATCH /groups/{id}/sections/{sid} | 8 → 3 | 58.8 / 64.9 | 23.4 / 26.1 | 148.6 / 159.0 | 54.8 / 60.9 |
| PUT /groups/{id}/sections/{sid}/members | 9 → 4 | 46.1 / 48.4 | 12.4 / 14.4 | 142.0 / 428.8 | 54.6 / 56.0 |
| POST /groups/{id}/sections/{sid}/members/me | 7 → 2 | 36.2 / 38.9 | 1.8 / 2.4 | 108.4 / 132.3 | 22.8 / 24.0 |
| DELETE /groups/{id}/sections/{sid}/members/me | 7 → 2 | 36.0 / 38.1 | 1.8 / 3.0 | 109.4 / 314.2 | 23.4 / 25.1 |
| DELETE /groups/{id}/sections/{sid} | 8 → 3 | 57.7 / 60.8 | 22.9 / 24.6 | 139.8 / 422.1 | 55.1 / 67.3 |
| POST /calendar/external/connections | 8 → 6 | 34.7 / 42.4 | 14.0 / 16.8 | 119.9 / 130.6 | 77.7 / 132.2 |
| DELETE /calendar/external/connections/{id} | 7 → 5 | 35.7 / 41.9 | 13.5 / 15.1 | 108.6 / 111.0 | 65.1 / 87.5 |
| PATCH /calendar/external/connections/{id} | 6 → 4 | 34.2 / 36.3 | 12.5 / 16.2 | 98.0 / 99.1 | 54.8 / 59.4 |
| PUT /calendar/external/connections/{id}/device-sync | 17 → 14 | 40.7 / 48.0 | 17.0 / 23.5 | 218.5 / 223.5 | 164.7 / 169.1 |
| PUT /calendar/external/calendars/{id}/shares | 16 → 11 | 48.4 / 53.8 | 15.1 / 18.1 | 218.5 / 224.5 | 133.3 / 177.2 |
| PUT /calendar/external/overrides | 9 → 6 | 46.1 / 52.8 | 13.2 / 16.5 | 140.3 / 143.3 | 77.1 / 89.3 |
| GET /calendar/ical | 5 → 2 | 6.3 / 10.9 | 7.1 / 8.8 | 61.5 / 77.2 | 26.8 / 31.5 |
| PATCH /auth/me | 24 → 6 | 202.9 / 212.4 | 13.1 / 15.5 | 456.1 / 545.5 | 77.3 / 107.8 |
| POST /auth/register | 3 → 3 | 274.2 / 452.2 | 256.7 / 279.0 | 280.4 / 309.2 | 285.6 / 312.9 |
| POST /auth/login | 6 → 6 | 305.3 / 314.0 | 291.3 / 328.3 | 354.2 / 377.3 | 345.1 / 372.3 |
| POST /auth/guest | 3 → 3 | 33.9 / 55.5 | 33.1 / 35.1 | 64.6 / 68.0 | 64.2 / 68.7 |
| POST /auth/token/refresh | 6 → 4 | 13.8 / 16.0 | 13.2 / 16.9 | 76.3 / 79.0 | 54.7 / 56.4 |
| POST /auth/logout | 3 → 3 | 22.4 / 22.8 | 22.1 / 24.0 | 53.7 / 55.8 | 53.3 / 54.3 |
| POST /auth/device-tokens | 6 → 5 | 12.2 / 16.0 | 12.4 / 14.2 | 75.6 / 77.0 | 65.7 / 66.6 |
| POST /auth/integration-credentials | 3 → 3 | 12.1 / 15.6 | 12.6 / 17.5 | 43.6 / 45.4 | 43.4 / 47.8 |
| POST /events | 2 → 2 | 12.1 / 36.6 | 12.2 / 15.2 | 32.6 / 34.3 | 32.3 / 34.6 |
| POST /attachments/upload-intent | 9 → 5 | 48.4 / 70.1 | 25.2 / 39.0 | 140.2 / 144.3 | 77.1 / 78.9 |
| GET /groups/{id}/home (2 years) | 4 → 1 | 8.8 / 135.4 | 10.2 / 32.0 | 48.5 / 90.1 | 16.3 / 30.3 |
| GET /lists (2 years) | 4 → 1 | 3.6 / 8.7 | 4.2 / 5.3 | 45.6 / 48.1 | 13.3 / 18.8 |
| GET /lists/{id}/items (2 years) | 4 → 1 | 9.1 / 13.6 | 4.9 / 16.2 | 48.7 / 53.3 | 17.2 / 19.2 |
| GET /expenses (2 years) | 4 → 1 | 5.6 / 11.3 | 4.1 / 7.0 | 46.6 / 50.6 | 14.3 / 20.8 |
| GET /finance/summary (2 years) | 4 → 1 | 4.7 / 28.9 | 3.6 / 5.7 | 46.8 / 49.6 | 13.4 / 15.3 |
| GET /chores/current (2 years) | 5 → 1 | 5.7 / 8.3 | 4.9 / 10.4 | 60.1 / 67.6 | 16.5 / 18.0 |
| GET /calendar (2 years) | 4 → 1 | 5.7 / 17.2 | 5.8 / 9.9 | 46.6 / 51.1 | 15.8 / 23.1 |
| GET /pinwall/posts (2 years) | 4 → 1 | 4.5 / 7.9 | 2.3 / 3.4 | 45.8 / 47.2 | 12.5 / 16.0 |
| GET /activity (2 years) | 3 → 1 | 11.0 / 64.7 | 13.2 / 28.1 | 45.9 / 62.5 | 23.2 / 28.6 |
| GET /notifications/unread-count (2 years) | 2 → 1 | 1.1 / 2.4 | 1.4 / 7.8 | 22.5 / 24.2 | 12.1 / 13.9 |
| GET /widget/snapshot (2 years) | 29 → 3 | 37.5 / 59.3 | 23.9 / 40.1 | 328.2 / 342.2 | 53.5 / 65.2 |
| GET /groups/{id}/home (120 people) | 4 → 1 | 11.9 / 18.5 | 11.9 / 17.9 | 49.8 / 76.3 | 21.8 / 30.5 |
| GET /lists (120 people) | 4 → 1 | 2.7 / 5.8 | 2.0 / 3.0 | 46.9 / 53.3 | 12.7 / 16.3 |
| GET /lists/{id}/items (120 people) | 4 → 1 | 2.0 / 2.5 | 1.3 / 2.2 | 44.3 / 45.6 | 11.9 / 13.1 |
| GET /expenses (120 people) | 4 → 1 | 8.5 / 11.7 | 4.3 / 7.4 | 47.9 / 51.3 | 15.6 / 22.1 |
| GET /finance/summary (120 people) | 4 → 1 | 14.3 / 40.2 | 14.8 / 20.7 | 63.9 / 74.2 | 25.9 / 42.2 |
| GET /chores/current (120 people) | 5 → 1 | 6.6 / 11.1 | 4.9 / 7.4 | 58.1 / 66.5 | 15.1 / 19.6 |
| GET /calendar (120 people) | 4 → 1 | 10.7 / 15.0 | 3.7 / 10.0 | 46.2 / 53.2 | 15.3 / 17.8 |
| GET /pinwall/posts (120 people) | 4 → 1 | 3.2 / 4.1 | 2.6 / 7.5 | 44.2 / 46.5 | 13.7 / 15.5 |
| GET /activity (120 people) | 3 → 1 | 14.5 / 23.6 | 13.9 / 15.7 | 48.1 / 68.9 | 25.5 / 38.3 |
| GET /notifications/unread-count (120 people) | 2 → 1 | 2.3 / 4.8 | 1.3 / 3.7 | 22.3 / 23.9 | 11.4 / 12.0 |
| GET /widget/snapshot (120 people) | 12 → 3 | 21.2 / 27.8 | 19.0 / 26.3 | 150.1 / 167.4 | 64.3 / 76.3 |
