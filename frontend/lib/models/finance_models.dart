import '../utils/json_int64.dart';

class Expense {
  final String id;
  final String groupId;
  final String payerId;
  final int amount;
  final int baseAmount;
  final double fxRate;
  final String description;
  final String category;
  final String currency;
  final String notes;
  final DateTime date;
  final DateTime createdAt;

  /// Server's last-modified stamp, kept so an offline edit can send the base it
  /// was made against (`expected_updated_at`) and the server can reject a
  /// clobber instead of silently accepting it. Null for a row created locally
  /// that the server has not confirmed yet — there is no server version to
  /// conflict with.
  final DateTime? updatedAt;

  /// Who owes what of this expense, in the household currency. The server
  /// sends them with the expense list, a create and an edit; the app works
  /// them out for a write it has not sent yet. Null when not known (an
  /// older server's list).
  final List<Split>? splits;

  /// Who added it when that was not its payer (D-82: they may delete it
  /// too). Null otherwise, for older expenses, and from an older server.
  final String? createdBy;

  const Expense({
    required this.id,
    required this.groupId,
    required this.payerId,
    required this.amount,
    required this.baseAmount,
    this.fxRate = 1.0,
    required this.description,
    required this.category,
    required this.currency,
    this.notes = '',
    required this.date,
    required this.createdAt,
    this.updatedAt,
    this.splits,
    this.createdBy,
  });

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        payerId: json['payer_id'] as String,
        amount: parseJsonInt64(json['amount'], fieldName: 'amount'),
        baseAmount: json['base_amount'] == null
            ? parseJsonInt64(json['amount'], fieldName: 'amount')
            : parseJsonInt64(json['base_amount'], fieldName: 'base_amount'),
        fxRate: (json['fx_rate'] as num?)?.toDouble() ?? 1.0,
        description: json['description'] as String,
        category: json['category'] as String? ?? 'other',
        currency: json['currency'] as String? ?? 'USD',
        notes: json['notes'] as String? ?? '',
        date: DateTime.parse(json['date'] as String),
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: json['updated_at'] == null
            ? null
            : DateTime.parse(json['updated_at'] as String),
        splits: (json['splits'] as List?)
            ?.map((s) => Split.fromJson(s as Map<String, dynamic>))
            .toList(),
        createdBy: json['created_by'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'payer_id': payerId,
        'amount': amount,
        'base_amount': baseAmount,
        'fx_rate': fxRate,
        'description': description,
        'category': category,
        'currency': currency,
        'notes': notes,
        'date': date.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
        if (splits != null) 'splits': [for (final s in splits!) s.toJson()],
        if (createdBy != null) 'created_by': createdBy,
      };

  /// What this expense means for [userId], with the balance's own math: the
  /// payer is credited the whole (household-currency) amount and everyone
  /// owes their split. Positive: they lent that much; negative: they owe it;
  /// 0: not involved or even. Null when the splits are not known.
  /// Whether [userId]'s money is in this expense: they paid it or share it.
  /// Null when the split is not known (an older server's list). With
  /// `household_seniority` (D-82) only they may delete it or change its split.
  bool? involves(String userId) {
    if (payerId == userId) return true;
    final splits = this.splits;
    if (splits == null) return null;
    return splits.any((s) => s.userId == userId);
  }

  /// Whether [userId] may delete it without an admin (D-82): someone whose
  /// money is in it, or whoever added it. Null when the split is not known
  /// and they did not add it: the server decides.
  bool? deletableBy(String userId) {
    if (createdBy == userId) return true;
    return involves(userId);
  }

  int? netFor(String userId) {
    final splits = this.splits;
    if (splits == null) return null;
    final owed = splits
        .where((s) => s.userId == userId)
        .fold<int>(0, (sum, s) => sum + s.amount);
    final paid = payerId == userId ? baseAmount : 0;
    return paid - owed;
  }
}

enum SettlementStatus {
  pending,
  confirmed,
  declined;

  static SettlementStatus fromApi(String? value) => switch (value) {
        'confirmed' => SettlementStatus.confirmed,
        'declined' => SettlementStatus.declined,
        _ => SettlementStatus.pending,
      };
}

class Settlement {
  final String id;
  final String groupId;
  final String fromUserId;
  final String toUserId;
  final int amount;
  final SettlementStatus status;
  final String createdBy;
  final DateTime? respondedAt;
  final DateTime createdAt;

  /// Confirmed on this device while the balances it has do not count it yet
  /// (the answer is on its way, or their next read is). On the device only.
  final bool uncounted;

