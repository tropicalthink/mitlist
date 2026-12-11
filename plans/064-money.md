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
| T3 | Category right without choosing (gold set) | measured below | measured below |
| T4 | Same split as last time for a repeat expense ("Rent" by shares) | re-pick mode and weights every time | 0 taps when the description matches this household's history |
| T5 | This month's spending by category | 0 surfaces | 1 tap |

## Scoreboard

| Item | State | Evidence |
|---|---|---|
| Plan and teardown | done | this file |
| T1 edit an expense (server PATCH splits + app) | in progress | |
| T2 explain my balance | todo | |
| T3 category guesser + gold set | todo | |
| T4 split from household history | todo | |
| Delight: category icons, balance rolls to zero | todo | |
| T5 month overview | todo | |
| Itemised receipt split | later / call | |

## Delight candidates, ranked by how often a person meets them

1. Category icon on every expense row (every Money visit).
2. The category fills itself in as you type (every new expense).
3. The balance rolls to its new value, and to zero when settled, with the
   existing odometer (reduced motion: instant).
4. A confirmed payment: the row turns to a quiet green "Confirmed" with one
   success haptic (already plays the haptic; check the row).
5. Receipt lines arriving one by one into the sheet (scan only).

## Calls for the user

(filled in as the work goes)
