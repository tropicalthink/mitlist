/// The moments of plan 072: what happened decides how big the answer is
/// (law 2), never where it happened.
library;

/// How big a moment's answer is.
enum MomentTier {
  /// Any press: its press state in the same frame, the selection haptic.
  touch,

  /// One thing finished by the person: the thing itself changes (drawn,
  /// settled, rolled), the light haptic on the motion's contact frame.
  done,

  /// A whole finished: one ink line under the whole, one line of words,
  /// the success haptic.
  closed,

  /// Someone else's mark reaching you: their ink arriving, their first name
  /// for a moment, no haptic (it was not your hand).
  together,

  /// A rare household first or anniversary, only on the pinwall board.
  keepsake,
}

/// When moments meet on one screen only one plays, in this order (law 10).
/// Lower index wins.
enum MomentPriority {
  error,
  undo,
  ownDone,
  threadEnd,
  closed,
  arrival,
  ripple,
  memory,
}

/// One moment. Each kind has a card in the catalogue (catalogue.dart)
/// answering what changed, for whom, why now and what is next; a kind
/// without one does not exist.
sealed class Moment {
  const Moment();

  /// The catalogue card's id.
  String get kind;

  MomentTier get tier;

  /// Where it stands when moments meet.
  MomentPriority get priority => switch (tier) {
        MomentTier.touch || MomentTier.done => MomentPriority.ownDone,
        MomentTier.closed => MomentPriority.closed,
        MomentTier.together => MomentPriority.arrival,
        MomentTier.keepsake => MomentPriority.memory,
      };

  /// Whether it says something in words: those share the words budget
  /// (Restraint: at most 3 a run, 5 a day per person).
  bool get speaks => false;

  /// A Closed line plays once per thing per day: the thing's key.
  String? get budgetKey => null;

  /// Whether a Closed moment plays the success haptic. A thread's end or a
  /// ripple told on a screen the person just opened has no finger under
  /// it: words, never a buzz.
  bool get buzzes => true;
}

/// A press: a chip, a tab, a row opened. The selection haptic, nothing else.
final class Touch extends Moment {
  const Touch();
  @override
  String get kind => 'touch';
  @override
  MomentTier get tier => MomentTier.touch;
}

/// The person ticked a line: the check drawn in their hand and ink, a faint
/// strike, the line settling to the ticked group.
final class ItemTicked extends Moment {
  const ItemTicked(this.itemId);
  final String itemId;
  @override
  String get kind => 'list.tick';
  @override
  MomentTier get tier => MomentTier.done;
}

/// The person added a line: it lands in its place.
final class ItemAdded extends Moment {
  const ItemAdded(this.itemId);
  final String itemId;
  @override
  String get kind => 'list.add';
  @override
  MomentTier get tier => MomentTier.done;
}

/// Several lines at once (pasted, dictated): one moment.
final class ItemsAdded extends Moment {
  const ItemsAdded(this.count);
  final int count;
  @override
  String get kind => 'list.add_several';
  @override
  MomentTier get tier => MomentTier.done;
}

/// The person dropped a line in a new place.
final class ItemMoved extends Moment {
  const ItemMoved();
  @override
  String get kind => 'list.reorder';
  @override
  MomentTier get tier => MomentTier.done;
}

/// The ticked lines were cleared away: they fall away, no words.
final class TickedCleared extends Moment {
  const TickedCleared(this.listId);
  final String listId;
  @override
  String get kind => 'list.clear_checked';
  @override
  MomentTier get tier => MomentTier.done;
}

/// Undo or redo: the same moment played backwards. Its toast plays the
/// haptic.
final class Undone extends Moment {
  const Undone();
  @override
  String get kind => 'list.undo';
  @override
  MomentTier get tier => MomentTier.done;
  @override
  MomentPriority get priority => MomentPriority.undo;
}

/// The last open line of a list was ticked (one by one, or Check all): an
/// ink line under the list and one line of words.
final class ListFinished extends Moment {
  const ListFinished(this.listId);
  final String listId;
  @override
  String get kind => 'list.finished';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  bool get speaks => true;
  @override
  String get budgetKey => 'list:$listId';
}

