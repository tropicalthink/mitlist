import 'dart:convert';

import '../models/notification_models.dart';
import 'calendar_days.dart';

/// One line of the inbox: a notification, or a day's news about one thing (a
/// list, the meal plan) as one.
class InboxLine {
  InboxLine(NotificationModel first) : of = [first];

  /// Newest first.
  final List<NotificationModel> of;

  NotificationModel get newest => of.first;

  /// What the line says: the newest one's words, over everything that was
  /// added that day and by everyone who added it.
  dynamic get data {
    if (of.length < 2) return newest.data;
    final newestData = notificationData(newest);
    final copy = newestData?['copy'];
    if (copy is! Map || copy['template'] != 'list_items_added') {
      return newest.data;
    }
    final params = [for (final n in of) _params(n)];
    if (params.any((p) => p['item_names'] is! String)) return newest.data;
    final people = {for (final p in params) p['actor_name']};
    final others = people.length - 1;
    return {
      ...newestData!,
      'copy': {
        ...copy,
        'params': {
          ...params.first,
          'item_names': {
            for (final p in params) ...(p['item_names'] as String).split(', '),
          }.join(', '),
          if (others > 0) 'other_actors': '$others',
        },
      },
    };
  }
}

/// [notifications] (newest first) as the inbox shows them: a day's news about
/// one thing stands once, where the newest of it does.
List<InboxLine> inboxLines(Iterable<NotificationModel> notifications) {
  final lines = <InboxLine>[];
  final said = <String, InboxLine>{};
  DateTime? day;
  for (final n in notifications) {
    final at = n.createdAt.toLocal();
    if (day == null || daysBetween(day, at) != 0) {
      day = at;
      said.clear();
    }
    final thing = _thing(n);
    if (thing != null && said[thing] != null) {
      said[thing]!.of.add(n);
      continue;
    }
    final line = InboxLine(n);
    lines.add(line);
    if (thing != null) said[thing] = line;
  }
  return lines;
}

/// What a notification is about when a second one the same day says nothing
/// more; null for news of its own.
String? _thing(NotificationModel n) => switch (n.type) {
      'list_item_added' || 'list_items_added_digest' => switch (
            notificationData(n)?['id']) {
          final String id => 'list:$id',
          _ => null,
        },
      'meal_plan_changed' => 'meals:${n.groupId}',
      _ => null,
    };

Map<dynamic, dynamic> _params(NotificationModel n) {
  final copy = notificationData(n)?['copy'];
  final params = copy is Map ? copy['params'] : null;
  return params is Map ? params : const {};
}

/// The payload of [n], which a server may have sent as text.
Map<String, dynamic>? notificationData(NotificationModel n) {
  final data = n.data;
  if (data is Map) return Map<String, dynamic>.from(data);
  if (data is! String) return null;
  try {
    final read = jsonDecode(data);
    return read is Map ? Map<String, dynamic>.from(read) : null;
  } catch (_) {
    return null;
  }
}
