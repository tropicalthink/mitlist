# 064: Money, the best household money in its category

Goal: adding an expense takes seconds, every balance explains itself, and
the app works out what it can (category, split, recurring) on the device,
easy to correct. Branch `feat/064-money` from a2f1d41eb.

How this was judged: the code of every money surface walked (Money tab,
expense sheet, expense detail, settlements, recurring, receipt scan, cost
summary, server finance service and handlers), against the leading
bill-splitting apps' public feature pages, help centres, reviews and forum
threads (web research 2026-12-11; sources are mostly review sites and the
leaders' help centres, so prices and caps are "as reported").

## Teardown: jobs a household needs, best competitor, mitlist today, gap

| Job | Best competitor (as reported) | mitlist today (code walk) | Gap |
|---|---|---|---|
| Add an expense in seconds | Leader: free tier capped at about 4 new expenses a day, ads and a wait between entries; Pro removes it | No cap, offline-first, one sheet, "paid by you, split equally" folded to one line | None; keep it |
| Fix a mistake in a saved expense | Every app: open, edit, save; leader keeps an edit history | **No edit at all.** The detail sheet shows splits, receipts and Delete. The server has PATCH and the repository has `updateExpenseOfflineFirst`, but nothing in the UI calls it. A typo means delete (3 taps) and re-enter everything, losing the receipt photo, the date and the feed's "Changed from €30 to €42" (D-22) | **Top gap** |
| Split by shares, amounts, percentages | All leaders | Equal, exact, shares, percent, with live validation | None |
| Itemised receipt (lines to people) | Leader: Pro only (a free restaurant itemiser reported in US/UK); separate receipt-split apps | On-device OCR reads store, date, total and priced lines; lines go into the notes only | Gap: assign lines to people |
| Why do I owe this? | Leader's own forum calls "simplify debts" a black box: you are told to pay someone you never shared a cost with, and the advice is to export the transactions and check by hand | One number ("You owe €42.10") and a per-person net list; nothing shows which expenses and payments make the number | **Top gap**, and the leaders' loudest trust complaint |
| Fewest payments to settle | Leader: optional "simplify debts" | Always simplified on the server (`suggestReimbursements`) | Explain it (row above) |
| Payment confirmation | Leader: none found (a payment is recorded, not confirmed) | Pending, confirm, decline by the other person, offline (D-33) | mitlist ahead |
| Multi-currency | Leader: conversion is Pro; trip app: free | Per-expense currency with a live advisory rate, balances in the household currency | Trips as separate ledgers: **call** |
| Recurring bills | Leader: yes; trip app: none (re-enter rent by hand) | Rules with splits, paused with a reason when they cannot run | Not spotted from repeats |
| Category without choosing | Leader: Pro auto-categorises | Only "groceries" is ever guessed (grocery resolver plus a few store names); every other category is a manual pick | Gap |
| Who paid / how split, from habit | Leader: remembers the group's default split | Always "you, equally between everyone" | Gap: reuse this household's split for the same kind of expense |
| Monthly overview and categories | Leader: charts are Pro | Nothing: no month total, no category breakdown | Gap |
| Export | Leader: CSV | CSV and JSON from You > Data | None (CSV wording fixed on fix/060-real-bugs) |
| Links only mitlist has | Single-purpose apps cannot | Shopping trip total -> expense, list cost summary -> expense, receipt purchases tick the list | Meal plan cost and chore supplies cost: later |
| Delight | Leader: category icons on every row | Category as small text only; balance number swaps instantly; a confirmed payment has no moment | Gap (small) |

## Unfair advantages here

- One household system: the receipt's lines already link to the
  household's own grocery items; the shopping trip and list totals already
  become expenses; the calendar already shows bills.
- Offline-first with an outbox: an edit or a confirmation works in a
  basement and syncs later.
- Private and on-device: categorisation and history guesses never leave the
  phone; no ad-funded cap.
- Confirmation by the other person is built in (the leader has none).

## Targets and baselines

| # | Target | Baseline (code walk) | Goal |
|---|---|---|---|
| T1 | Fix a wrong amount or split on a saved expense | impossible; workaround 3 taps to delete + a full re-entry (6+ taps and typing), receipt and feed history lost | 2 taps to the form (row, Edit), Save; feed shows the change |
| T2 | See why my balance is what it is | 0 surfaces | 1 tap on the balance; the lines add up to the shown balance to the cent (test) |
| T3 | Category right without choosing (gold set, 235 descriptions in en/de/nl/fr/es, words alone without the grocery model) | tune rows 14.9%, holdout 14.8%, 0 confident wrong (only groceries ever guessed) | tune 100%, holdout 53.1%, 0 confident wrong in both |
| T4 | Same split as last time for a repeat expense ("Rent" by shares) | re-pick mode and weights every time | 0 taps when the description matches this household's history |
| T5 | This month's spending by category | 0 surfaces | 1 tap |

## Scoreboard

| Item | State | Evidence |
|---|---|---|
| Plan and teardown | done | this file |
| T1 edit an expense (server PATCH splits + app) | done: 2 taps to the form (row, Edit), Save; only what changed is sent, the split only when it changed; offline-first | `finance_expense_split_edit_test.go`, `expense_edit_sheet_test.dart`, `finance_repository_test.dart` |
| T2 explain my balance | done: 1 tap on the link under the balance; lines add up to the balance to the cent, pending payments shown apart, the pooled "fewest payments" case explained | `balance_explanation_test.dart`, `balance_explainer_sheet_test.dart` |
| T3 category guesser + gold set | done: right 14.9% -> 100% (tune), 14.8% -> 53.1% (holdout), 0 confident wrong; a guessed non-grocery category saves 2 taps (open the line, pick) | `expense_category_gold_test.dart` |
| T4 split from household history | done: "Rent" split 3:2 last time comes back 3:2: 0 taps instead of 4+ (open split, Shares, two numbers); the person's own split always wins; a correction is what the next one reads | `expense_history_guess_test.dart`, `expense_history_split_test.dart` |
| Delight: category icons, balance counts to zero | done: icons on rows, chips and the sheet's category line (fades in as guessed); the balance counts to its new value, reduced motion instant | `expense_row_share_test.dart`, `expense_balance_card_count_test.dart` |
| Discoverability: receipt scan | done: "Scan receipt" in the add expense sheet (Money, Home, calendar) | `expense_history_split_test.dart` |
| T5 month overview (D-52) | done: "Spent this month €X" row on the Money timeline, 1 tap to the month by category against the month before; a category opens its expenses; earlier months by arrows; works from the saved copy offline | `month_spending_test.dart`, `month_spending_screen_test.dart`, `expenses_screen_test.dart` |
| Split a receipt by item (D-52) | done: a 12-line shared receipt where 3 lines are one person's: before 4 taps (split line, Exact, two amount fields) plus adding up 12 lines by hand; after, the first time 5 taps (Split by item, 3 lines, Done) and no arithmetic; once the household has split those lines, 0 taps (applied unasked). Default right: 64/71 lines (90.1%) against 46/71 (64.8%) for everyone equally, 2 confident wrong (gold set of 3 households read in order). An older server gets exact amounts only | `line_split_test.dart`, `receipt_line_split_gold_test.dart`, `line_split_source_test.dart`, `expense_split_by_item_test.dart`, `split_by_item_screen_test.dart` |
| Make it repeat (D-52) | done: a bill added the last two times a month or a week apart for about the same amount offers "Make it repeat" in the add sheet: 1 tap makes the rule (before: open Repeat, pick monthly, pick the date, 3 taps, and only if the person thought of it); dismissed once, never again for that bill; no prompt-budget slot | `repeat_offer_test.dart`, `expense_history_split_test.dart` |
| Labelled Repeating row (D-52) | done: "Repeating · 2 bills" on the Money timeline when the household has rules; the unlabelled app bar icon is gone | `expenses_screen_test.dart` |
| Sentence case sweep | done: "SHARES" in the split editor and 6 more upper-cased labels (tour, premium, feature board, weekly summary, pinwall summary); a structure test keeps them out | `no_uppercase_labels_test.dart` |
| Big households, comings and goings (D-55) | done: split by item is between the people in the split; past 6 people a line shows "Everyone" or "Ana, Mo +3" and opens a list instead of a row of names (small households unchanged); "like last time" reads an equal split among everyone then as everyone now, so a newcomer shares the rent and a leaver is dropped; remembered line choices keep only current members | `split_by_item_screen_test.dart`, `expense_history_guess_test.dart` |

## Discoverability audit (first-time person, steps to the job)

| Job | Before | After | Note |
|---|---|---|---|
| Scan a receipt | unlabelled camera icon in the app bar, not shown before the first expense; found only by poking | Add expense, Scan receipt (2 labelled taps) from Money, Home and the calendar | The icon stays for people who know it |
| Fix a saved expense | impossible | expense row, Edit | |
| Why do I owe this | impossible | the link under the balance | |
| Settle up | "Settle up" on the balance card when you owe or are owed | unchanged | Already labelled in context |
| Split by shares | the "Paid by you · split equally" line (a sentence with a caret), then the mode | unchanged; repeats need 0 taps | Fine as it is |
| Recurring | "Repeat" in the add sheet (labelled); the list of rules only behind an unlabelled repeat icon | a labelled "Repeating" row on the timeline; "Make it repeat" offered on a bill that recurs | |
| Month by category | impossible | "Spent this month" row on the timeline | |
| Split a receipt by item | impossible | "Split by item" under the split line whenever the notes have priced lines | |
| Confirm a payment | a "Needs you" row on Settlements plus a notification | unchanged | Already in context |
| Export | You > Data | unchanged | Rare; fine where it is |

Found on the way: the Settlements tab plays confetti when everyone is
settled (against D-20). fix/060-real-bugs already removes it (d20522c93),
so it is left alone here.

## Delight candidates, ranked by how often a person meets them

1. Category icon on every expense row (every Money visit).
2. The category fills itself in as you type (every new expense).
3. The balance rolls to its new value, and to zero when settled, with the
   existing odometer (reduced motion: instant).
4. A confirmed payment: the row turns to a quiet green "Confirmed" with one
   success haptic (already plays the haptic; check the row).
5. Receipt lines arriving one by one into the sheet (scan only).

## Calls for the user

Calls 1, 3, 5 and 6 were approved and built (D-52); 2 and 4 stay as
recommended. New calls:

7. Big households: the month screen and the balance explainer list by
   category and by expense, so they do not grow with the member count; a
   per-person "what each spent" view was not added. Recommendation: leave
   it out until a big household asks.
8. Make it repeat looks at the last two times only. A bill that changes
   amount (electricity) is not offered. Recommendation: keep it; a wrong
   offer costs more than a missed one.

Earlier calls:

1. Itemised receipt split (assign the receipt's lines to people, guessed
   from what each usually buys). The OCR already reads priced lines and
   links them to household items. Recommendation: build it next; it is the
   biggest remaining gap and the leader charges for it.
2. Trips as separate ledgers (a weekend away apart from the household
   balance). A new feature area. Recommendation: not now; the per-expense
   currency covers most trips.
3. Recurring bills spotted from repeats ("Netflix" three months running:
   make it repeat?). Recommendation: yes, as a quiet line in the add sheet
   when the description matches, not a prompt, so it needs no slot in the
   prompt budget.
4. Payment details on Settle up (an IBAN or a payment link to copy).
   Recommendation: later, opt-in per person; it touches what the server
   stores about people.
5. The recurring rules list sits behind an unlabelled icon. Recommendation:
   a labelled "Repeating" row at the top of the Money timeline when the
   household has a rule, and drop the icon.
6. T5 month overview by category. Recommendation: build next to item 1;
   categories are now filled in often enough to make it worth reading.