/// A shopping trip ended with things got.
final class TripFinished extends Moment {
  const TripFinished(this.listId);
  final String listId;
  @override
  String get kind => 'trip.finished';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  bool get speaks => true;
  @override
  String get budgetKey => 'trip:$listId';
}

/// A scanned page went onto a list.
final class ScanAdded extends Moment {
  const ScanAdded(this.listId);
  final String listId;
  @override
  String get kind => 'scan.added';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  bool get speaks => true;
}

/// A housemate ticked a line while the person looks: their stroke draws in
/// their ink, their first name beside it for a moment. No haptic.
final class HousemateTicked extends Moment {
  const HousemateTicked(this.itemId, this.userId);
  final String itemId;
  final String userId;
  @override
  String get kind => 'list.housemate_tick';
  @override
  MomentTier get tier => MomentTier.together;
}

/// A housemate added a line while the person looks: it grows in. No haptic.
final class HousemateAdded extends Moment {
  const HousemateAdded(this.itemId, this.userId);
  final String itemId;
  final String userId;
  @override
  String get kind => 'list.housemate_add';
  @override
  MomentTier get tier => MomentTier.together;
}

/// Someone moved in: their ink in the roster. The one housemate moment
/// that keeps its buzz (owner, D-84).
final class HousemateJoined extends Moment {
  const HousemateJoined(this.userId);
  final String userId;
  @override
  String get kind => 'household.joined';
  @override
  MomentTier get tier => MomentTier.together;
}

/// The person marked a chore's turn done: stamped in their ink, the next
/// person's colour sliding into the slot.
final class ChoreDone extends Moment {
  const ChoreDone(this.choreId);
  final String choreId;
  @override
  String get kind => 'chore.done';
  @override
  MomentTier get tier => MomentTier.done;
}

/// Every turn due this week is done: one ink line over the queue and one
/// line of words.
final class ChoresWeekDone extends Moment {
  const ChoresWeekDone(this.groupId, this.week);
  final String groupId;

  /// The week's first day, as the budget key: once a week, not once a day.
  final String week;
  @override
  String get kind => 'chore.week_done';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  bool get speaks => true;
  @override
  String get budgetKey => 'chores_week:$groupId:$week';
}

/// A housemate marked a chore done while the person looks: their stroke on
/// the row, their first name for a moment. No haptic.
final class HousemateChoreDone extends Moment {
  const HousemateChoreDone(this.choreId, this.userId);
  final String choreId;
  final String userId;
  @override
  String get kind => 'chore.housemate_done';
  @override
  MomentTier get tier => MomentTier.together;
}

/// The person saved an expense: its amount rolls into the balance.
final class ExpenseSaved extends Moment {
  const ExpenseSaved();
  @override
  String get kind => 'expense.saved';
  @override
  MomentTier get tier => MomentTier.done;
}

/// The person's balance reached zero during this visit: it rolls to
/// nothing, the two inks meet in the bar, one line of words.
final class BalanceEven extends Moment {
  const BalanceEven(this.groupId, this.withUserId);
  final String groupId;

  /// The one person they were even with, or null for several.
  final String? withUserId;
  @override
  String get kind => 'balance.even';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  bool get speaks => true;
  @override
  String get budgetKey => 'even:$groupId:${withUserId ?? '*'}';
}

/// A housemate's payment to the person arrived (they recorded it, or
/// confirmed the one the person recorded): their ink, their name. No
/// haptic.
final class PaymentArrived extends Moment {
  const PaymentArrived(this.settlementId, this.userId);
  final String settlementId;
  final String userId;
  @override
  String get kind => 'payment.arrived';
  @override
  MomentTier get tier => MomentTier.together;
}

/// Cook mode finished: the recipe gets its cooked mark, drawn in the cook's
/// hand, dated.
final class RecipeCooked extends Moment {
  const RecipeCooked(this.recipeId);
  final String recipeId;
  @override
  String get kind => 'cook.finished';
  @override
  MomentTier get tier => MomentTier.done;
}

