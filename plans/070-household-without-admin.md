# 070: A household without an admin

Status: proposed, 2026-12-18. Decision: D-82 (replaces D-21). D-62 stays as it is.

## Why

A household is a group of equals who live together. Admin was a role one person held. With the guest-first start (D-79), that person is often a guest, and a guest is one closed incognito window, cleared browser or lost phone away from being gone for good. On 2026-12-18 the owner's own household was left with an admin nobody could sign in as. Nobody could remove a member, delete an expense or rename the household.

The owner chose to replace the role with seniority: who moved in first decides. The rules below must be fair in real living situations, which the cases section works through:
- flatmates who come and go;
- a founder who moved out but kept the app;
- couples who split up;
- big co-living houses;
- a stranger who got in through a leaked link.

## What admin guards today

Everything `requireAdmin` / `requireGroupAdmin` / `isGroupAdmin` checks, with the rule each one gets:

| Today (admin only) | Where | New rule |
| --- | --- | --- |
| Remove another member | `GroupService.RemoveMember` | Seniority (below) |
| Set another member's last day | `GroupService.SetMemberStay` | Seniority: for someone who moved in after you, set it; for someone before you, "Moved out" request |
| Rename, description, currency | `GroupService.UpdateGroup` | Any member; a feed line |
| Delete the household | `GroupService.DeleteGroup` | Only its last member; everyone else leaves |
| Change a role | `GroupService.UpdateMemberRole` | Gone; the route answers 410 |
| Pending claims list, approve, reject | `GetPendingClaims`, `ApproveClaim`, `RejectClaim` | Any member (check what claims still do; remove if dead) |
| Name another member as payer | `FinanceService.checkPayer`, `UpdateExpenseWithSplitMode` | Any member. The named payer is in the expense, so they get its push (D-62) and can change or delete it |
| Delete an expense | `FinanceService.DeleteExpense` | Anyone whose money is in it (payer or in the split) and whoever added it. The feed keeps the deletion (D-76) |
| Change the split of someone else's expense | `FinanceService.splitsForWrite` | Anyone whose money is in it |
| Delete someone else's payment | `FinanceService.DeleteSettlement` | Only its two sides |
| Confirm a payment to someone who left | `confirmsForFormerMember`, `notifyAdminsInPlaceOfFormerMember` | The former member themselves (they keep access to their money, below); else the longest-standing member |
| Delete a repeating expense | `FinanceService.DeleteRecurringExpense` | Anyone in it |
| Rotate a chore by hand | `ChoreService.RotateChore` | Any member |
| Sections: make, rename, delete, set members | `SectionService` | Any member; a feed line |

The guest clean-up job (`jobs/guest_cleanup.go`) and `GroupRepository.EndMembership` stop handing out the admin role. There is no role left to hand out.

## Seniority

- **Who counts as moved in first:** `group_memberships.first_joined_at` (000116). A rejoin keeps it, so someone who moves back does not lose their place. Ties go by `user_id`. A temporary member (a `leaves_on` set, D-62) still counts by move-in date.
- **Removing someone who moved in after you:** done at once, with a feed line ("Sam removed Alex") and Undo for 24 hours. Undo is open to Sam and to anyone who moved in before Alex; it restores the membership with `first_joined_at` unchanged.
- **Someone who moved in before you, "Moved out":** you ask, and it sets their `leaves_on` 7 days ahead, using D-62's stay machinery.
  - They get a push and, where they have one, an email in their language (`notifcopy`): "Alex says you moved out of Home. You leave on 25 Dec unless you still live here."
  - One tap, "I still live here", cancels it. The household sees "Sam still lives here".
  - After a cancel, nobody can ask again about that person for 30 days. Nobody can be pushed out by asking every day.
  - The existing `member-stays` job ends the membership on the day, as it does now.
- **A guest nobody has seen for 7 days** (`is_guest` and `COALESCE(guest_last_seen_at, created_at)` older than 7 days): anyone can remove them at once, with Undo. A guest cannot be asked about by email, and is usually one person's lost session.
- **Leaving** stays open to everyone, any time. The last member cannot leave; they delete the household.

## A removed person keeps their money

Today leaving ends all access. From now on, a former member can still read:
- the expenses and payments they are in;
- their balance with each person;
- and they can record or confirm a payment.