  const Settlement({
    required this.id,
    required this.groupId,
    required this.fromUserId,
    required this.toUserId,
    required this.amount,
    required this.status,
    required this.createdBy,
    this.respondedAt,
    required this.createdAt,
    this.uncounted = false,
  });

  /// Whether a debt between the two is already dealt with by this payment,
  /// though the balances still show it: suggesting it again would have them
  /// pay twice.
  bool get coversDebt => status == SettlementStatus.pending || uncounted;

  /// This payment, [uncounted] or not.
  Settlement withUncounted(bool uncounted) => Settlement(
        id: id,
        groupId: groupId,
        fromUserId: fromUserId,
        toUserId: toUserId,
        amount: amount,
        status: status,
        createdBy: createdBy,
        respondedAt: respondedAt,
        createdAt: createdAt,
        uncounted: uncounted,
      );

  /// The participant who must approve — the one who didn't record it.
  String get counterpartyId => createdBy == fromUserId ? toUserId : fromUserId;

  factory Settlement.fromJson(Map<String, dynamic> json) => Settlement(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        fromUserId: json['from_user_id'] as String,
        toUserId: json['to_user_id'] as String,
        amount: parseJsonInt64(json['amount'], fieldName: 'amount'),
        status: SettlementStatus.fromApi(json['status'] as String?),
        createdBy: (json['created_by'] as String?) ?? '',
        respondedAt: json['responded_at'] == null
            ? null
            : DateTime.parse(json['responded_at'] as String),
        createdAt: DateTime.parse(json['created_at'] as String),
        uncounted: json['uncounted'] == true,
      );

  /// Inverse of [fromJson], for the offline settlements cache.
  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'from_user_id': fromUserId,
        'to_user_id': toUserId,
        'amount': amount,
        'status': status.name,
        'created_by': createdBy,
        'responded_at': respondedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        if (uncounted) 'uncounted': true,
      };

  /// True while this settlement exists only in the local outbox. Such a row
  /// must never be sent to the server by id — there is nothing there yet.
  bool get isLocal => id.startsWith('local-');
}

class BalanceEntry {
  final String userId;
  final String displayName;
  final int paid;
  final int owed;
  final int total;

  const BalanceEntry({
    required this.userId,
    required this.displayName,
    required this.paid,
    required this.owed,
    required this.total,
  });

  factory BalanceEntry.fromJson(Map<String, dynamic> json) => BalanceEntry(
        userId: json['user_id'] as String,
        displayName:
            json['display_name'] as String? ?? json['user_id'] as String,
        paid: parseJsonInt64(json['paid'], fieldName: 'paid'),
        owed: parseJsonInt64(json['owed'], fieldName: 'owed'),
        total: parseJsonInt64(json['total'], fieldName: 'total'),
      );
}

class ReimbursementSuggestion {
  final String fromUserId;
  final String fromDisplayName;
  final String toUserId;
  final String toDisplayName;
  final int amount;

  const ReimbursementSuggestion({
    required this.fromUserId,
    required this.fromDisplayName,
    required this.toUserId,
    required this.toDisplayName,
    required this.amount,
  });

  factory ReimbursementSuggestion.fromJson(Map<String, dynamic> json) =>
      ReimbursementSuggestion(
        fromUserId: json['from_user_id'] as String,
        fromDisplayName: json['from_display_name'] as String? ??
            json['from_user_id'] as String,
        toUserId: json['to_user_id'] as String,
        toDisplayName:
            json['to_display_name'] as String? ?? json['to_user_id'] as String,
        amount: parseJsonInt64(json['amount'], fieldName: 'amount'),
      );
}

class FinanceSummary {
  final List<BalanceEntry> balances;
  final List<ReimbursementSuggestion> reimbursements;

  const FinanceSummary({
    required this.balances,
    required this.reimbursements,
  });

  factory FinanceSummary.fromJson(Map<String, dynamic> json) => FinanceSummary(
        balances: ((json['balances'] as List?) ?? const [])
            .map((j) =>
                BalanceEntry.fromJson((j as Map).cast<String, dynamic>()))
            .toList(),
        reimbursements: ((json['reimbursements'] as List?) ?? const [])
            .map((j) => ReimbursementSuggestion.fromJson(
                (j as Map).cast<String, dynamic>()))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'balances': balances
            .map((b) => {
                  'user_id': b.userId,
                  'display_name': b.displayName,
                  'paid': b.paid,
                  'owed': b.owed,
                  'total': b.total,
                })
            .toList(),
        'reimbursements': reimbursements
            .map((r) => {
                  'from_user_id': r.fromUserId,
                  'from_display_name': r.fromDisplayName,
                  'to_user_id': r.toUserId,
                  'to_display_name': r.toDisplayName,
                  'amount': r.amount,
                })
            .toList(),
      };
}

