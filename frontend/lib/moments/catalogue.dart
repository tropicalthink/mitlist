import 'package:flutter/foundation.dart';

import 'moment.dart';

/// One moment's card (plan 072, law 10): a moment that cannot answer all
/// four questions does not exist. Kept next to the code so a new action
/// cannot ship without a tier (test/moments/catalogue_test.dart).
@immutable
class MomentCard {
  const MomentCard({
    required this.kind,
    required this.tier,
    required this.what,
    required this.forWhom,
    required this.whyNow,
    required this.next,
    required this.where,
  });

  final String kind;
  final MomentTier tier;

  /// What changed, in one line.
  final String what;

  /// The person who acted, the people it affects, or both.
  final String forWhom;

  /// Why this instant and this screen.
  final String whyNow;

  /// Nothing, or the one next step.
  final String next;

  /// Where it plays.
  final String where;
}

/// Every moment, built (moment.dart) and planned (later phases of plan
/// 072). English, for the people building it: none of it is shown.
const List<MomentCard> momentCatalogue = [
  MomentCard(
    kind: 'touch',
    tier: MomentTier.touch,
    what: 'A press landed.',
    forWhom: 'The person pressing.',
    whyNow: 'The finger is on it now.',
    next: 'Nothing.',
    where: 'Every tab: chips, tabs, rows, menus',
  ),
  MomentCard(
    kind: 'list.tick',
    tier: MomentTier.done,
    what: 'A line is ticked off.',
    forWhom:
        'The person who ticked it; the line keeps their ink for the household.',
    whyNow: 'The box is under their finger.',
    next: 'Nothing: the line settles into the ticked group.',
    where: 'Lists, cold start, shopping trip',
  ),
  MomentCard(
    kind: 'list.add',
    tier: MomentTier.done,
    what: 'A line is on the list.',
    forWhom: 'The person adding.',
    whyNow: 'They pressed enter or a staple.',
    next: 'Nothing: the add line is ready for the next one.',
    where: 'Lists, cold start',
  ),
  MomentCard(
    kind: 'list.add_several',
    tier: MomentTier.done,
    what: 'Several lines are on the list at once.',
    forWhom: 'The person adding.',
    whyNow: 'A pasted or dictated block was read as lines.',
    next: 'Nothing.',
    where: 'Lists',
  ),
  MomentCard(
    kind: 'list.reorder',
    tier: MomentTier.done,
    what: 'A line has a new place.',
    forWhom: 'The person dragging.',
    whyNow: 'They let go.',
    next: 'Nothing.',
    where: 'Lists',
  ),
  MomentCard(
    kind: 'list.clear_checked',
    tier: MomentTier.done,
    what: 'The ticked lines are gone.',
    forWhom: 'The person clearing.',
    whyNow: 'They asked for it.',
    next: 'Nothing.',
    where: 'Lists',
  ),
  MomentCard(
    kind: 'list.undo',
    tier: MomentTier.done,
    what: 'The last change is taken back.',
    forWhom: 'The person who made it.',
    whyNow: 'They pressed undo.',
    next: 'Redo.',
    where: 'Lists',
  ),
  MomentCard(
    kind: 'list.finished',
    tier: MomentTier.closed,
    what: 'Nothing is left on the list.',
    forWhom: 'Everyone who ticked something on it.',
    whyNow: 'The last open line was just ticked.',
    next: 'Split this shop, when lines had prices.',
    where: 'Lists, cold start',
  ),
  MomentCard(
    kind: 'trip.finished',
    tier: MomentTier.closed,
    what: 'The shop is done.',
    forWhom: 'The person shopping and whoever ticked with them.',
    whyNow: 'They finished the trip.',
    next: 'Add the expense, when lines had prices.',
    where: 'Shopping trip',
  ),
  MomentCard(
    kind: 'scan.added',
    tier: MomentTier.closed,
    what: 'A scanned page went onto a list.',
    forWhom: 'The person scanning.',
    whyNow: 'They confirmed the lines.',
    next: 'Nothing.',
    where: 'Scanner review',
  ),
  MomentCard(
    kind: 'list.housemate_tick',
    tier: MomentTier.together,
    what: 'A housemate ticked a line.',
    forWhom: 'Everyone looking at the list.',
    whyNow: 'Their tick arrived while the list is open.',
    next: 'Nothing.',
    where: 'Lists',
  ),
  MomentCard(
    kind: 'list.housemate_add',
    tier: MomentTier.together,
    what: 'A housemate added a line.',
    forWhom: 'Everyone looking at the list.',
    whyNow: 'Their line arrived while the list is open.',
    next: 'Nothing.',
    where: 'Lists',
  ),
  MomentCard(
    kind: 'household.joined',
    tier: MomentTier.together,
    what: 'Someone moved in: their ink is seen for the first time.',
    forWhom: 'Everyone in the household.',
    whyNow: 'They joined while the list is open, or the list is the first one '
        'opened since.',
    next: 'Nothing.',
    where: 'Lists: the people line (the one buzz, D-84); a ring in their ink '
        'on household settings and the who\'s-around card',
  ),
  MomentCard(
    kind: 'household.reinked',
    tier: MomentTier.closed,
    what: "A guest's marks are someone's now (\"That was me\").",
    forWhom: 'The person, and everyone who saw the guest\'s marks.',
    whyNow: 'The first visit to each feature after the merge.',
    next: 'Nothing.',
    where: 'Lists, Chores, Money, Home feed, Kitchen, Calendar, household '
        'settings',
  ),
  MomentCard(
    kind: 'pinwall.keepsake',
    tier: MomentTier.keepsake,
    what: 'The household reached a first or an anniversary.',
    forWhom: 'The household.',
    whyNow: 'The day it became true.',
    next: 'Nothing.',
    where: 'Pinwall board only',
  ),
  MomentCard(
    kind: 'pinwall.pin',
    tier: MomentTier.done,
    what: 'A note is on the board.',
    forWhom: 'The person who pinned it.',
    whyNow: 'They pinned it; it lands where they are looking.',
    next: 'Nothing.',
    where: 'Pinwall board, Home\'s wall',
  ),
  MomentCard(
    kind: 'pinwall.move',
    tier: MomentTier.done,
    what: 'A note has a new place on the board.',
    forWhom: 'The person who moved it; its pin keeps their ink.',
    whyNow: 'They let go of it.',
    next: 'Nothing.',
    where: 'Pinwall board (the free board on a bigger screen)',
  ),
  MomentCard(
    kind: 'pinwall.housemate_pin',
    tier: MomentTier.together,
    what: 'A housemate pinned a note.',
    forWhom: 'Everyone looking at the board.',
    whyNow: 'Their note arrived while the board is open.',
    next: 'Nothing.',
    where: 'Pinwall board',
  ),
  MomentCard(
    kind: 'pinwall.housemate_move',
    tier: MomentTier.together,
    what: 'A housemate moved a note.',
    forWhom: 'Everyone looking at the board.',
    whyNow: 'Their move arrived while the board is open.',
    next: 'Nothing.',
    where: 'Pinwall board (the free board on a bigger screen)',
  ),
  MomentCard(
    kind: 'chore.done',
    tier: MomentTier.done,
    what: 'A turn is done.',
    forWhom: 'The person who did it and the next one on the rota.',
    whyNow: 'They marked it done.',
    next: 'Nothing.',
    where: 'Chores, Home',
  ),
  MomentCard(
    kind: 'chore.housemate_done',
    tier: MomentTier.together,
    what: 'A housemate did a chore.',
    forWhom: 'Everyone looking at the chores.',
    whyNow: 'Their turn arrived done while the queue is open.',
    next: 'Nothing.',
    where: 'Chores',
  ),
  MomentCard(
    kind: 'chore.week_done',
    tier: MomentTier.closed,
    what: 'Every chore of the week is done.',
    forWhom: 'The household.',
    whyNow: 'The last one was just done.',
    next: 'Nothing.',
    where: 'Chores',
  ),
  MomentCard(
    kind: 'expense.saved',
    tier: MomentTier.done,
    what: 'An expense is in the balance.',
    forWhom: 'The payer and everyone in the split.',
    whyNow: 'They saved it.',
    next: 'Nothing.',
    where: 'Money',
  ),
  MomentCard(
    kind: 'balance.even',
    tier: MomentTier.closed,
    what: 'Two people are even.',
    forWhom: 'The two of them.',
    whyNow: 'The payment that evened it was confirmed.',
    next: 'Nothing.',
    where: 'Money',
  ),
  MomentCard(
    kind: 'payment.arrived',
    tier: MomentTier.together,
    what: 'A housemate paid you.',
    forWhom: 'The person paid.',
    whyNow: 'The payment arrived.',
    next: 'Confirm it.',
    where: 'Money, Home',
  ),
  MomentCard(
    kind: 'cook.finished',
    tier: MomentTier.done,
    what: 'A recipe was cooked.',
    forWhom: 'The cook and the household.',
    whyNow: 'Cook mode ended.',
    next: 'Nothing.',
    where: 'Kitchen',
  ),
  MomentCard(
    kind: 'plan.week_full',
    tier: MomentTier.closed,
    what: 'Every dinner to Sunday is planned.',
    forWhom: 'The household.',
    whyNow: 'The last free dinner was just planned.',
    next: 'Shop for this week.',
    where: 'Kitchen',
  ),
  MomentCard(
    kind: 'cook.memory',
    tier: MomentTier.done,
    what:
        'The first time anyone made this recipe here, or a round number of times.',
    forWhom: 'The cook; it is about the recipe, never them.',
    whyNow: 'The cook was just recorded and the count is known to be true.',
    next: 'Nothing.',
    where: 'Cook mode, finished',
  ),
  MomentCard(
    kind: 'plan.cooked',
    tier: MomentTier.done,
    what: 'A planned meal was cooked.',
    forWhom: 'The person who marked it; the mark keeps their ink.',
    whyNow: 'They marked it cooked.',
    next: 'Nothing.',
    where: 'Meal plan',
  ),
  MomentCard(
    kind: 'member.merged',
    tier: MomentTier.closed,
    what: 'A lost guest is the person again.',
    forWhom: 'The household.',
    whyNow: 'The merge happened.',
    next: 'Nothing.',
    where: 'Household',
  ),
  MomentCard(
    kind: 'thread.meal_in',
    tier: MomentTier.closed,
    what: 'Every list line for a planned meal is ticked.',
    forWhom: 'Whoever cooks it and the household eating it.',
    whyNow: 'The meal plan is open for the first time since it became true.',
    next: 'Nothing: the check stays on the meal.',
    where: 'Kitchen: the meal plan day card',
  ),
  MomentCard(
    kind: 'thread.leftovers',
    tier: MomentTier.closed,
    what: 'Last night cooked more servings than people were home.',
    forWhom: 'The household.',
    whyNow: 'The next morning, on the plan, while lunch is free.',
    next: 'Plan the leftovers for lunch.',
    where: 'Kitchen: the meal plan, today',
  ),
  MomentCard(
    kind: 'thread.shop_balance',
    tier: MomentTier.closed,
    what:
        "A shop's expense, made from its list or the shopping trip, moved the balance.",
    forWhom: 'The person who split the shop.',
    whyNow: 'Money is opened for the first time since.',
    next: 'Nothing.',
    where: 'Money: the balance',
  ),
  MomentCard(
    kind: 'thread.receipt',
    tier: MomentTier.closed,
    what: 'A receipt became an expense and ticked what it covered.',
    forWhom: 'The person who scanned it.',
    whyNow: 'The expense was just saved.',
    next: 'Nothing.',
    where: 'Money: under the balance',
  ),
  MomentCard(
    kind: 'thread.away_back',
    tier: MomentTier.closed,
    what: 'Time away that passed turns on is over.',
    forWhom: 'The person who was away.',
    whyNow:
        'Chores is opened for the first time since, or they said they are back.',
    next: 'Nothing.',
    where: 'Chores: the away line',
  ),
  MomentCard(
    kind: 'ripple.told',
    tier: MomentTier.closed,
    what: 'Someone joined, left or went away, and this feature changed.',
    forWhom: 'Everyone else in the household.',
    whyNow: 'The first visit to the feature after the change.',
    next: 'Nothing.',
    where: 'Chores, Money, Lists (who joined)',
  ),
];

/// The card of [kind], or null.
MomentCard? momentCardFor(String kind) {
  for (final card in momentCatalogue) {
    if (card.kind == kind) return card;
  }
  return null;
}
