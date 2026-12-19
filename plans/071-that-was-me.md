# 071: "That was me": merging a lost guest into the person who comes back

Status: decided 2026-12-19 (owner's calls at the bottom, with the quiet time changed to 1 hour); built 2026-12-19 on feat/071-that-was-me (server: migration 000126, `services/member_claim_service.go`, job `member-claims`; app: household settings, `MemberClaimLine`, `sheets/that_was_me_sheet.dart`). Follows plans/070 ("Not decided here"), D-82.

## The problem

Someone uses mitlist as a guest (no email, no Google or Apple), then loses that account: incognito closed, phone reset, app deleted. They come back as a new account and join the household again. Now the household has two of them: the lost guest still holds their place, their lines in the feed, their chore turns and, worst, their money. The lost guest can never settle up, sign in or answer anything. Removal (D-82: anyone may remove a guest nobody has seen for 7 days) clears the place but strands the history and the balance.

"That was me" makes the two one person: the person who came back says the lost guest was them, a housemate confirms, and everything the guest did in that household becomes theirs.

## Rules (proposed)

1. **Only a guest can be claimed.** An account with an email, Google or Apple can sign in again; it is never merged by someone else.
2. **Only a guest nobody has seen for an hour** (`last_seen_at`): long enough that nobody claims a guest who is using the app right now, short enough that someone who just came back can fix it the same day. Any sign of the guest after the claim cancels it, and the guest is told (push, and email when they have one) where they can be reached.
3. **Only in a household you both belong to**, and only what the guest did in that household moves. The guest's things elsewhere stay.
4. **A housemate confirms.** The claim waits for one other current member (not the claimer, not the guest) to say "Yes, that was Sam". When the household is only the two of them, no one else can confirm: the claim completes after 24 hours with no sign of the guest, so a real person who was only asleep or offline has time to say "Not me". A claim nobody confirms lapses after 14 days. Anyone may say "No"; that ends it and keeps everyone from claiming that guest again for 30 days.
5. **Before asking, the claimer sees what they take on**: the guest's lines, chores, recipes and, plainly, their balance ("Happy Otter owes 12.40: that becomes yours"). Taking on a debt is as real as taking on a credit; the housemate sees the same line.
6. **What moves:** list items added and ticked, expenses paid and added, their shares (where both are in one expense, the shares add up), payments to and from others, chore turns, completions and time away, meals to cook, cooks, recipes made and shared with the household (they become the claimer's), pinwall notes, the feed lines. **Payments between the two** become a payment to oneself and are dropped (named in the confirmation). **Seniority:** the claimer keeps the earlier of the two move-in dates.
7. **Then the guest's membership ends**, marked as merged (not removed, not left), and the feed says "Sam said Happy Otter was them".
8. **No undo after confirming.** Once new activity builds on merged rows, splitting them apart again cannot be exact. The confirmation screens are the safety: they say what moves, and two people agree.

## Abuse considered

- *Grabbing someone's credit:* needs a housemate's yes, shows the balance to both, and only works on a guest gone 7 days.
- *Grabbing seniority* (an old guest's move-in date gives the claimer more say under D-82): same gate; the housemate sees "Sam will count as moved in on 3 March".
- *Hiding a debt by claiming a guest who owes you:* the balance moves with the guest, so a claim cannot erase what is owed to others.
- *Two people claim the same guest:* one claim at a time per guest.

## Build outline

- Server: `member_claims` table (household, guest, claimer, created, confirmed_by, refused_by, quiet_until); `POST /groups/{id}/members/{guest}/claim`, `POST .../claim/confirm`, `DELETE .../claim` (refuse or withdraw); one transaction that rewrites the guest's rows in that household (inventory every table with a user column: list items, expenses, splits, settlements, chore tables, meal plans, recipe cooks, recipes, pinwall, member away, household changes, activity sources), then ends the membership with `merged_into`. Feed kinds `member_claimed`, `member_merged` behind `include=household`. `/oauth/providers` says `member_merge`. Push and email to the housemates who can confirm.
- App: in household settings, a lost guest's row offers "That was me" (to members who joined after the guest went quiet, or anyone?) → a review page of what moves → sent; housemates get the ask as a line on Home and in settings; the result is a feed line.
- Tests: the money stays balanced (sum of all balances is zero before and after; every other member's balance is unchanged), shares in one expense add up, a returning guest cancels, a refused claim keeps quiet for 30 days.

## Owner's calls

1. Only guests can be claimed (rule 1)? Yes, but 7 days of quiet is far too long: 1 hour (rule 2), with 24 hours in a household of two (rule 4).
2. One housemate's yes is enough (rule 4)? Yes.
3. The balance moves with the guest, debts included (rule 5)? Yes.
4. The claimer keeps the earlier move-in date (rule 6)? Yes.
5. No undo after confirming (rule 8)? Yes.