class CreateExpenseRequest {
  final String groupId;
  final String payerId;
  final int amount;
  final int baseAmount;
  final double fxRate;
  final String description;
  final String category;
  final String currency;
  final String notes;
  final DateTime date;
  final List<String> splitUserIds;
  final String splitMode;
  final List<CreateExpenseSplitRequest> splits;

  /// The list lines a shopping trip charged in this expense (plans/072):
  /// the server marks them as charged in it, as "Generate expense" does,
  /// which links the expense to their lists. Sent only to a server that says
  /// `trip_expense_lists` (the sheet decides); lines still made only on this
  /// device are left out when it goes.
  final List<String> listItemIds;

  const CreateExpenseRequest({
    required this.groupId,
    required this.payerId,
    required this.amount,
    required this.baseAmount,
    this.fxRate = 1.0,
    required this.description,
    this.category = 'other',
    this.currency = 'USD',
    this.notes = '',
    required this.date,
    this.splitUserIds = const [],
    this.splitMode = 'equal',
    this.splits = const [],
    this.listItemIds = const [],
  });

  Map<String, dynamic> toJson() => {
        'group_id': groupId,
        'payer_id': payerId,
        'amount': amount,
        'base_amount': baseAmount,
        'fx_rate': fxRate,
        'description': description,
        'category': category,
        'currency': currency,
        'notes': notes,
        'date': date.toIso8601String(),
        'split_user_ids': splitUserIds,
        'split_mode': splitMode,
        if (splits.isNotEmpty) 'splits': splits.map((s) => s.toJson()).toList(),
        if (listItemIds.isNotEmpty) 'list_item_ids': listItemIds,
      };
}

class CreateExpenseSplitRequest {
  final String userId;
  final int? amount;
  final int? shares;
  final int? percentage;

  const CreateExpenseSplitRequest({
    required this.userId,
    this.amount,
    this.shares,
    this.percentage,
  });

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        if (amount != null) 'amount': amount,
        if (shares != null) 'shares': shares,
        if (percentage != null) 'percentage': percentage,
      };
}

class UpdateExpenseRequest {
  final String? payerId;
  final int? amount;
  final int? baseAmount;
  final double? fxRate;
  final String? description;
  final String? category;
  final String? currency;
  final String? notes;
  final DateTime? date;

  /// The server `updated_at` this edit was based on. When present the server
  /// returns 409 (with its current row) rather than overwriting a change made
  /// by someone else while this edit sat in the outbox. Omitted for a chained
  /// edit on an already-queued change — that chain is all ours.
  final DateTime? expectedUpdatedAt;

  /// A new split, worked out on the server like a new expense's. Null keeps
  /// the expense's splits (rescaled to a new amount).
  final String? splitMode;
  final List<CreateExpenseSplitRequest>? splits;

  const UpdateExpenseRequest({
    this.payerId,
    this.amount,
    this.baseAmount,
    this.fxRate,
    this.description,
    this.category,
    this.currency,
    this.notes,
    this.date,
    this.expectedUpdatedAt,
    this.splitMode,
    this.splits,
  });

  /// Reads back an edit [toJson] wrote (a queued outbox patch).
  factory UpdateExpenseRequest.fromJson(Map<String, dynamic> json) =>
      UpdateExpenseRequest(
        payerId: json['payer_id'] as String?,
        amount: (json['amount'] as num?)?.toInt(),
        baseAmount: (json['base_amount'] as num?)?.toInt(),
        fxRate: (json['fx_rate'] as num?)?.toDouble(),
        description: json['description'] as String?,
        category: json['category'] as String?,
        currency: json['currency'] as String?,
        notes: json['notes'] as String?,
        date: json['date'] == null
            ? null
            : DateTime.parse(json['date'] as String),
        expectedUpdatedAt: json['expected_updated_at'] == null
            ? null
            : DateTime.parse(json['expected_updated_at'] as String),
        splitMode: json['split_mode'] as String?,
        splits: (json['splits'] as List?)
            ?.whereType<Map>()
            .map((m) => CreateExpenseSplitRequest(
                  userId: m['user_id'] as String,
                  amount: (m['amount'] as num?)?.toInt(),
                  shares: (m['shares'] as num?)?.toInt(),
                  percentage: (m['percentage'] as num?)?.toInt(),
                ))
            .toList(),
      );

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    if (payerId != null) m['payer_id'] = payerId;
    if (amount != null) m['amount'] = amount;
    if (baseAmount != null) m['base_amount'] = baseAmount;
    if (fxRate != null) m['fx_rate'] = fxRate;
    if (description != null) m['description'] = description;
    if (category != null) m['category'] = category;
    if (currency != null) m['currency'] = currency;
    if (notes != null) m['notes'] = notes;
    if (date != null) m['date'] = date!.toIso8601String();
    if (expectedUpdatedAt != null) {
      m['expected_updated_at'] = expectedUpdatedAt!.toUtc().toIso8601String();
    }
    if (splits != null) {
      m['split_mode'] = splitMode ?? 'equal';
      m['splits'] = [for (final s in splits!) s.toJson()];
    }
    return m;
  }
}

