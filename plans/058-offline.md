# 058: Offline and bad networks

Goal: every tab and the shopping trip feel as good on one bar, a dropped link or no network as
online. Measured with `test/support/fake_network.dart` on a fake clock (time to content, requests),
never wall time. Regression tests: `test/offline/offline_audit_test.dart` (every tab cold, seeded
copy, per condition) and `test/offline/offline_actions_test.dart` (list and trip actions).

## Tabs, cold open with a saved copy

| Screen | Offline | Slow 5 s | Hang | Before |
|--------|---------|----------|------|--------|
| Home (pinwall notes) | 200 ms | 200 ms | 200 ms | same |
| Lists | 100 ms | 100 ms | 100 ms | same |
| List detail | 100 ms | 100 ms | 100 ms, quiet | hang: "This list didn't load" toast at 30 s |
| Shopping trip | 100 ms | 100 ms | 100 ms | same |
| Money | 100 ms | 100 ms | 100 ms | never painted in all three (balance read waited on a stream) |
| Chores, Recipes, You | 100 ms | 100 ms | 100 ms | same |
| Calendar | 200 ms | 200 ms | 200 ms | same |

Cold-start bar: hidden for the first 5 s of a refresh, then a neutral "Refreshing…"; a refresh that
did not land says "Saved copy · last updated: 5 min ago" in the same neutral bar, tap to retry
(before: orange at once, then red "Couldn't refresh" after two 30 s timeouts). The sync-status sheet
says "Last updated: …" (newest saved server answer, `lastServerContactProvider`).

## Actions (offline and hang)

| Action | Result |
|--------|--------|
| Tick, add, rename, delete in list detail | on screen in ≤ 100 ms, no error; the queue reaches the server once back (an add showed twice until its catalog lookup ended: fixed) |
| Tick on the trip, then a link that drops half the requests | kept; on the server after 2 to 4 drains |
| Background photo (note, receipt) on a dropped request | retried on its own after 2, 5, 15, 30, 60 s; failed (tap to retry) only after that or a refusal |
| Housemate edits another field of the same item | merges without asking; only the same field asks; the client sends only changed fields |

## Transport, reachability, timeouts, retries

- Answers not from our server (an HTML page, a redirect, a 502/503/504 without our `{"error"}`
  body) become a lost connection at the Dio boundary (`ForeignAnswerInterceptor`): the saved copy
  is served, the server counts as unreachable, the outbox spends no attempt. 0/16 -> 16/16 bad
  cases (`foreign_answer_test`); our own 401/404/409/500 JSON untouched. The captive-portal row
  above is held to the same bar as the others.
- The `/healthz` probe accepts only 200 "ok" and follows no redirect (6/9 -> 0/9 wrong,
  `healthz_probe_test`); the login screen's server check uses the same probe.
- Outbox retries: stalls, 408/429/502/503/504, 409 with Retry-After and certificate errors spend
  no attempt (a 500 still does). Coordinator backoff: full jitter, 2 s base, 2 min cap, reset on
  progress or reconnect, honours our Retry-After. 26 changes over 24 bad cycles: 1 dead-lettered,
  10 attempts burned -> 0 and 0, each idempotency key applied once (`outbox_never_lost_test`).
  Failing link: 121 -> 17 drain passes per 10 min. Proxy down 10 min: change lost -> kept.
- A GET with a saved copy gets an 8 s receive budget (Hang: 30 s -> 8 s); attachment image fetches
  time out after 20 s of silence.

## Live updates (SSE)

- The client keeps the last event id per household and sends `Last-Event-ID`; the server replays
  the gap. A `cursor_expired` 409 emits one `sse:resync` and every live cache refetches once.
  The server opens each stream with an id-only head frame (read before the replay), and a gap over
  1000 events answers 409 instead of being cut short.
- 65 s without a byte reconnects; no answer in 20 s gives up the attempt; backoff 2..60 s spread
  0.5-1.5x; Retry-After honoured; a non-`text/event-stream` 200 is a failure; no attempts while
  known offline or signed out.
- `sse_bad_network_test`: 2-min drop 12/12 events lost -> 0; half-open never recovered -> 67 s;
  offline 10 min 14 attempts -> 0; captive portal 301 -> 15; Retry-After 30: 2 s -> 32 s.
- Deploy the server first: an old server sends no head frame, so a quiet household refetches its
  open screens on every reconnect.

## Open

- Five set-a-value calls send no idempotency key (language, profile, notification marks, group
  update); a replay is harmless, so left as is.
- A first connect, or a switch to a household not seen this run, does not resync (screens fetch
  on open).
