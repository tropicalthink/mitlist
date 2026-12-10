# 049: Bug sweep, most critical first

A standing backlog for working through every mitlist feature with `/poteto-mode`, one area per run,
top to bottom. An area is critical when a bug in it loses or leaks data, gets money wrong, or locks
people out, and when most households touch it every day.

Each run: pick the first area not marked done, find bugs (read the code, the tests, the recent
commits), fix each at its root with a test that fails before the fix, keep `dart analyze lib/`,
`flutter test`, `go build ./...` and `go test ./...` green, then mark the area here with the date and
what was found.

## Tier 1: data loss, security, money

| # | Area | Where | Status |
|---|------|-------|--------|
| 1 | Auth and sessions (sign-up, login, OAuth, refresh tokens, email verification, account deletion) | `backend/.../handlers/auth.go`, `oauth.go`, `screens/auth/` | done 2026-12-08: 20 bugs found, all fixed with a failing test first (see below) |
| 2 | Household membership and access control (invites, join, leave, roles, every handler's group check) | `handlers/group.go`, `share.go`, invite preview | done 2026-12-08: 13 bugs found, all fixed with a failing test first (see below) |
| 3 | Offline outbox and sync (drain, retries, conflicts, SSE, refresh races) | `repositories/outbox_drainer.dart`, `services/outbox_coordinator.dart`, `sync_scheduler.dart`, `handlers/sse.go` | done 2026-12-09 (with 4): 5 bugs fixed with a failing test first (see below) |
| 4 | Lists and items (add, check off, undo, inline edit, reorder, claim, photos, reminders) | `screens/lists/`, `repositories/list_repository.dart`, `handlers/list.go` | done 2026-12-09 (with 3) |
| 5 | Money (expenses, splits, balances, settlements and approval, recurring expenses, FX, receipts) | `screens/money/`, `handlers/finance.go`, `fx.go`, `expense_receipts.go` | done 2026-12-08: 20 bugs found, all fixed with a failing test first (see below) |
| 6 | Billing and entitlements (Polar, IAP webhooks, premium gates) | `handlers/billing.go`, `polar_webhook.go`, `iap_webhook.go`, `screens/premium/` | done 2026-12-09: 3 bugs fixed (renewals failing after the covered household was deleted, undated Polar redelivery undoing newer state, Play replacement purchase dropping the household); billing on account deletion being built |

## Tier 2: daily core

| # | Area | Where | Status |
|---|------|-------|--------|
| 7 | Shopping trips and grocery resolution (suggestions, canonical ids, purchases, aisles) | `screens/shopping/`, `handlers/grocery.go`, grocery reference DB | done 2026-12-09 (with 15): 1 bug fixed (aisle feedback naming an item twice failed the whole batch) |
| 8 | Chores (scheduling, rotation, assignments, subtasks, supplies, zones, scheduler job) | `screens/chores/`, `handlers/chore.go`, `internal/jobs/` | done 2026-12-09 (with 13): 4 bugs fixed (every-N-weeks repeated weekly; undone completion still counted; undo on an unassigned chore left a turn; editing who does a chore kept the old rotation) |
| 9 | Notifications and push (FCM, APNs, web push, preferences, batching, inbox) | `services/fcm_service.dart`, `handlers/notification.go`, `vapid.go` | done 2026-12-09: 1 bug fixed with a failing test first (see below) |
| 10 | Home hub and onboarding (first run, quick add, app areas, activity) | `screens/home/`, `screens/tour/`, `handlers/home.go`, `activity.go` | done 2026-12-09 (with 13): no bugs found; activity feed rewrite checked |
| 11 | Calendar and shared calendars (aggregation, iCal import, recurrence, time zones, device sync) | `screens/calendar/`, `handlers/calendar.go`, `external_calendar.go`, `services/ical/` | done 2026-12-09: 1 bug fixed with a failing test first (see below) |

## Tier 3: the rest

| # | Area | Where | Status |
|---|------|-------|--------|
| 12 | Home screen widgets (credential, snapshot, queued ops, Android + iOS) | `services/widgets/`, `handlers/widget.go`, native widget code | done 2026-12-09: 1 bug fixed with a failing test first (see below) |
| 13 | Recipes and meal plans (create, share links, cookbooks, generate shopping list) | `screens/recipes/`, `screens/meal_plans/`, `handlers/recipe.go`, `meal_plan.go` | done 2026-12-09 (with 8, 10): 3 bugs fixed (generate-shopping-list order/duplicates/revived rows on the server; the app misread its answer; meal planner weeks off by a day across DST) |
| 14 | Pinwall (notes, media, reminders, entity links, live presence) | `screens/pinwall/`, `handlers/pinwall.go`, `pinwall_media.go` | done 2026-12-09: 3 bugs fixed with a failing test first (see below) |
| 15 | Attachments and storage quota (S3/R2 and local disk) | `handlers/attachment.go`, `list_item_photos.go` | done 2026-12-09 (with 7): 4 bugs fixed (finalize failed under quotas of 3 GB+; deleted notes/lists kept photos and quota; deleted households left files in storage; long non-Latin file names 500) + MAX_FILE_SIZE_MB honoured |
| 16 | Scanner and OCR (lists, receipts, recipes) | `screens/scanner/`, `services/scan/` | done 2026-12-09: 2 bugs fixed with a failing test first (see below) |
| 17 | Templates, share target, weekly summary, email (unsubscribe, re-engagement) | `handlers/template.go`, `weekly_summary.go`, `email_unsubscribe.go` | done 2026-12-09: 6 bugs across 17-19 fixed with a failing test first (secrets in the startup log, German fallback locale, tour sample data untranslated, hard-coded version, weekly digest reaching former members, template PATCH wiping fields) |
| 18 | You/account, settings, localization, feedback (reqtrack), product events | `screens/you/`, `lib/l10n/`, `handlers/product_event.go` | done 2026-12-09 (with 17) |
| 19 | Self-hosting and ops (setup script, compose, config checks, health, metrics, admin/debug guards) | `scripts/selfhost-setup.sh`, `docker-compose.yml`, `handlers/health.go`, `debug.go`, `pprof.go` | done 2026-12-09 (with 17) |

## Area 1 log: auth and sessions (2026-12-08)

Three hunters (backend sessions, OAuth, Flutter session client) reported 20 bugs, most reproduced against a real Postgres. Five fixers landed 37 commits on `new-main-fr`, each fix after a test that failed. Backend `go test -p 1 ./...` with a database and `flutter test` (1543 pass) are green at the end.

Fixed:
- Pre-registering an address took over the account of whoever later verified it, and a guest that converted to an unproven address kept a live session in the prover's account. A sign-up or conversion is now a claim carrying its own password (migration 000083); the account exists only once that claim's code is proven, and verify and resend name the claim the person's app made.
- A guest's OAuth link URL attached whoever opened it to the guest's account; the app cashed in any handoff it was sent. The guest's own app now completes a link (`POST /auth/oauth-link/complete`), and the app accepts only a callback carrying back the `app_state` it sent. A plain sign-in clears an abandoned link cookie.
- Integration credentials survived password change, reset, claim and guest upgrade.
- The token returned right after any sign-out-everywhere got 401 (iat in whole seconds against a microsecond cutoff): access tokens carry `iat_us`.
- A retried or concurrent refresh revoked the token family and signed the person out: 60 s retry grace (migration 000084). Replay after the rotation had finished was never detected before.
- Strangers could lock an address out of password login; sign-up and reset timing revealed registered addresses.
- On the device: a refused refresh, Remember me off, or an emailed link for another account left the previous account's households, queued writes and cached responses for the next account. Local data now records its owner and a different account's session wipes it first. Refresh used the server the app launched with; account deletion left widgets; a refused session kept push; an iOS reinstall opened signed in; web Remember me did nothing.

Open follow-ups (not fixed):
- Guest conversion's verify-by-code is not bound to the guest's claim: return `claim` from `/auth/guest/convert` and pass it through `account_screen.dart`. **Fixed** c18e3ad7 (server), 2241ee0e (app passes the claim).
- The per-address code budget (3 per 15 min) can be spent by a stranger, delaying the owner's sign-up or reset code by 15 minutes. **Fixed** c18e3ad7: the budget is per requester address too.
- Resend still stores and mails inside the request, which reveals a pending sign-up (not an account). **Fixed** c18e3ad7: resend answers first, then stores and mails.
- `UserService.Drain()` is not called on shutdown, so a code being mailed during shutdown can be lost. **Fixed** c18e3ad7.
- On web, a session restored from the cookie does not record the local-data owner; its first token save (a password change) wipes its own queued writes once. **Fixed** 2241ee0e.
- Web Remember me applies to password login only, not OAuth, register or verify. **Fixed** 2241ee0e (register, verify, Google/Apple, handoff; deploy the server first).
- Deploy order: the server must ship before an app build with the OAuth `app_state` check, or app sign-in with Google/Apple fails against the old server. **Your call**: a release-order rule, not code (also holds for 2241ee0e's `remember_me`).

## Area 2 log: household membership and access control (2026-12-08)

Three hunters (household lifecycle, access checks across two halves of the handlers) reported 13 bugs, all reproduced against Postgres; fixers found 2 more. Five fixes landed (41 commits). Backend suite with a database and `flutter test` (1545 pass) green; whole-frontend `dart analyze` has no warnings.

Fixed:
- A credential scoped to one household reached every household of its owner (read, change, delete) by naming its own household in the header. The credential's households now narrow membership where it is decided (`repositories.WithGroupScope`), so new routes are covered.
- Any member could add splits of any amount, negative too, for anyone, including non-members, corrupting balances; recurring expenses skipped the payer rules. Split writes now need the payer or an admin and keep the expense whole.
- The recurring-expense job never wrote an expense (it updated a column that does not exist). On the first run after deploy each overdue recurring expense writes one expense dated that day.
- A removed member rejoined with an old invite code: removal now expires the household's codes.
- A deleted account or retired guest stayed an active member; a sole admin deleting their account left the household with no usable admin. Memberships end, the longest-standing member is promoted, chore turns pass on (migration 000085 repairs existing data).
- The creator could not leave without deleting the household: "Leave household" in household settings.
- A removed member's live stream ran on up to about 100 s, and sign-out never closed one: streams end at removal at once and at revocation within 25 s.
- The activity feed showed titles of private and other-household recipes; cookbooks kept recipes their reader can no longer open; a private planned recipe blocked other members and leaked its title in notifications and the calendar.
- Deleting one household wiped other households' grocery aliases, aisles and pairs (migration 000086 gives each household its own canonical rows).

Open follow-ups (not fixed):
- The widget snapshot names tonight's meal with no reader check (widgets area, passed to the teammate in Heed T-9); the weekly summary still counts recipes through the author's membership (counts only).
- Any member can remove any other member, including a non-last admin. Documented as intended; a product decision.
- A credential with `groups:write` can join a household by invite code or create one (it still cannot read it).
- `UpdateExpense` lets any member change any expense's amount; only payer reassignment needs an admin. Product decision.
- Account deletion and guest retirement publish no `member:left` event, so other members' open apps see the roster change on refresh. Fixed 2026-12-10 (3ff5970b).
- Paused recurring expenses send no notice. Fixed 2026-12-10 (0e8c5d0b): the household gets a `recurring_expense_paused` notice saying why (a member left, or the currency changed).

## Area 5 log: money (2026-12-08)

Three hunters (server money math, the app's money client, settlements/FX/receipts) reported 18 bugs, most reproduced against Postgres or in widget tests; 2 more surfaced where the fixes met. Six fixers landed 47 commits. Backend `go test -p 1 ./...` with a database and `flutter test` green (one known load flake, `resolution_baseline_test`, passes alone); whole-frontend `dart analyze` has no warnings.

Fixed:
- Recurring expenses: a monthly rule on the 29th-31st skipped a month (Jan 31 jumped to Mar 3) and downtime dropped periods. Each missed period is now written once on the rule's own day (migration 000087 `anchor_day`), capped at the 31 most recent. Editing a rule from a stale copy moved `next_due` back and charged a period twice: an edit now moves it only forward, and the app sends it only when the start date was changed. Resuming a paused rule starts at the next period and charges none of the paused ones.
- Changing the household currency relabelled every balance (1000 USD owed became 1000 JPY) and recurring rules in another currency were written at rate 1. The currency is fixed once money is recorded (400 on `currency`); the change is online-only in the app with a clear message; rules must use the household currency.
- Split math: shares gave the whole rounding remainder to the highest UUID every month; changing an amount drifted splits (100 -> 0.01 -> 100 left one person owing everything); huge share weights overflowed into negative splits; a new payer left the old payer's split marked settled. One largest-remainder function on both sides, in big integers, checked against shared vectors (`contracts/splits/split_vectors_v1.json`); amounts too small to split are refused.
- Editing an expense's currency kept rate 1, and the app's body (with `fx_rate`) got 400.
- A debt with someone who had left could never be settled. Now it can; the receiver or an admin confirms in their place.
- Cancelling a settlement as it was confirmed deleted the confirmed payment.
- Deleting an expense left its receipt files stored and counted against the quota.
- FX: the documented Frankfurter URL never returned a rate (now `/v1`, and a bad URL is logged once at start); the rate is now the expense day's, not today's; a slow lookup no longer overwrites a newer currency or a typed rate.
- App: a member left at 0 passed the sheet, then the server refused the expense after "Expense added" (a 0 now leaves them out); a refresh during a sync wiped the just-synced expense; "Load more" skipped a server expense while one was queued; "1,200" saved 12.00 (amounts follow the device locale and ask when ambiguous).

Open follow-ups (not fixed):
- The sheet does not refuse an amount too small to split (0.02 three ways); the server's 400 then dead-letters the expense. Expense rows have no per-row "failed to save" mark (list rows do). **Fixed** ca74f920 (sheet refuses it), ee43dfb6 (rows marked "Failed to save").
- A queued edit or delete that syncs while a refresh's GET is in flight is undone until the next refresh. **Fixed** baa8efaa.
- Recurring days match in UTC; east of UTC a rule on the 29th-31st can land on the 1st locally. Needs a household time zone. Fixed 2026-12-10 (0e8c5d0b, migration 000090).
- A currency change racing the household's first expense is not locked. The FX day cache grows until restart. **Fixed** 38ae3abd (both).
- The API server does not exit on SIGTERM (area 19). **Already fixed** on new-main-fr (b38f4909: streams end at shutdown).
- Handler tests sign in through a helper that times out under heavy load and then fail with 401; they pass alone. Fixed 2026-12-10 (7ebd7b86): the tests use the production middleware, and a session store error is a 5xx in production too, not a 401 that signs people out.

## Areas 9, 12, 16 log: notifications, widgets, scanner (2026-12-09)

One pass, reading the code and the tests; each fix landed after a test that failed (backend handler tests against Postgres, `flutter test`). Native widget code was read only.

Fixed:
- Widgets: the snapshot named tonight's meal with no reader check, so a housemate's private recipe title reached a member's widget. Titles now come from the readable-recipes query the calendar and Home use.
- Notifications: a read-all is queued and may go out long after the tap; the server then marked notifications that arrived in between as read. The app sends the tap time as `before` and the server marks only what was created by then (older apps still read everything).
- Scanner: scanned items were created all at once, each reading the list's highest position before any wrote, so they all took one place and the list card counted one. They are added in turn.
- Scanner: a receipt line OCR ran into a 20-digit number threw in `int.parse` and lost the whole receipt. More than nine whole digits is not read as a price.

Open follow-ups (not fixed):
- A widget's `chore.complete` op carries no assignment: replayed late (offline, after a housemate completed it and the turn moved on), it completes the next person's turn. **Fixed** 73899ecd (Kotlin/Swift changes not run: no native toolchain here).
- A widget snapshot fetch in flight at sign-out can land after the widgets were cleared and show the old account's household until the next snapshot. **Fixed** 4c2c4360.
- While a read-all is queued the app's badge shows 0 even for notifications that arrived after the tap. **Fixed** 4c2c4360.
- Web push: `service_worker.js` opens `/` for the weekly summary (no `weeklySummary` case) and has no localized copy for list reminders and digests (server English is shown). **Fixed** 4c2c4360.
- `ListRepository.createItemOfflineFirst` reads the list's positions outside its transaction, so any other caller that creates items concurrently gets the same position. **Already fixed** on new-main-fr (65483963).

## Area 14 log: pinwall (2026-12-09)

Fixed:
- A note linked to a chore, list or expense was refused by the server (the create body did not accept the link fields, and strict decoding answered 400), so the app dead-lettered the whole note. The link is now stored when it names an entity of the note's household and left out of reads once that entity is deleted.
- A note pinned offline whose reminder time passed before it synced (or from a phone whose clock runs behind) was refused with 400 and lost in the outbox. It is kept and the reminder fires at once.
- An edit or move of a note a housemate deleted meanwhile failed for good (404) and stayed in the sync sheet. It is dropped and the note leaves the board.

Also: deleting an account or retiring a guest now cancels its Polar subscription at period end (after the response, retried every 15 minutes until Polar takes it); the delete dialog tells App Store and Google Play subscribers to cancel there first.

Open follow-ups (not fixed):
- The board and Home read the 50 newest notes; older notes vanish from the board (their reminders still fire). Paging or a higher cap touches the Home aggregate's size. Fixed 2026-12-10 (6d2604c5): the board's refresh reads every page; Home's newest 50 merge into the cache instead of replacing it. No board UI change.
- A reminder set inside a DST gap (02:30 on the spring-forward night) expands to a zero-length occurrence in an imported calendar. Fixed 2026-12-10 (cb118ddb).

## Area 11 log: calendar and shared calendars (2026-12-09)

Fixed:
- The app asks for a week as from=Monday&to=Sunday; expenses, recurring bills, pinwall and list reminders and chores due after midnight UTC on that Sunday were never returned. The timestamped sources now read up to the next midnight.

Checked and found correct: the iCal parser on DST crossings (Europe, US, custom VTIMEZONE, Windows zone names), EXDATE in zone and UTC form, RECURRENCE-ID moves, UNTIL in UTC, monthly 31st and -1FR rules, all-day spans; the two visibility rules agree; device all-day dates.

Open follow-ups (not fixed):
- `GET /calendar` takes dates, read as UTC midnights; for a viewer far from UTC an event within a few hours of the week's edges is fetched for the neighbouring week only. Needs local bounds from the app.
- `GET /calendar` has no cap on the range.

## Areas 3 and 4 log: offline sync, lists and items (2026-12-09)

One pass over the outbox, the new list op batches (plans/050) and the list item paths, reading the code
and the tests; each fix landed after a test that failed (handler tests against Postgres, `flutter test`).

Fixed:
- A list item edit's answer carried the updated_at from before the write, so the next edit of the same
  item after the visit's ops went out (app paused, a photo, generating an expense) was refused as
  "changed by someone else" and landed in the conflict sheet. The SSE echo used to refetch the real
  stamp; the app now skips its own echoes. The server returns the stamp it wrote.
- A reorder bumped updated_at on every item it moved, so an edit queued behind it (reorder, fix an
  amount, leave the list), or made while a housemate reordered, was refused the same way. Moving items
  no longer counts as an edit.
- A refresh whose GET was in flight while a create, delete, edit or clear synced dropped the new item,
  brought back the deleted or cleared one, or put back the old value: what was pending was read only
  after the answer. It is now also taken before the GET.
- Items added side by side (scan, recipe, quick add) read the list before their transaction and took
  one position; the card counted one, and the same new word added twice made two lines. The read is in
  the write's transaction now.
- An op backing off after a failure was overtaken by later ops of the same entity (an untick sent
  before the tick it followed, then overwritten by the tick's retry). The outbox holds them back.

Open follow-ups (not fixed):
- `refreshItems` prunes against the first page even when it is full (500 items), so a list longer **Fixed** 1ae45a92.
  than that loses its tail on the device until it shrinks.
- The batch's own clear of checked items is not echoed back, so items a housemate checked that this **Fixed** 1ae45a92.
  device never heard of stay shown here until the next refresh.
- A reorder naming an item a housemate deleted is refused (400) and dead-lettered whole. **Fixed** 1ae45a92.
- An op on a list a housemate deleted dead-letters as "Failed to save" instead of being dropped. **Fixed** 1ae45a92.
- "Keep mine" on a conflict re-queues the edit without an idempotency key. **Fixed** 1ae45a92 (expenses too).

## Areas 13, 8, 10 log (2026-12-09)

One agent, branch fix/049-a13-8-10 (8 fixes, each after a failing test; also the Money skeleton flash from plans/050). Open follow-ups: no household time zone for chores (UTC weekday and overdue cut-off, same gap as area 5); the scheduler ignores random and least-done assignment types; meal plan edits accept servings <= 0 and a cook outside the household; add-to-list accepts servings <= 0; recipe create/save-shared is not one transaction; weekMealPlansSummaryProvider titles every meal "Meal"; Home and chores "tomorrow" add 24 h; the activity feed still shows deleted list items. All fixed 2026-12-10 on fix/054-backlog-time: time zone 0e8c5d0b and 7ad1e1bf (with random and least-done assignment), validation 6d6dd03c, one transaction b5f59b7a, meal titles and deleted items 021875a3.

## Areas 7, 15 log (2026-12-09)

One agent, branch fix/049-a7-15, 8 commits (tests first). Open follow-ups: uploads that finish but are never attached are never reaped (needs a grace period); finalize is not idempotent (a retry after a lost response reads as failed); grocery corrections are not idempotent (retry double-counts alias weight); local-disk files with no stored content type are served by extension; files still uploading when a household is deleted stay stored; delta apply merges global rows twice per apply (cost only). **Backlog 054**: reaping, idempotent finalize, type by content, files of a deleted household fixed in a8fc757a; grocery corrections and the double merge in 82acdf2a.

## Backlog 054 log: time, scheduling, data rules, server hygiene (2026-12-10)

One agent, branch fix/054-backlog-time, each fix after a failing test (Postgres handler tests on ada, `flutter test`; DST tests under TZ=Europe/Amsterdam).

Fixed:
- Household time zone (migration 000090): set on create from the creator's device, editable in household settings, else the members' most common device zone, else UTC. Chores (due days, overdue cut-off, weekday maths, `GET /chores/current`), recurring expense days, the weekly summary's days and "tonight" on widgets count in it; Home and chores "tomorrow" is the next calendar day; `GET /calendar` takes the reader's local midnights and caps a range at 366 days (0e8c5d0b, 7ad1e1bf, fa41289d).
- The chore scheduler assigns random and least-done chores by their rule (0e8c5d0b).
- Meal plan servings and cook, add-to-list servings (6d6dd03c); recipe create and save-shared in one transaction (b5f59b7a); `member:left` on deletion and retirement (3ff5970b); paused recurring expense notice (0e8c5d0b); deleted list items in the feed and "Meal" titles (021875a3); DST gap (cb118ddb); pinwall paging (6d2604c5).
- Server: widget snapshot 16 to 11 statements per household (fa41289d); share-target limits, `/debug/pprof/allocs`, `TRUSTED_PROXIES` default is loopback plus `own-networks` instead of every private range (c7a306a3); auth store errors and the flaky test sign-in (7ebd7b86).

Checked, no change: list templates. `/templates` (CRUD and apply) is registered and tested on the server, and the app still has `TemplateService`, its provider and models, but no screen, sheet or provider reads them since the tools flow was removed; Home Assistant does not use them. Only a direct API call reaches list templates. Chore templates are used by the app.

Deploy order: the server before an app build that sends RFC 3339 calendar bounds (an older server answers 400). Self-hosts that relied on the old `TRUSTED_PROXIES` default with a proxy on another LAN machine must list it.

## Area 6 log: billing (backlog 054, 2026-12-10)

Branch `fix/054-backlog-money`, each fix after a failing test.

Fixed:
- Play purchases are acknowledged by the server, so a purchase verified while the app died is not refunded after 3 days; Apple and Play state is stamped only when the store says it happened; a restore no longer overwrites a newer period; notifications for another app get a 2xx instead of endless retries; a second live subscription is refused at checkout; a Polar purchase is credited to the buyer named by the checkout; the household member limit is checked under a lock; old webhook event ids are pruned nightly (`billing-webhook-prune`). 237f44be.
- "Restore purchases" with nothing to restore spun forever; it now says so. A full household on a device that cannot buy showed a blank premium page; it now says where premium comes from. ca74f920.

Also in money (area 5): settlement notifications wrote "20.00 EUR"; the amount is now written in the recipient's language ("€20.00", "20,00 €"). 21d61e95.
