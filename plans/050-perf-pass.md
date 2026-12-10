# 050: Performance pass

Goal: make mitlist feel instant. Every change is tied to a number measured before and after with a harness someone can rerun; a change with no measured win does not land.

Areas, measured first, then fixed in order of what a person feels most:

| # | Area | Status |
|---|------|--------|
| 1 | App cold start and first Home frame; Home and tab-switch request fan-out | measured 2026-12-09 (4 first visits wait a round trip despite cache; /healthz every 9 s; 32 requests per cold start; first-launch freeze); fixer running |
| 2 | App hot paths in a session: list detail add/tick, money, calendar, outbox drain, SSE refetch storms, rebuilds, Drift query plans | measured 2026-12-09 (serial drain 5.8 s/100 ops, 100 re-emits per drain, photo refetch per add, SSE echo, no coalescing on pinwall/chores, Money and meal plans never live); live-update fixer running, list-sync fixer queued |
| 3 | Backend hot endpoints with realistic data: query plans, N+1, payload size, summary/calendar/home/snapshot | done 2026-12-09: Home 130→8 ms, feed 109→11, balances 88→19, weekly summary 265→29, chores/current 35→11, widget 52→18 queries, grocery delta 19→0.65 ms, gzip (130→9.5 KB), shutdown hang and NULL-rating 500 fixed; migrations 000088-000089 |
| 4 | Felt-speed audit: every tap path, waits before the screen responds | audited 2026-12-10 (055 startup): fixed recipes, cook mode, add to list, expense detail, list people and cost summary; leftovers below |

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

## 055 last pass (2026-12-10): startup, felt speed, size

Startup, felt speed and size. Every number is before -> after on the same harness; widget numbers are fake time with a 1 s server, so they do not depend on machine load.

