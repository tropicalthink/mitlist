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

## As built (server, feat/070-server)

### Where the build differs from the plan above

- **Migration 000124 holds more than the plan listed.** Besides `leave_requested_by`, `leave_requested_at` and `leave_contested_at`, it adds:
  - `group_memberships.removed_by`: who removed a former member. Undo needs it (only a removal can be undone, and the remover may undo it), and so does the feed.
  - `expenses.created_by`: who added an expense that someone else paid. "Whoever added it may delete it" needs it. It is NULL when the payer added it, and for every expense made before 000124 (those are deleted by the people in them).
  - `household_changes`: the feed lines for removals, restores, "Moved out" and its answers, and household and section edits. No table recorded who made those changes.
- **"Moved out" is refused (409 `already_leaving`) for someone who set their own last day.** That day is theirs. A request would replace it, and a cancel would then clear it.
- **The server lets anyone ask "Moved out" about anyone else.** The member list offers it (`can_ask_moved_out`) only where the reader cannot remove the person at once. Asking about someone you could remove gives that person a week and a voice, so it is never worse for them.
- **Setting or clearing someone else's last day follows the removal rule.** That covers someone who moved in after you, and a guest nobody has seen for 7 days. For anyone else, `PUT .../stay` answers 403 `moved_in_before_you`.
- **`DELETE .../stay` also answers a "Moved out", so an older app's "clear my last day" works.**
  - By the person asked about, it is "I still live here".
  - By the asker, it is a withdrawal.
  - A person who has been asked, and then sets a day of their own, replaces the request with their day.
- **A withdrawal by the asker starts no 30-day quiet.** Only the person's own "I still live here" does. Otherwise asking and taking it back would shield someone from everyone else.
- **Undo restores the membership and the move-in day. What the removal released stays released:**
  - chore turns, which went to the next person;
  - item claims and dinners to cook;
  - calendar shares;
  - time away;
  - the household's invite codes, which every removal expires.

  Undo is also refused on a household at its member limit, with the answer a join gets there.
- **Confirming a payment to someone who left:**
  - That person may confirm or decline it themselves.
  - Otherwise the longest-standing member may, but never when they are the payer. Under D-21 an admin could confirm their own payment to someone gone.
  - The longest-standing member is told only when they are not the payer. The former member is now told too.
- **Deleting a payment:**
  - The one who recorded it may delete it while it is pending.
  - The other side may delete it at any time.
  - Nobody else may: before this, an admin could delete it.
  - A former member may cancel a payment they recorded, which today's code refused.
- **Changing an expense's split through `PATCH /expenses/{id}` stays open to any member (D-22).** Only the per-split routes (`/expenses/{id}/splits`) need money in the expense. Like any edit, the PATCH is a feed line.
- **Pending claims were dead.** Nothing creates one, and the app never calls the routes. The routes, handlers, service and repository methods are gone, and the `pending_claims` table stays until a later migration.
- **A former member's `/finance/summary` holds only their own balance and the payments that settle it,** not the others' balances, which hold money that is none of theirs.
- **"Moved out" reaches the person whatever their switches say:** a push even with pushes off, and an email even with emails off, where they have a confirmed address (`mustReachTypes` in `services/notification_service.go`). The plan says "they get a push and an email". A switch turned off long ago must not cost someone their home.
- **Three notification texts that named an admin are reworded in all five languages:**
  - the settlement to someone who left ("…has left, so you can confirm it");
  - both paused-repeating-expense notices ("Choose who pays now to resume it").
- **`CreateGroup` now writes `role` `member`.** No check reads the column. The `role` sent is computed from who moved in first.

### API

All routes are under `/api/v1` and need a session. Error bodies are `{"error": code, "message": text, "reason": reason}`, and `reason` is present only where listed. The server reports `"household_seniority": true` in `GET /oauth/providers`.

