# 056: Release prep

## Branch `feat/056-server` (server)

### 1. Grocery brain hit rate

Measured through the production path (`EnsembleResolver`, the real reference DB and the real embedder). Each cell is correct / confident-wrong / unlinked.

| Set | Before | After |
|---|---|---|
| gold (212) | 206 / 0 / 6 | 207 / 0 / 5 |
| intl, new (194: de, nl, fr, es) | 101 / 14 / 79 | 186 / 0 / 8 |
| intl tune half | 49 / 9 / 39 | 92 / 0 / 5 |
| intl holdout half | 52 / 5 / 40 | 94 / 0 / 3 |
| 65-row scan eval | 43 / 3 / 19 | 41 / 2 / 22 |

- The holdout before any catalog data was added (cross-language name similarity and the short-word guard only) went 52 / 5 to 73 / 2. The Dutch aliases were written by the same hand as the holdout, so their share of the holdout gain is coverage, not generalisation.
- Changes: name similarity reads every catalog language (`resolution_features.dart`); a query under four letters links only on an exact name or a household alias (`EnsembleResolver`); an item's French or Spanish name is that item's word in the catalog build; Dutch is a catalog language (`aliases_nl`, about 130 staples) plus everyday shorthand in de/fr/es (zewa, schoki, h-milch, o-saft, pq, sopalin, carne picada…); ASSET_VERSION 10, REF_VERSION 6.
- Bug: a typed word with a hyphen or colon ("h-milch", "saft:") threw an FTS5 syntax error and suggestions went blank. Fixed in `searchAliasWordPrefix`, with a test.
- Floors raised and the intl set gated: gold link 0.96 / top suggestion 0.97, intl 0.93 / 0.93 (`resolution_gold_test.dart`). Top suggestion now: gold 99 %, intl 96 %.
- The scan eval trade: "rce" and "Ri" went unlinked; "Mil" and "prn" are no longer linked wrongly.
- Tried and dropped: folding diacritics in name similarity (no gain).
- Still unlinked: hagelslag, lechuga, kip, sla, pdt (short words), typos such as vollmilh and melck.

### 2. Self-hosting

**a. Closed sign-up.** `SIGNUP_MODE` = `open` (default, unchanged) / `invite` / `closed` (`services/signup_policy.go`). In both closed modes the first account always gets in. It gates every way an account is created: password sign-up (`invite_code` in the body), a first Google or Apple sign-in (`invite_code` on the OAuth start, kept in a cookie through the round-trip) and a new guest (`POST /auth/guest?invite_code=`). Sign-in, guest upgrade and password reset are untouched. `/oauth/providers` reports `signup`. The setup script asks (default 1 = open); the guide has "Who can sign up". Tests: `signup_policy_test.go` (8 cases), `signup_mode_test.go` (invite and closed end to end on the DB). App work left: send `invite_code` from a pending invite on register, OAuth start and guest, and read `signup` to explain a closed server.

**b. Prebuilt images.** `.forgejo/workflows/release-images.yml`: on a `vX.Y.Z` tag (or by hand), builds the API and web images for linux/amd64 and linux/arm64 with buildx and pushes `<image>-backend|-frontend:X.Y.Z` and `:X.Y` to the registry in the `SELFHOST_IMAGE` repository variable with the `SELFHOST_REGISTRY_USER/TOKEN` secrets. Unset, it logs and does nothing. No account is named and it has not been run. Both Dockerfiles now run their heavy stage on the build platform (Go cross-compiles; the Flutter web output is the same on every arch), so only the final stages run under QEMU; a plain `docker build` is unchanged. Not built here (no docker outside mb-run). The setup script takes `MITLIST_IMAGE` + `MITLIST_TAG`; the guide has "Use prebuilt images".

