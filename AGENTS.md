# mitlist — Agent Reference

## Project Overview
Shared household coordination app (lists, money, chores, recipes). Flutter frontend + Go backend.

## Repository Layout

```
frontend/     Flutter app (Dart, Riverpod, go_router, Drift)
backend/      Go API server (chi, pgx, S3/R2)
PRODUCT.md    Product and design context
```

## Common Commands

### Frontend
```bash
cd frontend
dart analyze lib/           # Type check all Dart
flutter test                # Run tests
```

### Regenerating generated code (Drift)

Generated files (`*.g.dart`, e.g. `lib/storage/app_database.g.dart`) are
committed, so normal builds, `dart analyze`, and `flutter test` work without
running codegen. To regenerate after changing Drift tables:

```bash
cd frontend
dart run build_runner build
```

CI runs the same command and fails if generated files are stale.

### Backend
```bash
cd backend
go build ./...              # Compile
go test ./...               # Run all tests
docker compose up -d        # Start postgres
```

### Self-hosting
`./scripts/selfhost-setup.sh && docker compose up -d --build` (guide: `docs/SELF_HOSTING.md`). One public URL (`MITLIST_URL`) serves the web app and the API: a web build without `API_BASE_URL` calls its own origin and the web image's nginx (`frontend/nginx/default.conf.template`) proxies `/api` to the backend. Attachments use local disk (`STORAGE_LOCAL_PATH`) without S3; without an email provider, sign-up skips verification. `SIGNUP_MODE` (`open` default / `invite` / `closed`, `services/signup_policy.go`) gates every new account (password sign-up, a first Google/Apple sign-in, a new guest); the first account always gets in, and `invite` takes `invite_code` (register body, OAuth start query, `POST /auth/guest?invite_code=`); `/oauth/providers` reports it as `signup`, and says `email` when an email provider is set up (without one the notification preferences hide the email switch; an older server without the key keeps it). The app sends a pending invite (`?invite=`) on all three, and on a closed server, or an invite-only one reached without an invite, explains it on the sign-up screen instead of the form and hides Continue as guest (`SignupMode`/`signupRefusal` in `providers/oauth_provider.dart`; the server's 403 wording is translated by `signupRefusalMessage`). Guest-first cold start (D-79): with `GUEST_AUTH_ENABLED`, `GUEST_START_ENABLED` (default on) and `SIGNUP_MODE=open`, `/oauth/providers` says `guest_start: true` and `POST /auth/guest` works without an invite (off: only with a working `invite_code`); new guests are budgeted per IP (`GUEST_CREATE_IP_HOURLY_LIMIT`, default 10/h, plus a fixed 30/day) and per `X-Mitlist-Install-ID` (`GUEST_CREATE_DEVICE_DAILY_LIMIT`, default 5/day), 0 turns one off. Every invite also answers a 4-character `spoken_code` (48 h; `spoken_invites: true`); spoken codes that match nothing are budgeted per IP and server-wide (`INVITE_CODE_GUESSES_PER_IP_HOUR` 10, `INVITE_CODE_GUESSES_PER_HOUR` 120; `services/invite_guess_guard.go`), past which spoken codes answer 429 `rate_limited` while links keep working. Invite links and QR codes open the server's own web app: `/oauth/providers` sends `web_app_url` (its `FRONTEND_URL`) and `inviteLinkBaseProvider` (`utils/invite_link.dart`) uses it; with an older server that does not send it, a web build uses its own origin and a phone the build's `WEB_APP_URL` (default `https://app.mitlist.me`). The web image's nginx sends every app file with `Cache-Control: no-cache` (Flutter web file names carry no hash), so an update reaches browsers on their next load. Prebuilt multi-arch images: the official ones are `ghcr.io/tropicalthink/mitlist-{backend,frontend}`, built by `.github/workflows/release-images.yml` on the GitHub mirror on `vX.Y.Z` tags (D-31); `.forgejo/workflows/release-images.yml` is the opt-in path for forks (registry from the `SELFHOST_IMAGE` variable; nothing without it); run with `MITLIST_IMAGE` + `MITLIST_TAG`. Phone pushes from a self-host: `PUSH_RELAY_URL` (off when empty; when set it replaces `FIREBASE_*`/`APNS_*` for phones and widgets) sends notifications, widget refreshes and WidgetKit pushes through the project's push relay (`backend/cmd/push-relay` + `internal/pushrelay`, deploy note in plans/056 2c), because store builds only take pushes sent with the official credentials; the server's instance key is derived from `SECRET_KEY` and it registers itself on the first push. The relay sees the token, the kind, the owner's language and, when the device registered a `relay_key` (`POST /auth/device-tokens`, migration 000103), the notification sealed with that key (`contracts/push-relay.md`); it shows its own placeholder text and logs no tokens or contents. The app sends no key yet, so relayed notifications show the placeholder. Server error reports: `SENTRY_DSN` or `GLITCHTIP_DSN`, off when empty; `observability.scrubEvent` strips bodies, query strings, cookies, all but a few headers and email addresses, and `middleware.ErrorReportingScope` tags each report with the request id. Keep new required config optional for a self-host, or add it to the setup script and the guide.

## Architecture

### Frontend
- **State**: Riverpod (`flutter_riverpod`)
- **Routing**: `go_router` — see `frontend/lib/router.dart`
- **Local DB**: Drift (SQLite) — caching layer
- **Grocery assets**: `pubspec.yaml` lists `assets/grocery/` file by file: `seed.json` ships only on web (`GrocerySeedLoader`), `grocery_ref.sqlite.gz` only on native. A new file there must be added to the list (`test/assets_manifest_test.dart` fails otherwise).
- **Theme**: `frontend/lib/theme/` — design tokens (`colors.dart`, `spacing.dart`, `typography.dart`, `theme.dart`)
- **Widgets**: `frontend/lib/widgets/` — design system components
- **Hub Widgets**: `frontend/lib/widgets/hub/` — `pinwall_section`, `activity_wall`, `stats_grid`, `hub_skeleton`, `quick_add_sheet`, `hub_create_actions` (shared "create a list / add to a list / add an expense" launchers: use these from Home and empty states instead of re-implementing them)
- **Screens**: `frontend/lib/screens/` — one subfolder per feature area
- **Sheets**: `frontend/lib/sheets/` — bottom sheet creation/detail forms
  - **Sheet vs. Page threshold**: If a form has >3 distinct sections or >6 interactive fields, push a full-page route instead of a bottom sheet. Bottom sheets are for focused, single-purpose actions. Complex creation/edit flows (recipe creation, household settings) should be full screens.