| Method and route | Who | Body | Answer |
| --- | --- | --- | --- |
| `GET /groups/{id}/members` (`?include_former=true`) | Members | – | Each member as before (`role`, `leaves_on`, `left_at` …) plus the fields below this table |
| `DELETE /groups/{id}/members/{user_id}` | Someone who moved in before the person; anyone for a guest unseen 7 days | – | 204. 403 `reason: moved_in_before_you`; 403 not a member; 404 not living there. Your own id: leaving |
| `POST /groups/{id}/members/{user_id}/moved-out` | Any member, about anyone else | – | 200 `{"user_id": id, "leaves_on": "YYYY-MM-DD"}` (the household's today + 7). 400 about yourself; 404; 409 `already_asked`, `already_leaving`, `asked_recently` |
| `DELETE /groups/{id}/members/{user_id}/moved-out` | The person ("I still live here", starts 30 days' quiet) or the asker (withdrawal) | – | 204. 409 `not_asked`; 403 anyone else |
| `POST /groups/{id}/members/{user_id}/restore` | The remover, or a member who moved in before the person, within 24 h | – | 204. 409 `not_removed` (lives there, or left by themselves); 409 `undo_expired`; 403 `moved_in_before_you`; 404 never lived there; a join's member-limit answer |
| `PUT`/`DELETE /groups/{id}/members/{user_id}/stay` | Themselves, or someone the caller may remove | `{"leaves_on": "YYYY-MM-DD"}` | As before (D-62). 403 `moved_in_before_you`. `DELETE` of a "Moved out" is answering it (above) |
| `PATCH /groups/{id}/members/{user_id}` | – | – | 410 `gone` |
| `PATCH /groups/{id}` | Any member | as before | 200; a `household_edited` feed line |
| `DELETE /groups/{id}` | The last member | – | 204. 403 `reason: others_live_here` |
| `GET /finance/former-households` | Anyone | – | `[{"group_id", "name", "currency", "left_at", "people": [{"user_id", "display_name"}]}]`: households they left and still have expenses or payments in, with the people they share them with |
| `GET /expenses?group_id=`, `/expenses/{id}`, `/expenses/{id}/splits`, `/finance/summary?group_id=`, `/finance/settlements?group_id=` | Members; a former member for what they are in | – | For a former member, only the expenses and payments they are in, and only their own balance |
| `POST /finance/settlements`, `.../{id}/confirm`, `.../{id}/decline`, `DELETE .../{id}` | Members, and a former member who is one of the payment's sides | as before | As before |

**New member list fields:**
- `first_joined_at`: the day they first moved in. A rejoin keeps it.
- `last_seen_at`: guests only.
- `can_remove` and `can_ask_moved_out`: what the reader may do.
- `leave_requested_by`: set when `leaves_on` comes from a "Moved out".
- `ask_quiet_until`: set during the 30 days after "I still live here".
- `removed_by` and `can_restore`: for former members.
- `role`: `admin` for the longest-standing active member, `member` for the rest, for older apps.

**SSE:**
- `member:removed` `{user_id, removed_by}`;
- `member:joined` `{user_id, restored: "true"}` after an Undo;
- `member:stay_changed` and `group:updated` after "Moved out" and its answers;
- `group:updated` after a household edit;
- `group:sections_changed` as before.

**Feed** (`GET /activity` and `GET /groups/{id}/home` with `include=household`; older apps get none of them):

| Type | `user_id` | `target_user_id` | `title` | `context` | `due_at` |
| --- | --- | --- | --- | --- | --- |
| `member_removed` | Who removed | The person | Their first name | – | – |
| `member_restored` | Who undid it | The person | Their first name | – | – |
| `moved_out_asked` | Who asked | The person | Their first name | – | Their last day |
| `still_lives_here` | The person | The person | Their first name | – | – |
| `moved_out_withdrawn` | The asker | The person | Their first name | – | – |
| `household_edited` | Who | – | The household's name | Fields changed: `name`, `description`, `currency`, `time_zone`, comma-separated | – |
| `section_edited` | Who | – | The section's name | `created`, `renamed`, `deleted` or `members` | – |

With `household` asked, a removal is not also a `member_left` line.

**Notification** `moved_out`:
- Copy template `moved_out_asked`, with params `actor_name`, `group_name` and `leaves_on` (YYYY-MM-DD).
- In English: "Moved out of {group}?" and "{actor} says you moved out of {group}. You leave on Dec 25 unless you still live here."
- The day is written the way the app's `DateFormat.MMMd` writes it in each language.
- It opens the household hub.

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