They see nothing else of the household: no lists, chores, feed or members beyond the people they have money with. This is what keeps removal safe in the hard cases (a couple splitting up, a spiteful removal): nobody loses track of what they owe or are owed. The balance stays in the household's numbers either way, as it does today.

Check what exists first: `confirmsForFormerMember` already lets a former member confirm in some cases.

## Real situations

| Situation | What happens |
| --- | --- |
| The founder was a guest and is gone (this plan's cause) | 7 days unseen, then anyone removes them. Nothing else ever needed them |
| A shared flat with rotating tenants | The longest-standing tenant has the most say, as in real life. New tenants cannot remove them directly, only ask, and the person gets a week and a "still here" |
| The founder moved out two years ago but still checks the app | Anyone asks "Moved out"; a week later they are out, and their money stays visible to them |
| A couple splits up and the earlier one removes the other | It works, and the removed person keeps their money history and can settle |
| A newer flatmate tries to push out an older one | A request, not a removal. The older one is told and says no, and there are 30 days of quiet before anyone can ask again |
| A leaked invite link lets a stranger in | The stranger is the newest member, so everyone can remove them, and they can remove nobody |
| Two strangers get in | Same, and neither can touch anyone who was there first |
| A big co-living house (12+, sections) | Same rules; sections become editable by anyone, with feed lines |
| Parents and kids | The parents moved in first |
| One person alone | Nothing changes |

## Server

- `services/membership.go`: `requireGroupAdmin` and `isGroupAdmin` go; a `seniority` helper comes in. `canRemove(actor, target)` is true when the target moved in after the actor, or is a guest unseen for 7 days.
- **Migration 000124**, plain SQL, no PL/pgSQL:
  - `group_memberships.leave_requested_by uuid` and `leave_requested_at timestamptz`: a "Moved out" request, which is a `leaves_on` someone else set;
  - `group_memberships.leave_contested_at timestamptz`: the 30-day quiet.
  - The `role` column stays, no longer read by any check. A later migration drops it once no app sends role changes.
- **Routes:**
  - `DELETE /groups/{id}/members/{user_id}` follows the seniority rule.
  - `POST /groups/{id}/members/{user_id}/moved-out` asks; `DELETE` on the same path is "I still live here" (the target only) or a withdrawal (the one who asked).
  - `POST /groups/{id}/members/{user_id}/restore` is the 24-hour Undo.
  - Every change is a feed line and an SSE event the app already reloads on (`member:removed`, `member:joined`, `group:updated`).
- `/oauth/providers` says `household_seniority: true`.
- `GET /groups/{id}/members` sends `first_joined_at`, `last_seen_at` (guests only) and, per member, what the reader may do: `can_remove`, `can_ask_moved_out`.

## Older apps

Older app versions read `role`:
- the remove buttons in household settings (`_iAmAdmin`);
- the settlement answer (`settlement_response.dart`);
- the sections card;
- the Home "joined" line (`needs_you_section.dart`).

The server keeps sending `role`: `admin` for the longest-standing active member and `member` for the rest. An older app then looks as it does today. When it offers something the reader may no longer do, the server answers 403 and the app shows its usual error; that only happens with old apps. When it hides something the reader may now do, the person updates the app.

## App

- **Household settings:**
  - Members in move-in order, with "Moved in March 2025".
  - A quiet guest fades, with "Last here 9 days ago".
  - Each row offers only what the reader may do: Remove, "Moved out", or nothing.
  - Remove is a row action with a toast and Undo, not a dialog stack. "Moved out" opens a small sheet that names the 7 days.
- **The person asked about:**
  - An unmissable but calm line on Home and in household settings: "Alex says you moved out. You leave on 25 Dec." It has two buttons, "I still live here" and "That's right".
  - It is a line, not a prompt: no prompt-budget slot.
- **A former member:** opens to their money with that household (a read-only Money view of what involves them), with Settle up. They see no lists, chores or feed.
- **Everything admin-gated** in `group_settings_sheet.dart`, the sections card and Money opens to everyone, as the table above says.
- Strings in all five languages; the notification copy goes through `notifcopy` (`go run ./cmd/notifcopy-gen`).

## Tests

- **Server, one test per row of the "What admin guards today" table:**
  - who may and may not;
  - the seniority edge cases: a tie, a rejoin keeping the place, a temporary member, a guest seen 6 days ago versus 8 days ago;
  - "Moved out" ending through the `member-stays` job, and cancelled by "I still live here";
  - the 30-day quiet;
  - Undo restoring `first_joined_at`;
  - a former member reading only their own money.
- **App:** household settings rows per reader; the "Moved out" line and both answers; a former member's Money; the older-server path (no `household_seniority`: today's admin UI unchanged).
- **The owner's case end to end:** a guest starts Home; an account joins; the guest is lost; 7 days later the account removes the guest, and nothing else ever waited on them.

