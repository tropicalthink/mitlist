# 076: The cleaning plan

Everyone has an area for the week, then all swap. No day is set, what is left undone follows nobody, and a new week starts afresh. This is the model it is built on; the look is D-122 and D-124.

## An area is a chore

An area ("Bathroom") is a row in `chores` with `plan_id`: weekly (every 1, 2 or 4 weeks), no weekday, day-only, due on the last day of its week. So subtasks, ticks, crossing off, undo, thanks, live events, the outbox, the feed and an older app all work on it as they are. It has no rotation of its own (no `chore_rotation_states` row): who has it comes from the plan. An area taken out of the plan, or of a plan that was stopped, is `is_active = false` with its `plan_id` kept: hidden everywhere, and back as it was when that is undone. A chore that "goes into the plan" rests (`is_active = false`, `rests_in`) until the plan stops.

## The plan is one shared rotation

`cleaning_plans`, one at a time per household: `every_weeks`, `share` (two share an area, or weeks off), `everyone` or chosen `people` (their order is the rotation), the open week (`week_on` up to, not including, `swaps_on`) and `next_no`, the number of the week that starts on `swaps_on`. The weekday of `swaps_on` is the day the household swaps.

One pure function says who has which area in week number *n* (`choreschedule/cleaning.go`, `utils/cleaning_plan.dart`, held to each other by `contracts/cleaning/weeks_v1.json`):

1. `holders`: everybody moves one area on each week. Fewer areas than people: the weeks off lie as far apart as they can. Shared: whoever has no area joins somebody, and somebody else every round. More areas than people: each has some.
2. swaps for that week (`cleaning_swaps`): two people change places.
3. whoever is away for more than half of the week is covered by whoever has least, first of all somebody with the week off.

## The open week is rows, the weeks to come are worked out

A week's turn at an area is one `chore_assignments` row (`week_on`, `shared_with`), with an id made from the area and the week, so a phone without a connection knows it too. So changing the plan leaves this week alone, and a tick or a "done" that waited on a phone goes to the week it was made in, also when that week is over.

A week is opened by `turnOver`: what is still open is closed (skipped, with the ticks it had), the parts are to do again, people who came or went since are taken into the order (turned so that as few as possible keep what they had), and the new rows are written. The job `chore-days` does it every quarter of an hour in each household's zone; a read that finds a week over does it first, so nobody is ever shown last week as this week. A phone without a connection does the same to its own copy. The same step gives a holder's area on when they have left, and moves bins whose day has passed on to the next person's next collection day.

## People

Everyone follows the household: a newcomer joins at the next swap, who leaves or is away has their area taken over at once by whoever has least. A temporary member is away from the day after their last one. "That was me" renames the guest in the order, the swaps and the turns. One person left has every area, every week.

## Older apps and servers

An older app sees areas as weekly chores with somebody's name, due at the end of the week and never overdue. Done and skip close it for the week, handing it over swaps the two people, a new date is not taken, putting it away or deleting it takes it out of the plan. `GET /chores/current` answers the plan only when asked (`include=cleaning`), as an object `{chores, cleaning_plan}`; an older server ignores that and answers its list, and `/oauth/providers` says `cleaning_plan` where a plan can be made. Deploy the server first.
