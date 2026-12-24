# Two-phone check

For a person with two phones, before a store release. The tests cover the logic; this covers what they cannot: whether it looks, feels and arrives right. Last written for 1.1.2 (22).

**Report** a problem as: step number, which phone, what you saw. A screen recording is best for anything that moves.

Two things that are *not* bugs:

- **Missing words.** The small lines ("Pinned.", "All 5 done…") are limited to 3 per app launch and 5 a day per person. The ink and motion still play without them.
- **No buzz for someone else's action.** A phone buzzes only for what you do on it. The one exception is a housemate joining.

## Part 1: the update (phone A, before it has the new version)

Do this first: once the phone is updated, it cannot be repeated without reinstalling the store version. On Android the new version must come from Google Play (a test track), since a copied APK may not install over the store one.

| # | Do | You should see |
|---|---|---|
| 1 | With the **store version**, signed in to a household with real data, open every tab once. | Everything loads. |
| 2 | Turn on airplane mode. Tick an item, add "Test bread" with a note, add an expense, finish a chore, pin a note. Close the app completely. | All five show at once. |
| 3 | Turn airplane mode off, update to the new version **without opening it**, turn airplane mode on again, then open it. | Still signed in. All five changes are still there. Nothing old is missing. |
| 4 | Turn airplane mode off. Look at the same household on app.mitlist.me. | Each of the five is there exactly once, the note on "Test bread" too. |

## Part 2: a new household (both phones on the new version)

On both phones sign out, delete the app and install the new version, so they start fresh. Only do this with an account you can sign in to again: a guest that signs out is gone.

| # | Do | You should see |
|---|---|---|
| 5 | **A:** open the app. Quickly type three things. | A "Groceries" list with the keyboard up and "What do you need?". Nothing flashes, jumps or gets lost, and the keyboard stays. |
| 6 | **A:** tap "Show a code" under "Who do you live with?". | It asks "What should they call you?" first, then shows 4 characters. |
| 7 | **B:** open the app, tap "Invite code" (in the menu on a narrow screen), type the code. | "You're about to join …'s household" with the right name, then the same list with A's items. A buzzes once and shows that B joined. |
| 8 | **Both** on the list. B adds "Eggs". Then each ticks one item. | It appears on the other phone within a few seconds. Each tick is drawn in the ticker's own colour. Only the phone that ticked buzzes. |
| 9 | **A:** tap an item's words and give it a price of 10. Take turns ticking the rest; **A** ticks the priced one last. | An ink line under the list, "All … done, between you and …", then "Split this shop with the household?". |
| 10 | **A:** tap "Split it". Open Money on both. | A lent 5, B owes 5. |
| 11 | **B:** settle up and record the payment. **A:** confirm it on Home. | B says "Waiting for confirmation" until A confirms. Then both are at zero in Money. |
| 12 | **A:** pin button at the top of Home, add a note. **B:** open the pinwall and drag that note. | On A it drops on with one buzz. On B it arrives without a buzz. A sees it move. |
| 13 | **A:** add a recipe with two ingredients, "Plan for dinner" today, then "Shop for this week". | The new lines say what they are for, on both phones. |

## Part 3: bad signal

| # | Do | You should see |
|---|---|---|
| 14 | **B:** airplane mode. Add two items and tick one. Meanwhile **A** ticks a different one and adds one. | B says "Offline — changes will sync when you reconnect" and everything still works at once. |
| 15 | **B:** airplane mode off, leave the list, wait half a minute. | Both lists are the same. Nothing twice, nothing missing, no error. |
| 16 | Use the list somewhere with one bar (a cellar, a lift, a supermarket). | Ticks and adds stay instant. The bar never says "Syncing". |

## Part 4: German, dark, large text

| # | Do | You should see |
|---|---|---|
| 17 | Set one phone to German and open every tab, the list menu, an expense and a chore. | No English, no words cut off, no button covered. |
| 18 | The same phone in dark mode with the largest text size. Tick a list to the end once. | Everything readable. The ink is visible on dark. |

Through all of it, notice anything that stutters, buzzes twice, or moves when you did not ask it to.
