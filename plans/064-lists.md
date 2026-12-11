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

1. An item picture on every line and suggestion (every visit).
2. A tick that feels finished: the line settles, one haptic (every trip; exists, check).
3. The list arriving in the person's own store's order after one trip (every trip).
4. A housemate's add arriving live with their first name (weekly).
5. The trip's last item (every trip; exists as one toast).

## Smart instead of asked (things a person chooses, types or sorts today)

- Category and aisle on typing: exists through the resolver; shown as the item's picture.
- "2 l milk" amounts and merging: exists (`parseComposerItem`, `addItemAmountOfflineFirst`).
- Several items in one go: split pasted lines and dictated "and" lists (new).
- Store walk order: learned from check-offs (new).
- Running low from rhythm: exists.
- List type and name from what is added: call below.

## Bug: choosing a suggestion does not add it

Real-device path (found by reading the code, then reproduced in a test): the suggestion lines are rebuilt while the finger is down. (a) Each line's key is `canonicalItemId ?? name`, so a line first shown from household products ("Mint", no id) changes key when the catalog answers with an id, and its tap recogniser is thrown away. (b) A refresh of the same text (the list's load finishing, the second catalog query after the seed) clears every source before they answer again, so for a moment only the list's own rows show and the tapped line is gone. Test fakes answer at once, so the existing tests never saw it; a phone's catalog query and network load take long enough to land inside a tap.

## Calls for the user

(filled in as they come up)

## Scoreboard

- [ ] Plan and teardown (this file)
- [ ] Suggestion tap fix
- [ ] Item pictures
- [ ] Paste and dictation
- [ ] Learned store walk
- [ ] Delight moments
- [ ] Final verify on ada