/// What the house remembers about the recipe just cooked: the first time
/// anyone made it here, or a round number of times. One line, the lowest
/// in a collision.
final class CookRemembered extends Moment {
  const CookRemembered(this.recipeId, this.times);
  final String recipeId;

  /// How many times the household has cooked it now (1: the first).
  final int times;
  @override
  String get kind => 'cook.memory';
  @override
  MomentTier get tier => MomentTier.done;
  @override
  MomentPriority get priority => MomentPriority.memory;
  @override
  bool get speaks => true;
  @override
  String get budgetKey => 'cook:$recipeId:$times';
}

/// A planned meal marked cooked: the mark stamped in the person's ink.
final class MealCooked extends Moment {
  const MealCooked(this.mealPlanId);
  final String mealPlanId;
  @override
  String get kind => 'plan.cooked';
  @override
  MomentTier get tier => MomentTier.done;
}

/// Every dinner from today to the week's end is planned: one ink line under
/// the week and one line of words.
final class DinnersPlanned extends Moment {
  const DinnersPlanned(this.groupId, this.week);
  final String groupId;

  /// The week's first day: once a week, not once a day.
  final String week;
  @override
  String get kind => 'plan.week_full';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  bool get speaks => true;
  @override
  String get budgetKey => 'plan_week:$groupId:$week';
}

/// A rare household first or anniversary, pinned on the pinwall board.
final class Keepsake extends Moment {
  const Keepsake(this.id);
  final String id;
  @override
  String get kind => 'pinwall.keepsake';
  @override
  MomentTier get tier => MomentTier.keepsake;
  @override
  bool get speaks => true;
  @override
  String get budgetKey => 'keepsake:$id';
}

/// The person pinned a note: it drops onto the board (or Home's wall) on
/// the settle spring and "Pinned." shows at its foot for a moment, in their
/// ink. The light haptic as it lands. The words share the budget: past it,
/// the note just lands.
final class NotePinned extends Moment {
  const NotePinned(this.postId);
  final String postId;
  @override
  String get kind => 'pinwall.pin';
  @override
  MomentTier get tier => MomentTier.done;
  @override
  bool get speaks => true;
}

/// The person let go of a note in a new place on the board: it settles
/// there, its pin in their ink, the light haptic as it comes to rest. The
/// place is saved on the drop, never while dragging.
final class NoteMoved extends Moment {
  const NoteMoved(this.postId);
  final String postId;
  @override
  String get kind => 'pinwall.move';
  @override
  MomentTier get tier => MomentTier.done;
}

/// A housemate pinned a note while the board is open: it drops on with its
/// pin in their ink and "Sam pinned this." at its foot for a moment. No
/// haptic.
final class HousematePinned extends Moment {
  const HousematePinned(this.postId, this.userId);
  final String postId;
  final String userId;
  @override
  String get kind => 'pinwall.housemate_pin';
  @override
  MomentTier get tier => MomentTier.together;
}

/// A housemate moved a note while the board is open: it glides to where
/// they put it, its pin in their ink, "Sam moved this." for a moment. No
/// haptic.
final class HousemateMovedNote extends Moment {
  const HousemateMovedNote(this.postId, this.userId);
  final String postId;
  final String userId;
  @override
  String get kind => 'pinwall.housemate_move';
  @override
  MomentTier get tier => MomentTier.together;
}

/// The end of a thread (plan 072, law 8), told on the screen of the thing it
/// started from, once, the first time that screen shows it. No haptic: the
/// hand that made it true was somewhere else.
abstract final class ThreadEnd extends Moment {
  const ThreadEnd();
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  MomentPriority get priority => MomentPriority.threadEnd;
  @override
  bool get speaks => true;
  @override
  bool get buzzes => false;
}

