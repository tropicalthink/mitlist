import '../models/activity_models.dart';
import 'calendar_days.dart';

/// One line of the feed and where it stands among what the same person did
/// in a row that day: the feed names them once, on the [first].
class ActivityLine {
  const ActivityLine(this.event, this.day,
      {required this.first, required this.last});

  final ActivityLogModel event;

  /// Midnight, on this device's clock.
  final DateTime day;
  final bool first;
  final bool last;
}

/// [events] (newest first) as the feed shows them. What a person added to or
/// ticked off one list is one line however many times they came back to it:
/// "Added 9 things to Groceries".
List<ActivityLine> activityLines(Iterable<ActivityLogModel> events) {
  final runs = <List<ActivityLogModel>>[];
  final days = <DateTime>[];
  for (final e in events) {
    final day = addDays(e.createdAt.toLocal(), 0);
    if (runs.isEmpty ||
        days.last != day ||
        runs.last.first.userId != e.userId) {
      runs.add([e]);
      days.add(day);
      continue;
    }
    final run = runs.last;
    final same = _pilesUp.contains(e.action)
        ? run
            .indexWhere((l) => l.action == e.action && l.entityId == e.entityId)
        : -1;
    if (same < 0) {
      run.add(e);
    } else {
      run[same] = run[same].countedAs(run[same].count + e.count);
    }
  }
  return [
    for (final (r, run) in runs.indexed)
      for (final (i, e) in run.indexed)
        ActivityLine(e, days[r], first: i == 0, last: i == run.length - 1),
  ];
}

const _pilesUp = {'list_item_added', 'list_item_checked'};
