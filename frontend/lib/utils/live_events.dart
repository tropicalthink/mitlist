import '../services/sse_service.dart';

/// What a live event says changed, for the parts of the app that read more
/// than one kind of thing.
extension LiveEventReach on SseEvent {
  /// Who lives in the household, or how someone there is shown: their name,
  /// their picture, their last day.
  bool get changesMembers => isResync || _memberEvents.contains(type);

  /// Something the activity feed has a line for. A note moved on the board
  /// has none.
  bool get changesFeed =>
      changesMembers ||
      changesChores ||
      _feedPrefixes.any(type.startsWith) ||
      _feedEvents.contains(type);

  /// Whose turn a chore is, or when, as the calendar, the widgets and the
  /// feed show it. A subtask ticked and a thanks change nothing there.
  bool get changesChores =>
      isResync ||
      type.startsWith('chore:') &&
          !type.startsWith('chore:subtask') &&
          type != 'chore:thanks';

  /// The household's money: expenses, balances or payments. The balances
  /// name the people in them, so a new name or a departure changes them too.
  bool get changesMoney =>
      changesMembers ||
      type.startsWith('expense:') ||
      type.startsWith('settlement:');

  /// The recipes the Kitchen tab lists. A cook changes none of them.
  bool get changesRecipes =>
      isResync || type.startsWith('recipe:') && type != 'recipe:cooked';

  /// What the household cooked. A recipe that is deleted takes its cooks
  /// with it.
  bool get changesCooks =>
      isResync || type == 'recipe:cooked' || type == 'recipe:deleted';

  /// The meals planned.
  bool get changesMeals => isResync || type.startsWith('meal_plan:');

  /// The household's repeating expenses.
  bool get changesRepeating =>
      isResync || type.startsWith('recurring_expense:');
}

const _memberEvents = {
  'member:joined',
  'member:left',
  'member:removed',
  'member:stay_changed',
  'member:updated',
};

const _feedPrefixes = [
  'expense:',
  'settlement:',
  'meal_plan:',
  'recipe:',
  'list:',
];

const _feedEvents = {
  'group:updated',
  'group:sections_changed',
  'pinwall:post_created',
  'pinwall:post_deleted',
};