- **Services**: `frontend/lib/services/` — API clients (Dio)
- **Offline outbox**: `frontend/lib/repositories/outbox_drainer.dart` + `services/outbox_coordinator.dart`. Never start a drain (`drainOutboxOnce()`) or other fire-and-forget DB work from inside a `_db.transaction(...)` callback: Drift binds every query in that async chain to the transaction, which has committed by the time the network call returns, and the local bookkeeping then fails with "transaction was used after being closed" while the server has already applied the write (`test/repositories/list_repository_checkoff_drain_test.dart`). Local writes do not drain on their own: repositories call their injected `onLocalWrite` hook (production wires it through `SyncScheduler` to `OutboxCoordinator.noteLocalWrite()`; with no hook and `autoSync` on they still drain immediately, which the repository tests rely on), and the coordinator flushes that *sync session* once per screen visit, on a route change, app pause, connectivity restore or retry, or after `kSyncSessionIdleWindow` (20 s) without a new write. **Holds**: `SyncScheduler.hold(reason)` (reference-counted, `services/sync_scheduler.dart`; the coordinator gets the same scheduler) keeps the outbox from draining on its own: while any hold is active the idle timer is not armed, and local writes, route changes, connectivity restores, app resumes, the retry timer and plain `drain()` only note that a flush is owed; releasing the last hold always flushes. Only explicit flushes pass a hold: `flushSession` (app pause, which keeps the hold; meal plan and recipe share) and the manual retries (`retryFailed`/`retryOp`, `drain(force: true)`). The list detail screen is the only holder: it holds while the router location is its own (sheets, dialogs and the scanner pushed over it keep the location) and releases on leaving it and in `dispose`, so housemates and widgets see a visit's list changes when the person leaves the list or backgrounds the app. Server-only actions there send just what they need through the hold (`ListRepository.sendQueuedOpsNow`): a photo on an item added this visit sends that item's create first, a reminder op goes out at once (the server schedules it), and generating an expense drains the list's ops first. The shopping trip does not hold: its ticks keep the normal session. A drain sends a visit's list item writes (create, add amount, update, delete, clear, reorder; not restores or purchases) in batches of up to 100 through `POST /lists/ops` (`ListRepository._sendListOps`; a server without the route, 404/405, gets one request per op, asked once per run) and stores each batch's answers in one transaction, patching each list's card preview once, so open screens redraw once per request rather than once per op. List requests carry `X-Mitlist-Client-Id` (`listSyncClientId`), the server puts it on the domain event as `client_id`, and the app skips refetching its own SSE echo. The banner shows "Syncing" only while a drain is actually running; queued-but-deferred ops only appear in the sync-status sheet.
- **Bad networks** (plans/058): `ForeignAnswerInterceptor` (`services/api_client.dart`) turns an answer not from our server (HTML, a redirect, a 502/503/504 without our `{"error"}` body) into a connection error, so the response cache serves the saved copy and the outbox spends no attempt; `ConnectivityService.probeServer` accepts only `/healthz` 200 "ok" and is the one reachability check (the login server picker uses it). Outbox retries back off with full jitter (2 s to 2 min, `services/retry_backoff.dart`); stalls, 408/429/502/503/504 and certificate errors never dead-letter. A GET with a saved copy waits 8 s (`ApiConfig.savedCopyReceiveTimeout`). SSE sends `Last-Event-ID` (the server opens each stream with an id-only head frame and replays the gap), reconnects after 65 s of silence, rests while known offline, and emits `sse:resync` on `cursor_expired`, which every live cache answers with one refetch. Test with `test/support/fake_network.dart` (scripted latency, hangs, portals, proxy errors) and `fake_sse_server.dart`; `test/offline/` holds every tab to "saved copy within 1 s, no error".
- **Background photo uploads** (`services/background_uploads.dart`, `backgroundUploadsProvider`): a photo saved with something already on screen (a pinwall note's photos, a scanned receipt on a new expense) never holds the sheet or composer. The owner is written locally first; each photo then uploads, attaches once the owner has its server id (`PinwallRepository.syncPostNow`, `FinanceRepository.syncExpenseNow`) and is handed to `AttachmentImageCache.remember` so it is not downloaded back. While the owner's create is still queued (offline, or the server could not take it yet) the photo waits for it like the rest of the outbox (`OwnerNotSyncedYet`), never failing for that. Until then the note card shows the photo from its bytes and the Money row a receipt line; a failure stays there with a retry (a retry after a failed attach does not upload again). In memory only: a photo still uploading is lost if the app is killed.
- **Lists** (`screens/lists/`): tapping a line's words edits it in place (`widgets/list/list_item_line.dart`) with the detail row pinned above the keyboard (`list_item_edit_accessory.dart`: amount, unit, price, note, photo, delete); a commit diffs against the item as the edit began (`utils/list_item_edit.dart`) and makes one `updateItemFields` call, none when nothing changed; an emptied name deletes. Undo/redo: per-visit, in-memory history (`list_undo_stack.dart`, driven by `list_detail_controller.dart`), dropped on leaving the list; the arrows commit an open edit first and skip a step a housemate has since changed. Because the screen holds the outbox (see Offline outbox), a visit's ops are normally still queued, and undo takes them back instead of sending a correction: an undone tick withdraws its queued `updateItem` and `recordPurchase` and puts every local count back (purchase history, bought-together pairs, the unrecognised-word tally, and a promotion it minted while its alias upload, now sent with the next drain, has not gone out; `ListRepository.withdrawQueuedPurchases`, journal in memory); an undone add of a never-sent item drops its queued create (and edits), which redo queues again unchanged; an undone delete or clear withdraws its op and puts the exact rows back (same id, position, photos). Only when something was already sent (the app was paused mid-visit, a photo or expense needed the server) does undo fall back: a `restoreItem` op calls `POST /lists/{id}/items/{item_id}/restore` (an older server without it, 404/405, gets the row re-created under a new id, at the end of the list and without photos), and a purchase already sent stays counted. An open edit follows its line when the item's create syncs (`itemIdChanges` is synchronous; `ListDetailController.onItemIdAdopted`). Not undoable: photos. Item notes are cached in Drift (`list_items_table.note`, schema v18), filled from the API, SSE refetches and the outbox, so an edit starts from the real note and undo restores it.
- **First run (D-79)**: guest-first. On a server whose `/oauth/providers` says `guest_start`, a signed-out first launch is `ColdStartScreen` (`screens/auth/cold_start_screen.dart`, shown by `/welcome` without an invite): a local "Groceries" list with the add line focused ("What do you need?"), staple chips (`widgets/list/staple_chips.dart`, shopping lists only) and "Invite code" / "Sign in" in the app bar. Behind it, with backoff while offline, it makes a guest (`POST /auth/guest`, no name or code), then `makeFirstHome` (`services/first_home.dart`: reuses a household the account has, else creates "Home" with the device's currency; the newest open list, else "Groceries", both in the app's language). Lines typed meanwhile are kept in pref `cold_start_pending_lines` and handed to the real list through `coldStartHandoffProvider`; the list opens at `firstListPath` (`?add=1&start=1`, no transition). Unknown server (offline): the cold start shows and keeps trying; a server that answers without `guest_start` gets the account-first welcome (one solid Get started, I have an account, the quiet guest door). Onboarding reached on a `guest_start` server makes Home and Groceries silently instead of asking a name. On the list (`screens/lists/list_detail_screen.dart`): `ListPeopleLine` (who is there, "Sam started this · 2 min ago", from the earliest item's `added_by`) for a household under a week old or when someone arrived this visit; `ListHouseholdLines` (`widgets/list/list_household_lines.dart`): after the second open item in a household of one, "Who do you live with?" (Share this list: `utils/list_share.dart`, the first 5 open items, "…and N more", the invite link and, where `spoken_invites`, the 4-letter `spoken_code`, with a PNG card of the list from `widgets/list/list_share_card.dart`; Show a code: `screens/lists/invite_code_screen.dart`; a guest without a first name is asked one first, `sheets/your_name_sheet.dart`), SSE `member:joined` ("Alex joined · added coffee", one haptic, the badge grows in), the notification ask the first time a housemate's line arrives (`PromptBudget.tryClaimInContext`), and `SaveAccountLine` (a guest in a household of 2+, also on Home: Apple, Google or email + code, `sheets/save_account_sheet.dart` over the existing guest convert and OAuth link). A guest still under the server's placeholder name (`has_name` false) is asked for one before others see it: on first sharing (`ensureShownName`) and, once someone else lives there, a quiet "Your housemates see you as Happy Otter" line (`PATCH /auth/me`). A guest alone has Invite code and Sign in in the list menu. The cold start sends `language` and `time_zone` with `POST /auth/guest` (only to a `guest_start` server); a 429 there is retried like being offline. A guest's language is reported like anyone's (`languageToQueueMarker`). Ticking the last item when something had a price offers "Split this shop?" (2+ members; the list's generate-expense). Joiners (link, typed code, onboarding) land in the household's newest open list (`landingAfterJoin`, `utils/open_joined_household.dart`: the join answer's `open_list_id`, else the newest open list on the device), else Home. A spoken-code guess limit answers 429 `rate_limited` even for a right code: `friendlyErrorMessage` says "Too many tries", never "wrong code". The code sheet (`sheets/join_household_sheet.dart`) previews a typed code ("You're about to join Sam's household · 3 people") before Join. There is no feature tour, Home checklist or welcome slides any more.
- **Tabs teach themselves (D-79)**: Chores, Money, Kitchen and Calendar show one line and one real action while empty (`widgets/tab_intro_line.dart`; done per person and household in `tab_intro_done:<tab>:<userId>:<groupId>`, set when acted on, dismissed, or the tab is seen in use). Part of the screen, not a prompt.
- **Home screen widgets** (plans/047): the widget UI is native (Jetpack Glance under `android/app/src/main/kotlin/me/mitlist/widgets/`; WidgetKit in the `MitlistWidgets` extension plus `ios/WidgetShared/`, compiled into both iOS targets). The app talks to it over the `me.mitlist/widgets` method channel through `lib/services/widgets/`: it issues the device's widget credential, writes the server snapshot (`GET /widget/snapshot`), and imports ops widgets queued (`repositories/widget_ops_repository.dart`, replayed as `widgetRequest` outbox ops with the widget's exact bytes). Formats and golden fixtures: `contracts/widgets/`. A session with "Remember me" off gets no widget credential: `HomeWidgetsController.start()` calls `clearAll(reason: 'not_remembered')` and the widgets show "Widgets need Remember me"; sign-out clears with no reason ("Sign in"). The **Widgets page** (`screens/you/widgets_screen.dart`, route `/you/widgets`, deep link `mitlist:///you/widgets`, linked from the You screen, redirects to `/you` where widgets are unsupported) previews every kind (`services/widgets/home_widget_kind.dart`; quick add on both platforms) with `widgets/home_widget_preview.dart`, marks the ones `installedWidgets` reports (unknown kind strings are ignored), and pins in one tap where the Android launcher supports it, else shows the steps. The **promo sheet** (`widgets/hub/widget_promo_sheet.dart`, rules in `services/widgets/widget_promo.dart`) is offered on the third list visit within 7 days (`noteListVisitAndMaybeOfferWidgets`, called by the list screen; never in the first-run session, see the prompt budget), then again every 42 days while no widget is installed (never twice when native cannot tell); last shown in pref `widget_promo_last_shown_at`, kept across sign-out. The FCM/APNs push token is registered at sign-in without waiting for notification permission (`FcmService.init` via `PushTokenRegistrar`), so the silent widget refresh pushes (C6) arrive for people who never allowed notifications.
- **Item pictures** (`widgets/item_icon.dart`): a line drawing in front of an item (lists, recipes, cook mode, plan review), in `onSurfaceVariant`, fainter when ticked, the same on every platform, web included. The font is Noto Emoji (monochrome, OFL; licence `assets/fonts/NotoEmoji-OFL.txt`, listed by `ItemIcon.prepare()` in `main.dart`, which also builds the word index when the first screen is idle), bundled as `assets/fonts/NotoEmoji-ItemIcons.ttf` (family `Noto Emoji Items`) and cut to exactly the table's pictures by `tool/subset_item_font.py`: run it after adding a picture (`test/utils/item_glyph_font_test.dart` fails until the font has it). Lines share laid-out pictures (a cache of `TextPainter`s), so a long list lays out each picture once. `itemGlyphFor` (`utils/item_glyph.dart`, words in `utils/item_glyph_words.dart`, written folded) picks: a pinned catalog id, else the words of the id and the name (English, German and Dutch name the thing last, French and Spanish first; what follows "de", "with" or "mit" is what it is made with; a German compound by its known end, else by a known beginning in `_heads`; frozen and tinned say nothing), never a food picture for a household or care item or the reverse (`_fits`), else its category's picture; answers are kept per (id, name, category). A doubtful word draws the category: a wrong picture is worse. `dart run tool/item_glyph_coverage.dart` measures the catalog (item, kind or none, per language, and items whose languages disagree); `test/utils/item_glyph_test.dart` holds it to floors that only go up, with `test/fixtures/item_glyph_gold.jsonl` for tricky names. Cost: `test/perf/item_icon_perf_test.dart`.
- **Home screen widgets** (plans/047): the widget UI is native (Jetpack Glance under `android/app/src/main/kotlin/me/mitlist/widgets/`; WidgetKit in the `MitlistWidgets` extension plus `ios/WidgetShared/`, compiled into both iOS targets). The app talks to it over the `me.mitlist/widgets` method channel through `lib/services/widgets/`: it issues the device's widget credential, writes the server snapshot (`GET /widget/snapshot`), and imports ops widgets queued (`repositories/widget_ops_repository.dart`, replayed as `widgetRequest` outbox ops with the widget's exact bytes). Formats and golden fixtures: `contracts/widgets/`. A session with "Remember me" off gets no widget credential: `HomeWidgetsController.start()` calls `clearAll(reason: 'not_remembered')` and the widgets show "Widgets need Remember me"; sign-out clears with no reason ("Sign in"). The **Widgets page** (`screens/you/widgets_screen.dart`, route `/you/widgets`, deep link `mitlist:///you/widgets`, linked from the You screen, redirects to `/you` where widgets are unsupported) previews every kind (`services/widgets/home_widget_kind.dart`; quick add on both platforms) with `widgets/home_widget_preview.dart`, marks the ones `installedWidgets` reports (unknown kind strings are ignored), and pins in one tap where the Android launcher supports it, else shows the steps. The **promo sheet** (`widgets/hub/widget_promo_sheet.dart`, rules in `services/widgets/widget_promo.dart`) is offered on a Home visit after onboarding (never in the first-run session, see the prompt budget), then again every 42 days while no widget is installed (never twice when native cannot tell); last shown in pref `widget_promo_last_shown_at`, kept across sign-out. The FCM/APNs push token is registered at sign-in without waiting for notification permission (`FcmService.init` via `PushTokenRegistrar`), so the silent widget refresh pushes (C6) arrive for people who never allowed notifications.
- **Shared calendars** (`screens/you/shared_calendars_screen.dart`, route `/you/calendars`, linked from You and the calendar app bar): a member connects their own calendars and chooses what each household sees. Two kinds: `device` (the phone's calendars, read on device through `services/device_calendar/`: the `device_calendar_plus` plugin on iOS, the native `me.mitlist/device_calendar` channel on Android, which needs only READ_CALENDAR and exposes the private flag) and `ics` (a private iCal link the server polls; works on web). Per calendar and household: Not shared (default) / Busy only / With titles; per event: Hidden / Busy / With title. The rule lives once per side: `utils/external_calendar_visibility.dart` (what a housemate sees, and `buildDeviceUpload`: no events from unshared calendars, hidden events never uploaded, a title only when it could be shown) and `ResolveExternalEventView` in `backend/internal/services/external_calendar_visibility.go` (the server enforces it; membership is checked at query time). `DeviceCalendarSync` runs after a settings change and on start/resume at most every 15 minutes; before every upload it reads `GET /calendar/external/overrides` and sends pending local choices, and uploads nothing if either fails, so a reinstall cannot re-upload a hidden event. The household calendar asks for `include=external` (old builds read unknown event types as meal plans, so the server only sends `external_event` on request and never to widget or integration credentials), shows housemates' events and a "who's around" card for the selected day (`utils/household_availability.dart`), and refetches on SSE `calendar:external_changed`. Server side: `internal/services/ical/` is an in-repo iCal parser with bounded recurrence expansion; the ICS URL is encrypted at rest with a key derived from `SECRET_KEY` (changing it breaks existing links) and is never returned or logged; job `external-calendar-refresh` polls every 30 minutes with backoff; stored window is now-1 day to now+90 days. Ending a membership (`GroupRepository.EndMembership`) deletes that person's shares for the household. **Calendar tour**: coach marks (`widgets/coach_mark.dart`, reusable: target by `GlobalKey`, cut-out, drawn arrow, Next/Skip, back dismisses) driven by `widgets/calendar_tour.dart` across Home → Calendar → Shared calendars; rules in `services/calendar_tour.dart` (`CalendarTourDecision`): once per signed-in person with a household after onboarding, held until someone else lives there and the household is 3 days old (`CalendarTourDecision.settleIn`; an unknown member count waits), again every 42 days while no calendar is connected (never repeated when that is unknown), never on a Home visit that showed the widget promo or with something on top; last shown in pref `calendar_tour_last_shown_at.<userId>`, kept across sign-out; "Show me how" on the page replays it. Who's-around wording and the evening line (18:00–23:00, speaks only for people who share) live in `utils/household_availability.dart`; member badge colours in `theme/member_colors.dart`.
- **Money rows say "you owe"**: `GET /expenses` sends each expense's `splits` (only the list; create/get/update do not), cached in Drift `expenses_table.splits_json` (schema v20). `Expense.netFor(userId)` is the balance's own math per row (the payer is credited the base amount, everyone owes their split): the row shows "You owe €12" / "You lent €30" under the amount, nothing when not involved, even, or the splits are unknown (an older server, or an amount edit until the next list read).
- **Money: split by item, month, repeating** (plans/064): an expense whose notes have two or more priced lines ("Milk 2.50", what a receipt scan writes) offers "Split by item" (`screens/money/split_by_item_screen.dart`): each line goes to some of the people in the split and the split is sent as exact amounts (`utils/line_split.dart`), so any server takes it. Defaults (`services/line_split_source.dart`): the household's own past choice for that line (pref `line_split_chosen:<groupId>`, current members only), else one person who adds that item to lists far more than their usual share, else everyone; a known receipt is split unasked. Past 6 people a line opens a picker instead of a row of names. Money's timeline starts with "Spent this month" (`screens/money/month_spending_screen.dart`, `utils/month_spending.dart`: by category against the month before) and, when the household has rules, a labelled "Repeating · N bills" row. The add sheet offers "Make it repeat" (`utils/repeat_offer.dart`) for a bill added the last two times a month or week apart at about the same amount and with no rule; dismissed bills are kept in pref `repeat_offer_dismissed:<groupId>`. It is part of the form, not a prompt, so it takes no prompt-budget slot. A monthly bill paid on the 31st first repeats on a short month's last day and sends `anchor_day` 31, so the rule returns to the 31st; only to a server whose `/oauth/providers` says `recurring_anchor_day` (`POST /recurring-expenses` takes it only where the first charge is its month's last day and the day is later; an older server would refuse it). "Like last time" (`utils/expense_history_guess.dart`) reads an equal split among everyone around then as everyone now.
- **Repeating expenses follow the household** (D-62): `recurring_expenses.split_everyone` (migration 000114; set by the server on save when an equal split names everyone living there; existing rules read from who lived there when they were made) makes the job split each run equally between whoever lives there and had moved in by that bill's morning (`splitAt` in `jobs/recurring_expense.go`), so newcomers join from their next bill, never an earlier one. A rule between chosen people drops someone who moved out and keeps the rest's proportions; nobody is added. Only a payer who moved out pauses a rule. `GET /recurring-expenses` sends `split_everyone`; the app shows "Split among everyone living here" and an edit selects everyone living here. Deploy the server before the app release.
- **Expense sheet guesses** (plans/064): the category comes from the household's newest expense with the same description (`utils/expense_history_guess.dart`, which also brings back that split: equal, small whole shares or percentages, with "Split like last time"), else from the word and store-name table in `categoryFromWords` (`services/grocery_expense_category_service.dart`, five languages), else the grocery resolver for groceries; unsure means no guess. `test/fixtures/expense_category_gold.jsonl` (tune and holdout rows) holds it to floors that only go up, with at most a few confident wrong guesses. A split the person set is never overridden. Saved expenses are edited in the same sheet (`ExpenseCreationSheet.showEdit`), and the balance card's link opens `BalanceExplainerSheet` (`utils/balance_explanation.dart`: the lines always add up to the balance, with an "earlier" line for what is older than the list). An edit, delete or payment answer still queued counts there as the server has it (the `updateExpense`/`deleteExpense` ops keep the server's copy as `before`, `respondSettlement` already did; `FinanceRepository.countedBeforeQueuedChanges`), and the change is its own "Not counted until it syncs" line.
- **Sections of a big household** (plans/064, D-62): floors or kitchens. `householdSectionsProvider` (`providers/section_provider.dart`) is empty on a server without `sections: true` in `/oauth/providers` and refetches on SSE `group:sections_changed`. Only in a household of 12 or more (a smaller one never asks the server): household settings' Sections card (`widgets/household_sections_card.dart`); a chip per section of the person's on the lists bar (right after All) and in the expense sheet's big-household split; Section in the list menu when the household has any.
- **Pinwall board** (`screens/pinwall/`): `pinwall_board_screen.dart` keeps the camera and animations; `PinwallBoardController` (ChangeNotifier) owns the notes, their places, live sync and drag/drop saves, like `list_detail_controller.dart`; geometry in `pinwall_board_layout.dart`, widgets in `pinwall_board_{canvas,presence,summary,controls}.dart`.
- **Meals** (`screens/recipes/`, `screens/meal_plans/`): amounts are written by `formatAmount` (`utils/recipe_quantity.dart`) everywhere: ⅓ cup, 1½ tbsp, "0,5 l" in German, counts to the nearest half. The recipe page has a servings stepper; it starts at a meal plan's servings when opened from one, and Cook and Add to list follow it. Add to list gets the recipe's own amounts and servings and the servings to open at, and scales itself. "Plan for dinner" on the recipe page (`sheets/plan_recipe_sheet.dart`) shows the next seven days with what is planned for dinner; a free day plans the recipe there at the page's servings, offline-first, with Undo in the toast. The meal picker ranks recipes with a short reason (`utils/meal_suggestions.dart`), and "Fill empty dinners" plans every free dinner from today in one tap (Undo in the toast). One pure function, `planList` in `utils/grocery_merge.dart`, turns meals into list lines, for the week and for one recipe. Ingredient rows show `ItemIcon` (`widgets/item_icon.dart`), the same pictures as list items. A cook-mode timer that runs out turns its chip done, buzzes once and shows one toast naming the step; no flash. With the app in the background it rings as a local notification (`services/cook_timer_alarms.dart`, `flutter_local_notifications`): notification permission is asked only when a timer is first started, through the prompt budget (`AppPrompt.cookTimerAlarms`), a timer that ends with the app in front, or leaving cook mode, takes its alarm back. On Android 12+ the alarm is inexact (no `SCHEDULE_EXACT_ALARM`/`USE_EXACT_ALARM`, which Play reserves for alarm apps), so it can ring a few minutes late. A night can also be **leftovers** (optionally of a recipe) or **eating out** (D-57, migration 000113): `MealEntry` in `models/meal_plan_models.dart` is a sealed type (`RecipeMeal` / `Leftovers` / `EatingOut`, each with an optional note up to 200 characters), Go's `models.MealKind`. The picker offers them as plain rows above the recipes ("Leftovers: X" when X was cooked in the 3 days before), day cards show them as a muted line with no picture or servings, and only recipe meals reach `planList`, "Shop for this week", the suggestions' history and Fill empty dinners (which never replaces them). Labels in the app's language come from `utils/meal_entry_label.dart`. They sync only to a server whose `/oauth/providers` says `meal_plan_entries`: the drain sends nothing to an older one and keeps the meal on the device as a failed change ("This server can't save leftovers or eating out yet"); a plain recipe meal is still sent without `kind`.
- **Models**: `frontend/lib/models/` — data classes with `fromJson`/`toJson`
- **Providers**: `frontend/lib/providers/` — Riverpod async providers for services
- **Error Handling**: `frontend/lib/services/error_reporter.dart` — GlitchTip/Sentry-compatible error reporter

### Backend
- **Router**: `backend/cmd/api/main.go` — all route registration
- **Handlers**: `backend/internal/api/handlers/`
- **Services**: `backend/internal/services/`
- **Migrations**: `backend/migrations/` — PostgreSQL (golang-migrate). No PL/pgSQL (functions, triggers, `DO` blocks): 000096/000097 failed on production on 2026-12-11 with it (cause unconfirmed) and were rewritten in plain SQL; do batched backfills from Go (`db.BackfillSplitsGroupID`). Production runs migrations only when `RUN_MIGRATIONS_ON_STARTUP` is turned on for a deploy.
- **Push wording**: phones get notifications in their owner's language: `internal/notifcopy` renders a payload's copy template with the app's own words, generated from `frontend/lib/l10n/app_*.arb` into `catalog_gen.go`; the same generator writes `frontend/web/notification_copy.js` for web pushes and holds the calendar export's and recipe note's words. After changing a notification string or adding a template, run `go run ./cmd/notifcopy-gen` from `backend/` (a test fails when the catalog is stale).
- **Notification words contract**: `contracts/notification-copy/vectors_v1.json` holds every notification copy template's title and body in en/de/fr/es/nl; `internal/notifcopy` (pushes, notification emails) and `notification_copy.dart` (the inbox) both run it. After a wording change, `UPDATE_NOTIFCOPY_VECTORS=1 go test ./internal/notifcopy -run Contract` rewrites it from the server's renderer; review the diff, the app's test then checks it.
- **Jobs**: `backend/internal/jobs/` — cron (chore scheduler, reminders, recurring expenses, weekly summary; scheduled news goes out on the household's clock (`householdtime/day.go`, plans/067): the chore push (one per person, the morning their chores are due), the Monday summary and a repeating bill arrive from 09:00 household time (a bill whose stored time is 22:00 or later, as the app's "tomorrow at this time" default makes it, waits for the next morning: `householdtime.MorningOf`), and housemates' digests that fall between 22:00 and 07:00 wait until 07:00, as does a payment's news (a settlement to confirm, its answer: `heldOvernightTypes` in `services/notification_service.go`, replayed by the activity digest, which drops it when the payment has since been cancelled, answered or deleted: `heldSettlementStatus` in `jobs/activity_notification_digest.go`); `dead-row-prune` at 03:40 deletes expired auth and replay rows, sessions 90 days after they were revoked or expired and read notifications 12 months after they were read, in batches of 5,000 (D-34); `billing-webhook-prune` at 03:50 drops old billing webhook event ids; `product-events-prune` at 04:10 deletes `product_events` older than 13 months in batches of 5,000, D-26)
- **Infrastructure**: `docker-compose.yml` — postgres:16-alpine