class CreateSettlementRequest {
  final String? groupId;
  final String fromUserId;
  final String toUserId;
  final int amount;

  const CreateSettlementRequest({
    this.groupId,
    required this.fromUserId,
    required this.toUserId,
    required this.amount,
  });

  Map<String, dynamic> toJson() => {
        if (groupId != null) 'group_id': groupId,
        'from_user_id': fromUserId,
        'to_user_id': toUserId,
        'amount': amount,
      };
}

class Split {
  final String id;
  final String expenseId;
  final String userId;
  final int amount;
  final bool isSettled;
  final DateTime createdAt;

  const Split({
    required this.id,
    required this.expenseId,
    required this.userId,
    required this.amount,
    required this.isSettled,
    required this.createdAt,
  });

  factory Split.fromJson(Map<String, dynamic> json) => Split(
        id: json['id'] as String,
        expenseId: json['expense_id'] as String,
        userId: json['user_id'] as String,
        amount: parseJsonInt64(json['amount'], fieldName: 'amount'),
        isSettled: json['is_settled'] as bool? ?? false,
        createdAt: DateTime.parse(json['created_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'expense_id': expenseId,
        'user_id': userId,
        'amount': amount,
        'is_settled': isSettled,
        'created_at': createdAt.toIso8601String(),
      };
}

/// One participant's share of a recurring expense. The job materialises real
/// splits from these every time the rule fires; a rule with no inputs falls
/// back to a settled payer-only split (i.e. it charges nobody).
class RecurringSplitInput {
  final String userId;
  final int amount;
  final int shares;

  /// Basis points — 50% is 5000, matching [CreateExpenseSplitRequest].
  final int percentage;

  const RecurringSplitInput({
    required this.userId,
    this.amount = 0,
    this.shares = 0,
    this.percentage = 0,
  });

  factory RecurringSplitInput.fromJson(Map<String, dynamic> json) {
    // Absent weights mean "unused for this mode", not a malformed payload.
    int optionalInt(String key) =>
        json[key] == null ? 0 : parseJsonInt64(json[key], fieldName: key);
    return RecurringSplitInput(
      userId: json['user_id'] as String,
      amount: optionalInt('amount'),
      shares: optionalInt('shares'),
      percentage: optionalInt('percentage'),
    );
  }

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'amount': amount,
        'shares': shares,
        'percentage': percentage,
      };
}

class RecurringExpense {
  final String id;
  final String groupId;
  final String payerId;
  final int amount;
  final String description;
  final String category;
  final String currency;
  final String frequency;
  final DateTime nextDue;
  final bool isActive;
  final DateTime createdAt;

  /// One of `equal`, `amount`, `shares`, `percentage`, or `payer_only` for
  /// legacy rules created before splits were configurable.
  final String splitMode;
  final List<RecurringSplitInput> splitInputs;

  /// True when the rule is split equally between whoever lives in the
  /// household when it runs, not between the people it names (D-62): the
  /// server works it out as the rule is saved. Null from an older server,
  /// and on a rule still waiting in the outbox.
  final bool? splitEveryone;

  const RecurringExpense({
    required this.id,
    required this.groupId,
    required this.payerId,
    required this.amount,
    required this.description,
    required this.category,
    required this.currency,
    required this.frequency,
    required this.nextDue,
    required this.isActive,
    required this.createdAt,
    this.splitMode = 'payer_only',
    this.splitInputs = const [],
    this.splitEveryone,
  });

