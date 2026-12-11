# 060 — adversarial bug sweep

Branch `fix/060-adversarial` from 872fbb48a. Every bug has a test that
failed first; all builds and tests ran on ada. Ranked by harm × frequency.

## Passes

| Pass | What it ran | Found |
|------|-------------|-------|
| 1 | `TestStrangersReachNothingOfAnotherHousehold` + `TestHostileBodiesNeverBreakTheServer` (every route, two households seeded through the API, hostile JSON) | 183 problems: NUL bytes, int overflow, duplicate rows, unmapped not-found errors (all 500), foreign chore assignees |
| 2 | Same suite after the fixes | 0 |
| 3 | `TestHostileQueriesNeverBreakTheServer` (41,360 GETs, 22 hostile values for every query parameter) | negative offset (4 routes), `%00` in a search → 500 |
| 4 | `TestScopedCredentialReachesOnlyItsHousehold` (B-only integration credential against household A) | recipe and cookbook reads and writes, list reads, digest flushes cross the credential scope |
| 5 | Time zones, DST, month ends (chores, recurring expenses) | monthly chores skip February; start date read as a UTC day; cron rules every minute; PATCH frequency unchecked |
| 6 | App: leaving or deleting a household, base Flutter failures, analyze gate | delete-household flow; 17 analyze infos |
| Final | Full `go test -p 1 ./...` (DB-backed) + full `flutter test`, analyze, format | 0 |

## Fixed

1. Integration credential scope bypass (d0fb4ad23). Repro: `TestScopedCredentialReachesOnlyItsHousehold`.
2. Recurring expense frequency: a cron rule could write 31 bills an hour; PATCH accepted any frequency, after which the bill stopped (f89c0f12c). `TestRecurringExpenseFrequencyIsOneTheJobCanUse`.
3. Chore assignees from another household accepted (1adff8256). Adversarial suite.
4. Monthly chores finished on the 29th–31st skipped a month; yearly ones moved off Feb 29; start date read as a UTC day (4d1be7a15, app 6d6dbd4bb). `TestNextDueForRule*`, `calendar_days_test`.
5. Deleting a household left the app on it and popped the tab's own page (a0844b148). `group_settings_sheet_test`.
6. A clipped rating out of 100 made the recipe unsavable (6555b571e). `TestRecipeScraping_RatingOnAnotherScale`.
7. 500s on writes: NUL in text (065743842, ecb73f73f), duplicate rows (f8531adec), numbers over column limits (da49685b5, 1adff8256, 6555b571e), unknown ids on delete or claim (cebc31528, da49685b5, 6555b571e), negative offsets (d685191cd, cherry-picked from fix/060-real-bugs).
8. `flutter analyze` red at base on 17 infos, including the deprecated `onReorder` and `TickerMode.of` (63c87f3fa).

## Base Flutter failures (5 at 872fbb48a)

- `scan_resolution_eval_test`, `resolution_baseline_test`: not a code bug. The prescribed rsync excludes `intelligence/`, so `intelligence/ml/data/resolution_eval.jsonl` (tracked, 12K) is missing on ada. Both tests pass when it is there, and they are right to refuse a vacuous pass. The sync should also send that file.
- `offline_audit_test` Calendar (offline, hang, captive portal): real. Offline the household roster does not load, so the share-your-calendar hint shows and pushes the day's events off screen. Fixed by 880dc44f8 on `ux/059-money-chores` (verified on ada); not duplicated here.

## Left

- Merge overlap with `fix/060-real-bugs`: its d087a4cdd also maps unique violations to 409 and no-rows to 404 in `api/errors.go`, and changes `DeleteDeviceToken`. At merge, take theirs in `errors.go` and `auth_repo.go`; this branch's `user_service.go` mapping still holds.
- An integration credential still lists its owner's private recipes (they belong to no household). Kept as designed.
