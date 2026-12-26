class ActivityLogModel {
  final String id;
  final String groupId;
  final String? userId;
  final String? userName;
  final String action;
  final String entityType;
  final String entityId;
  final String? title;
  final String? context;
  final dynamic metadata;

  /// What an `expense_edited` event changed: `changed` (field names),
  /// `amount_before`, `amount_after` (minor units), `currency` and, when
  /// the edit changed it, `currency_before`.
  final Map<String, dynamic>? change;
  final DateTime createdAt;

  /// Minor units of [currency]: an `expense_deleted` or a settlement event.
  final int? amount;
  final String? currency;

  /// The other person of a payment or a handed-on chore turn.
  final String? targetUserId;
  final String? targetUserName;

  /// The day a rescheduled chore turn moved to.
  final DateTime? dueAt;

  /// How many events a merged line stands for ("Added 8 things to
  /// Groceries"); 1 for a single event.
  final int count;

  const ActivityLogModel({
    required this.id,
    required this.groupId,
    this.userId,
    this.userName,
    required this.action,
    required this.entityType,
    required this.entityId,
    this.title,
    this.context,
    this.metadata,
    this.change,
    required this.createdAt,
    this.amount,
    this.currency,
    this.targetUserId,
    this.targetUserName,
    this.dueAt,
    this.count = 1,
  });

  factory ActivityLogModel.fromJson(Map<String, dynamic> json) =>
      ActivityLogModel(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        userId: json['user_id'] as String?,
        userName: json['user_name'] as String?,
        action:
            json['action'] as String? ?? json['type'] as String? ?? 'unknown',
        entityType: json['entity_type'] as String? ?? 'event',
        entityId: json['entity_id'] as String? ?? json['id'] as String,
        title: json['title'] as String?,
        context: json['context'] as String?,
        metadata: json['metadata'],
        change: json['change'] is Map
            ? (json['change'] as Map).cast<String, dynamic>()
            : null,
        createdAt: DateTime.parse(json['created_at'] as String),
        amount: (json['amount'] as num?)?.toInt(),
        currency: json['currency'] as String?,
        targetUserId: json['target_user_id'] as String?,
        targetUserName: json['target_user_name'] as String?,
        dueAt: json['due_at'] is String
            ? DateTime.tryParse(json['due_at'] as String)
            : null,
        count: ((json['count'] as num?)?.toInt() ?? 1).clamp(1, 1 << 30),
      );

  /// This line standing for [count] things.
  ActivityLogModel countedAs(int count) =>
      ActivityLogModel.fromJson({...toJson(), 'count': count});

  /// The event as [ActivityLogModel.fromJson] reads it back (Home's saved
  /// copy keeps every field, so a line reads the same offline).
  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'user_id': userId,
        'user_name': userName,
        'action': action,
        'entity_type': entityType,
        'entity_id': entityId,
        'title': title,
        'context': context,
        'metadata': metadata,
        if (change != null) 'change': change,
        'created_at': createdAt.toIso8601String(),
        if (amount != null) 'amount': amount,
        if (currency != null) 'currency': currency,
        if (targetUserId != null) 'target_user_id': targetUserId,
        if (targetUserName != null) 'target_user_name': targetUserName,
        if (dueAt != null) 'due_at': dueAt!.toIso8601String(),
        if (count > 1) 'count': count,
      };
}

/// A page of the household feed and where the next one starts (null at the
/// end).
class ActivityPage {
  final List<ActivityLogModel> events;
  final String? nextBefore;

  const ActivityPage({required this.events, this.nextBefore});
}