  factory RecurringExpense.fromJson(Map<String, dynamic> json) =>
      RecurringExpense(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        payerId: json['payer_id'] as String,
        amount: parseJsonInt64(json['amount'], fieldName: 'amount'),
        description: json['description'] as String,
        category: json['category'] as String? ?? 'other',
        currency: json['currency'] as String? ?? 'USD',
        frequency: json['frequency'] as String? ?? 'monthly',
        // UTC on the wire (the household's midnight); screens read the day.
        nextDue: DateTime.parse(json['next_due'] as String).toLocal(),
        isActive: json['is_active'] as bool? ?? true,
        createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
        splitMode: json['split_mode'] as String? ?? 'payer_only',
        splitInputs: (json['split_inputs'] as List?)
                ?.map((e) => RecurringSplitInput.fromJson(
                    (e as Map).cast<String, dynamic>()))
                .toList() ??
            const [],
        splitEveryone: json['split_everyone'] as bool?,
      );

  /// Inverse of [fromJson], for the offline recurring-expenses cache and the
  /// optimistic rows queued creates carry in their outbox payload.
  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'payer_id': payerId,
        'amount': amount,
        'description': description,
        'category': category,
        'currency': currency,
        'frequency': frequency,
        'next_due': nextDue.toUtc().toIso8601String(),
        'is_active': isActive,
        'created_at': createdAt.toUtc().toIso8601String(),
        'split_mode': splitMode,
        'split_inputs': splitInputs.map((e) => e.toJson()).toList(),
        if (splitEveryone != null) 'split_everyone': splitEveryone,
      };

  /// True while this rule exists only in the local outbox.
  bool get isLocal => id.startsWith('local-');

  /// Whether [userId] may delete it without an admin (D-82): someone in it
  /// (its payer, someone it names, or anyone when it is split among
  /// everyone living there). Null when that is not known (an older server,
  /// or a rule still in the outbox): the server decides.
  bool? deletableBy(String userId) {
    if (payerId == userId) return true;
    if (splitInputs.any((s) => s.userId == userId)) return true;
    if (isLocal || splitEveryone == null) return null;
    return splitEveryone!;
  }
}

class CreateRecurringExpenseRequest {
  final String groupId;
  final String payerId;
  final int amount;
  final String description;
  final String category;

  /// Recurring expenses are materialised at fx_rate=1, so this must be the
  /// household's base currency or the resulting splits would be mis-denominated.
  final String? currency;
  final String frequency;
  final DateTime nextDue;
  final bool isActive;
  final String splitMode;
  final List<RecurringSplitInput> splitInputs;

  /// The day of the month the rule keeps to when [nextDue] is a short
  /// month's last day (a bill paid on the 31st, first repeating on the 30th
  /// of September). Sent only to a server that takes it.
  final int? anchorDay;

  const CreateRecurringExpenseRequest({
    required this.groupId,
    required this.payerId,
    required this.amount,
    required this.description,
    this.category = 'other',
    this.currency,
    this.frequency = 'monthly',
    required this.nextDue,
    this.isActive = true,
    this.splitMode = 'payer_only',
    this.splitInputs = const [],
    this.anchorDay,
  });

  Map<String, dynamic> toJson() => {
        'group_id': groupId,
        'payer_id': payerId,
        'amount': amount,
        'description': description,
        'category': category,
        if (currency != null) 'currency': currency,
        'frequency': frequency,
        'next_due': nextDue.toUtc().toIso8601String(),
        'is_active': isActive,
        'split_mode': splitMode,
        'split_inputs': splitInputs.map((e) => e.toJson()).toList(),
        if (anchorDay != null) 'anchor_day': anchorDay,
      };
}

class UpdateRecurringExpenseRequest {
  final String? payerId;
  final int? amount;
  final String? description;
  final String? category;
  final String? currency;
  final String? frequency;
  final DateTime? nextDue;
  final bool? isActive;
  final String? splitMode;
  final List<RecurringSplitInput>? splitInputs;

  const UpdateRecurringExpenseRequest({
    this.payerId,
    this.amount,
    this.description,
    this.category,
    this.currency,
    this.frequency,
    this.nextDue,
    this.isActive,
    this.splitMode,
    this.splitInputs,
  });

  Map<String, dynamic> toJson() => {
        if (payerId != null) 'payer_id': payerId,
        if (amount != null) 'amount': amount,
        if (description != null) 'description': description,
        if (category != null) 'category': category,
        if (currency != null) 'currency': currency,
        if (frequency != null) 'frequency': frequency,
        if (nextDue != null) 'next_due': nextDue!.toUtc().toIso8601String(),
        if (isActive != null) 'is_active': isActive,
        if (splitMode != null) 'split_mode': splitMode,
        if (splitInputs != null)
          'split_inputs': splitInputs!.map((e) => e.toJson()).toList(),
      };
}
