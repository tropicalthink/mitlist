# 064 Lists: the fastest, smartest shared shopping list

Branch `feat/064-lists` from a2f1d41eb. Playbook: Feature, with hillclimb where a number exists. Scoreboard at the end is kept current so a restart loses nothing.

## Teardown (jobs a household needs, best mechanic elsewhere, mitlist today, gap)

Research: the leading dedicated grocery list apps, two household organizers, two OS list apps and two to-do apps (feature pages, release notes, store reviews; Reddit refused automated fetches). Names stay in the sources column only.

| Job | Best mechanic elsewhere | mitlist today (code walk) | Gap |
|---|---|---|---|
| Type an item | Autocomplete from the household's history, ranked by recency; "already on the list" warning | Add line with on-device catalog + household words + products + list rows; "on the list" / "checked off" lines; amounts parsed ("2 l milk") and merged into the existing row | Picking a suggestion can drop the tap on a real phone (bug below). No picture of the item anywhere. |
| Add many at once | Pasted block from an email or chat becomes separate items; voice takes several items joined by "and" | One item per Return; a pasted block becomes one item named "milk\neggs\nbread" | Paste and keyboard dictation of several items |
| Recipe to list | All ingredients in one tap, quantities merged | Recipe "Add to list" and meal plan "Generate shopping list" (D-33, on device) | At parity |
| Re-add staples | Recents, favourites, repurchase predictions (one app tested a pantry ring; never shipped) | Running low from purchase rhythm, folded into one row | At parity or ahead |
| Categories | Every item gets a category and an icon; manual recategorization is remembered | Catalog category on linked items; household words minted after 3 check-offs | No icon; category not shown on the line |
| Store order | One category order per store, dragged by hand (paid in the best app); no app learns it | Shipped store layouts + household drag feedback from the scan review; trip sorts by the selected store's aisles | Nobody learns a store's walk from check-offs: first in category if we do |
| In-store trip | Checked items sink; long-press guard against accidental ticks; screen stays on (paid); running total | Trip screen with aisles, ticks, live activity, priced total into Money | "Someone is shopping now" exists nowhere (one app had "going shopping" messages, since removed) |
| Live collaboration | Changes visible in seconds (one polls every 20 s); per-change notifications (spam is the top complaint) | SSE live updates, client-id echo skip, outbox held per visit so housemates see a visit's changes when the person leaves the list | Who added a line is not shown; a housemate's add lands silently |
| Reminders | Location reminders (paid, 5 steps) | Time reminders per list (server scheduled) | Location: a call, not built here |
| Widgets | Add and tick from the widget, lock screen | Native widgets incl. quick add (plans/047) | At parity |
| First use | Link invites, no account for the invitee | Invite links, guest accounts, calm empty states (059) | At parity |
| Money and privacy | Ads in the list, sponsored items, location shared with ad networks; paywalled store order and prices | No ads, on-device intelligence, self-hostable | mitlist's advantage: say nothing, keep it |

Top findings:
1. Users' first love is sync that stops two people buying the same thing; their first hate is ads or items nobody chose. mitlist already wins the second by construction.
2. Store order is the most demanded intelligence, and every competitor makes people drag sections by hand. Learning it from the order of check-offs is open ground.
3. Adding many items at once (paste, dictation with "and") is table stakes elsewhere and missing here.
4. An icon per item is the most visible "the app understands me" moment in the category.
5. "X is shopping now" and receipt ticks are asked for and unmet. mitlist already ticks list items from a receipt (AGENTS.md, receipts).

