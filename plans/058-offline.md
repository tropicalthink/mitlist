# 058: Offline and bad networks, screens (workstream C)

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

## Open

- Captive portal (200 HTML on a JSON read): Lists, Shopping trip, Chores and Recipes go empty
  (row kept in the audit, not yet held to the bar). Fix belongs in the API client (workstream B
  rejects HTML pages); then add the row's bounds.
- `OutboxCoordinator` can arm a retry after `dispose` (seen at test teardown, reads a disposed ref).
