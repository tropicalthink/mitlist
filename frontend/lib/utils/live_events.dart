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
      _feedPrefixes.any(type.startsWith) ||
      _feedEvents.contains(type);

  /// The household's money: expenses, balances or payments. The balances
  /// name the people in them, so a new name or a departure changes them too.
  bool get changesMoney =>
      changesMembers ||
      type.startsWith('expense:') ||
      type.startsWith('settlement:');
}

const _memberEvents = {
  'member:joined',
  'member:left',
  'member:removed',
  'member:stay_changed',
  'member:updated',
};

const _feedPrefixes = [
  'chore:',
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