## Design System

Direction: calm (plans/051). Warm, quiet, organized: the household's content is the loudest thing on screen. Tokens live in `frontend/lib/theme/`; `test/theme/theme_contrast_test.dart` holds every accent, light and dark, to WCAG AA.
- Colour: one strong orange (`colorScheme.primary`, clementine `primary500` = `#F97316`, ink label) for the one solid button per screen; everything else outline or ghost. The accent as text or an icon on a surface is `MitlistTones.of(context).primaryText` (`primary` itself is too light for small text). Success is green: `colorScheme.tertiary`, never a neutral. Use `mitlistColors`, never `Color(0x...)`.
- Borders: two colours. `colorScheme.outline` for controls (checkboxes, inputs, chips, switches, outline buttons; 3:1 on every surface), `colorScheme.outlineVariant` 1px hairlines for containers and dividers. The heavy 2px ink border only on solid buttons and at most one highlight card per screen (`AppCard(highlight: true)`; Home's is "Needs you"). Repeated things are plain rows in one surface, not a box each. No offset shadows; `MitlistShadows.lifted` only for what floats over the screen (toasts).
- Shape: square containers (cards, fields, buttons, dialogs' content); rounded chips, pills, toggles and the nav selection.
- Type: Space Grotesk for titles (`titleLarge` and up, the app bar title is `titleLarge`); Inter for everything a person reads or operates, no extra tracking. Monospace (`MitlistTypography.money`) only for money amounts; other numbers use `MitlistTypography.figure`.
- Case: sentence case everywhere (buttons, dialog titles, field labels, chips, nav). Components show text as written, so tests find the authored string.
- Floating buttons: a scroll view under a FAB ends with `MitlistSpacing.fabClearance` of room, so the button never covers the last row or an empty state's button. Check German at 360 wide.
- Components: `AppCard`, `AppButton`, `AppIcon`, `mitlistAppBar`, `showAppDialog` — use these instead of raw Material widgets
- Spacing: Use `mitlistSpacing` tokens (xs=4, sm=8, md=16, lg=24, xl=32, xxl=48)
- Decoration (cork, tape, pins) only on the pinwall board
- Motion: durations and curves only from `theme/animations.dart` (`MitlistAnimations`); exits are quicker than entrances; anything timed goes through `MitlistAnimations.resolve(context, d)` / `enabled(context)` so reduced motion (`disableAnimations`) turns it off. Page transitions, `showAppDialog` and `showAppBottomSheet` already do. Lists enter with `ListEntrance` (`listItemEnter` 200 ms, `listStagger` 30 ms). No celebrations (confetti) outside the pinwall board.
- Haptics: one per moment, from `utils/haptics.dart` (tab or chip change = `selection`); `AppToast` plays its own, so a call site with a toast adds none (`test/structure/one_haptic_per_toast_test.dart`).
- Unasked prompts (a promo sheet, a tour, a permission ask) claim the session's one slot from `promptBudgetProvider` (`services/prompt_budget.dart`) right before they show: at most one per app run, none in the run where the person signed up, set up a household or joined one. A new prompt adds an `AppPrompt` kind and calls `tryClaim`. An ask the person's own moment brings up (the notification ask when a housemate's change first shows on a list) calls `tryClaimInContext`: still one per run, but allowed in the first run.
- `AppButton` is a real button: button semantics with enabled state, keyboard focus with a ring, Enter/Space press it.
- Tabs name the household: Lists, Chores, Money, Calendar and Kitchen pass `MitlistAppBar(showHousehold: true)`, which puts the active household's name under the title only for someone in 2+ households (`widgets/household_tab_title.dart`).
- Both light and dark mode must be supported

## Anti-Patterns to Avoid
- Raw `AppBar()`, `Card()`, `FloatingActionButton()`, `OutlinedButton()`, `FilledButton()` — use design system components
- `Color(0x...)` — use `mitlistColors` tokens
- Hardcoded pixel values — use `mitlistSpacing`
- `VisualDensity.compact` or `MaterialTapTargetSize.shrinkWrap` on touch targets (must be ≥44dp)
- Missing `tooltip` on `IconButton` widgets
- Missing `Semantics` labels on image/gesture interactions
- Text widgets without `maxLines`/`overflow` in constrained layouts
- Raw `AlertDialog` — use `showAppDialog()` with optional `actions` parameter
- Raw error strings (`e.toString()`) in user-facing SnackBars — use friendly messages instead
- `toUpperCase()` on UI labels, 2px borders or offset shadows on rows and cards, monospace for anything but money
- Semicolons after Go final-clause block types

## Key Routes

| Route | Name | Screen |
|-------|------|--------|
| `/home` | home | Household hub (directly, no sub-route) |
| `/chores` | chores | Chores list |
| `/recipes` | recipes | Recipes |
| `/money` | money | Expenses |
| `/lists` | lists | Shopping/todo lists |
| `/calendar` | calendar | Weekly calendar |
| `/home/activity` | activityFeed | The household's whole feed, paged (Home's "See all"); `?group=` picks the household |
| `/you` | you | Account |
| `/you/notifications` | notifications | Notification inbox |
| `/you/notification-preferences` | notificationPreferences | Preference toggles |
| `/you/household` | householdSettings | Household settings (name, members, invites, money, zones, leave); `?id=` picks the household, default the active one. `GroupSettingsSheet.show` opens it |
| `/you/calendars` | sharedCalendars | Shared calendars: connect own calendars, choose what each household sees |
| `/you/widgets` | widgets | Home screen widgets page (also `mitlist:///you/widgets`; Android/iOS only) |
| `/scanner` | scanner | OCR scanner for receipts, lists, recipes, chores |

### Route Notes
- `/home` renders `HouseholdHubScreen` directly (no `_HomeEntryScreen`/`_GroupResolver` wrapper)
- Group switching happens via `currentGroupIdProvider` state, not route navigation
- Bottom nav Home button navigates to `/home` (no group path param)
- `currentGroupIdProvider` defined in `router.dart` as `StateProvider<String?>`
- The `:groupId/hub` sub-route was removed to avoid back-button issues when switching households

## AI / OCR

The mobile scanner uses bundled **PP-OCRv6 ONNX models** and an on-device grocery resolution pipeline. Images and recognised text are processed locally; no hosted AI service is called. Scanning is available on iOS and Android and is currently unavailable on web.

- Service: `frontend/lib/services/scan/scan_pipeline_service.dart`
- Screen: `frontend/lib/screens/scanner/scanner_screen.dart`
- One engine for every photo: `ocrServiceProvider` (`providers/ocr_provider.dart`). Lists read with `OcrPageKind.list` (household vocabulary + catalog); receipts and recipes read with `OcrPageKind.document` (text as printed, up to 240 boxes) through `screens/scanner/document_photo_reader.dart`.
- Receipts: the Money screen's camera button → `screens/money/receipt_scan.dart` → `services/scan/receipt_parser.dart` (store, date, total, priced lines; checks the lines add up to the total) → the expense sheet, prefilled with the photo attached and the lines in the notes. Eval: `samples/receipts/` + `test/fixtures/receipts/`. A switch in that sheet (remembered in prefs, default on) records the receipt's purchases on save: `ReceiptPurchaseMatcher` only accepts lines the household-aware resolver links confidently to an item the household already tracks (`getHouseholdCanonicalIds`): receipt shorthand links confidently to wrong catalog items, so a receipt confirms purchases but never introduces items. `ListRepository.recordReceiptPurchases` writes them like check-offs (one `recordPurchase` op, bought-together pairs once) and skips anything already recorded within 12 h. A second switch (pref `receipt_tick_list_items`, default on) ticks off the open shopping-list items those purchases cover (`ReceiptPurchaseMatcher.openListItems`): same canonical id only (never name similarity), one item per receipt line, preferring the list the receipt covers most, skipping items added after the receipt day. Ticked items go through `completeItemsOfflineFirst` and so record their own purchase; the receipt then records only the rest.
- Grocery resolution gold sets: `test/fixtures/resolution_gold.jsonl` (212 rows) and `resolution_gold_intl.jsonl` (219 groceries + 8 non-groceries in de/nl/fr/es, each row `lang` and `split` tune/holdout), run through the production ensemble with the real reference DB by `test/services/resolution_gold_test.dart`; its floors (link rate and top suggestion per set) only go up, and its ceiling on unrelated second and third suggestions (another category, no shared word stem) only goes down. The embedder (`StaticEmbeddingService.nearest`) embeds only the whole vocabulary words of a query, never the char-trigram fallback pieces of an unknown word (they pooled into junk: "hafermilch" near lilies), and under a suggestion that names the words exactly, a suggestion with only semantic evidence shows only if the household buys it (`GrocerySuggestionService`). Dutch is a catalog language: `intelligence/ml/data/curated_aliases.jsonl` rows with `lang: nl` become `aliases_nl` in `assets/grocery/seed.json` and alias rows in `grocery_ref.sqlite.gz` (`build_app_seed.py` `LANGS`, `build_grocery_db.py`); bump `ASSET_VERSION`/`REF_VERSION` with any catalog change. A query under four letters links only on an exact name or household alias (`EnsembleResolver`).
- Recipes: "Read a photo" on recipe creation → `services/scan/recipe_text_parser.dart` (title, two-column ingredients, method split into sentences, ½ fractions repaired). Eval: `samples/recipes/` + `test/fixtures/recipes/`.

## Cross-Feature Integration

### Households and the activity feed
- Removing another member needs the admin role (D-21, `GroupService.RemoveMember`); anyone can leave.
- Temporary members (D-62): a member's last day (`leaves_on`, `PUT`/`DELETE /groups/{id}/members/{user_id}/stay`) is set by themselves or an admin. Turns due after it pass on at once and the rotation counts them away from the next day (`LoadRotationContext`); job `member-stays` (hourly at :05) reminds them and the housemates the Money tab pairs them with to settle up 3 days before, in the household's morning (`stay_ending`, none for an even balance), and ends the membership through `endMemberships` once the day is over in the household's zone, never emptying a household. App: household settings (own row's button, an admin taps others' rows), and a quiet line on Chores and Money for last days in the next 14 days (`utils/member_stays.dart`); offered only where `/oauth/providers` says `member_stay`, so deploy the server first.
- Any member may edit an expense, and every edit shows in the feed (D-22): `UpdateExpense`/`UpdateExpenseWithSplits` write an `expense_edits` row in the same transaction when something changed, and `GET /activity` returns it as type `expense_edited` with a `change` object (`changed`: amount, description, payer, date, category, notes, split; `amount_before`/`amount_after` in cents, `currency`, `currency_before` when it changed). The Home feed says "Changed Groceries from €30.00 to €42.00" for an amount change, else "Edited Groceries" (`formatActivityLine` in `utils/hub_helpers.dart`).
- The feed tells what happened (plans/069, D-76): besides adds, expenses made and edited, chores done, meals, recipes and members, `GET /activity` and `GET /groups/{id}/home` send, only when the reader asks with `include=` (older apps print unknown types raw), `expense_deleted` (title, `amount`, `currency`, who deleted it; migration 000119's `expense_deletions`, written in the delete's transaction, so the expense's own "added" line and its edits stay too), `settlement_sent`/`settlement_confirmed`/`settlement_declined` (`settlements`; `target_user_id`/`target_user_name` the other side, `context` `from`/`to` which way the money went; the answer is credited to the counterparty), `list_item_checked` (`list_items.checked_at`/`checked_by`, set by a tick and cleared by an untick; a cleared item's tick stays), `chore_skipped`/`chore_rescheduled` (`due_at`)/`chore_handed_on` (`chore_turns`; `chore_turn_changes`, written by `ChoreService` through `SetTurnLog`) and `pinwall_post_created` (the note's first 120 characters). `include=grouped` merges runs (same person, kind and list, one right after another, each within 30 min) into one line with `count` ("Added 8 things to Groceries"); an app that does not ask gets one event each. Pages: `limit` lines, then `before=<next_before>` (an opaque cursor; absent at the end). Each source reads its newest rows from an index. The app asks for all of it (`activityFeedInclude` in `services/activity_service.dart`), Home shows five lines and "See all" opens `/home/activity` (`screens/home/activity_feed_screen.dart`); line wording in `formatActivityLine`.
- List templates were removed (D-24); chore templates (`/chore-templates`) stay.

### Calendar Aggregate Types
`GET /calendar` takes `from`/`to` as the reader's local midnights in RFC 3339 with their offset (`[from, to)`, what the app sends), or as bare dates read as the household's days (`to` inclusive); a range is at most 366 days. An older server answers 400 to RFC 3339 bounds, so deploy the server before an app release that sends them.

The calendar aggregates these event types:
- `meal_plan` — Meal plans with recipe title; leftovers and eating out (`kind`, `note`, title in the reader's language) only with `include=entries`
- `chore` — Chore assignments with due dates
- `recurring_expense` — Recurring expense due dates
- `expense` — One-time expense dates (added: `ListExpensesByDateRange`)
- `pinwall_reminder` — Pinwall posts with `remind_at` set (added: `ListPostsByGroupAndRemindAtRange`)
- `external_event` — a member's synced calendar event, only with `include=external` (see Shared calendars)

### Pinwall Entity Linking
- Migration `000022` added `linked_entity_type` + `linked_entity_id` to `pinwall_posts`
- Composer has a link button that opens an entity picker (fetches actual chores/lists/expenses)
- Linked entity badges in note cards are tappable — navigate to the entity's screen

### Chore → Shopping List
- Chore items with `supplies` configured show a "N supplies" badge inline
- Detailed supply management in the chore detail sheet

### Shopping Trip → Expense
- After completing shopping trip items, if any have `priceCents`, shows a SnackBar with total + "Add expense" action

### Meal Plan → Shopping List → Money
- "Shop for this week" in the meal plan adds the meals from today on into the household's open shopping list (no new list), after a short review (`sheets/list_plan_review_sheet.dart`): how many go on, which are already on the list, and "Probably have" lines (bought in the last 3 days, or salt, pepper or oil with no amount), each with a toggle to add it anyway.
- The toast after says how many went on and offers Open, which opens that list.

### Navigation Badges
- Bottom nav: Chores tab shows due count badge, Money tab shows settlement count badge
- Data from `navBadgeCountsProvider` in `providers/nav_badge_provider.dart`

## Testing

### Frontend Tests
- Integration tests: `frontend/test/frontend_flows_test.dart` (mocked services via Riverpod)
- 15 of 15 tests pass ✅

**Riverpod override pattern** (for mocking services):
```dart
await tester.pumpWidget(
  ProviderScope(
    overrides: [
      groupServiceProviderAsync.overrideWith((ref) async => fakeGroupService),
      choreServiceProviderAsync.overrideWith((ref) async => fakeChoreService),
    ],
    child: MaterialApp(home: child),
  ),
);
```

**Animation-safe pump** (replace `pumpAndSettle` for shimmer/Lottie):
```dart
Future<void> _pumpAfter(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) await tester.pump(const Duration(milliseconds: 300));
}
```

**Drift in-memory DB** (for future test improvements):
```dart
final database = AppDatabase(
  DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,  // Required for widget tests
  ),
);
```

### Backend Tests
| Package | Status | Notes |
|---------|--------|-------|
| `internal/services` | ✅ Pass | Service logic (fixed: added missing mock methods) |
| `internal/db` | ✅ Pass | Database connection |
| `internal/middleware` | ✅ Pass | Auth/CORS/logging |
| `pkg/validation` | ✅ Pass | Validation utilities |
| `internal/api/handlers` | ✅ Pass | Fixed: stale test signatures, duplicated routers |
| `internal/repositories` | ✅ Pass | Fixed: notification arg count, list column mismatches |
| `internal/jobs` | ✅ Pass | Fixed: expected job count 4→5 (added pinwall-reminder) |

**Mock method pattern** (when adding methods to backend interfaces):
```go
func (m *MockListRepo) ClaimItem(ctx context.Context, itemID uuid.UUID, userID uuid.UUID) error {
	args := m.Called(ctx, itemID, userID)
	return args.Error(0)
}
```

### Lint
- `dart analyze lib/` and `go build ./...` before every commit

## In-App Feature Requests (reqtrack)

Users can submit feature requests from the You screen ("Send feedback" row) to the
studio's request tracker (the `reqtrack` repo, Cloudflare Worker at
`reqtrack.tropicalthink.com`). Not routed through the Go backend.

- Config: `frontend/lib/config/feedback_config.dart` — build with
  `--dart-define=REQTRACK_APP_KEY=...` (and optionally `REQTRACK_URL=...`);
  the entry point is hidden when no key is baked in.
- Service: `frontend/lib/services/feedback_service.dart` — own Dio instance
  (different host; sends `X-App-Key`, never the user's Bearer token).
- Sheet: `frontend/lib/sheets/feedback_sheet.dart` — captures the current route
  as `sourcePage` (plus the prior route as `metadata.previousPage` via
  `utils/route_history.dart`) so the team can replicate the submitter's context.

## Error Handling

- Crash and error reports: `lib/services/error_reporter.dart` (`ErrorReporter.start` wraps `runApp` in `main.dart`). Off unless the build sets `--dart-define=GLITCHTIP_DSN=...` (`lib/config/error_reporting_config.dart`; no DSN = Sentry never starts, nothing sent; self-hosted builds have none). When on, `sentry_flutter` catches Flutter, zone/platform-dispatcher and native errors, tagged with the release (`<package>@<version>+<build>`, or `SENTRY_RELEASE`) and `ENVIRONMENT` (default `production` in release builds). `scrubEvent` drops user, request, device name and extras and scrubs emails, tokens, query strings and Drift SQL parameters from every message; the only breadcrumbs are route templates (`/lists/:listId`, from the router listener). Never set `FlutterError.onError` or `PlatformDispatcher.onError` yourself: it would replace Sentry's handlers. Report a caught error with `ErrorReporter().captureException`. Flags: `docs/build-configuration.md`.

## AppDialog Actions

`showAppDialog()` now supports an optional `actions` parameter:
```dart
showAppDialog<bool>(
  context: context,
  title: 'Delete item',
  body: const Text('This cannot be undone.'),
  actions: [
    AppButton(text: 'Cancel', variant: AppButtonVariant.outline, onPressed: ...),
    AppButton(text: 'Delete', color: AppButtonColor.error, onPressed: ...),
  ],
)
```

## Migration History

| Migration | Description |
|-----------|-------------|
| 000001 | Core schema (users, groups, lists, chores, finance, recipes, etc.) |
| 000002–000021 | Various schema additions (pinwall, attachments, meal plans, chore subtasks, etc.) |
| **000022** | Added `linked_entity_type` + `linked_entity_id` to `pinwall_posts` |
| 000023–000027 | Offline/outbox, canonical grocery graph, and intelligence sync support |
| 000028–000033 | List item canonical ids, finance additions, chore zones, notification preferences, pinwall positioning |
| 000034 | Attachment storage accounting and quota reservations |
| 000035 | PostgreSQL-backed refresh-token sessions |
| 000036–000067 | Settlement approval, billing, auth hardening, integrations, recipe sharing, and launch consent |
| 000068 | Onboarding email attempt reservation |
| 000069 | Batched activity notifications |
| 000070–000072 | Calendar range-query indexes for expenses, recurring expenses, and pinwall reminders |
| 000073 | List reminders |
| 000074 | `invited_at` on `testing_signups` (store invitation email) |
| 000075 | `users.last_active_at`, `users.language` (app UI language, reported by the app) + `reengagement_email_sends` (feedback check-in after 7 days away) |
| 000076 | `integration_credentials.kind` (`integration` / `widget`), `device_id`, `expires_at`: device-bound home screen widget credentials (plans/047) |
| 000077 | `integration_credentials.push_token`: iOS 26 WidgetKit push token of a device's widgets (plans/047) |
| 000078 | `product_events`: first-party onboarding-funnel and Home events (plans/048 stage 8); no IP, user agent or free text |
| 000079 | `group_invites.created_by`: who minted an invite code, for the signed-out preview (plans/048 stage 7) |
| 000080 | `users.email_unproven`: password account created verified on a server with no email provider; never linked to an OAuth identity by email until an emailed code proves the address |
| 000081 | `store_aisles.store_key` (a shipped store layout's slug) and a unique index that treats a missing store as one value, so aisle feedback updates in place; dedupes the NULL-store rows that piled up |
| 000082 | Shared calendars: `calendar_connections`, `external_calendars`, `external_calendar_shares`, `external_events`, `external_event_overrides` |
| 000083 | Email claims: a sign-up or guest conversion is a row in `email_verification_tokens` carrying its own email and password hash; the account is created (or the guest upgraded) only when that claim's code is proven, so an address belongs to whoever proves it (plans/049) |
| 000084 | `auth_sessions.replaced_by`: the session a refresh rotation replaced this one with, so a retry of the just-rotated token within 60 s gets a sibling session instead of revoking the family (plans/049) |
| 000085 | Ends memberships of deleted accounts and retired guests, promotes the longest-standing member in households left without an admin, and passes former members' chore turns on (plans/049) |
| 000086 | `canonical_items` keyed by `(group_id, id)`: each household keeps its own row per canonical id (catalog ids are shared v5 UUIDs), so deleting one household no longer cascades another's aliases, aisles and pairs (plans/049) |
| 000087 | `recurring_expenses.anchor_day`: the day of the month a monthly rule is due on, so a rule on the 31st falls on a short month's last day and returns to the 31st (plans/049) |
| 000088 | `chore_completions.group_id` (backfilled, written by the completion inserts) and household-by-time indexes on chore completions, list items, expenses and meal plans, plus a chore's latest finished turn, so the Home feed, the weekly summary and GET /chores/current read only the household's newest rows |
| 000089 | Partial index on global canonical items' version, so a grocery delta page reads the household's and the global items from two index scans |
| 000090 | Household time zone: `groups.time_zone` (set on create from the creator's device, editable in household settings) and `users.time_zone` (each app reports its device's IANA zone with its language); SQL `household_time_zone(group_id)` reads the household's, else its members' most common, else UTC. Chore due days and the overdue cut-off, recurring expense days, the weekly summary's days and widget "tonight" count in it |

| 000095 | `stored_file_deletions`: object keys of a deleted household's uploads whose signed URL could still land a file; deleted once the URL has expired |

| 000096 | `household_time_zone(group_id)` rewritten in PL/pgSQL (same answer; the SQL version was re-planned inside every query that called it) |
| 000097 | `splits.group_id` (set from the expense by a trigger; 000104 fills existing rows, 000105 adds `idx_splits_group_user`), so balances sum a household's splits from one index |
| 000100 | `expense_edits`: who changed which expense, which fields and the amount before and after, for the activity feed's `expense_edited` (D-22) |
| 000101 | Drops the list template tables `templates` and `template_items` (D-24) |
| 000102 | Index on `product_events.occurred_at`, so the nightly 13-month retention delete reads only the expired rows |
| 000103 | `device_tokens.relay_key`: an install's own 32-byte key; the server seals notifications sent through the push relay with it |
| 000104 | Fills `splits.group_id` (000097 adds only the column and its trigger) 5,000 rows a transaction, so no long lock on splits |
| 000105 | `idx_splits_group_user`, built concurrently |
| 000106 | `recipe_ingredients.note`, `recipe_ingredients.section` and `recipes.total_time`: what a recipe link import reads survives saving (plans/062) |
| 000107 | `member_away`: a member's time away (household dates, both ends included); chore turns pass over them (plans/064) |
| 000108 | `chores.effort` (1 to 3, empty counts as 2): the split and "whoever has done least" count effort points (plans/064) |
| 000109 | Releases former members' claims on list items and their dinners to cook from today on (leaving does this itself now, `releaseFormerMembersHolds`) |
| 000110 | `activity_notification_batches.recipient_ids`: an expense digest goes to the people in the expense; NULL means the whole household |
| 000111 | `list_notification_follows` (who follows a list: opened or added to it, or their own "Notify me") and `lists.digest_sent_at`: past eight members a list's digest goes once an hour to its followers only (plans/067, D-59) |
| 000112 | `recipe_cooks`: the household's cooked history (plans/064, D-57). One row per cook, keyed by the id the app made; a planned meal is cooked at most once (unique partial index on `meal_plan_id`); indexed by household and recipe, and by household and time |
| 000113 | `meal_plans.kind` (`recipe` default, `leftovers`, `out`) and `meal_plans.note` (up to 200 characters); `recipe_id` nullable (required for `recipe`, optional for `leftovers`, none for `out`) (D-57) |
| 000114 | `recurring_expenses.split_everyone`: a repeating expense split equally between everyone follows the household (whoever lives there when it runs shares it); existing equal rules naming everyone who lived there when they were made are set (D-62) |
| 000115 | `group_memberships.leaves_on` and `leave_reminded_on`: a temporary member's last day and the day their settle-up reminder went out for (D-62) |
| 000116 | `group_memberships.first_joined_at`: a rejoin keeps the first join day; `joined_at` stays the current stay. The feed's `member_joined` says `context: "rejoined"` (D-55) |
| 000117 | Sections of a big household (plans/064): `household_sections`, `household_section_members`, nullable `lists.section_id` (ON DELETE SET NULL) |
| 000118 | `lists.generated_expense_id` (ON DELETE SET NULL) and `lists.generated_items` (a digest of the priced items' ids and prices): "Generate expense" charges the same shopping once |
| 000119 | The feed (plans/069): `expense_deletions` (what a deleted expense was and who deleted it), `chore_turn_changes` (turns skipped, rescheduled, handed on), `list_items.checked_at`/`checked_by`; `expense_edits` no longer cascades from `expenses` |
| 000120 | `idx_list_items_list_checked` (a list's newest ticks), built concurrently |
| 000121 | `list_items.generated_expense_id` (ON DELETE SET NULL, foreign key NOT VALID): the expense "Generate expense" charged each priced item in, so a later generate charges only the items added since; fills it for lists generated since 000118 (items made before that expense) |
| 000122 | `idx_list_items_generated_expense` (the items an expense charged, for the delete's SET NULL), built concurrently |
| 000123 | `group_invites.spoken_code` and `spoken_expires_at` (D-79): an invite's 4-character code to say out loud, 48 hours; a partial unique index keeps it unique among codes that still work (one dead a week is reused, `GroupRepository.CreateInvite`) |

Latest migration: `000123_spoken_invite_codes`. A file runs as one transaction: fill a big table in a separate file as one `DO` statement that commits per batch, and build its index `CONCURRENTLY` in a file of its own (plans/056 rehearsal).

## Key API Endpoints Added

| Method | Route | Added When |
|--------|-------|-----------|
| `GET` | `/expenses/{id}/splits` | Calendar density — list expense splits |
| `GET` | (via calendar) `ListExpensesByDateRange` | Calendar density — one-time expenses in calendar |
| `GET` | (via pinwall) `ListPostsByGroupAndRemindAtRange` | Pinwall reminders in calendar |
| `POST` | `/testing/signups` (Staffroom/reqtrack, not this API) | Public Turnstile-attested mobile-beta signups; see the staffroom repo's `apps/api` |
| `POST`/`DELETE` | `/auth/widget-credential` | Home screen widgets — issue/revoke this install's widget credential (session auth only) |
| `POST` | `/auth/oauth-link/complete` | Guest → Google/Apple upgrade (plans/049): the provider callback only returns a link handoff; the guest's own signed-in app completes the link. The app sends `app_state` with every OAuth start and accepts only a callback carrying it back, so deploy the server before an app release that has this |
| `GET` | `/widget/snapshot` | Home screen widgets — households, open list items, due chores, tonight's meal, balance (plans/047) |
| `PUT` | `/widget/push-token` | Home screen widgets — an iOS widget extension registers its WidgetKit push token (widget credential only) |
| `GET` | `/invites/{code}/preview` | Signed-out invite preview (plans/048 stage 7): `household_name`, `inviter_name` (first name, omitted if unknown or gone), `member_count`, `status`; no ids or emails; public, 20/min per IP |
| `POST` | `/auth/guest` | Guest-first cold start (D-79): works without `invite_code` where `/oauth/providers` says `guest_start`; optional body `{first_name, language, time_zone}` (language else from `Accept-Language`; an unreadable language or zone is dropped). A guest with no name gets a placeholder ("Happy Otter") so the feed, notifications and balances always name them; user JSON says `has_name: false` until the person names themselves (`PATCH /auth/me`). Answer as before (201, session). Budgets: see Self-hosting; 429 past them |
| `POST` | `/groups/{id}/members` | Invite answers `spoken_code` (4 characters of the invite alphabet, no I/O/L/0/1) and `spoken_expires_at` (48 h, or the invite's end) beside `code`; the spoken code works, any case, wherever a code does (`/invites/{code}/preview`, `/groups/invites/{code}`, `/groups/join`, `invite_code`). `/oauth/providers` says `spoken_invites`; an older server sends none |
| `POST` | `/groups/join` | Answers the household plus `open_list_id`, its newest list that is not archived (omitted when none), so the app opens the person into it (D-79) |
| `GET` | `/auth/me` (every user in a session answer) | `has_name`: false while a guest still carries its placeholder name |
| `POST` | `/lists/{id}/items/{item_id}/restore` | List undo: puts a deleted item back with its id, position, checked state and photos; idempotent; publishes `list:item_created` only when a row came back |
| various | `/groups/{id}/sections` | Sections of a big household (plans/064): GET lists them with active `member_ids` and `list_ids`; POST/PATCH/DELETE and `PUT .../{sid}/members` are admin only; `POST`/`DELETE .../{sid}/members/me` let anyone join or leave; `PUT /lists/{id}/section` `{"section_id": id or null}` places a list. SSE `group:sections_changed`. `/oauth/providers` says `sections: true` |
| `GET` | `/activity?include=member_left` | Adds `member_left` events (D-55); without the ask, and on `GET /home`, they are left out |
| `GET` | `/activity`, `/groups/{id}/home` | `include=` `expense_deleted`, `settlements`, `list_item_checked`, `chore_turns`, `pinwall_post_created` add those kinds, `grouped` merges runs into lines with `count` (plans/069); `/activity` pages with `before=` and answers `next_before` while there is more. Additive: an older app asks for none of it. Deploy the server first |
| `GET` | `/expenses`, `/finance/summary` | Send an `ETag` of the answer and answer 304 to a matching `If-None-Match` (plans/064); the app sends one only after a server gave one |
| `GET` | `/events?presence=delta` | The stream sends the whole presence set on connect, then `presence:delta` `{joined, left}`, the whole set again every 12 keep-alives; without the ask, `presence:state` as before |
| `POST` | `/lists/ops` | List sync: up to 100 queued item writes (create, add amount, update, delete, clear, reorder) in one request, each answered on its own and stopping at one to retry; each op passes the idempotency middleware; events carry the `X-Mitlist-Client-Id` of the writer |
| `PATCH` | `/recipes/{id}` | Recipe edit (plans/063): optional `ingredients` and `steps` (the create request's shapes) replace the recipe's own in one transaction; left out they stay. The app's Edit (detail menu → `recipeEdit`, the one-page form with `RecipeCreationScreen(editing:)`) sends only changed fields, offline through `RecipeRepository.updateRecipeOfflineFirst`. An older server (v1.0.5) refuses the fields (400), so the server reports `recipe_content_edit` in `/oauth/providers` and only then does the form offer and send ingredients and steps; without it they show read-only and the rest still saves |
| `PATCH` | `/expenses/{id}` | Takes `fx_rate`, `base_amount`, `split_mode` and `splits` (a changed split replaces the old one). v1.0.5 refuses them (400), so the server reports `expense_split_edit` in `/oauth/providers`; without it the edit sheet (`ExpenseCreationSheet(initialExpense:)`) keeps the currency, rate and split as saved and sends only payer, amount, name, category, date and notes, which that server rescales the split for |
| `POST`/`PATCH` | `/recipes`, `/recipes/{id}` | An ingredient sent without a `name` is read from its `raw_text` by the server with the importer's parser (`ParseIngredient`): the recipe form sends typed and edited lines as written, so there is one ingredient-line parser. `note` and `section` are kept on create and on an edit that replaces the ingredients. An older server stores such a line with an empty name (the app shows the raw line), so deploy the server first |
| `PUT`/`DELETE` | `/shopping/now` | "Sam is shopping now" (D-51): the shopping trip says it opens (`{group_id, list_ids}`), repeats every 5 min and on ticks, and ends it; the SSE hub keeps it in memory only and sends the transient `presence:shopping` (`shoppers: [{user_id, list_ids, stale_in}]`), stale 15 min after the last word, and ended when the person's membership ends (`member:removed`/`member:left`) or the household is deleted (`group:deleted`; the other nodes are told each trip's end over the shopping channel, as that event cannot be stored once the household's row is gone); members and the household's own lists only, no integration credentials; per process like `presence:state` |
| `POST`/`PUT` | `/lists/{id}/notifications/opened`, `/lists/{id}/notifications/follow` | Big households (plans/067, D-59): the app reports a list open (answers `notify`, `big_household`) and sets "Notify me"; past eight members (`models.BigHouseholdMembers`) a list's digest merges per list, once an hour, to followers only, and its reminder goes to followers only. An older server answers 404 and the app shows no switch |
| `POST`/`PATCH`/`GET` | `/meal-plans`, `/meal-plans/{id}` | Leftovers and eating out (D-57): `kind` (`recipe`/`leftovers`/`out`) and `note` on create and update (a PATCH with `kind` replaces kind, `recipe_id` and note together). Lists, `GET /calendar` and `GET /home` return those meals only with `include=entries` (an older app would read them as recipes); the shopping-list generate skips them; the widget snapshot's tonight and the iCal feed name them in the owner's language; the feed shows "Updated the meal plan". `/oauth/providers` says `meal_plan_entries`. An older server refuses the fields (400), so deploy the server before an app release that has them |
| `GET` | `/recipes/{id}/ingredients`, `/shared-recipes/{token}` | Each ingredient whose line writes a range ("2-3 tbsp") answers `quantity_max`, the high end, read from `raw_text` with `ParseIngredient` on every read and not stored (`withRanges`; left out when the amount or unit was changed since). The app (`RecipeIngredient.quantityMax`) shows "4–6 tbsp" on the recipe page and in cook mode (`formatAmount(quantityMax:)`) and puts the top end on a shopping list (`listQuantity`). An older server sends none and the app shows one amount; no deploy order |
| `POST` | `/lists/{id}/generate-expense` | Records the list's priced items that no expense covers yet as one expense (payer the caller, equal split, household currency) with 201, and marks each with it (`list_items.generated_expense_id`): each item is charged once. A later generate charges only the items added or priced since; with none, from another phone or a retry, it holds on the list's row and answers the list's last expense with 200, and the app says it was already recorded and offers to open it. When the new expense is less than the list's total, the app's toast names its amount ("Added €5.00: the rest is already in an expense"). Deleting an expense frees its items; repricing an item already charged does not charge it again (edit the expense) |
| `POST` | `/lists/{id}/items/clear` | Answers `deleted` and `deleted_ids`, the rows it removed, so a device drops checked items it never heard of |
| various | `/calendar/external/*` | Shared calendars (session auth only): `connections` (GET/POST/PATCH/DELETE, `/{id}/sync`, `/{id}/device-sync`), `calendars/{id}/shares` (PUT), `events/mine` (GET), `overrides` (GET/PUT); `GET /calendar?include=external` adds housemates' events |
| `GET` | `/chores/current`, `/chores/{id}/details` | A done turn carries `completed_by` (who did it; a housemate who covered differs from `user_id`). Additive: older apps ignore it, and the app reads a missing one as the assignee. New chores start their rotation with whoever holds the fewest open turns, and "whoever has done it least" counts the doer (plans/064) |
| `GET`/`PUT`/`DELETE` | `/chores/away` | Away mode (plans/064), the member's own only: `PUT {group_id, starts_on, ends_on}` (household dates) passes their open turns due then to housemates; rotations and "whoever has done least" skip them on a turn's due day, reminders and the weekly summary skip them. "Whoever has done least" (`choreschedule.Ledger`) weighs each member's effort points, done and open, against their even share of the work due on the days they were home, so time away leaves no debt. The app hides "I'm away" when `GET` answers 404/405 |
| `PUT`/`DELETE` | `/groups/{id}/members/{user_id}/stay` | Temporary members (D-62): `{"leaves_on": "YYYY-MM-DD"}` (from the household's today, at most a year ahead; not for a sole member), set by the member or an admin; `DELETE` means they stay. `GET /groups/{id}/members` sends `leaves_on`; `/oauth/providers` says `member_stay`. The app hides the option on a server without it |
| `POST`/`PATCH` | `/chores`, `/chores/{id}` | Take an optional `effort` (1 to 3); `GET /chores/load` adds `points`. An older server refuses the field (400), so the app sends the save again without it under a fresh idempotency key: no deploy order |
| `POST` | `/chores/{id}/complete` | Takes an optional `assignment_id` (the widget snapshot's chores carry the turn they show): a completion naming a turn that is no longer pending answers 409 and completes nothing |
| `POST` | `/auth/guest/convert` | Answers with `claim`: the emailed code proves that conversion only, so the app passes it to verify |
| `POST` | `/auth/register`, `/auth/verify-email`, `/oauth/google/callback`, `/oauth/apple/callback` (JSON), `/oauth/handoff/exchange`, `/auth/password-reset/confirm` | Accept `remember_me` (sent by the web app only, as login already did). An older server refuses the unknown field, so deploy the server before the app; the reset confirm alone resends without it when refused (`AuthService.confirmPasswordReset`). A password change keeps the web session's own Remember me |
| `GET` | `/auth/me` (and every user in a session answer) | `has_password`: false for an account a Google/Apple sign-in made; You hides "Change password" for it (absent on an older server: shown) |
| `PUT` | `/pinwall/posts/{id}` | Takes `remind_at`: a time sets or moves the reminder, `null` or `""` clears it, absent leaves it. A new time is sent again even after the old one went out (the job marks only the time it sent; the inbox item is keyed by note and time); the same time keeps its delivery. An older server refuses the field, so the editor offers it only where `/oauth/providers` says `pinwall_reminder_edit` |
| `PATCH` | `/expenses/{id}` | Takes optional `split_mode` and `splits` (same shapes as create): the edit replaces who shares the expense and how (an empty list answers 400), recorded in the feed as a `split` change. An older server refuses the fields, so deploy the server before an app release that edits splits |
| `POST` | `/auth/device-tokens` | Takes an optional `relay_key` (32 bytes, base64) for the push relay; registering without it clears it. An older server refuses the field, so the app must retry without it |
| `POST`/`DELETE`/`GET` | `/recipes/{id}/cooks`, `/recipes/{id}/cooks/{cook_id}`, `/recipes/cooks?group_id=&since=` | Cooked history (plans/064): a member records a cook of a recipe they can read (`id` from the app, so a replay is the same cook: 201 new, 200 again, 409 if the id or the planned meal already holds a different cook; a meal of another household is left unlinked), takes it back (204), and lists the household's cooks of recipes they can read (default one year back, at most 2000). Recipe reads add `cook_count` and `last_cooked_at` for the asked household (`GET /recipes?group_id=`) or the recipe's own. A cook outlives the member who left (`user_id` null when the account is gone). The app records a cook when cook mode finishes (with servings and the planned meal) and from the meal plan's "Cooked" on a meal from today back, as `recordRecipeCook`/`deleteRecipeCook` outbox ops; the meal suggestions read cooks first and plans only before the first cook. Deploy the server first: an older server answers 404/405, and the app then keeps cooks on the device (prefs `recipe_cooks_kept:<groupId>`), stops asking for the session and sends them once a server lists cooks |
| `POST` | `/recipes/clip` | Recipe import (plans/062): `{"url"}` or `{"text"}` (a pasted caption, read in five languages). Answers each ingredient's amount, range (`quantity_max`), unit and `unit_code` (`contracts/recipes/units.json`, shared with the app), name, `note`, `section`; `servings_count`, `total_time_minutes`. TikTok/YouTube links go through their public endpoints (`YOUTUBE_API_KEY` optional); a video without recipe text answers 422 `video_without_recipe` with title, picture and link. Repeat imports of a link are answered from a 6 h in-memory cache. Scored against a 183-page, five-language corpus (`TestRecipeCorpus`, floors only go up) |
| `POST` | `/events` | First-party product events (plans/048 stage 8): public, optional session; app client `lib/services/product_events.dart` sends only when built with `--dart-define=MITLIST_PRODUCT_EVENTS=true` and after the signed-in person turns "Share how you use mitlist" on under You > Data (D-25: per person, pref `product_events_consent:<userId>`, default off; signed out or off, events are dropped, so steps before sign-up are never reported) |