**c. Push relay (built on `feat/057-push-relay`; the app's decryption is not).**

Problem: the store apps register FCM/APNs tokens of the project's Firebase project and bundle id. A self-host has no credentials for them, so a phone connected to a self-host gets no push (web push works, VAPID keys are per server).

Design: a small relay the project runs (`push.mitlist.me`), which holds the FCM and APNs credentials and forwards pushes that self-hosts send it.

1. Registration: the operator sets `PUSH_RELAY_URL` (off by default). On start the server registers an instance key pair with the relay and gets an instance id; requests are signed with it.
2. Device keys: the app generates a random 256-bit key per install and sends it with its push token to its own server only (as today's `device_tokens`, plus the key). The relay never receives it.
3. Send: the server encrypts the notification (title, body, route, widget refresh flag) with AES-GCM under the device key and posts `{token, platform, ciphertext}` to the relay. The relay sends an alert push with a neutral placeholder ("New activity in mitlist") and the ciphertext; the app decrypts it (an iOS Notification Service Extension, the Android FCM handler) and shows the real text. If decryption fails the placeholder stays.
4. Abuse: per-instance and per-token rate limits; a token only works for the official app anyway; the relay can revoke an instance id.

Privacy model: the relay sees the instance id, the device push token, the time and the ciphertext size; never the text, the account, the household or the server's address beyond the request source. It stores instance ids, public keys and daily counts; no tokens or payloads are logged or kept. Apple and Google see what they see for any push (token, timing, size). The operator opts in, and the self-host privacy note says so.

Size: a new deployable (relay), server changes (key storage, encryption, a relay sender next to FCM/APNs), app changes (key generation and registration, decryption in a new iOS extension and the Android handler).

Built (the user asked for it after D-27; it lands when ready):

- Relay: `backend/cmd/push-relay` + `internal/pushrelay` (server, store, limits, messages). `POST /v1/instances` registers an Ed25519 public key; `POST /v1/push` takes one signed push (`alert`, `refresh` or `widgetkit`). Tests: `server_test.go`.
- Server: `PUSH_RELAY_URL` (off when empty) routes notifications, widget refreshes and WidgetKit pushes through `pushrelay.Client`, a `push.MobileSender` like direct FCM. `POST /auth/device-tokens` takes `relay_key`; migration 000103 stores it. Tests: `client_test.go` (against a live relay), `push_relay_test.go` and `device_token_relay_key_test.go` (on the DB), `mobile_test.go`.
- App: nothing needed for delivery. A store build pointed at a self-host already registers its FCM token (`FcmService` → `/auth/device-tokens` on the chosen server) and its WidgetKit token (`PUT /widget/push-token`). Device contract: `contracts/push-relay.md`.

Where this deviates from the design, and why:

- Instance key: derived from `SECRET_KEY` (HKDF), not generated and stored. Nothing to keep on the server, registration is idempotent (the id is a hash of the key), and the server registers again by itself when the relay has lost its store. Rotating `SECRET_KEY` makes a new instance.
- Language: the relay also receives the owner's app language (`en de es fr nl`, else nothing), so its placeholder is not English for everyone. The relay holds the placeholder text, so an instance cannot put its own words on the official app's notifications.
- Collapse keys reach the relay as an HMAC under a key from `SECRET_KEY`, so no entity ids. The widget refresh drops `group_id` (the app never read it).
- Counts: rate limits are in memory (token buckets per instance, per device token and per address for registration); no daily counts are stored. A restart resets the buckets.
- Not built: the app side of the encryption (key generation, sending `relay_key`, opening `c` in an iOS notification service extension and in the Android handler). It needs a new Xcode target and native Android work that cannot be built or tested on ada. Until then every relayed notification shows the placeholder and opens the app; widgets refresh normally.

Deploy note (nothing deployed; not run on ada or prod):

1. Build: `cd backend && CGO_ENABLED=0 go build -trimpath -o push-relay ./cmd/push-relay`. One static binary, no database.
2. Environment: `RELAY_DATA_DIR` (a persistent volume, holds `instances.json`; back it up, though losing it only makes instances register again), `FIREBASE_PROJECT_ID` + `FIREBASE_SERVICE_ACCOUNT_JSON` of the official project, and for WidgetKit `APNS_KEY_P8`, `APNS_KEY_ID`, `APNS_TEAM_ID` (`APNS_BUNDLE_ID` defaults to `me.mitlist`). Optional: `RELAY_ADDR` (`:8090`), `RELAY_TRUST_PROXY=true` behind a proxy that sets `X-Real-IP`, the `RELAY_*_PER_MINUTE`/`_BURST`/`RELAY_REGISTER_PER_HOUR`/`RELAY_MAX_INSTANCES` limits, `RELAY_REVOKED_INSTANCES` (comma-separated ids; restart to apply).
3. Expose it as `https://push.mitlist.me` behind TLS (the server refuses a non-https `PUSH_RELAY_URL` except on loopback). Health: `GET /healthz` answers 204. Logs are JSON on stdout: registrations (instance id), provider failures (instance id, kind, error without URL); never tokens or ciphertexts. Do not add an access log that records request bodies.
4. Smoke test from any self-host: set `PUSH_RELAY_URL`, restart, look for `mobile push goes through the push relay` with the instance id, then trigger a notification to a phone with a store build.
5. The guide (docs/SELF_HOSTING.md, Phone notifications) already names `https://push.mitlist.me`: deploy before a release points self-hosters at it.

### 3. Server error reporting

Reporting already existed (`SENTRY_DSN`, off when empty); this closes what it leaked and missed.

- Leak: sentry-go buffers up to 10 KB of every request body and attaches it to a panic report, a sign-in password included. Reports now drop bodies, query strings, cookies and env, keep only an allowlist of headers (accept, content type and length, host, X-Mitlist-Client, X-Request-ID) and only the user id, and mask email addresses anywhere in the text and invite codes or share tokens in paths (`observability.scrubEvent`).
- Missed: a handled 5xx was captured on the global hub, with no request. `api.WriteError` now reports through the request's hub (carried on the response writer, through the idempotency buffer too), tagged `request_id` (`middleware.ErrorReportingScope`).
- Bug: a request id the server made never reached the logs (the request logger read the header before `RequestID` ran; the request line read an unset header). `RequestID` now runs first and sets the header.
- `GLITCHTIP_DSN` is read when `SENTRY_DSN` is empty, the same name the app builds use (`docs/build-configuration.md` on the app branch).
- Tests: `observability_test.go` (body, query, cookies, headers, user, emails, tokens), `error_reporting_test.go` (5xx tagged with the request id, through the idempotency buffer, off without a client, the log line carries the id).

### Coordinator items

- **A. Only an admin removes another member (D-21).** `GroupService.RemoveMember` requires the admin role; leaving stays open. The handler test failed before (a plain member removed the admin, 204) and passes after (403, roster unchanged).
- **B. Expense edits in the feed (D-22).** Migration 000100 `expense_edits`; `UpdateExpense`/`UpdateExpenseWithSplits` write a row in the same transaction when a field changed; `GET /activity` returns `expense_edited` with a `change` object (`changed`, `amount_before`, `amount_after`, `currency`, `currency_before`). Who may edit is unchanged. The app's feed has no case for the kind yet (it shows the raw type).
- **C. Password rule (D-23).** At least 10 characters, counted as characters (still at most 72 bytes for bcrypt), no composition rules, on sign-up, change, reset and guest upgrade. Sign-in never checked it, so older 8-character passwords keep working (handler test).
- **D. List templates removed (D-24).** Routes, handlers, service and repository methods, models, mocks and tests; the app's unused service, provider and models. Nothing else read them. Migration 000101 drops `templates` and `template_items`. Chore templates stay.
- **E. Privacy policy (D-25).** privacy, datenschutz and PRIVACY.md describe the opt-in usage statistics (the switch, what an event holds, no IP, user agent or free text, consent, deletion with the account) and the server's error reports.

### Needs your call

1. **Push relay.** Built (server and relay, `feat/057-push-relay`); the app's decryption is open: until then relayed notifications show the placeholder. Recommendation: deploy the relay, ship as is, and build the decrypting app (iOS notification service extension, Android data handler) as its own item.
2. **Where self-host images are published.** The workflow needs a registry and an account (`SELFHOST_IMAGE`). Recommendation: the project's Forgejo registry under a public package, mirrored to GHCR if pulls from git.tropicalthink.com are slow.
3. **How long usage statistics are kept.** Today until the account is deleted. Recommendation: delete events older than 13 months with a nightly job, and say so in the policy.
4. **The first account on an invite or closed server** is whoever signs up first: two people signing up in the same second could both get in. Recommendation: accept it (the operator signs up right after setup).

## Branch `feat/056-app` (app)

### 1. Error reporting

Crash and error reports are real and off by default. `ErrorReporter.start` wraps `runApp`; with no `GLITCHTIP_DSN` it only runs the app (Sentry never starts). With a DSN: Flutter, zone/platform and native errors, release (`<package>@<version>+<build>`) and environment tags; no user, request, device name, screenshots, sessions or tracing; emails, tokens, query strings and Drift SQL parameters scrubbed from messages; breadcrumbs are route templates only. Removed the unused `widgets/error_boundary.dart` (it replaced Sentry's handlers if mounted). Test: `test/services/error_reporter_test.dart`. Flags: `docs/build-configuration.md`.

### 2. Taps that waited on the network

Harness: `test/perf/saved_copy_first_test.dart` (the app's real Dio stack and response cache, server 1 s away, fake time) plus timing tests in the screens' own tests. Before = the same tests run against d7e069c8's `lib/`.

| Tap | Before | After |
|---|---|---|
| Cookbooks list (saved copy first) | 1008 ms | 16 ms (fresh 1008) |
| Cookbook detail | 1008 ms | 16 ms |
| Add recipes to a cookbook (kitchen from Drift) | 1008 ms | 16 ms |
| Cookbook create/rename/delete/remove recipe | held until a network reload | shows from the queued op at once, reload behind |
| Notification preferences | 1008 ms | 16 ms |
| Household settings open (saved household, members) | 1008 ms | 16 ms |
| Household rename confirmed (server decides: admin only, currency lock) | 2000 ms | 1008 ms (group list refreshes behind) |
| Needs you: confirm a payment (server decides) | 3008 ms, 3 round trips | 1008 ms, 1; the server's answer replaces the cached settlement; balances refresh behind. Money tab's confirm/decline does the same |
| Shared calendar share choice | 1008 ms | 16 ms; a refusal puts the old choice back with an error |
| Remove a photo from an item | 3004 ms, 3 requests | 0 ms, 2 requests (no refetch); a refusal puts it back |
| Add a photo to an item | already shown at once from the device | uploaded bytes kept in the image cache, so the server copy is not downloaded again |
| Meal plan "Generate shopping list" | icon greyed, no progress | spinner on the button while the server builds the list. Left server-first: its grocery matching decides the list's contents |

### D. Only admins remove a member (D-21)

The household settings sheet offers "Remove" on a member's row only to an admin; Leave stays for everyone. The server enforces it (other branch). Test: `group_settings_sheet_test.dart`.

### E. Password rule (D-23)

At least 10 characters, nothing else (`PasswordPolicy`, counted in code points like Go's runes). Sign-up, reset, the login sheet's reset and the You password change all state and check it; the checklist is one line; the same wording in en, de, fr, es, nl. The server enforces it (other branch).

### C. Product events opt-in (D-25)

`ProductEvents` sends only for a signed-in person who turned "Share how you use mitlist" on (You > Data, one sentence of what is sent, pref `product_events_consent:<userId>`, default off); the `MITLIST_PRODUCT_EVENTS` build flag stays the outer gate and hides the switch when off. Events while off or signed out are dropped, not queued, so the welcome/tour/sign-up steps (before anyone can opt in) are no longer reported. Tests: `test/services/product_events_test.dart`.

### B. seed.json out of the phone builds

`pubspec.yaml` lists `assets/grocery/` per file with `platforms:` (Flutter 3.44 supports it; CI pins 3.44.0): `seed.json` web only, `grocery_ref.sqlite.gz` native only. Measured with `flutter build bundle --target-platform linux-x64` (the ada image has no Android SDK, so no APK/IPA): native asset bundle 168,417,341 -> 163,737,302 bytes (-4.68 MB raw; about -0.83 MB compressed inside an APK/IPA, gzip -9 of seed.json). `flutter build web`: seed.json still there, grocery_ref.sqlite.gz (11.3 MB) no longer in the web assets (24.2 MB). Tests still load seed.json (flutter test bundles every asset). Guard: `test/assets_manifest_test.dart`.

### 3a. AppToast migration

Already complete at the branch base: no raw SnackBar left outside `AppToast`. The one screen still reaching for the messenger (meal plan "Track costs") did so because a toast action left the toast up; every toast action now closes its toast. Test: `app_toast_test.dart`.

### 3b. Calm empty and error states (D-20)

`AppEmptyState` is now a title, one sentence and one `action`: no outlined box, no error fill, no icon or Lottie illustration. A quiet ghost `secondaryAction` only where two ways in are equally real (create or join a household; write or import a recipe), and a `footer` for the starter chips on empty Lists and Chores. 59 call sites moved over; the feature board's second button went (Add stays in its app bar). The three hand-built states (recipes and households load errors, list search with no match) now use `LoadErrorState` / `AppEmptyState`. Removed the now-unused `BobbingIcon`, the unused `utils/error_boundary.dart` and 9 unused Lottie files (Checkmark stays for joining a household). Test: `test/widgets/empty_state_test.dart`.

### 3c. Fairness strip and "Add a note"

The chores "How it splits" strip (the one that read as a progress bar, full when one person did everything; it is on Chores, not the expense sheet) is now a line of words: "Aylin 6 · You 3 · Theo 2" (`utils/chore_share_line.dart`, tested). The board's "Add a note" pill no longer floats over the notes in the bottom corner: it sits with Close in the top controls, as a plus on a phone (named for screen readers and on long press). Test: `pinwall_board_sync_test.dart`.

### A. "You owe" on each Money row

`GET /expenses` now carries each expense's splits (one extra query per page, `ListSplitsByExpenseIDs`); the app caches them in Drift `expenses_table.splits_json` (schema v20, migration tested) and each row says "You owe €12" or "You lent €30" under the amount (money in `MitlistTypography.money`, owe in the accent text tone, lent in green), from `Expense.netFor`: the balance's own math. Nothing when the reader is not involved, comes out even, or the splits are not known yet (an older server; an amount edit until the next list read). Five languages. Tests: `finance_models_test.dart`, `expense_row_share_test.dart`, `expense_splits_migration_v20_test.dart`, Go `TestFinance_ListExpenses`. Deploy order: the app reads a missing field as unknown, so either order is safe.
### Server follow-ups (from `feat/056-server`)

- **Expense edits in the Home feed (D-22).** `expense_edited` reads "Changed Groceries from €30.00 to €42.00 · today" when the amount changed (both currencies when the edit changed currency), else "Edited Groceries · today"; five languages. Test: `test/utils/activity_line_test.dart`.
- **Sign-up modes.** The app sends the pending invite (`?invite=` on the route) as `invite_code` on sign-up, on the OAuth start and on guest creation, and reads `signup` from `/oauth/providers`: on a closed server, or an invite-only one reached without an invite, the sign-up screen says so in place of the form (with Sign in), and Continue as guest is hidden. The server's refusals, as a 403 or as the OAuth callback's `error`, are shown in the app's language. Tests: `signup_mode_test.dart`, `signup_password_test.dart` (closed, invite-only, invite sent).
- **Templates** stay removed (D-24): nothing of them on this branch.

### 3d. Pinwall board decomposed

`pinwall_board_screen.dart` (2,072 lines) is now the screen (camera, animations, layout of the board and the phone column; 770 lines) plus `PinwallBoardController` (a ChangeNotifier: notes and their places, live sync, drag and drop, saving a move and putting it back when the save fails), `BoardLayout` (geometry) and four widget files: canvas (cork, wall, drag handle, pin-in, empty hint), presence, summary (stats card, tonight ticket) and controls (chip, Add a note, Close). Pure refactor, with one exception the structure test caught once the haptic and the toast sat together: a move that could not be saved buzzed twice (`Haptics.failure` and the error toast's own), now once; the 9 board tests pass unchanged, and `pinwall_board_controller_test.dart` (5) covers the controller on its own. Money needed nothing: it was already a controller (`expenses_controller.dart`) plus widgets.
