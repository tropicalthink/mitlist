# 060: Real bugs (signals from production, fixed below the UI)

Goal: mitlist bug-free, starting from what real people hit. Branch `fix/060-real-bugs` from 872fbb48.
Every fix landed after a test that failed on ada (`mb-run`), then passes. Commits name the repro.

## Signals read

- Production API logs (Staffroom `logs`, fuwuqier and anansi, stack mitlist; newest lines only, the tool
  returns ~3.8 KB): API down on fuwuqier 00:24-01:27 (PL/pgSQL migration, fixed by 85e2f55b), a
  `PATCH /groups/{id}` 400, refresh 401s, every request logged as `user_id: anonymous`.
- GlitchTip: credentials are in the vault, which MCP never returns; not readable from here.
- Staffroom feature requests (5, none a bug) and notes; Heed threads (T-9 landed).

## Found and fixed

| # | Bug | Harm | Fix |
|---|-----|------|-----|
| 1 | Household time zone picked offline said "Saved" and was never sent; a queued rename cleared it | lost setting | f4fefa98 |
| 2 | Request log said `user_id: anonymous` for every signed-in request | ops blind | ba2ef92a |
| 3 | A device zone Go cannot read refused household creation and the language update | onboarding blocked | 191ef812 |
| 4 | Tick/edit/delete of an item a housemate removed: "Failed to save" forever | stuck sync | b8eb0c24 |
| 5 | Same for chores (edit, complete, skip, reschedule, undo, subtasks) | stuck sync | 5bb92561 |
| 6 | Same for expense edits, recurring rule edits, answers to a cancelled payment | stuck sync | 3983e577 |
| 7 | Same for meal edits (removed meal kept showing), list rename/reminder/archive/restore, cookbook rename/filing, household edits | stuck sync, wrong display | 05d85aa4 |
| 8 | A proxy/portal HTML 400/401/403 answering the token refresh signed the person out | sign-out, data wiped | 5c3ee5bd |
| 9 | Push relay retry after a lost answer delivered the notification twice | duplicate alert | ef3f5a46 |
| 10 | Two simultaneous edits of one expense: both 200, one silently undone | wrong money | 59a3772d |
| 11 | Tick/edit/delete of a widget-added item before the widget add synced: lost (a delete came back) | lost change | b78b0970 |
| 12 | Server 500 (retried, holding the queue) for: a shop/product created twice, a taken meal slot, a deleted recipe, removing a cookbook recipe twice, splits of a deleted expense, a device token deleted twice, negative offsets; product unit and store were never saved | stuck sync, lost data | d087a4cd, 8c18f212, bca35a99 |
| 13 | After a Postgres blip a node stopped relaying the other node's live updates until restart | no live sync for half the writes | 0cca90b9 |
| 14 | Chore days shown a day early east of UTC (all of Europe): "Overdue" on the due day | wrong display | 525bcb48 |
| 15 | Recurring expense "next" a day early east of UTC | wrong display | 26e4e176 |
| 16 | Discarding a failed expense/note/chore change kept the abandoned change on screen | wrong money shown | 92ad0585 |
| 17 | A Home visit trimmed the offline Money history to the newest 50 | lost offline data | 6a9031ab |
| 18 | Chores done/skipped/rescheduled offline stayed on their old day in the calendar | wrong display | a6c7827b |
| 19 | Weekly summary could go out twice with two nodes | duplicate alert | 417453fc |
| 20 | Both nodes fetched every private calendar feed at :00/:30; the second write failed | provider 429s, errors | 86b30e99 |
| 21 | Late in the week the calendar opened on Sunday with today below the fold (looked empty, offline too) | wrong display | 1a75343d |
| 22 | Removed from a household while away: the app asked the server for its live stream every minute, refused each time | battery | add3962d |
| 23 | "Generate expense" said done but the server only drafted it (in USD): the shopping was never charged | wrong money | 2af7b9b6 |
| 24 | A tick/edit of an item whose add failed went out under its temporary id and took the item off the list (regression of 4) | lost item | 808f15d5 |
| 25 | An older expense a housemate deleted or changed while Money was closed stayed, with a stale "You owe" (regression of 17) | wrong money shown | caaa4b43 |
| 26 | The week view jumped back to today when who's around opened or a banner came and went (regression of 21) | wrong display | 7b77ced6 |
| 27 | A node dying mid weekly summary left the remaining households without it (regression of 19) | missed alert | 737efc74 |
| 28 | Pinwall reminders on the push-only path went to former members too | wrong person | d36fbfdf |
| 29 | `TestMealPlanHandler_DeleteMealPlan_NotFound` passed without reaching the handler | blind test | 8a0da70f |
| 30 | Housemates whose streams landed on different API nodes never saw each other "here" on the pinwall board | wrong display | 262a114a |
| 31 | One failed add (and every reorder naming it) filled the drain window: no other list change was sent, and the app drained every 2 min (regression of 24) | stuck sync, battery | 32104771 |
| 32 | A widget-added item did not answer to its old id once synced: undo or an open edit on it failed | lost change | 32104771 |
| 33 | A database blip during a stream reconnect answered 403, and the app stopped asking (regression of 22) | no live sync | 296e66d4 |
| 34 | "Generate expense" pressed twice on the open summary recorded the shopping twice (regression of 23) | wrong money | afa546ae |
| 35 | "Log when done" chores said Overdue for their whole due day (server), flipping the app's "Due today" | wrong display | cb092322 |
| 36 | Chore reminders and the weekly summary went out at 09:00 UTC for every household (01:00 in Los Angeles) | alert at night | 6ca98abc |
| 37 | On the web a mouse wheel did not stop the week following today (cosmetic, regression of 26) | wrong display | 7a68b2f2 |
| 38 | Retrying only a failed add left its parked changes failed; discarding it left them as cards for an item never made (regression of 31) | stuck sync | 6a85e128 |
| 39 | Week, Month, Week reopened the week at Sunday with today below the fold (regression of 21) | wrong display | b6ee39a6 |
| 40 | Generate expense during a running drain missed the list's newest price edits | wrong money | fce544a4 |
| 41 | A rescheduled, handed-on or undone chore turn was never reminded again | missed reminder | cc82a863 |
| 42 | "Log when done" turns were reminded "due soon" the day before and never on their day | wrong reminder | d0f9f263 |
| 43 | A LISTEN connection that ended on a query error went back to the pool still listening | memory | 7bb38f13 |
| 44 | Cost summary read 0 (Generate refused) when every priced item's adder had deleted their account | wrong money | 0bbc2194 |
| 45 | `TestGroupLifecycle_RemovedMembersChoreTurnPassesOn` passed only during the 09:00 UTC hour after 6ca98abc | flaky test | 692f85e2 |
| 46 | Both weekly digest handler tests failed except on Monday 09:xx UTC after 6ca98abc | flaky test | 87265b7d |
| 47 | A chore reminder test would have failed from 2027-01-11 12:00 UTC (real-clock due date) | flaky test | dbe728e8 |
| 48 | Undoing a completion re-sent "Chore due today" for a turn possibly days late (regression of 41) | wrong reminder | 121416e6 |
| 49 | Discarding a failed "2 milk" add (addItemAmount) left the item and its parked change (gap in 38) | stuck sync | bbbfe250 |
| 50 | Late in the week, the next week opened at this week's offset, Monday to Wednesday out of sight (regression of 21) | wrong display | 4737b1f4 |
| 51 | Generate expense charged without a home screen widget's unsent add or a failed change the summary showed | wrong money | 9b7f279e |
| 52 | Generate refused for a whole visit after a widget add (the held coordinator never sent it), and for good after a failed list reminder, as "Check your connection" (regression of 51) | stuck action | 23d8ad9d |
| 53 | In a week starting on a Sunday clock change (Sunday-first locales), the week view lost or doubled days | wrong display | 234b85c4 |
| 54 | A chore turn handed on or moved, or a list reminder set again, while its reminder was going out was never reminded at its new holder/time | missed reminder | 03d77917 |
| 55 | A turn first reminded after its day said "Chore due today" | wrong wording | 03d77917, dcc1ed3c |
| 56 | A reminder sent again under the same key only rewrote an already-read inbox row in its old place | inbox | f1814af0 (narrowed to sends over an hour apart in a later commit) |
| 57 | One member's phone that refuses pushes made a list/pinwall reminder go off for the whole household every 5 minutes forever (chores: every morning) | notification spam | 6fa1b9f6 |
| 58 | f1814af0 brought back a read inbox entry on a reminder retried minutes later | inbox | e7a81cb8 |
| 59 | With two API nodes, "Recurring expense paused" was pushed and emailed twice | duplicate notice | 40feb46f |
| 60 | On clock-change weekends, "due soon" was a 24-hour window: a turn got its reminder on the wrong day | wrong reminder | 4652916d |
| 61 | For a week after each spring clock change, day counts were a day short: Home's "Needs you", the feed, pinwall dates, notification sections, recurring "Today", Money's "Yesterday", optimistic due buckets | wrong display | 297f5a92 |
| 62 | The chores ledger said "yesterday" for anything 24-48 hours old, every morning | wrong wording | 297f5a92 |
| 63 | A flush during a running drain returned at once, so Generate could miss a widget's add and say "Check your connection" | stuck action | 349d87be |
| 64 | Spanish overdue copy agreed with "tarea", not with the chore's name | wording | 60b1892c, f52b625e |
| 65 | During a push outage, a housemate with no device made the reminder count as delivered (regression of 57) | missed reminder | 0a02de35 |
| 66 | A list/pinwall batch outlasting its 5-minute lease was sent by both servers | duplicate push | f3fd9169 |
| 67 | A timed turn first reminded after its time said "due today" while the app showed overdue | wording | abde47e3 |
| 68 | The second API node reported every rule the first had processed as an error (Sentry noise) | error reports | b3555710 |
| 69 | Two flushes waiting on one drain: the second returned before its ops were sent (gap in 63) | stuck action | 71c05be3 |
| 70 | "Synced yesterday" for a sync two calendar days old; ledger date on a 25-hour day | wording | b08f47b3 |
| 72 | An expired browser subscription counted as a device reached, so an outage looked delivered (gap in 65) | missed reminder | c1854c62 |
| 73 | A list reminder reset to now during the old one's send was marked sent by the old send | missed reminder | 53b5e82e |
| 74 | Notification ages said "1d" under "Earlier"; tour/premium tags drew 2px hairlines | wording, design rule | ae873801 |
| 75 | foreign_answer_test 'counts as not reaching the server' flaked (random recovery probe) | flaky test | cc7944fc |
| 76 | Restoring an archived list sent its long-past reminder to the whole household | wrong push to everyone | bb280dfe |
| 77 | Email subjects "Weekly Summary", "New Recurring Expense"; "had 1 activities" | wording | 38cd6321 |
| 78 | Recipes from a page with no title saved as "Untitled Recipe" | wording | 42987475 + app fallback |
| 79 | CI ran handler and sse DB tests side by side; clearTables could break or skip the sse tests | flaky CI | b235a3d5 |
| 80 | The chore done toast said a plain week (day, month) out, ignoring interval and weekdays | wrong date shown | 299cd242 |
| 81 | Needs you kept a chore you had just skipped, with a Done that would complete the next person's turn | wrong turn done | e25770f7 |
| 82 | Photo timing tests held "at once" to 100 ms under real timers | flaky test | 0405794d |
| 83 | A late Done or Skip (queued offline or in the sync session) completed or skipped the next person's turn | wrong turn done | ee2e0ec8 (server skip check), d7843917 (app sends the turn) |
| 84 | Done recently lost "back <date>" and the next person right after Done; a skipped chore vanished from the tab until sync | wrong display | 6824be73 |
| 85 | Calendar: a repeating chore done offline vanished with no next turn | missing turn | db9a0fb4 |
| 86 | Recurring charges announced as "New recurring expense" every month | wording | b832be2a |
| 87 | French emails said "vous"; the app says "tu" | wording | 39ebd80f |
| 88 | Two households' weekly digests were identical emails | confusion | 962595ca |
| 89 | A paused chore's turn was still reminded | wrong reminder | 96cb0333 |
| 90 | Generated shopping list named "Shopping 2026-10-12" in English | wording | 5734dcc7 |
| 91 | A completion sent late was dated, and its next turn counted, from when it arrived | wrong next date | 5832c23d |
| 92 | (this branch, never shipped) completed_at/skip turn as body fields: an older server's 400 was stored under the idempotency key and the fallback's 409 dropped every Done and Skip | lost taps on older servers | f541b323 |
| 93 | Home screen widget completions were dated, and counted, from when they reached the server | wrong next date | f541b323 |
| 94 | An unassigned chore done offline was dated when it arrived | wrong date | f541b323 |
| 95 | A turn done early (bins the night before a Monday turn) came back on its own day | duplicate turn | f541b323 (server), b62e2eb3 (app) |
| 96 | A skipped turn's sheet named the skipped person; Done after a skip credited the wrong person; calendar ghost turn for unassigned chores | wrong display | b62e2eb3 |
| 97 | A member's private recipe counted in every household's weekly digest and summary | wrong count, push | 46a71df9 |
| 98 | A paused chore stayed on the calendar and the widget (with a working Done) | wrong display | 6db55525 |
| 99 | Done still sent its turn as a body field: every released server (v1.0.5) refused it, so Done failed on them (app and widgets) | lost taps on older servers | 361c38dd, c4b44e25, 96b3751e |
| 100 | Undo after a Done a housemate beat (or of an unassigned chore done offline) took back the housemate's Done | lost a housemate's work | 361c38dd, c4b44e25 |
| 101 | A skip made early (the night before a Monday turn) gave the next person that same Monday; a skip sent late counted from when it arrived | duplicate turn | 361c38dd, c4b44e25 |
| 102 | Done on a turn skipped here: toast, ledger and calendar disagreed with the server on the next day | wrong display | c4b44e25 |
| 103 | A chore made for anyone and then given turns never had a turn: every Done answered 404 and the app dropped it silently | lost taps | b6547461 |
| 104 | Taken off turns, a chore stayed the old holder's turn | wrong display | b6547461 |
| 105 | Undo after a Done sent late took back the wrong turn (or was refused) | wrong turn undone | b6547461 |
| 106 | A monthly chore on the 29th-31st skipped the next month (Oct 31 -> Dec 1) and stayed on the 1st; yearly from Feb 29 | missed month | 96b5b2c4 |
| 107 | Done after a skip with no known next person kept the skipped day on the calendar and the ledger | wrong display | c758918f |
| 108 | Move to tomorrow on a skipped row showed a week after tomorrow | wrong display | c758918f |
| 109 | Undo in the app of a widget's unsent Done took back the Done before it (often a housemate's) | lost a housemate's work | c758918f |
| 110 | A pinwall note with only a photo was refused: it never reached anyone and its photo never attached | lost note | f2e7af08 |
| 111 | "2 milk" after Milk x2 was ticked off made the open line 4 | wrong amount to buy | 7c5a8fe9 |
| 112 | You > Data > Export calendar always failed (asked for 15 months, the server serves 366 days) | broken action | 7fb13df5 |
| 113 | Exported meal plans showed on the day before west of UTC; no DTSTAMP | wrong export | 7fb13df5 |
| 114 | Long pinwall reminder titles on the calendar could end in a broken character | cosmetic | 7fb13df5 |
| 115 | A widget's queued Done came back as due on any chores refresh (and the calendar) | wrong display, double Done | 2d4f3705 |
| 116 | Undo of a widget's Done with a move queued here took back the Done before it | lost a housemate's work | 2d4f3705 |
| 117 | Skipped here, an unscheduled chore showed the next turn on the skipped day | wrong display | 2d4f3705 |
| 118 | A recipe ingredient typed with "1" ("1 kg flour", "1 egg") lost its amount and did not scale | wrong recipe | 284ebcc6 |
| 119 | A decimal share in the expense split counted as 0: that person paid nothing behind a green tick | wrong money | 924639ca |
| 120 | Deleting a household left the app on it (and the second pop closed the screen below) | broken state | 086f3fc1 |
| 121 | Pasting the app's own invite message did not find the code | blocked join | aa6814c1 |
| 122 | Undo of a widget's Done that had been tried went out first: the Done came back, or a housemate's was taken back | lost work | dfb8da43 |
| 123 | A photo-only note's reminder had no words (push, inbox, Needs you, calendar menu, export) | cosmetic | b27b9436 |
| 124 | "2 milk" with a ticked Milk above an open one reopened the ticked row; undo then deleted it | wrong list | d2392aeb |
| 137 | "Add to list" from a planned meal scaled from the wrong base (planned 4 of a 2-serving recipe added 200 g, not 400 g) | wrong list | a053b0dc |
| 138 | Record offered on a payment between two other people; the server refused after a success toast | false success | e63776ec |
| 139 | A pending settlement whose counterparty left could never be confirmed in the app; nobody was told | stuck money | bbe82f36 |
| 140 | A settlement notification opened Money on the last tab | wrong screen | e63d4990 |
| 141 | CSV export: cents, payer UUIDs, UTC dates (a Berlin expense on the day before) | wrong data | 8fb8dcab |
| 142 | Recipe page "0.5" vs cook mode "½", "." decimals in de/fr/es/nl; shared recipe image rounded | cosmetic | 5b5a8574 |
| 143 | Resuming a rule paused because someone left looked active, then failed | false success | d92aebd5 |
| 144 | Settlements read only the newest 50: an older unanswered one could not be confirmed | stuck money | f022bb11 |
| 145 | A list change the server said to retry was dead-lettered ("Sync failed"), with the ones behind it | lost write | c08780de |
| 146 | A list reminder that synced after its time was refused and dropped while the chip kept showing it | lost write | 7bba5489 |
| 147 | The server never returned items' canonical id: meal-plan dedupe dead, housemates' items unlinked on phones | wrong list | e3b6b8b1 |
| 148 | The sync conflict sheet showed developer text (price_cents: 250), English only | cosmetic | e0715830 |
| 149 | Inbox: list digest rows had the bell icon; paging stopped early with a delete queued | cosmetic, missing rows | af99ed2b |
| 150 | Reminder banner clear button 40 dp; pinwall link chip 20 dp, raw Icon | touch target | a3a759e3 |
| 151 | Phone pushes always in English for de/fr/es/nl users | wrong language | 1447b1c8 |
| 152 | The admins' notice of a payment to a former member was English only | wrong language | f66b26ca |
| 153 | A new expense or rule failed to save in a household someone had left (former members in the split) | lost write | b8f1cc1a |
| 154 | Scanning a receipt from Money left the app stuck on "Reading…" | stuck screen | 28a4f34d |
| 155 | Cancelling a payment the other person had just answered: it vanished (member) or the confirmation was deleted (admin) | wrong balance | 3785a91e, 1c494964 |
| 156 | "Add only what's missing" ignored the servings, the unticked ingredients, and skipped items bought last time | wrong list | 78c45209 |
| 157 | English in cook mode ("(unscaled)"), the import toast and the recipe note on list items (app and server) | wrong language | e054152c |
| 158 | Heavy 2px outlines on panels, bars and marks (26 places) | cosmetic | b8de2a95, ee628aed, 90175f0a |
| 159 | The list scan's reading panel stayed up if the person left the list mid-scan | stuck screen | ddb63d7e |
| 160 | A renamed list item got its old grocery link back (regression of 147) | wrong list | 6cabd8b9 |
| 161 | List prices and amounts in English number format in every language | wrong format | 8398677a |
| 162 | Web pushes worded from a drifting hand-kept table (French "vous", empty photo-note body, missing template) | wrong words | c9b65d83 |
| 163 | The inbox kept notifications of a household you left; tapping one (or a push) switched there | wrong household | 3f2e180c, 0aac403a |
| 164 | A long pinwall note in non-ASCII text was refused by byte count after the composer cleared | lost note | a335c835 |
| 165 | The shopping trip's Done stamp: offset shadow, heavy border, tracking, rotation | cosmetic | 517f6537 |
| 166 | Calendar export: DESCRIPTION was the raw event type; English fallbacks | wrong words | 59b614c7 |
| 167 | A failed change blocked Log out and Delete account with "go online" | stuck | 8c8c67ec |
| 168 | Log out discarded queued account changes, even when it then refused | lost write | 8c8c67ec |
| 169 | The reading panel closed by popping whatever route was on top | stuck screen | 38b50f75 |
| 170 | A rule paused because its payer left reopened "Paid by you" but saved the former payer | false success | 3c7f297f |
| 171 | First offline open of the expense sheet put former members in the split | lost write | 3c7f297f |
| 172 | Prefilled amounts with "." in de/fr/es/nl | wrong format | 3c7f297f |
| 173 | After a rename, the server's answer erased the link the phone found for the new name | wrong list | 2b15c2fb |
| 174 | The new app broke invited sign-up, household creation and the language report on v1.0.5 self-hosts | broken action | 44bff3a3 |
| 175 | Household settings offered members admin-only edits and Delete ("Permission denied") | false action | 6115f123 |
| 176 | Home's Tonight and the meal count ignored housemates' changes | stale | b3f76c49 |
| 177 | Server refusals shown in English in every language | wrong language | eb470ee7 |
| 178 | Member roles shown as raw "admin"/"member" | wrong language | 6115f123 |
| 179 | Recurring charges and paused rules sent no live event (open screens, widgets stale) | stale | 8b1af6f8 |
| 180 | Dismissing the join sheet after joining left the app on the old household; confetti | wrong household | f5c4fc0a |
| 181 | After a rename, housemates' phones (refresh, 409 merge, edit answer) kept the old grocery link | wrong list | 87348d37, b3a770945 |
| 182 | Web push clicks ignored the household and opened the wrong tab | wrong screen | 8f1d3677 |
| 183 | A deleted household's notifications stayed in inboxes and badges | stale | 836df462 |
| 184 | English "Meal" (or the slot code) for a meal from a private recipe in the calendar and export | wrong language | 9618005b |
| 185 | Trip "Add expense" and widget links prefilled "12.50" in de/fr/es/nl | wrong format | d51abd29 |
| 186 | Coach mark 2px border; hardcoded trip and coach durations | cosmetic | 5e8d9967, 60a4ef474 |
| 187 | Members offered Share/Edit/Delete on a housemate's recipe or cookbook; the refused op hid or renamed it | false action | 470980304 |
| 188 | Sync-status and failed-changes sheets showed English error text in every language | wrong language | 64a6ab47 |
| 189 | Recipes past page one went missing with a local or failed create on the device | missing data | 8fea9999 |
| 190 | Deleting a recipe whose create failed brought it back (Retry all would create it) | wrong data | f8b176fb |
| 191 | A payment answer given on the other phone first was reverted and dead-lettered | false failure | 14fe6b36 |
| 192 | The sync bar's Retry was 40 dp with no button semantics | a11y | 0ca79b87 |
| 193 | The web push copy test failed on the generated worker's switch (stale check) | test | 8cb53c517 |
| 194 | The calendar ignored housemates' changes (and own changes made elsewhere) for up to 5 min | stale | ade466d0 |
| 195 | Deleting a planned recipe left its meals on housemates' phones and widgets | stale | a291c57e |
| 196 | Widgets not refreshed on household delete or for the member removed/leaving | stale | 27d92ecd |
| 197 | Joining a full household said "Something went wrong" in de/fr/es/nl (regression of 177) | wrong words | 5602b114 |
| 198 | Household settings counted former members | wrong count | f8335378 |
| 199 | The Calendar tab failed on every v1.0.5 server | broken screen | 79b24d7d |
| 200 | A linked pinwall note was refused for good on v1.0.5 | lost write | 9f6b8768 |
| 201 | "2 oat milk" on the add line became two "oat" of milk (any short second word read as a unit) | wrong list | 40fd69c3 |
| 202 | No length limit on the add line or list name: long text dead-lettered | lost write | 70be37bb |
| 203 | Un-ticking on the shopping trip still recorded the purchase | wrong data | 9e56b673 |
| 204 | The orange fill shade on small text and icons (fails AA) | a11y | 0e54cefb |
| 205 | Zero-decimal currencies: list prices "¥500.00", prefills with decimals | wrong format | c39d5fe9 |
| 206 | Screen readers could not see the sync bar on any screen (route barrier hid it) | a11y | 6bbf2fbb |
| 207 | Wrong password, throttling, expired invite, offline code check all said "check your connection"; OAuth errors raw English | wrong words | 2b6559cf |
| 208 | Shared calendars on a v1.0.5 server: only "Not found", and the tour led there | broken screen | 2b6559cf |
| 209 | Emoji-heavy names passed the in-place edit and list rename, then dead-lettered | lost write | aaa94e05 |
| 210 | 31 more orange-fill text and icon uses (fails AA) | a11y | a120e0de, 5097a1d8, e5cdfa8a |
| 211 | A stale controller test expected the old merged-add amount (red test) | test | b710a2cd |
| 212 | Every orange-fill text/icon use now gone; the structure test holds everywhere | a11y | 96b9a8f9..bf955f75 |
| 213 | Google/Apple refusals for an unconfirmed or taken account showed only a generic line | wrong words | d10c72d9 |
| 214 | "2 cans of beans" named "of beans"; "200 g de farine" "de farine" | wrong list | f7173cc1 |
| 215 | Spelled-out units (Päckchen, cuillère, taza, pound...) read as part of the name (regression of 201) | wrong list | f7173cc1 |
| 216 | Unticking on the list (or Uncheck all) still recorded the purchase | wrong data | 871c11cb |
| 217 | Opening a yen line rewrote a price with cents (regression of 205) | wrong data | 61449f4e |
| 218 | Yen rule, split, receipt-notes and trip-link prefills with decimals | wrong format | 032c1e91 |
| 219 | A new list name of emoji passed the field and was refused | lost write | 18aa06f1 |
| 220 | Housemates never saw a note's photos come or go (attach/detach published nothing) | stale | 221c448b |
| 221 | An app untick of an item ticked on a widget was reverted by the widget's replayed tick | wrong list | 18afa700 |
| 222 | The server let a rule whose payer left be resumed (job re-paused and re-notified) | loop | 95d41ca6 |
| 223 | Resuming a legacy foreign-currency rule failed after the switch showed active | false success | aed832f1 |
| 224 | Paused chores counted in Needs you, the nav badge and the board stats | wrong count | f7bc9e73 |
| 225 | Presence bar: raw colour, white initials at 2.8:1 | a11y | 7cd98ce4 |
| 226 | Recipe Add to list made "eggs" beside "Eggs" (app and server merge exact-case) | wrong list | 29e68d4e |
| 227 | Adding a recipe overwrote a note someone wrote on the item (both sides) | lost data | 29e68d4e |
| 228 | Cook mode: false timers ("2 minced garlic") and none in de/fr/es/nl | wrong display | f2564feb |
| 229 | 13 more orange-fill text/icon uses the structure test missed; cook timer chip square with a 2px border | a11y | 01818aac |
| 230 | Tick, untick, tick, undo twice lost the purchase | wrong data | 23087e40 |
| 231 | Typing into a name at the limit deleted its last character | lost text | b994ebd7 |
| 232 | English category codes under every add-line suggestion | wrong words | 9aae1b0b |
| 233 | Scanner camera hints English only | wrong words | 5c955aa8 |
| 234 | "Jede Tag", "Tous les jour": repeat units without agreement | wrong words | fd77e558 |
| 235 | Counts without plurals ("1 recipes", "Für 1 Portionen", ...) | wrong words | 69b5228c |
| 236 | Guest sign-up check failures in English | wrong words | 5335a039 |
| 237 | The premium preview's sample household in English | wrong words | c46eaa71 |
| 238 | QR scanner close and torch buttons without tooltip | a11y | 5395c1d6 |
| 239 | Fixed green/amber text below AA (password, weekly summary, capture, scan review) | a11y | 049418f8 |
| 240 | Long chip labels overflowed | layout | d4ad0bcc |
| 241 | Renaming a list erased its type (shopping list stopped being one) | wrong list | 987969bd |
| 242 | Ticking a subtask moved it to the top; a title-only edit would untick it | wrong order | ac92f8a2 |
| 243 | Recipe form counts, tooltips, empty lines and step states in English | wrong words | c312475c |
| 244 | Hardcoded animation durations (some ignoring reduced motion) | motion | 1aff4142 |
| 245 | A shared recipe link wrote English "Source:" (app and server) and lost the link | wrong words | 43659254 |
| 246 | Money "you are owed" green at 3.7:1 | a11y | 5c8aedbe |
| 247 | Confetti on the Money tab's settled-up state (calm: pinwall only) | cosmetic | d20522c93 |
| 248 | Housemates' new/renamed/archived/deleted lists never reached an open app | stale | 8e0d2f84 |
| 249 | Fractions in typed/photographed ingredients ("1 1/2 cups", "½ tsp") lost their amount | wrong amount | 0a97384c |
| 250 | Scanning into a list duplicated lines already on it | wrong list | 2a9cc828 |
| 251 | Undo deleted a whole line after a case-different unit top-up; "restored" toast for a new line | lost item | 69dd3aa8 |
| 252 | Cook mode: "1/2 hour" as 2 h, "1 h 30" as 1 h, split hour+minute timers | wrong display | 6c9b8b01 |
| 253 | An input method could push a name past the server's limit | lost write | 8df02b03 |
| 254 | The sync bar unreadable in dark mode; "Syncing" white on clementine | a11y | 412cffa1 |
| 255 | The Money badge counted others' debts and payments already made | wrong count | 095a43b4 |
| 256 | A new household's currency from a country-less locale (UK users got USD; the sheet always USD) | wrong default | c140cac5 |
| 257 | A guest's email upgrade had no way back to the code (and a disposed-controller crash in the sheet) | stuck | cd0b9cab |
| 258 | Guests could never upgrade on a server without email (500 after writing the claim) | stuck | 015f5f66 |
| 259 | Invite seats: white on fixed clementine, 2px border | a11y | 8c7bf806 |
| 260 | Lists stored with an empty type left out of widgets and shopping checks | missing data | 1c0a2447 |
| 261 | A guest with a pending email upgrade could not change the address; Google/Apple hidden (regression of 257) | stuck | 733ec4b9 |
| 262 | On a v1.0.5 server the guest upgrade said "Account created" and never asked for the code (regression of 258) | false success | 733ec4b9 |
| 263 | A guest upgrade to a taken address said "Someone else changed this" | wrong words | 733ec4b9 |
| 264 | "All my data" said "Not found" on v1.0.5 servers | broken action | 733ec4b9 |
| 265 | Amount adds (add line, recipe, scan) never sent the grocery link; batch-add merge too | missing data | 43e95f06, 3e2c7294 |
| 266 | Renamed to-do/custom lists read as shopping (regression of 260): read-time guess removed, stored rows backfilled once from their items | wrong list | a273024f |
| 267 | Cook mode: "1h30", "20min", "45mn" without timers | wrong display | 36e8067b |
| 268 | "12/5 dentist" read as an amount (regression of 249) | wrong list | 70d4639f |
| 269 | A scan of lines already on the list said nothing | no feedback | a256a0d3 |
| 270 | An IME word committed into a full name cut the name's tail (regression of 253) | lost text | d0fe2655 |
| 271 | Orange fill shade on text/icons via locals, accent: and MitlistTypography (calendar today, stats, tours, composer) | a11y | 1ba9151f |
| 272 | The recurring expenses screen never updated live | stale | 7323e3d0 |
| 273 | Counts without plural forms: es "1 atrasadas", fr "place(s)", "1 shares" | wrong words | c71a7547 |
| 274 | Cook mode threw on "20/25 min" (step unusable) (regression of 252/268) | crash | 81c40a31 |
| 275 | v1.0.5: a linked add went out after the tick behind it (regression of 265) | wrong list | f3ac9751 |
| 276 | v1.0.5: renames erased the list type; the app now sends the type with every list edit | wrong list | 8804a4a1 |
| 277 | deviceCurrency gave USD for en_DE and German Firefox (regression of 256) | wrong default | ab2fecfa |
| 278 | Guest upgrade with a short password or bad email said "Something went wrong" | wrong words | b48523fa |
| 279 | Notification emails always English | wrong language | 65547875 |
| 280 | Sign-up, guest upgrade and reset emails always English (and the reset never read the stored language); the app now sends Accept-Language | wrong language | aa274f59, 4a6594cf |
| 281 | The weekly digest lost its household name in de/fr/es/nl (regression of 279) | wrong words | acf4b3d1 |
| 282 | Lists renamed on a v1.0.5 server stayed untyped for good (regression of 266) | wrong list | 8ea33df8 |
| 283 | A password over 72 bytes got a generic error | wrong words | 7fc07cdd |
| 284 | Editing or deleting a just-pinned note from its sheet did nothing once it synced | lost write | 9eb0a5c7 |
| 285 | Deleting something whose create went out unanswered brought it back (expense, payment, recurring, list, note, recipe, chore, subtask) | wrong data | e9dc909e |
| 286 | Renaming a list whose create went out unanswered lost the list (409 on the reused key) | lost data | b861ced1 |
| 287 | A meal planned on an offline recipe was refused for good | lost write | 15b83020 |
| 288 | A note's link to something made offline was lost | missing link | 764c8945 |
| 289 | Retry made an already-sent create look unsent, so a delete or rename after it was lost (outbox `sent` column, schema v21) | wrong data | fcab3e47 |
| 290 | An op refused under its key could never go through after its ids were rewritten (fresh key on refusal) | lost write | fcab3e47 |
| 291 | Deleting a list item whose create went out unanswered kept it on the server | wrong data | fcab3e47 |
| 292 | A rename or delete while a create was in flight was folded or dropped (sent marked before the request) | lost data | 07ab2a78 |
| 293 | A note parked behind a dead linked create counted as sent, leaving "Sync failed" rows after a delete | wrong status | fcab3e47 |
| 294 | On a v1.0.5 server a renamed shopping list was guessed to-do and the guess sent to the server (D-51) | wrong list | 1768881d |
| 295 | Editing or removing a meal before its create synced went out under a local id and was lost | lost write | 559eb8df |
| 296 | Undo of a delete, clear or tick that had already gone out withdrew it locally while the server kept it | lost item | 97a41b9b |
| 297 | A refused profile, household or list edit was folded into the next one, which was refused too | lost write | 0b5611dd |
| 298 | Item ops held behind a failed list create counted as sent | wrong sync | 7aff7523 |
| 299 | The v21 upgrade re-keyed ops last answered 401/408/429 (could apply a create twice) | duplicate | c0d1a964 |
| 300 | Recipes imported from a link saved as serves 1, so plans, cook mode and Add to list scaled ×4 | wrong amounts | 4084d292 |
| 301 | A guest tapping Log out lost the account with no warning | lost data | fb8d440b |
| 302 | A page without a title imported as English "Untitled recipe" (server sends none now; the app reads an older server's placeholder as none) | wrong words | 4084d292, 98d8ac482 |
| 303 | The email unsubscribe page was English only | wrong words | 079fead2 |
| 304 | Two haptics for one moment in nine places (recipe save, trip finish, invite paste, chore tick, payment confirm, settle-up, reminder, export copy); the structure test now catches a haptic after a toast and raw HapticFeedback | cosmetic | 97dc3ea0 |
| 305 | Deleting an item again after an undo replayed the first delete's key and deleted nothing; redo left the unsent restore queued | wrong data | dbc3966b |
| 306 | A refused profile, household or list edit was painted over a newer accepted one, and Retry would send it on top | wrong data | 13404772 |
| 307 | Retrying a failed note or meal create left the changes parked behind it failed | lost write | e6262bf6 |
| 308 | Retrying a failed recipe or list create left the meal or note waiting on it failed | lost write | 46b19f39 |
| 309 | A delete the server refused kept hiding the thing on this phone (lists, notes, chores, expenses, recurring, meals); a retried delete that got through now takes it off screen | wrong data | 6196e298, 99e1b8df |
| 310 | Discarding a failed recipe or list create left the meal or note waiting on it to go out under a dead temp id (meals now go with the recipe; notes go out without the link) | wrong data | 850fb0c2 |
| 311 | A refused chore, note, meal or expense edit was still painted over the server copy | wrong data | ccfc3351 |
| 312 | A retried settlement cancel left the payment on screen | wrong data | 56f11bfd |
| 313 | A recipe import kept the real servers' "Untitled Recipe" (98d8ac48 compared case-sensitively) | wrong words | 66abf970 |
| 314 | Invite links on a self-host pointed at the hosted app (server now reports its web_app_url) | broken invite | 211178a5 |
| 315 | The web image cached unversioned /assets/ files for a year | stale app | 89b32584 |
| 316 | The Android chores widget wrote its due headers in capitals | cosmetic | ac4676b5 |
| 317 | Two raw colours on the pinwall wall | design rule | f8daa2ae |
| 318 | After merging new-main-fr: a recipe renamed after its create went out unanswered kept its old name (main's edit rewrote the sent create → 409) | lost write | 3b4a0115 |
| 319 | A refused list item edit, delete or clear still showed over the server copy | wrong data | e10eaef1 |
| 320 | A refused chore subtask tick or delete still showed | wrong data | 02343088 |
| 321 | A refused notification read, delete, read-all or preference still showed | wrong data | bdadb850 |
| 322 | Video and pasted-text imports without a title sent English "Untitled Recipe" | wrong words | 1192b84b |
| 323 | "Sam is shopping now" never crossed API nodes, and an end on the other node left it on for 15 min | missing live info | d26de581 |
| 324 | Joining by name with one word showed "Sam Guest" in every language | wrong words | 9334b56c |
| 325 | The Chore due reminders switch did nothing (nothing sends chore_due; D-59) | dead control | 28871da0 |
| 326 | A phone that ran this branch before the merge could not open its database | crash | 66d07a62 |
| 327 | Expense amount/split edits and recipe ingredient/step edits failed for good on a v1.0.5 server (capability flags; older server gets the fields it saves) | lost write | 66596fd1 |
| 127 | A one-word name (guest conversion, rename) was refused by the server; the rename dead-lettered with later account toggles | lost write | 4c0e62d4 |
| 128 | "Change password" shown to Google/Apple accounts (always "incorrect current password") | broken action | 4c0e62d4 |
| 129 | Web: changing or resetting the password dropped Remember me | signed out | 4c0e62d4 |
| 130 | Change-password and reset sheets trimmed passwords | locked out | 4c0e62d4 |
| 131 | Emptying a chore's note or zone came back after sync | lost edit | e3056e26 |
| 132 | Second API node logged an error for every chore each night | error reports | cfe2b11f |
| 133 | Leaving or deleting here showed two toasts | cosmetic | 334042c0 |
| 134 | Meals a day early west of UTC (calendar), the week's first meal missing | wrong day | 365e0c28 |
| 135 | Calendar opened a meal, recurring charge or list by stacking a second app shell | broken nav | 66f99c1e |
| 136 | Home's Tonight missed a meal planned since, kept yesterday's after midnight | stale | 87507df2 |
| 126 | Moved off a household with no word of why | confusing | ea3f60b3 |
| 125 | Housemates' apps (and a removed member's) stayed on a deleted or lost household: the stream closed without the event and the app had no handler | broken state | 4d74dce5, 68a3140f |
| 71 | Upper-cased labels (split header, weekly summary today, Comments, pinwall eyebrows, tour/premium chips) | design rule | e6d7508a |

## Checked, not a bug

- "1/2 price chicken" on the add line reads as half a "price chicken": the words cannot be told apart from "1/2 lemon". Rare; the line can be edited.

- A v1.0.5 app on a new server without email: the server upgrades the guest at once while the old app opens a code sheet; the upgrade did happen and shows after a restart. Only an app update changes the old app.
- A v1.0.5 app would show "expense_edited" raw in the feed, but no shipped app edits expenses, so it never appears.

- "Add photo" on a just-pinned note said "Check your connection": already fixed on origin/new-main-fr (ff43a69f moves Add photo into the note editor with background upload); no change here to avoid a conflicting rewrite. Verify after the merge.

- A photo-only pinwall note (or clearing a photo note's text) is refused by a v1.0.5 server ("content is required"); v1.0.5 itself behaved so, only a server update changes it. The failed change shows in the sync sheet in the reader's language.

- A pinwall note of 2000 multi-code-point emoji (flags) passes the app's 2000-character limit and exceeds the server's 2000 code points. Left: no real note is 2000 flags, and the composer keeps the text on a refusal's retry sheet.
- The server's add-missing-to-list endpoint takes no servings or ingredient choice; the app no longer calls it (the sheet adds item by item). Left as an API without those options.

- Splits without `group_id` from an older node during the rolling deploy: both nodes upgraded, backfill ran.
- Perf-list A (shutdown hang), B (NULL rating), compression: fixed at 872fbb48.
- SSE head cursor vs an out-of-order commit: one autocommit INSERT per event; microsecond window, healed by refetch.
- Expired sessions deleted at sign-in, sooner than D-34's "within 90 days": allowed.
- Startup log prints S3/SES access key ids: ids, not secrets; secrets masked (`TestMaskSecretsHidesEveryCredential`).
- A "move to tomorrow" queued offline for more than a day is refused (400) and shown as a failed change: correct.
- Cron jobs other than the weekly summary and feed refresh: claimed (SKIP LOCKED, unique keys, compare-and-set).
- Authorization: every id-taking service checks live membership.
- NULL scans: all nullable columns land in pointers or COALESCE (77 tables checked).

## Passes

1. Production signals + two hunters on code changed since 2026-12-09: found 1-4, 8-11.
2. Target-gone sweep (Flutter), crash paths, NULL scans and 500s (backend): found 5-7, 12.
3. Two nodes, authorization, SSE/cache/time (both sides): found 13-20; 21 found by the full suite.
4. Fresh sweep of both sides incl. this branch's own code: found 22-29 (24-27 were this branch's own regressions) and the expense-delete call.
5. Fresh sweep again, both sides, plus cross-node presence: found 30-36 (31, 33, 34 were this branch's own regressions).
6. Fresh sweep again: found 38-44 (38-40 regressions of this branch's own fixes, 41-44 older).
7. Fresh sweep again: found 46-51 (46-50 from this branch's own changes).
8. Fresh sweep again: found 52-56.
9. Fresh sweep again: found 57-64 (58 from this branch).
10. Fresh sweep again: found 65-71 (65, 69 from this branch; the rest cosmetic or rare).
11. Fresh sweep again: found 72-75 (72, 73 rare edges of this branch's own fixes; 74 cosmetic; 75 seen in the full run).
12. Fresh sweep again: found 76-82. Checked, kept: the bundled suggestion test's 1 s guard (already widened for CI, no failure seen); TestPresenceOfASilentNodeExpires timing (no failure seen in any run).
13. Fresh sweep again: found 83-90. Checked, kept: rollover not ported to nextChoreDue (no effect when counting from now); device vs household time zone for the toast date (differ only when the zones differ).
14. Fresh sweep again: found 92-98. Not run: the Android and iOS widget unit tests (no Gradle or Xcode job on ada); the change is one query parameter on the op path, covered by the Dart replay tests.
15. Fresh sweep again: found 99-102 (all in the chore turn code changed in pass 14). Full verify at this point: Go build, vet and every package ok; Flutter format clean after a format commit, analyze 0 errors/warnings, 2096 tests pass, 2 environmental failures (the eval tests need intelligence/, excluded from the ada copy).
16. Fresh sweep again: found 103-109, plus one call (a chore limited to named members who have all left has nobody to give turns to).
17. Fresh sweep again (chores both sides, app outside chores, backend outside chores): found 110-117 and four app bugs fixed by a delegate (118-121, below).
18. Fresh sweep again: found 122-126 and the money/recipe batch (widget undo order, photo-note reminders, ticked duplicate on add, household departure, recipe planned scale, Record for others, former-member confirm, settlement notification tab, CSV export, recipe fractions, shared recipe corners); all fixed.
19. Fresh sweep (two hunters: lists/pinwall/calendar/notifications/widgets/Home; chores/meals/auth/households/sync/jobs): found 127-136 and 145-150, plus phone pushes always in English (151). All fixed.
20. Fresh sweep (money/recipes/You/scanner, and the branch's own commits since dfb8da43): found 152 (a regression of bbe82f36: English-only admin notice), former members in new expense splits, the receipt scan stuck on "Reading…", cancel after the other side answered, "Add missing" scale, English wording in recipes, 2px borders. Being fixed. Lists/pinwall/calendar/notifications/widgets/Home: found a regression of 147 (a renamed item got its old grocery link back), English number formats on list lines, the web push table drifting from the app (French "vous", empty photo-note body), the inbox switching to a household you left, long pinwall notes refused by byte count, the shopping trip's Done stamp (offset shadow, rotation), developer text in the calendar export. Being fixed.
21. Fresh sweep (the branch's commits since 52614bb1 for regressions, money/recipes/scanner/You/accounts afresh): found failed changes blocking sign-out, sign-out discarding queued account changes before refusing, the reading panel closed by popping the top route (worse after ddb63d7e), a paused rule's former payer kept on edit, former members from cached balances offline, "." amounts prefilled in de/fr/es/nl. Being fixed. Chores/households/sync/jobs: found the app breaking invited sign-up, household creation and the language report on v1.0.5 self-hosts (new body fields), admin-only household settings shown to members, Tonight ignoring housemates' meals (136 covered only own writes), server English error text, raw role names, recurring charges with no live event, the join sheet leaving the app on the old household (and confetti). Being fixed.
22. Fresh sweep: lists/pinwall/web/calendar and the commits since c54d7881 found housemates keeping an old grocery link after a rename, web push clicks ignoring the household and tab, a deleted household's notifications left in inboxes, English "Meal" in the calendar, two more "." prefills, a 2px coach-mark border and hardcoded trip durations. Being fixed. Money/recipes/You: found members offered owner-only recipe/cookbook actions (and the refused op hiding the item), English error text in the sync sheets, recipe paging skipping rows with a local create, a deleted never-created recipe coming back, an already-answered confirm reverted and dead-lettered, a 40 dp Retry. Being fixed.
23. Fresh sweep: households/auth/chores/meals/widgets/jobs and the commits since 8b1af6f8 found the calendar ignoring housemates' changes, a deleted recipe's meals left on phones and widgets, widgets never refreshed on household delete or member removal, a 402 "Something went wrong" in non-English (regression of eb470ee7), former members in the settings count. Lists/pinwall/money afresh found units read from any short word ("2 oat milk"), the Calendar tab and linked pinwall notes broken on v1.0.5 servers, no length limit on the add line and list title, a trip un-tick still counting the purchase, the accent colour on small text and icons, zero-decimal currencies in list prices. Being fixed.
24. Fresh sweep: server/households/auth and the commits since 8cb53c51 found catch-all errors on every auth screen ("check your connection" for a wrong password, raw OAuth text) and Shared calendars broken on v1.0.5. Lists/money and the last batch's commits found "of"/"de" left in names after a unit, spelled-out units missing from the new unit table (regression of 201), unticking on the list still counting the purchase, a yen price rewritten by opening an edit (regression of 205), and yen prefills left with decimals. Fixed or being fixed.
25. Fresh sweep (pinwall board, inbox, recurring, chores, meal plans, widget bridge, both sides): housemates never seeing a note's photos (attach/detach publish nothing), an app untick reverted by a widget tick replayed after it, "Check your connection" on Add photo of a just-pinned note, the server resuming a rule whose payer left, a legacy foreign-currency rule failing to resume, paused chores counted in Needs you, a raw colour and white-on-orange initials on the presence bar. Being fixed.
26. Fresh sweep: regressions + lists/money/recipes found recipe Add to list duplicating "eggs" beside "Eggs", a recipe overwriting an item's note (both sides), cook-mode timers false in English and missing in other languages, four accent uses the structure test missed, a tick/untick/tick undo losing the purchase, the rune limit cutting a name's tail. The UI sweep found English category codes under suggestions, half-English recipe editors, English scanner hints, "Jede Tag", count strings without plurals, English guest-check failures, an English premium sample, untooltipped QR buttons, fixed green/amber text below AA, overflowing chips, hardcoded durations, an English "Source:" in shared recipes. Being fixed.
27. Server sweep (authorization, idempotency, paging, jobs, events vs the app, this branch's server commits): renaming a list erased its type, ticking a subtask moved it to the top (and a title-only edit would untick it), housemates' new/renamed/deleted lists never reaching an open app. Being fixed. App: the last UI batch also found confetti on the Money tab (fixed). 
28. Fresh sweep (full app, both halves): the sync bar unreadable in dark mode, the Money badge counting others' debts, a new household's currency from a country-less locale, a guest's email upgrade with no way back to the code, guests never upgradable on a server without email, white-on-clementine invite seats, ''-type lists missing from widgets; fractions in typed/photographed ingredients, scanning into a list duplicating items, undo deleting a line after a case-different unit top-up (regression of 226), a "restored" toast for a new line, cook-mode timers misreading fractions and "1 h 30", the IME going past the length limit (regression of 231). Being fixed.
29. Fresh sweep: lists/money/recipes found amount adds never sending the grocery link (now also scans), renamed to-do lists read as shopping (regression of 260), "1h30"/"20min" without timers, "12/5 dentist" read as an amount (regression of 249), no feedback for a scan that added nothing, an IME commit cutting a full name's tail (regression of 253). Auth/households/rest found a pending guest upgrade with no way to change the address (regression of 257), a v1.0.5 server's guest upgrade shown as done (regression of 258), a taken address read as "Someone else changed this", data export failing on v1.0.5. Being fixed. Server/design found orange text and icons passed through locals, accent: parameters and MitlistTypography (calendar today, stats, tours), the recurring screen never updating live, Spanish "1 atrasadas"; no server regressions and no PATCH or v1.0.5 breaks. Being fixed.
30. Fresh sweep: cook mode crashing on "20/25 min" (regression of 252/268), a v1.0.5 server getting a linked add after the ops behind it (regression of 265), renames on a v1.0.5 server erasing the type with the app no longer guessing, deviceCurrency giving USD for en_DE and German Firefox (regression of 256), a guest upgrade with a short password saying "Something went wrong", notification and account emails always in English. Being fixed.
31. Fresh sweep: regressions found the weekly digest losing its household name in other languages (regression of 279), renamed lists on a v1.0.5 server staying untyped (regression of 266), a >72-byte password with a generic message. The offline-replay lens found note edits/deletes from the sheet lost once the note synced, deletes after a create with an unknown outcome bringing it back (seven repositories), a rename after an unanswered list create losing the list, a meal on an offline recipe refused for good, a note's link to an offline item lost. Being fixed.
32. Regression read of 7d9d7ca7..764c8945 plus fresh: 4 new (old-server list typed todo and sent; meal edit/delete under a local id; in-flight create counted unsent; parked note counted sent). Being fixed.
33. Regression read of 764c8945..07ab2a78 plus fresh: 4 new (undo withdrew a sent delete/purchase; a refused profile/household edit folded into the next; item ops held behind a list create marked sent; v21 migration re-keyed 401/408/429). Being fixed.
34. Fresh whole-app sweep (every area, app and server, five languages, v1.0.5, design rules): 5 new (imported recipes saved as serves 1; guest log out with no warning; "Untitled recipe" in English; unsubscribe page English-only; double haptics in three places). Being fixed.
35. Regression read of the outbox commits 07ab2a78..c0d1a964 plus the sync layer end to end: 3 new (a repeat delete replayed by its fixed key; a refused edit painted over a newer one; parked edits left failed after Retry of a note/meal create). Being fixed.
36. Fresh whole-app sweep (every area incl. native widgets, web, authz) plus the non-outbox commits since 07ab2a78: 5 new (98d8ac48 missed the real servers' "Untitled Recipe" capital R; self-host invite links point at the hosted app; web /assets/ cached immutable for a year though unversioned; Android chores widget headers in capitals; two raw colours on the pinwall board). The parked/refused fixer also left 3 (Discard of a failed create leaves its dependents; refused edits still painted over the server copy; retried settlement cancel). Being fixed.
37. Merged new-main-fr (25489931a, 13 conflicts; Drift outbox `sent` step renumbered to v22 after main's v21). Post-merge read of every resolution plus main's new work: 6 new (shopping presence never crosses API nodes; expense edits and recipe ingredient/step edits refused for good by v1.0.5; one-word join name shows as "Sam Guest"; the Chore due reminders switch does nothing (D-59); a pre-merge install of this branch can't open its database). Being fixed.
38. Not run: stopped by the coordinator after 15 h (wrap-up). The last full pass (37) found 6; passes 32-37 each still found 3-6, so the bar "a fresh pass finds zero" was not reached.

## Left (calls)



- Admins can no longer delete a payment they recorded once the other person answered it (409, as for anyone). Recommendation: keep; deleting a confirmed payment silently moves balances back. An admin can still delete other people's.

- **Who may delete an expense / recurring rule.** The server lets only admins (`FinanceService.DeleteExpense`, `DeleteRecurringExpense`); the app offers Delete to everyone, so a member's delete vanishes locally, then fails with 403 and the expense comes back. D-22 lets any member edit. Recommendation: let the payer (and admins) delete, recorded in the activity feed like edits; otherwise hide Delete for non-admins.


## Open (hand to a fresh agent)

- The bar was not reached: passes 32-37 each found 3-6 new bugs. Run fresh whole-app passes until one finds zero.
- A refused list reorder keeps the local order (needs a Retry that lands to write the order).
- An open notification inbox or preferences screen does not redraw when a Retry lands; it updates on reload.
- A non-admin changing an expense's payer to someone else is offered in the sheet but refused (400) by every server, so it waits as failed. Hide it or allow it.
- The lone "Chore due day-of" switch label reads oddly now that "Chore due reminders" is gone (wording).
- The Android widget Kotlin change (ac4676b5) is not compiled anywhere: mb-run has no Android build kind.
- `undoChore` held behind a widget Done stays marked sent (nothing reads it today).

## Final verify (ada, HEAD 28871da0a, new-main-fr 383a7848f merged)
- Go: gofmt clean; build, vet, test -p 1 with Postgres: GO_EXIT=0, 35 packages ok.
- Flutter: dart format 0 changed; flutter analyze no issues; flutter test all passed (TEST_EXIT=0, eval set included).
