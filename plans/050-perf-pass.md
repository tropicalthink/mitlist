# 050: Performance pass

Goal: make mitlist feel instant. Every change is tied to a number measured before and after with a harness someone can rerun; a change with no measured win does not land.

Areas, measured first, then fixed in order of what a person feels most:

| # | Area | Status |
|---|------|--------|
| 1 | App cold start and first Home frame; Home and tab-switch request fan-out | measured 2026-12-09 (4 first visits wait a round trip despite cache; /healthz every 9 s; 32 requests per cold start; first-launch freeze); fixer running |
| 2 | App hot paths in a session: list detail add/tick, money, calendar, outbox drain, SSE refetch storms, rebuilds, Drift query plans | measured 2026-12-09 (serial drain 5.8 s/100 ops, 100 re-emits per drain, photo refetch per add, SSE echo, no coalescing on pinwall/chores, Money and meal plans never live); live-update fixer running, list-sync fixer queued |
| 3 | Backend hot endpoints with realistic data: query plans, N+1, payload size, summary/calendar/home/snapshot | done 2026-12-09: Home 130→8 ms, feed 109→11, balances 88→19, weekly summary 265→29, chores/current 35→11, widget 52→18 queries, grocery delta 19→0.65 ms, gzip (130→9.5 KB), shutdown hang and NULL-rating 500 fixed; migrations 000088-000089 |
| 4 | Felt-speed audit: every tap path, waits before the screen responds | auditing 2026-12-09 |
