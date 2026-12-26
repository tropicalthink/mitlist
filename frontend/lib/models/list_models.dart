import '../utils/uuid_validation.dart';

/// The reader's "Notify me" for one list (plans/067, D-59). Only a household
/// of more than eight sends list notifications to followers alone, so the
/// app offers the switch only when [bigHousehold] is true.
class ListFollow {
  const ListFollow({required this.notify, required this.bigHousehold});

  factory ListFollow.fromJson(Map<String, dynamic> json) => ListFollow(
        notify: json['notify'] == true,
        bigHousehold: json['big_household'] == true,
      );

  final bool notify;
  final bool bigHousehold;
}

/// How many lines of a list are open and how many there are, and when one of
/// them last changed (null for a list without any), from what is on this
/// device.
typedef ListCounts = ({int open, int total, DateTime? touched});

class ItemList {
  final String id;
  final String groupId;
  final String name;
  final String type;
  final int? itemCount;
  final bool isArchived;
  final DateTime? archivedAt;

  /// One-time household reminder for this list (server `remind_at`).
  /// [reminderSentAt] is set once the reminder was delivered.
  final DateTime? remindAt;
  final DateTime? reminderSentAt;

  /// First lines from the list (hub card preview), from API `item_preview`.
  final List<String> itemPreview;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ItemList({
    required this.id,
    required this.groupId,
    required this.name,
    required this.type,
    this.itemCount,
    this.isArchived = false,
    this.archivedAt,
    this.remindAt,
    this.reminderSentAt,
    this.itemPreview = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  /// True while a reminder is scheduled and has not been delivered yet.
  bool get hasPendingReminder => remindAt != null && reminderSentAt == null;

  factory ItemList.fromJson(Map<String, dynamic> json) {
    final rawPreview = json['item_preview'];
    List<String> preview = const [];
    if (rawPreview is List) {
      preview = rawPreview.whereType<String>().toList();
    }
    final archivedAtRaw = json['archived_at'];
    final remindAtRaw = json['remind_at'];
    final reminderSentAtRaw = json['reminder_sent_at'];
    return ItemList(
      id: json['id'] as String,
      groupId: json['group_id'] as String,
      name: json['name'] as String,
      // "" is a list an older server's rename left without a kind; a newer
      // server types it from its items when it starts. The app does not
      // guess one (D-51): it is no shopping list until then.
      type: json['type'] as String? ?? 'shopping',
      itemCount: json['item_count'] as int?,
      isArchived: json['archived_at'] != null,
      archivedAt: archivedAtRaw != null
          ? DateTime.parse(archivedAtRaw as String)
          : null,
      remindAt:
          remindAtRaw is String ? DateTime.parse(remindAtRaw).toLocal() : null,
      reminderSentAt: reminderSentAtRaw is String
          ? DateTime.parse(reminderSentAtRaw).toLocal()
          : null,
      itemPreview: preview,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'name': name,
        'type': type,
        if (itemCount != null) 'item_count': itemCount,
        if (remindAt != null) 'remind_at': remindAt!.toUtc().toIso8601String(),
        if (reminderSentAt != null)
          'reminder_sent_at': reminderSentAt!.toUtc().toIso8601String(),
        if (itemPreview.isNotEmpty) 'item_preview': itemPreview,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

class ListItem {
  final String id;
  final String listId;
  final String name;
  final double quantity;
  final String unit;
  final String note;
  final int? priceCents;
  final String? canonicalItemId;
  final bool checked;
  final int position;
  final String? claimedBy;

  /// Household member who put the item on the list; null for rows that
  /// predate the column or arrived without one. Rendered as the "added by"
  /// line so a shared list shows who asked for what.
  final String? addedBy;

  /// Who ticked it, when the server says (`checked_by`). Not stored on the
  /// device and not part of equality: it feeds InkMakers (plan 072), which
  /// draws the tick in its maker's ink.
  final String? checkedBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// The planned meal this line was put on the list for, and the chore whose
  /// supplies it is (plans/072 threads): stored links, never guessed. Null
  /// for a line that is for nothing in particular, or whose meal or chore was
  /// deleted.
  final String? forMealPlanId;
  final String? forChoreId;

  /// The expense whose receipt ticked this line (plans/072 thread 3); only
  /// while it is ticked. A receipt saved on this device keeps its local id
  /// here until its create syncs.
  final String? tickedByExpenseId;

  /// The expense that already covers this line's price ("Generate expense",
  /// or a shopping trip's own), as the server last said. Null while none
  /// does, and always on a server that does not say.
  final String? generatedExpenseId;

  /// When the server last changed this line, in microseconds: which of two
  /// copies of it is the later one. Only on a copy the server gave, as is
  /// [tag]; neither is part of equality.
  final int? version;

  /// Stands for everything the server stores of this line: two copies with
  /// the same one are the same.
  final int? tag;

  const ListItem({
    required this.id,
    required this.listId,
    required this.name,
    required this.quantity,
    required this.unit,
    this.note = '',
    this.priceCents,
    this.canonicalItemId,
    required this.checked,
    required this.position,
    this.claimedBy,
    this.addedBy,
    this.checkedBy,
    required this.createdAt,
    required this.updatedAt,
    this.forMealPlanId,
    this.forChoreId,
    this.tickedByExpenseId,
    this.generatedExpenseId,
    this.version,
    this.tag,
  });

  /// What a shopping trip still has to pay for this line: nothing when an
  /// expense already covers it.
  int get unpaidCents => generatedExpenseId == null ? priceCents ?? 0 : 0;

  factory ListItem.fromJson(Map<String, dynamic> json) {
    return ListItem(
      id: json['id'] as String,
      listId: json['list_id'] as String,
      name: json['name'] as String,
      quantity: (json['quantity'] as num?)?.toDouble() ?? 1,
      unit: json['unit'] as String? ?? '',
      note: json['note'] as String? ?? '',
      priceCents: json['price_cents'] as int?,
      canonicalItemId: json['canonical_item_id'] as String?,
      checked: json['checked'] as bool? ?? false,
      position: json['position'] as int? ?? 0,
      claimedBy: json['claimed_by'] as String?,
      addedBy: json['added_by'] as String?,
      checkedBy: json['checked_by'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      forMealPlanId: json['for_meal_plan_id'] as String?,
      forChoreId: json['for_chore_id'] as String?,
      tickedByExpenseId: json['ticked_by_expense_id'] as String?,
      generatedExpenseId: json['generated_expense_id'] as String?,
      version: serverMicros(json['updated_at'] as String),
      tag: (json['tag'] as num?)?.toInt(),
    );
  }

  /// [time] as the server writes it, in microseconds since 1970. Read by hand:
  /// a browser's DateTime keeps milliseconds only.
  static int serverMicros(String time) {
    final fraction = _fraction.firstMatch(time);
    final seconds =
        fraction == null ? time : time.replaceFirst(fraction[0]!, '');
    final digits = (fraction?[1] ?? '').padRight(6, '0').substring(0, 6);
    return DateTime.parse(seconds).millisecondsSinceEpoch * 1000 +
        int.parse(digits);
  }

  static final _fraction = RegExp(r'\.(\d+)');

  Map<String, dynamic> toJson() => {
        'id': id,
        'list_id': listId,
        'name': name,
        'quantity': quantity,
        'unit': unit,
        if (note.isNotEmpty) 'note': note,
        if (priceCents != null) 'price_cents': priceCents,
        if (canonicalItemId != null) 'canonical_item_id': canonicalItemId,
        'checked': checked,
        'position': position,
        if (addedBy != null) 'added_by': addedBy,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        if (forMealPlanId != null) 'for_meal_plan_id': forMealPlanId,
        if (forChoreId != null) 'for_chore_id': forChoreId,
        if (tickedByExpenseId != null)
          'ticked_by_expense_id': tickedByExpenseId,
        if (generatedExpenseId != null)
          'generated_expense_id': generatedExpenseId,
      };

  /// This item with its links set to [forMealPlanId] and [forChoreId]; null
  /// keeps a link as it is.
  ListItem withLinks({String? forMealPlanId, String? forChoreId}) => ListItem(
        id: id,
        listId: listId,
        name: name,
        quantity: quantity,
        unit: unit,
        note: note,
        priceCents: priceCents,
        canonicalItemId: canonicalItemId,
        checked: checked,
        position: position,
        claimedBy: claimedBy,
        addedBy: addedBy,
        createdAt: createdAt,
        updatedAt: updatedAt,
        forMealPlanId: forMealPlanId ?? this.forMealPlanId,
        forChoreId: forChoreId ?? this.forChoreId,
        tickedByExpenseId: tickedByExpenseId,
        generatedExpenseId: generatedExpenseId,
      );

  /// This item as the expense [expenseId] covers it; null when none does.
  ListItem coveredBy(String? expenseId) => expenseId == generatedExpenseId
      ? this
      : ListItem(
          id: id,
          listId: listId,
          name: name,
          quantity: quantity,
          unit: unit,
          note: note,
          priceCents: priceCents,
          canonicalItemId: canonicalItemId,
          checked: checked,
          position: position,
          claimedBy: claimedBy,
          addedBy: addedBy,
          createdAt: createdAt,
          updatedAt: updatedAt,
          forMealPlanId: forMealPlanId,
          forChoreId: forChoreId,
          tickedByExpenseId: tickedByExpenseId,
          generatedExpenseId: expenseId,
        );

  /// Equal when every field is: the list screen reuses a line whose item
  /// came back unchanged from the database instead of building it again.
  @override
  bool operator ==(Object other) =>
      other is ListItem &&
      other.id == id &&
      other.listId == listId &&
      other.name == name &&
      other.quantity == quantity &&
      other.unit == unit &&
      other.note == note &&
      other.priceCents == priceCents &&
      other.canonicalItemId == canonicalItemId &&
      other.checked == checked &&
      other.position == position &&
      other.claimedBy == claimedBy &&
      other.addedBy == addedBy &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.forMealPlanId == forMealPlanId &&
      other.forChoreId == forChoreId &&
      other.tickedByExpenseId == tickedByExpenseId &&
      other.generatedExpenseId == generatedExpenseId;

  @override
  int get hashCode => Object.hash(
      id,
      listId,
      name,
      quantity,
      unit,
      note,
      priceCents,
      canonicalItemId,
      checked,
      position,
      claimedBy,
      addedBy,
      createdAt,
      updatedAt,
      forMealPlanId,
      forChoreId,
      tickedByExpenseId,
      generatedExpenseId);
}

class CreateListRequest {
  final String groupId;
  final String name;
  final String type;
  const CreateListRequest(
      {required this.groupId, required this.name, this.type = 'shopping'});
  Map<String, dynamic> toJson() =>
      {'group_id': groupId, 'name': name, 'type': type};
}

class UpdateListRequest {
  final String? name;
  final String? type;

  const UpdateListRequest({this.name, this.type});

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    if (name != null) m['name'] = name;
    if (type != null) m['type'] = type;
    return m;
  }
}

class CreateListItemRequest {
  final String name;
  final double quantity;
  final String unit;
  final String note;
  final int? priceCents;
  final String? canonicalItemId;

  /// What the line is for (plans/072 threads). Sent only as server ids, and
  /// only to a server that says `item_links` (the repository decides).
  final String? forMealPlanId;
  final String? forChoreId;
  const CreateListItemRequest(
      {required this.name,
      this.quantity = 1,
      this.unit = '',
      this.note = '',
      this.priceCents,
      this.canonicalItemId,
      this.forMealPlanId,
      this.forChoreId});
  Map<String, dynamic> toJson() => {
        'name': name,
        'quantity': quantity,
        'unit': unit,
        if (note.isNotEmpty) 'note': note,
        if (priceCents != null) 'price_cents': priceCents,
        if (isApiUuid(canonicalItemId)) 'canonical_item_id': canonicalItemId,
        if (isApiUuid(forMealPlanId)) 'for_meal_plan_id': forMealPlanId,
        if (isApiUuid(forChoreId)) 'for_chore_id': forChoreId,
      };
}

class UpdateListItemRequest {
  final String? name;
  final double? quantity;
  final String? unit;
  final String? note;
  final int? priceCents;
  final bool? checked;
  final int? position;

  /// The `updated_at` the edit was based on, for optimistic concurrency. When
  /// set, the server returns 409 (with its current state) if the row moved on
  /// since — so a concurrent edit is detected instead of silently clobbered.
  final String? expectedUpdatedAt;

  /// Sets what the line is for (plans/072 threads); null leaves it.
  final String? forMealPlanId;
  final String? forChoreId;

  /// The expense whose receipt ticks the line (plans/072 thread 3), with
  /// [checked] true or on a line already ticked. Sent only as a server id,
  /// and only to a server that says `receipt_ink` (the repository decides).
  final String? tickedByExpenseId;

  const UpdateListItemRequest(
      {this.name,
      this.quantity,
      this.unit,
      this.note,
      this.priceCents,
      this.checked,
      this.position,
      this.expectedUpdatedAt,
      this.forMealPlanId,
      this.forChoreId,
      this.tickedByExpenseId});
  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    if (name != null) m['name'] = name;
    if (quantity != null) m['quantity'] = quantity;
    if (unit != null) m['unit'] = unit;
    if (note != null) m['note'] = note;
    if (priceCents != null) m['price_cents'] = priceCents;
    if (checked != null) m['checked'] = checked;
    if (position != null) m['position'] = position;
    if (expectedUpdatedAt != null) m['expected_updated_at'] = expectedUpdatedAt;
    if (isApiUuid(forMealPlanId)) m['for_meal_plan_id'] = forMealPlanId;
    if (isApiUuid(forChoreId)) m['for_chore_id'] = forChoreId;
    if (tickedByExpenseId != null) {
      m['ticked_by_expense_id'] = tickedByExpenseId;
    }
    return m;
  }

  /// This edit with what it names (a meal, a chore, a receipt's expense) by
  /// the ids [now] gives.
  UpdateListItemRequest pointingAt(String? Function(String? id) now) =>
      UpdateListItemRequest(
        name: name,
        quantity: quantity,
        unit: unit,
        note: note,
        priceCents: priceCents,
        checked: checked,
        position: position,
        expectedUpdatedAt: expectedUpdatedAt,
        forMealPlanId: now(forMealPlanId),
        forChoreId: now(forChoreId),
        tickedByExpenseId: now(tickedByExpenseId),
      );

  /// [item] with this edit applied, as the device stores it: a rename drops
  /// the canonical link, which no longer describes the words.
  ListItem applyTo(ListItem item, {required DateTime at}) => ListItem(
        id: item.id,
        listId: item.listId,
        name: name ?? item.name,
        quantity: quantity ?? item.quantity,
        unit: unit ?? item.unit,
        note: note ?? item.note,
        checked: checked ?? item.checked,
        position: position ?? item.position,
        priceCents: priceCents ?? item.priceCents,
        canonicalItemId: name != null &&
                name!.trim().toLowerCase() != item.name.trim().toLowerCase()
            ? null
            : item.canonicalItemId,
        claimedBy: item.claimedBy,
        addedBy: item.addedBy,
        createdAt: item.createdAt,
        updatedAt: at,
        forMealPlanId: forMealPlanId ?? item.forMealPlanId,
        forChoreId: forChoreId ?? item.forChoreId,
        // A tick or untick says by what; anything else keeps it.
        tickedByExpenseId: checked != null && checked != item.checked
            ? (checked! ? tickedByExpenseId : null)
            : tickedByExpenseId ?? item.tickedByExpenseId,
        generatedExpenseId: item.generatedExpenseId,
      );
}

class AddListItemAmountRequest {
  final String name;
  final double amount;
  final String unit;
  final String note;
  final String? canonicalItemId;

  /// A line for no meal or chore takes these (plans/072 threads).
  final String? forMealPlanId;
  final String? forChoreId;

  const AddListItemAmountRequest({
    required this.name,
    this.amount = 1,
    this.unit = '',
    this.note = '',
    this.canonicalItemId,
    this.forMealPlanId,
    this.forChoreId,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'amount': amount,
        'unit': unit,
        if (note.isNotEmpty) 'note': note,
        if (isApiUuid(canonicalItemId)) 'canonical_item_id': canonicalItemId,
        if (isApiUuid(forMealPlanId)) 'for_meal_plan_id': forMealPlanId,
        if (isApiUuid(forChoreId)) 'for_chore_id': forChoreId,
      };
}

class ReorderItemsRequest {
  final List<String> itemIds;
  const ReorderItemsRequest({required this.itemIds});
  Map<String, dynamic> toJson() => {'item_ids': itemIds};
}

class ShoppingLocation {
  final String id;
  final String groupId;
  final String name;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ShoppingLocation({
    required this.id,
    required this.groupId,
    required this.name,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ShoppingLocation.fromJson(Map<String, dynamic> json) =>
      ShoppingLocation(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        name: json['name'] as String,
        sortOrder: json['sort_order'] as int? ?? 0,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );
}

class Product {
  final String id;
  final String groupId;
  final String name;
  final String barcode;
  final String unit;
  final String? storeId;
  final double minStock;
  final double inStock;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Product({
    required this.id,
    required this.groupId,
    required this.name,
    this.barcode = '',
    this.unit = '',
    this.storeId,
    this.minStock = 0,
    this.inStock = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        name: json['name'] as String,
        barcode: json['barcode'] as String? ?? '',
        unit: json['unit'] as String? ?? '',
        storeId: json['store_id'] as String?,
        minStock: (json['min_stock'] as num?)?.toDouble() ?? 0,
        inStock: (json['in_stock'] as num?)?.toDouble() ?? 0,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );
}

class CreateShoppingLocationRequest {
  final String groupId;
  final String name;
  final int sortOrder;

  const CreateShoppingLocationRequest({
    required this.groupId,
    required this.name,
    this.sortOrder = 0,
  });

  Map<String, dynamic> toJson() =>
      {'group_id': groupId, 'name': name, 'sort_order': sortOrder};
}

class CreateProductRequest {
  final String groupId;
  final String name;
  final String barcode;
  final String unit;
  final String? storeId;
  final double minStock;
  final double inStock;

  const CreateProductRequest({
    required this.groupId,
    required this.name,
    this.barcode = '',
    this.unit = '',
    this.storeId,
    this.minStock = 0,
    this.inStock = 0,
  });

  Map<String, dynamic> toJson() => {
        'group_id': groupId,
        'name': name,
        'barcode': barcode,
        'unit': unit,
        if (storeId != null) 'store_id': storeId,
        'min_stock': minStock,
        'in_stock': inStock,
      };
}