Unfair advantages: one household system (a trip's total becomes an expense, meal plans write the list, chores carry supplies, the calendar and widgets read the same data), the grocery brain runs on the phone with no server and no ads, offline-first outbox, self-hostable.

## Targets and baselines

| Target | Baseline | Goal |
|---|---|---|
| A suggestion tap lands while the suggestions are still settling (a slower source answers, the list reloads) | dropped (test fails) | always adds |
| Lines with an item picture on the gold sets (resolution_gold*.jsonl) | 0% | measured, see scoreboard |
| Taps to add 6 items pasted from a chat | 6 adds (or 1 wrong item named with newlines) | 1 paste + 1 Return |
| Aisle reversals on a simulated trip at a store whose layout the app does not know | measured | fewer after one trip |

## Delight candidates, ranked by how often a person meets them

1. **An item picture on every shopping line and suggestion** (every visit). Built: `ItemIcon`.
2. **A tick that feels finished** (every trip). Already there: the line settles, one haptic (059).
3. **The trip arriving in the household's own walking order** (every trip). Built: `StoreWalk`.
4. **A housemate's add arriving live** (weekly). Built: it grows in where it lands.
5. **The trip's last item** (every trip). Already there: lines fold away, one toast with the total into Money.

## Item pictures

- One API for every area: `ItemIcon` (frontend/lib/widgets/item_icon.dart) over `itemGlyphFor` (frontend/lib/utils/item_glyph.dart). Catalog slug first, then the words in en/de/nl/fr/es (German compounds by their end, English plurals), then the catalog category, then a quiet dot. Announced to the team in Heed T-24.
- Licence and size: phones draw the OS emoji font, so the app ships no artwork (no licence question) and grows only by the table (~25 KB of Dart source). Only Emoji 12.0 or older, which Android 10 and iOS 13 draw. The web build would fetch an emoji font from a third-party server, so there it shows a Material icon of the item's kind instead.
- Coverage (test/utils/item_glyph_test.dart, floors only go up): gold rows with their catalog link 94.1% get their own picture, typed words alone 86.5% (406 rows); 0 of 18 non-grocery rows get an item picture; across the catalog 68.9% item-level and 100% with a picture (3257 items).

## Smart instead of asked (things a person chooses, types or sorts today)

| Job | Before | After |
|---|---|---|
| Category of an item | the catalog knew it; never shown (the loaded category map was never read) and the suggestions showed the untranslated key ("dairy") | the picture shows it the moment it is typed; the raw key is gone |
| Amount after the name ("milk 2 l", "eggs x6") | read as part of the name | read as the amount, like "2 l milk"; a bare trailing number stays in the name |
| Several items in one go | a pasted list became one item with the words run together (the single-line field's formatter deletes newlines); dictated "milk, eggs and bread" one item | one item per line, bullets dropped; a dictated list split at its commas and last "and"; "Mac and cheese" and "1,5 kg flour" stay whole |
| The shop's walking order | drag aisles by hand in the scan review, or pick a shipped chain layout; an unknown shop is unsorted | learned from the order of ticks: backtracks per list 5.96 as written, 2.71 after one trip, 1.20 after three (200 simulated lists, test/services/store_walk_test.dart) |
| Duplicates and merging, running low, receipts ticking items | already there | unchanged |

## Hidden features (newcomer walk, steps to find without help)

| Job | Before | After |
|---|---|---|
| Start a shopping trip from the list being shopped | not on the list at all: Lists tab, then the overflow menu, then "Shopping trip" (or Home's quick add) | 1: the one solid button at the foot of a shopping list with something left to buy, out of the way while writing |
| Add a pasted list | impossible | paste, Return |
| Item details (amount, price, note, photo, delete) | tap the words: the row above the keyboard | unchanged (findable) |
| Remove a line | swipe (toast with Undo explains it) or delete in the edit row | unchanged |
| Reorder | long press and drag; screen readers have move up/down | unchanged (rarely needed now that the trip sorts itself) |
| List reminder | overflow menu, labelled | unchanged; see calls |
| Running low | one folded labelled row | unchanged |

## Bug: choosing a suggestion does not add it

Two real-device paths. The coordinator fixed the web touch one on new-main-fr (cec0c5a7b: the add line blurs on pointer down and the suggestions hid before the tap completed); merged here. This branch fixes the native one (26851cb8a): the suggestion lines were rebuilt while the finger was down. (a) A line first shown from household products changed key when the catalog linked it, and its tap recogniser was thrown away. (b) A slower source pushed it out of the four shown. (c) A refresh of the same words (the list's load finishing, the second catalog query after the seed) cleared every source before they answered again. Now the lines under a finger stay until it lifts, and the same words asked again keep what is shown. Two tests reproduce it with a catalog answer and a load finishing between finger down and up; both failed before.

## Calls for the user

1. **Share the learned walk with the household.** It is per device today (the person shopping is the one walking). Recommendation: keep it per device for a release; share it through the existing aisle feedback endpoint only if households with two regular shoppers ask.
2. **"X is shopping now."** No competitor shows it; the SSE hub already tracks presence per household. Needs a transient server event and a line on the list. Recommendation: build it next (backward compatible: an older app ignores the event).
3. **The trip entry in the Lists screen's overflow menu.** Now that every shopping list offers Start shopping, the menu entry is a second door. Recommendation: keep it one more release, then remove.
4. **Location reminders** ("remind me at the shop"). The best paid competitor has them; they need location permission and background work. Recommendation: no, for privacy and battery; time reminders stay.
5. **Item pictures on to-do lists.** Off: to-do lines are words only. Recommendation: keep off.
6. **Guessing a list's type and name from what is added.** The create sheet asks Shopping or To-do (D-40). Recommendation: skip; one tap, and a wrong guess is harder to undo than the tap it saves.

## Shopping now (call 2, built after D-51)

While a housemate has the shopping trip open, the list says "Sam is shopping now" under its title bar and on its card: their initials badge in their member colour and one muted line. No push, no sound.

- Server: `PUT /shopping/now` (`group_id`, `list_ids`) and `DELETE /shopping/now?group_id=`. The SSE hub keeps trips in memory only and sends the transient `presence:shopping` event, like `presence:state`; a stream opened mid-trip gets it at connect. Members only, only the household's own unarchived lists, no integration or widget credentials. No migration; an older app ignores the event, an older server answers 404 and nothing shows.
- Stale after 15 minutes without a word. The trip speaks on open, on list changes, on ticks (at most once a minute), every 5 minutes while open and on resume, so an open trip never lapses; a locked phone keeps showing through a queue or a deli counter (gaps between ticks in a shop rarely pass 10 minutes); a trip left open when the app was killed clears a quarter of an hour later. Finish trip and leaving the screen end it at once. The app also drops the line itself when `stale_in` runs out.
- Limitation: per server process, as presence already is (transient events are not relayed between instances).
- Tests: Go `internal/sse/shopping_test.go` (household only, end, stale, keep-alive) and `internal/api/handlers/shopping_presence_test.go` with Postgres (a housemate's stream hears start and end with only the household's lists, a stream opened mid-trip sees it, outsiders refused); Flutter `test/widgets/list/shopping_now_line_test.dart` (line, badge, screen reader label, not for the reader/other lists/strangers, end and stale, German at 360 light and dark, the card), `test/services/shopping_trip_announcer_test.dart`, trip screen (opening says it, finishing and leaving end it).

Big households (D-55): one line and one badge whatever the number ("Person 1 and 11 others are shopping now", tested with 45 members in German at 360); someone who has left is never named (the app shows only roster members) and their trip lapses within 15 minutes because the server refuses a non-member's keep-alive; someone who joins mid-trip gets the current trips with their stream's first frames. A small household sees exactly what it saw before.

## Grocery words in four languages (website screenshots, after D-51)

Reported: in German, Spanish and French the add line showed "dairy", and "Hafermilch" offered Perch and Kinderpunsch, "leche de avena" Lychee Nectar.

- The top suggestion was right for all of them (probe with the real reference DB). The junk was the second and third lines, and it came from the embedder, not from aliases or fuzzy thresholds: no junk pair was within the fuzzy floor (perch 0.40, Kinderpunsch 0.33, lychee nectar 0.43).
- Root cause 1: a word the model does not know was embedded from its char-trigrams that happen to be vocabulary entries. That vector points nowhere: "haferdrink" was nearest to fern at 1.00, "leche de avena" to semolina noodles at 0.77. `nearest` now embeds only whole vocabulary words; receipt shorthand keeps its words ("L/GRAIN RICE" is rice).
- Root cause 2: a word the model knows only loosely ("hafermilch" itself) still lands among unrelated things (hemp seeds 0.59). Under a suggestion that names the words exactly, a suggestion with only semantic evidence now shows only when the household buys it.
- Root cause 3, catalog: Dutch exists only as curated aliases, and the plant-milk family had holes. "kokosmelk" linked confidently to coconut flour through its synthetic typo alias "kokosmel"; "boisson à l'avoine" confidently to an eggnog drink. Added the family in nl/fr/es/de (17 curated aliases, ASSET_VERSION 11, REF_VERSION 7; the seed diff is exactly those aliases).
- Category words: on this branch the line had been dropped in 5c15a8c88; brought in 9aae1b0bf from fix/060-real-bugs (`groceryCategoryLabel`, 17 codes in five languages) and show it only when the suggestion has no picture. The trip groups by aisle without printing the code; aisle names come from the store's own layout language.
- Numbers (gold test, real DB): intl set 194 to 219 rows (25 plant-milk rows, de/es/fr/nl). Intl linked 94% to 96%, top suggestion 94% to 97%, confident-wrong 2 to 0, unrelated second/third lines 120/387 to 67/324. English-and-mixed set unchanged at 98%/99%, unrelated 108/405 to 71/365. Floors raised (intl 0.95/0.96), new ceilings 0.20/0.21. Scan eval unchanged (44 of 65 correct, 2 wrong).
- Left: most remaining "unrelated" lines are fine variants across languages (hähnchen and frozen chicken); the real ones left are fuzzy neighbours of synthetic typo aliases (kip and kipper, boter and beer).

## Scoreboard

- [x] Plan and teardown (this file) ee9056978
- [x] Suggestion tap fix 26851cb8a (+ merge of the web fix)
- [x] Item pictures c3f06d381, 5c15a8c88
- [x] Paste, dictation, trailing amounts, Start shopping 24455bc98, 51edc9713
- [x] Learned store walk 2aa6a615a
- [x] A housemate's add grows in 5c15a8c88
- [x] "X is shopping now" (call 2, D-51) 550be46f8, e92cf4da3, 1f82e164b
- [x] Grocery words in four languages (see the section above)
- [x] Store aisles in the reader's language 189869a9f, a694277eb (shipped layouts name aisles in the store's language with no key; the closed list of names in `utils/aisle_label.dart` is the key, held to the asset by a test; category codes are their own key; a household's own aisle shows as written)
- [ ] Final verify on ada

Screenshots (not in the repo): /tmp/claude-1000/s/338431829971/scratchpad/ux-064-lists/before/ and .../after/, same file names (list-rest, list-typing, list-pasted, trip; en and de, light and dark, 360 wide).
