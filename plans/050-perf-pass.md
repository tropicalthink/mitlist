# 050: Performance pass

Goal: make mitlist feel instant. Every change is tied to a number measured before and after with a harness someone can rerun; a change with no measured win does not land.

Areas, measured first, then fixed in order of what a person feels most:

| # | Area | Status |
|---|------|--------|
| 1 | App cold start and first Home frame; Home and tab-switch request fan-out | measured 2026-12-09 (4 first visits wait a round trip despite cache; /healthz every 9 s; 32 requests per cold start; first-launch freeze); fixer running |
| 2 | App hot paths in a session: list detail add/tick, money, calendar, outbox drain, SSE refetch storms, rebuilds, Drift query plans | measured 2026-12-09 (serial drain 5.8 s/100 ops, 100 re-emits per drain, photo refetch per add, SSE echo, no coalescing on pinwall/chores, Money and meal plans never live); live-update fixer running, list-sync fixer queued |
| 3 | Backend hot endpoints with realistic data: query plans, N+1, payload size, summary/calendar/home/snapshot | done 2026-12-09: Home 130→8 ms, feed 109→11, balances 88→19, weekly summary 265→29, chores/current 35→11, widget 52→18 queries, grocery delta 19→0.65 ms, gzip (130→9.5 KB), shutdown hang and NULL-rating 500 fixed; migrations 000088-000089 |
| 4 | Felt-speed audit: every tap path, waits before the screen responds | auditing 2026-12-09 |

## 055 last pass (2026-12-10): the app in use

Harness: `frontend/test/perf/` (`perf_probe.dart` counts widget rebuilds by type through Flutter's debug rebuild hook, Drift statements through a query interceptor, and lists selects whose plan scans a table). Each test drives one screen with real Drift on an in-memory database and prints `PERF` lines; rerun with `flutter test test/perf`. Counts are load-independent; the one timing is a median of 7 interleaved runs on ada (load 7 to 10 on 16 cores).

| Change | Before | After |
|--------|--------|-------|
| List lines and Money rows select their own failed-to-save flag (every outbox write re-emitted the whole set) | unrelated queued write: 23 list lines / 760 element builds; 31 Money rows / 683 | 0 / 1; 0 / 1 |
| One grocery query per keystroke once the seed is done (it queried, awaited the finished seed, queried again) | 8 statements per keystroke | 4 |
| Typing state lives in a notifier, not the screen's state | first letter typed: 24 lines, 1552 element builds | 0 lines, 123 |
| Lists overview cards select their own counts | tick in one list: 20 cards, 401 element builds | 1 card, 21 |
| `idx_purchase_history_list_item` (schema v19): the per-tick "already bought since?" query | 344 us/query at 4,000 rows (316-404), SCAN | 110 us (98-151), SEARCH USING INDEX |
| List detail reuses a line whose item (now value-equal) and place are unchanged | add: 24 lines, 1493 builds; tick: 73 lines, 4423 | 1 line, 574; 26 lines, 2543 |
| Recipe import photo choices and the shared recipe hero decode at their shown size | 1600x1200 choice: 7.68 MB decoded; 3000x2000 hero: 24.0 MB | 0.39 MB; 8.2 MB |
| Pinwall board keeps note cards and cork items while unchanged | 10 drag frames, 20 notes: 240 card builds, 264 items, 5928 element builds | 0, 12, 996 |

Measured and left:
- `formatCurrency` builds a `NumberFormat` per call: 2.9 us a call (median of 7, 2.86-2.99). A full Money timeline rebuild costs about 30 ms in the test VM, so formatting is about 0.3% of it. No change.
- The lines below a ticked or removed item still rebuild: their reorder index moved, and the drag handle must carry the current one.
- A tick still sets the list screen's state three times (strike, collapse, re-section); each now rebuilds only the lines that changed.
- Money rows scrolled into view run their entrance slide (design). Home's "Needs you" card rebuilds on a list write because its counts are what it shows.
- Adding an item still rebuilds all 20 cards of the lists overview: the list's preview changes, the screen takes the new lists and the masonry lays out every card eagerly.
- `outbox_ops` selects scan the table (it holds only queued ops); a tick reads `local_item_signals_table` three times by primary key.
- No idle frames on list detail, lists overview or Money (0 builds in 1 to 1.5 s idle).