| Change | Before -> after | Harness |
|---|---|---|
| Web app served compressed: build leaves gzip -9 copies (`nginx/precompress.sh`), nginx `gzip_static` + on-the-fly gzip; `/api` untouched | cold web load 20.3 MB -> 6.2 MB on the wire; main.dart.js 7.77 MB -> 2.16 MB, CanvasKit wasm 5.43 -> 2.06 MB, fonts 1.20 -> 0.62 MB | real nginx with the image's template, curl, 16 files a first visit fetches, decoded bodies compared to the files |
| Recipe detail paints last visit's ingredients and steps (`RecipeRepository.loadSavedDetail`) | 1008 -> 16 ms | `recipe_saved_detail_test.dart` B3 |
| Cook mode opened without the recipe (Tonight's Cook): saved copy first, three requests at once | 3008 -> 16 ms (fresh copy 3008 -> 1008 ms) | same, B4 |
| Add to list: ingredients handed over by the recipe screen; saved copy from the kitchen | 1008 -> 16 ms | same, B5 |
| Expense detail paints saved splits and receipts | 1008 -> 16 ms | `expense_detail_saved_test.dart` B6 |
| List detail: saved profile names the author at once (an add before the refresh had no author, bug); me, household and roster load side by side | author null -> 'me'; roster and currency 4000 -> 2000 ms | `list_detail_controller_test.dart` B7 |
| Cost summary from the items on screen once the roster is known, current members only (the offline fallback counted members who had left) | 1008 -> 16 ms, 1 -> 0 requests | same, B8 |

Measured and left:
- main.dart.js by source map (`--source-maps`): package:image 196 KB, scanner screens and capture services about 50 KB. It reaches the core graph through `providers/grocery_provider.dart` -> `scan_pipeline_service.dart` -> `ocr_service.dart`/`document_rectifier_service.dart`, so deferring the scanner first needs that provider split out: about 3% of the JS, not worth the risk this late.
- App l10n is 427 KB of main.dart.js (5 languages) and flutter_localizations 304 KB. gen-l10n `use-deferred-loading` would save about 330 KB but adds a round trip before the first localized frame on web; no clear win.
- InterVariable.ttf is 880 KB (462 KB gzipped). Subsetting to Latin would change how Cyrillic or Greek household content renders; left.
- Android split APK: the build image has no Android SDK, so APK size was not measured. Assets: `seed.json` (4.7 MB, web only) ships in the APK and `grocery_ref.sqlite.gz` (11.3 MB, native only) in the web image (never fetched by a browser).
- Felt-speed audit leftovers (each waits on the network today): meal plan "Generate shopping list" (server grocery matching), Needs you "confirm payment" (two refreshes before the toast), cookbook screens network-first, photo add/remove on existing items, household settings sheet, notification preferences, shared-calendar share choice. Done in plans/056 (`feat/056-app`, item 2).

| 4 | Felt-speed audit: every tap path, waits before the screen responds | auditing 2026-12-09 |
| 5 | 055 last pass: backend code added since area 3 | done 2026-12-10, see below |

## 055 last pass (backend, 2026-12-10)

Branch `perf/055-backend`. Harness: the area 3 harness (seed with 302 households, the heavy household H and a small one R, per-request query tracer), with allocs per request from `runtime.MemStats` over 30 requests, and EXPLAIN ANALYZE of prepared statements as the median of 9 interleaved runs. Counts and allocations do not depend on load; times are medians.

| Change | Before -> after |
|--------|-----------------|
| uuid codec: `uuid.UUID` encodes and scans as 16 bytes, not through strings (`internal/db/uuid.go`, on every pool) | allocs per request, H: widget 38,773 -> 18,243; Home 3,370 -> 1,611; calendar with external events 32,739 -> 20,045; grocery delta 30,752 -> 14,040; chores/current 12,128 -> 6,024 |
| migration 000096: `household_time_zone()` in PL/pgSQL (the SQL function was never inlined and re-planned its sublinks in every query that called it); same answer for 302/302 households | GetGroupByIDForUser 0.54 / 0.49 -> 0.20 / 0.11 ms (H / R), ListGroupsByUser 0.59 / 0.54 -> 0.21 / 0.13 ms, `SELECT household_time_zone` 0.44 / 0.39 -> 0.12 / 0.03 ms |
| chores/current reads the zone in its one query; the widget's balances reuse the roster it already has | statements per request: chores/current 5 -> 4, widget 14 -> 12 |
| widget reads only the open items it shows (first 30 per list) and their count, in SQL | H: rows 835 -> 318, allocs 18,298 -> 12,641, bytes allocated 1.96 -> 1.10 MB per snapshot; response unchanged |
| widget skips the list preview lines it never shows | statements 12 -> 11 per request; one household 9 -> 8 (TestWidgetSnapshot_QueryBudget) |
| a settlement notification reads its household once (name and currency) | statements: create 13 -> 12, confirm 10 -> 9 |
| `householdtime.Location` keeps zones it loaded | BenchmarkLocation 20 us, 10,344 B, 32 allocs -> 15 ns, 0 B, 0 allocs per call |
| migration 000097: `splits.group_id` (backfilled, set by a trigger from the expense) and index (group_id, user_id) INCLUDE (amount); balances sum from it | split sums 7.57 / 0.63 -> 1.53 / 0.10 ms, buffers 6,781 / 555 -> 97 / 7; balance query in /finance/summary 8.7 -> 3.0 ms, in the widget 9.4 -> 2.8 ms |

Measured and left:
- Attachment reaper (`ListCleanupCandidates`, every 15 min): 154 ms cold, 1,405 buffers for 37k attachments (888 orphans). Reading less needs a bound on how far back it looks, or a mark on attachments in use, which changes what it deletes; left for a decision.
- Webhook prune (daily, uses the `processed_at` index), FX cache (bounded at 2,048 entries), pinwall paging (index on group and time, small offsets): fine as they are.
- `GET /calendar?include=external` over 366 days: 11 statements, 1.2 MB for the heavy household; the external events query is 0.7 ms to run (its 7 ms in a cold trace is planning, which a pooled connection caches).
- Home feed (8 ms) and weekly summary (12 ms) on the heavy household are the slowest reads left; both were tuned in area 3.