/// Every line on the lists for a planned meal is ticked: the meal's card
/// gets an ink check and, once, "Everything for Thursday's curry is in."
final class MealAllIn extends ThreadEnd {
  const MealAllIn(this.mealPlanId);
  final String mealPlanId;
  @override
  String get kind => 'thread.meal_in';
  @override
  String get budgetKey => 'meal_in:$mealPlanId';
}

/// The morning after a cook with more servings than people home, the plan
/// offers the leftovers for lunch, once.
final class LeftoversOffered extends ThreadEnd {
  const LeftoversOffered(this.cookId);
  final String cookId;
  @override
  String get kind => 'thread.leftovers';
  @override
  String get budgetKey => 'leftovers:$cookId';
}

/// A shop's expense, made from its list, is in the balance: Money rolls
/// from where it was to where it is the next time it is opened, with the
/// shop named under it.
final class ShopInBalance extends ThreadEnd {
  const ShopInBalance(this.expenseId);
  final String expenseId;
  @override
  String get kind => 'thread.shop_balance';
  @override
  String get budgetKey => 'shop:$expenseId';
}

/// A receipt became an expense and ticked the lines it covered: one line
/// for the whole, not one per part.
final class ReceiptApplied extends ThreadEnd {
  const ReceiptApplied();
  @override
  String get kind => 'thread.receipt';
}

/// Back from time away during which their turns were passed on: Chores
/// says, once, "Your turns are yours again." ([key] names that time away).
final class AwayBack extends ThreadEnd {
  const AwayBack(this.key);
  final String key;
  @override
  String get kind => 'thread.away_back';
  @override
  String get budgetKey => key;
}

/// A change to the whole household told once in one feature it changes
/// (plan 072, law 9), in that feature's words, the first visit after it.
final class RippleTold extends Moment {
  const RippleTold(this.rippleId, this.feature);
  final String rippleId;

  /// The feature's name (`RippleFeature.name`).
  final String feature;
  @override
  String get kind => 'ripple.told';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  MomentPriority get priority => MomentPriority.ripple;
  @override
  bool get speaks => true;
  @override
  bool get buzzes => false;
  @override
  String get budgetKey => 'ripple:$rippleId:$feature';
}

/// "That was me" merged a guest into someone (plan 072, thread 9): the
/// guest's marks cloud into the person's ink, told once per feature on its
/// next visit, seen happening, then settled. No words (the feed says it),
/// no haptic (nobody's hand here made it).
final class MarksReInked extends Moment {
  const MarksReInked(this.rippleId, this.feature);
  final String rippleId;

  /// The feature's name (`RippleFeature.name`).
  final String feature;
  @override
  String get kind => 'household.reinked';
  @override
  MomentTier get tier => MomentTier.closed;
  @override
  MomentPriority get priority => MomentPriority.ripple;
  @override
  bool get buzzes => false;
  @override
  String get budgetKey => 'reink:$rippleId:$feature';
}

/// Every concrete moment once, for the catalogue's completeness test.
const List<Moment> momentSamples = [
  Touch(),
  ItemTicked('i'),
  ItemAdded('i'),
  ItemsAdded(2),
  ItemMoved(),
  TickedCleared('l'),
  Undone(),
  ListFinished('l'),
  TripFinished('l'),
  ScanAdded('l'),
  HousemateTicked('i', 'u'),
  HousemateAdded('i', 'u'),
  HousemateJoined('u'),
  ChoreDone('c'),
  ChoresWeekDone('g', '2026-12-14'),
  HousemateChoreDone('c', 'u'),
  ExpenseSaved(),
  BalanceEven('g', 'u'),
  PaymentArrived('s', 'u'),
  RecipeCooked('r'),
  CookRemembered('r', 5),
  MealCooked('m'),
  DinnersPlanned('g', '2026-12-14'),
  Keepsake('k'),
  NotePinned('p'),
  NoteMoved('p'),
  HousematePinned('p', 'u'),
  HousemateMovedNote('p', 'u'),
  MealAllIn('m'),
  LeftoversOffered('c'),
  ShopInBalance('e'),
  ReceiptApplied(),
  RippleTold('r', 'chores'),
  MarksReInked('r', 'lists'),
];