## Not decided here

- **"That was me":** merging a lost guest into the person who comes back (their items, expenses, balance and turns become one person), with a housemate confirming. It fixes the owner's case better than removal does, and it is its own plan.
- **Leaving out of "split with everyone" anyone not seen for a while:** turned down, D-62 stays.
- **Dropping the `role` column:** after the app versions that read it are gone.

## App as built (feat/070-app)

Everything below shows only where `/oauth/providers` says `household_seniority` (`ServerFeatures.householdSeniority`). Without it the admin screens stay exactly as they were (`role`, the admin's remove icon and dialog, read-only details for a member).

- **Members** (`GroupMemberProfile`): reads `first_joined_at`, `last_seen_at`, `can_remove`, `can_ask_moved_out`, `can_restore`, `leave_requested_by` (and `leave_requested_at` when sent). Order and "who moved in first" come from `utils/household_seniority.dart` (`byMoveIn`: first move-in, ties by user id).
- **Household settings** (`sheets/group_settings_sheet.dart`): members in move-in order with "Moved in March 2025"; a guest unseen for 7 days fades and says "Last here 9 days ago". One ghost button per row, only as the server allows: Remove (at once, toast with Undo), "Moved out" (`sheets/moved_out_sheet.dart` names the week and that their money stays theirs), "Take back" on a row the reader asked about, "Put back" on a former member's row while `can_restore`. Name, description, currency and time zone are open to every member; Delete household shows only to the last member. Sections: anyone edits.
- **The person asked about** (`widgets/moved_out_ask_line.dart`): on Home above "Needs you" and at the top of household settings; refetches the roster on member and group events. "I still live here" is `DELETE .../moved-out`. **"That's right" is `PUT .../stay` with the same day by the member themselves**: the day becomes their own and the ask is answered (the server's `SetMemberStay` clears `leave_requested_by`). Not a prompt: no prompt-budget slot, no dismiss.
- **A former member** (`widgets/former_households_card.dart` on You, `screens/money/former_household_money_screen.dart` at `/you/former-money?id=&name=&currency=`): "Households you left" from `GET /finance/former-households` (404/405: none); the page reads the summary, expenses and payments, keeps only rows the person is in, and offers Settle up and the answer to payments waiting on them. Nothing else of the household.
- **Money**: delete and changing the split are offered only when the reader's money is in the expense (payer or in the split, `Expense.involves`); a split the app does not know is left to the server. Naming another payer is open to all (it was already offered). Repeating expenses keep their delete for everyone and the server decides.
- **Payments to someone who left** (`settlement_response.dart`): the former member, the receiver, or the longest-standing member unless they are the one paying.
- **Home's "joined" line** (`needs_you_section.dart`): someone moved in before the reader, instead of the member role.
- **Feed**: the app asks `include=household` and words `member_removed`, `member_restored`, `moved_out_asked` ("Said you moved out" for the reader), `still_lives_here`, `moved_out_withdrawn`, `household_edited` ("Renamed the household to …" when the name changed) and `section_edited` (`formatActivityLine`).

Choices the plan left open, decided for real households:
- **Setting someone else's last day** (D-62's stay) follows removal: the reader may give a last day to anyone they may remove, not to someone already asked about (that day is the ask's).
- **A creator not in the expense** may delete it on the server (`CreatedBy`), but the expense list does not say who added it, so the app does not offer it there. Sending `created_by` with `GET /expenses` would close that gap.
- **Someone removed from their only household** lands where any person without a household lands; their money is under You → Households you left.
