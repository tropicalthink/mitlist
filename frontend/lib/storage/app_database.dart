import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import '../models/list_models.dart';
import '../repositories/outbox_error_classifier.dart';
import '../services/restock_model.dart' show Bought;
import '../services/scan/resolution/string_sim.dart' show normaliseText;
import 'grocery_reference.dart';
import 'web/web_database_stub.dart'
    if (dart.library.js_interop) 'web/web_database.dart';

part 'app_database.g.dart';

/// The sentinel group id for the bundled global grocery reference rows. These
/// no longer live in the main DB (they moved to [GroceryReference]);
/// the constant is kept so aisle routing can distinguish a global lookup from a
/// household one.
const String kGlobalGroupId = '__global__';

class ListsTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get name => text()();
  TextColumn get type => text()();
  IntColumn get itemCount => integer().named('item_count').nullable()();
  TextColumn get itemPreviewJson =>
      text().named('item_preview_json').withDefault(const Constant('[]'))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class ListItemsTable extends Table {
  TextColumn get id => text()();
  TextColumn get listId => text().named('list_id')();
  TextColumn get name => text()();
  RealColumn get quantity => real()();
  TextColumn get unit => text()();
  BoolColumn get checked => boolean()();
  IntColumn get position => integer()();
  IntColumn get priceCents => integer().named('price_cents').nullable()();
  TextColumn get canonicalItemId =>
      text().named('canonical_item_id').nullable()();
  TextColumn get addedBy => text().named('added_by').nullable()();

  /// The item's note, as the server or this device last set it.
  TextColumn get note => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  /// The planned meal the line is for, and the chore whose supplies it is
  /// (plans/072 threads, schema v24). A meal or chore made on this device
  /// keeps its local id here until its create syncs.
  TextColumn get forMealPlanId => text().named('for_meal_plan_id').nullable()();
  TextColumn get forChoreId => text().named('for_chore_id').nullable()();

  /// The expense whose receipt ticked the line (plans/072 thread 3, schema
  /// v25), while it is ticked. A local id until that expense syncs.
  TextColumn get tickedByExpenseId =>
      text().named('ticked_by_expense_id').nullable()();

  /// The expense that already covers the line's price, as the server last
  /// said (schema v26): a shopping trip leaves such a line out of its total.
  TextColumn get generatedExpenseId =>
      text().named('generated_expense_id').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class OutboxOps extends Table {
  TextColumn get id => text()(); // uuid
  TextColumn get type => text()();
  TextColumn get payloadJson => text().named('payload_json')();
  TextColumn get idempotencyKey => text().named('idempotency_key').nullable()();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get lastAttemptAt =>
      dateTime().named('last_attempt_at').nullable()();
  IntColumn get attemptCount =>
      integer().named('attempt_count').withDefault(const Constant(0))();
  TextColumn get lastError => text().named('last_error').nullable()();

  /// Whether the server may hold what this op wrote: its request went out
  /// under its idempotency key and no answer refused it. Unlike the attempt
  /// bookkeeping above, a Retry leaves it as it is; a refusal clears it and
  /// gives the op a fresh key.
  BoolColumn get sent => boolean().withDefault(const Constant(false))();

  /// The domain entity this op mutates, e.g. 'listItem', 'expense'. Lets the
  /// failed-changes review UI label an op and the per-row flag find it.
  TextColumn get entityType => text().named('entity_type').nullable()();

  /// The id of the mutated entity (temp id for creates). Used to roll back the
  /// optimistic local row when a failed change is discarded.
  TextColumn get entityId => text().named('entity_id').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class Conflicts extends Table {
  TextColumn get id => text()(); // uuid
  TextColumn get entityType => text().named('entity_type')();
  TextColumn get entityId => text().named('entity_id')();
  TextColumn get localPayloadJson => text().named('local_payload_json')();
  TextColumn get serverPayloadJson => text().named('server_payload_json')();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get resolvedAt => dateTime().named('resolved_at').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class ExpensesTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get payerId => text().named('payer_id')();
  IntColumn get amount => integer()();
  IntColumn get baseAmount =>
      integer().named('base_amount').withDefault(const Constant(0))();
  RealColumn get fxRate =>
      real().named('fx_rate').withDefault(const Constant(1.0))();
  TextColumn get description => text()();
  TextColumn get category => text()();
  TextColumn get currency => text()();
  TextColumn get notes => text()();
  DateTimeColumn get date => dateTime()();
  DateTimeColumn get createdAt => dateTime().named('created_at')();

  /// Server last-modified stamp, kept as the optimistic-concurrency base for
  /// offline edits. Nullable: rows created locally have no server version yet,
  /// and rows cached before this column existed have none either.
  DateTimeColumn get updatedAt => dateTime().named('updated_at').nullable()();

  /// The expense's splits as the list sends them (JSON), so a row can say
  /// "you owe" offline. Null until a list read has brought them (schema v20).
  TextColumn get splitsJson => text().named('splits_json').nullable()();

  /// Who added it when that was not its payer (D-82: they may delete it),
  /// so the Money row keeps its Delete offline. Null until a list read has
  /// brought it, and from an older server (schema v23).
  TextColumn get createdBy => text().named('created_by').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class FinanceSummaries extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get summaryJson => text().named('summary_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId};
}

class CurrentChoresCaches extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get choresJson => text().named('chores_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId};
}

class RecipesTable extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get description => text()();
  IntColumn get prepTime => integer().named('prep_time')();
  IntColumn get cookTime => integer().named('cook_time')();

  /// The source's total time in minutes, 0 when unknown (schema 21).
  IntColumn get totalTime =>
      integer().named('total_time').withDefault(const Constant(0))();
  IntColumn get servings => integer()();
  TextColumn get imageUrl => text().named('image_url').nullable()();

  /// 'private' or 'household'. Replaces the old is_public boolean, which the
  /// server dropped in migration 000058.
  TextColumn get visibility => text().withDefault(const Constant('private'))();

  /// The household a 'household' recipe is shared with, else null.
  TextColumn get groupId => text().named('group_id').nullable()();

  /// Tags as a JSON array. The cache used to drop them entirely, so any recipe
  /// served from here came back untagged and the offline edit path could not
  /// touch them.
  TextColumn get tagsJson =>
      text().named('tags_json').withDefault(const Constant('[]'))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class PinwallPostsCaches extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get postsJson => text().named('posts_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId};
}

class HubGroupCaches extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get groupJson => text().named('group_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId};
}

/// Single-row cache of the current user's full household list (the payload of
/// `GroupService.listGroups`). Keyed by a constant so the entire list is read
/// and replaced atomically. Lets every screen resolve the active group offline
/// instead of failing on a network call.
class GroupsCaches extends Table {
  TextColumn get cacheKey => text().named('cache_key')();
  TextColumn get groupsJson => text().named('groups_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {cacheKey};
}

/// Cached settlements per household (the payload of
/// `FinanceService.listSettlements`), so the Settlements tab renders offline
/// and an offline-recorded settlement has somewhere to live until it syncs.
class SettlementsCaches extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get settlementsJson => text().named('settlements_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId};
}

/// Cached calendar events, keyed by household *and* the requested window.
///
/// Calendar and meal-plan reads are range queries, so a single row per group
/// would thrash as the user pages between months. [rangeKey] is derived from
/// the from/to pair; old rows are pruned per group so browsing does not grow
/// the database without bound.
class CalendarCaches extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get rangeKey => text().named('range_key')();
  TextColumn get eventsJson => text().named('events_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId, rangeKey};
}

/// Cached meal plans, keyed by household and window. See [CalendarCaches].
class MealPlanCaches extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get rangeKey => text().named('range_key')();
  TextColumn get plansJson => text().named('plans_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId, rangeKey};
}

class HubActivityCaches extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get activitiesJson => text().named('activities_json')();
  BoolColumn get hadError => boolean().named('had_error')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId};
}

/// Last good body of every JSON `GET` the API client made, keyed by method and
/// full URL (query string included).
///
/// The per-feature caches above are the primary offline story, but a dozen
/// screens (products, shopping locations, recurring expenses, notifications,
/// cookbooks, the feature board, the weekly summary, chore assignments…) read
/// straight from a service and had no cache at all, so offline they waited out
/// the connect timeout and rendered an error page. Rather than hand-roll a
/// table and a `toJson` for each, the [ResponseCacheInterceptor] serves the
/// stored body whenever the transport fails. Bounded by row count, see
/// [AppDatabase.upsertResponseCache].
class ResponseCaches extends Table {
  TextColumn get cacheKey => text().named('cache_key')();
  IntColumn get statusCode => integer().named('status_code')();
  TextColumn get bodyJson => text().named('body_json')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {cacheKey};
}

// =============================================================================
// Grocery Intelligence Graph
// =============================================================================

class CanonicalItemsTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get nameDe =>
      text().named('name_de').withDefault(const Constant(''))();
  TextColumn get nameEn =>
      text().named('name_en').withDefault(const Constant(''))();
  TextColumn get nameFr =>
      text().named('name_fr').withDefault(const Constant(''))();
  TextColumn get nameEs =>
      text().named('name_es').withDefault(const Constant(''))();
  TextColumn get category => text().withDefault(const Constant(''))();
  TextColumn get defaultUnit =>
      text().named('default_unit').withDefault(const Constant(''))();
  TextColumn get productId => text().named('product_id').nullable()();
  BoolColumn get isGlobal =>
      boolean().named('is_global').withDefault(const Constant(false))();
  IntColumn get version => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class ItemAliasesTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get canonicalItemId => text().named('canonical_item_id')();
  TextColumn get aliasText => text().named('alias_text')();
  TextColumn get lang => text().withDefault(const Constant('und'))();
  TextColumn get source => text().withDefault(const Constant('correction'))();
  IntColumn get weight => integer().withDefault(const Constant(1))();
  IntColumn get version => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class CorrectionsTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get userId => text().named('user_id').nullable()();
  TextColumn get scope => text().withDefault(const Constant('household'))();
  TextColumn get kind => text()();
  TextColumn get rawText =>
      text().named('raw_text').withDefault(const Constant(''))();
  TextColumn get resolvedCanonicalItemId =>
      text().named('resolved_canonical_item_id').nullable()();
  TextColumn get correctedValueJson =>
      text().named('corrected_value_json').nullable()();
  TextColumn get source =>
      text().withDefault(const Constant('manual_review'))();
  IntColumn get version => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get appliedAt => dateTime().named('applied_at').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class StoreAislesTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get storeId => text().named('store_id').nullable()();
  TextColumn get canonicalItemId => text().named('canonical_item_id')();
  TextColumn get aisle => text().withDefault(const Constant(''))();
  IntColumn get sortOrder =>
      integer().named('sort_order').withDefault(const Constant(0))();
  RealColumn get confidence => real().withDefault(const Constant(0.5))();
  IntColumn get version => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();
  DateTimeColumn get deletedAt => dateTime().named('deleted_at').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class PurchaseHistoryTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get canonicalItemId =>
      text().named('canonical_item_id').nullable()();
  TextColumn get listItemId => text().named('list_item_id').nullable()();
  RealColumn get quantity => real().withDefault(const Constant(1.0))();
  TextColumn get unit => text().withDefault(const Constant(''))();
  IntColumn get version => integer().withDefault(const Constant(0))();
  DateTimeColumn get purchasedAt => dateTime().named('purchased_at')();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class ItemCooccurrenceTable extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get itemAId => text().named('item_a_id')();
  TextColumn get itemBId => text().named('item_b_id')();
  IntColumn get count => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastSeenAt => dateTime().named('last_seen_at')();
  IntColumn get version => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>>? get primaryKey => {groupId, itemAId, itemBId};
}

class ScanArtifactsTable extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text().named('group_id')();
  TextColumn get userId => text().named('user_id').nullable()();
  TextColumn get imageRef =>
      text().named('image_ref').withDefault(const Constant(''))();
  TextColumn get engine =>
      text().withDefault(const Constant('ppocrv6-small-det-medium-rec-onnx'))();
  TextColumn get rawJson => text().named('raw_json').nullable()();
  TextColumn get resolvedJson => text().named('resolved_json').nullable()();
  IntColumn get version => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().named('created_at')();
  DateTimeColumn get syncedAt => dateTime().named('synced_at').nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

class GroceryVersionsTable extends Table {
  TextColumn get groupId => text().named('group_id')();
  IntColumn get currentVersion =>
      integer().named('current_version').withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().named('updated_at')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId};
}

/// On-device tally of grocery words that were checked off but never resolved to
/// a canonical item (resolver score < 0.85, so `canonical_item_id` was null).
///
/// Every such check-off increments the count for its household + normalised
/// name. Once the count crosses the promotion threshold, a household-local
/// canonical item + alias is minted so the word can finally surface in
/// autocomplete/suggestions and feed the learning loop. This table stays
/// strictly local — it is the pre-promotion scratchpad, never synced (unlike
/// [CorrectionsTable]) so sub-threshold noise never leaves the device.
class LocalItemSignalsTable extends Table {
  TextColumn get groupId => text().named('group_id')();
  TextColumn get normalizedName => text().named('normalized_name')();
  TextColumn get displayName => text().named('display_name')();
  IntColumn get count => integer().withDefault(const Constant(0))();

  /// Set once the word crossed the threshold and a canonical was minted. Guards
  /// against re-minting: later check-offs reinforce the existing alias instead.
  TextColumn get promotedCanonicalItemId =>
      text().named('promoted_canonical_item_id').nullable()();
  DateTimeColumn get firstSeen => dateTime().named('first_seen')();
  DateTimeColumn get lastSeen => dateTime().named('last_seen')();

  @override
  Set<Column<Object>>? get primaryKey => {groupId, normalizedName};
}

/// A point in what an open database has seen (see [AppDatabase.moment]).
typedef DatabaseMoment = ({int answered, int user});

@DriftDatabase(
  tables: [
    ListsTable,
    ListItemsTable,
    ExpensesTable,
    FinanceSummaries,
    CurrentChoresCaches,
    RecipesTable,
    PinwallPostsCaches,
    HubGroupCaches,
    HubActivityCaches,
    GroupsCaches,
    SettlementsCaches,
    CalendarCaches,
    MealPlanCaches,
    ResponseCaches,
    OutboxOps,
    Conflicts,
    CanonicalItemsTable,
    ItemAliasesTable,
    CorrectionsTable,
    StoreAislesTable,
    PurchaseHistoryTable,
    ItemCooccurrenceTable,
    ScanArtifactsTable,
    GroceryVersionsTable,
    LocalItemSignalsTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 26;

  /// The prebuilt read-only global grocery brain (canonical items, seed/OFF
  /// aliases + FTS, store aisles). Attached by [GroceryReferenceInstaller] once
  /// the bundled asset is copied into place. Null during the brief first-install
  /// window (and in tests that don't install it), in which case the grocery
  /// read methods degrade to household-only rows — resolution returns nothing
  /// (the caller's backfill links later) and autocomplete falls back to the
  /// bundled index.
  GroceryReference? _reference;

  /// Wires in the reference DB. Idempotent; safe to call after each reinstall.
  void attachReference(GroceryReference reference) {
    _reference = reference;
  }

  /// Creates all hot-query indexes.  Called from both onCreate and the v4
  /// onUpgrade block so that fresh installs and upgrades both get the indexes.
  Future<void> _createIndexes() async {
    // lists_table
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_lists_table_group_id ON lists_table(group_id);');
    // list_items_table
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_list_items_table_list_id ON list_items_table(list_id);');
    await _createListItemLinkIndexes();
    // expenses_table
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_expenses_table_group_id ON expenses_table(group_id);');
    // outbox_ops — ordered by created_at in every drain query
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_outbox_ops_created_at ON outbox_ops(created_at);');
    // canonical_items_table
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_canonical_items_table_group_id ON canonical_items_table(group_id);');
    // item_aliases_table — filtered by group_id and alias_text
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_item_aliases_table_group_id ON item_aliases_table(group_id);');
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_item_aliases_table_alias_text ON item_aliases_table(alias_text);');
    // Composite (group_id, alias_text) — the typed-autocomplete prefix search
    // filters group_id AND range-scans alias_text on every keystroke. Neither
    // single-column index lets SQLite do both: with ~280k rows all under the
    // '__global__' scope, seeking group_id still leaves a full alias_text scan.
    // This composite lets one seek land on the group and range the prefix,
    // turning a ~full-table scan per keystroke into a bounded index range.
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_item_aliases_group_alias ON item_aliases_table(group_id, alias_text);');
    // corrections_table
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_corrections_table_group_id ON corrections_table(group_id);');
    // store_aisles_table
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_store_aisles_table_group_id ON store_aisles_table(group_id);');
    // purchase_history_table — filtered by group_id + canonical_item_id
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_purchase_history_table_group_id ON purchase_history_table(group_id);');
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_purchase_history_table_canonical_item_id ON purchase_history_table(canonical_item_id);');
    await _createPurchaseHistoryListItemIndex();
    // item_cooccurrence_table — PK covers (group_id, item_a_id, item_b_id) but
    // queries also filter on item_b_id alone; add a covering index on group_id.
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_item_cooccurrence_table_group_id ON item_cooccurrence_table(group_id);');
    // local_item_signals_table — read by (group_id, normalized_name) on every
    // unresolved check-off.
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_local_item_signals_group_id ON local_item_signals_table(group_id);');
  }

  /// The thread providers (plans/072) read the lines for a meal or a chore;
  /// most lines are for neither, so the indexes hold only those that are.
  Future<void> _createListItemLinkIndexes() async {
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_list_items_table_for_meal ON list_items_table(for_meal_plan_id) WHERE for_meal_plan_id IS NOT NULL;');
    await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_list_items_table_for_chore ON list_items_table(for_chore_id) WHERE for_chore_id IS NOT NULL;');
  }

  /// Every check-off asks whether its row already made a purchase since a
  /// cut-off; without this the question scanned the household's whole
  /// purchase history.
  Future<void> _createPurchaseHistoryListItemIndex() => customStatement(
      'CREATE INDEX IF NOT EXISTS idx_purchase_history_list_item ON purchase_history_table(list_item_id, purchased_at);');

  /// Creates the FTS5 virtual table that powers word-level prefix search over
  /// alias text (e.g. "pad" matches "Breast Pads", "pringles" matches nothing
  /// under whole-string prefix but a word-prefix query on "pringles" now works
  /// once brand aliases are added to the seed).
  ///
  /// The FTS table is a *content table* pointing at item_aliases_table so the
  /// full-text index stays in sync via triggers on insert/update/delete.
  /// Queried with `alias_text_fts MATCH '"token*"'` (FTS5 prefix syntax on a
  /// single term, or `"word*" "word2*"` for multi-word). Results are JOIN'd back
  /// to item_aliases_table to filter by group_id and deleted_at.
  Future<void> createAliasFts() async {
    // Content FTS5 table — content= makes the tokenized data live in SQLite's
    // FTS index while the source columns remain in item_aliases_table.
    await customStatement('''
CREATE VIRTUAL TABLE IF NOT EXISTS item_aliases_fts
  USING fts5(
    alias_text,
    content=item_aliases_table,
    content_rowid=rowid,
    tokenize="unicode61 remove_diacritics 2"
  );
''');
    // Triggers to keep the FTS index in sync with the base table.
    await customStatement('''
CREATE TRIGGER IF NOT EXISTS item_aliases_fts_ai
  AFTER INSERT ON item_aliases_table BEGIN
    INSERT INTO item_aliases_fts(rowid, alias_text)
      VALUES (new.rowid, new.alias_text);
  END;
''');
    await customStatement('''
CREATE TRIGGER IF NOT EXISTS item_aliases_fts_ad
  AFTER DELETE ON item_aliases_table BEGIN
    INSERT INTO item_aliases_fts(item_aliases_fts, rowid, alias_text)
      VALUES ('delete', old.rowid, old.alias_text);
  END;
''');
    await customStatement('''
CREATE TRIGGER IF NOT EXISTS item_aliases_fts_au
  AFTER UPDATE ON item_aliases_table BEGIN
    INSERT INTO item_aliases_fts(item_aliases_fts, rowid, alias_text)
      VALUES ('delete', old.rowid, old.alias_text);
    INSERT INTO item_aliases_fts(rowid, alias_text)
      VALUES (new.rowid, new.alias_text);
  END;
''');
  }

  Future<void> dropAliasFtsTriggers() async {
    await customStatement('DROP TRIGGER IF EXISTS item_aliases_fts_ai;');
    await customStatement('DROP TRIGGER IF EXISTS item_aliases_fts_ad;');
    await customStatement('DROP TRIGGER IF EXISTS item_aliases_fts_au;');
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createIndexes();
          // No item_aliases_fts on the main DB: the global seed/OFF aliases (the
          // only rows worth a word-prefix FTS) now live in the read-only
          // reference DB. Household correction aliases are few and exact —
          // covered by the searchAliasPrefix range scan — so the main DB keeps
          // no FTS and its insert/update/delete triggers, and correction writes
          // stay cheap.
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            // SQLite can't change column types in-place; rebuild list_items_table.
            await customStatement('''
CREATE TABLE list_items_table__new (
  id TEXT NOT NULL PRIMARY KEY,
  list_id TEXT NOT NULL,
  name TEXT NOT NULL,
  quantity REAL NOT NULL,
  unit TEXT NOT NULL,
  checked INTEGER NOT NULL,
  position INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
''');

            await customStatement('''
INSERT INTO list_items_table__new (
  id, list_id, name, quantity, unit, checked, position, created_at, updated_at
)
SELECT
  id, list_id, name, CAST(quantity AS REAL), unit, checked, position, created_at, updated_at
FROM list_items_table;
''');

            await customStatement('DROP TABLE list_items_table;');
            await customStatement(
                'ALTER TABLE list_items_table__new RENAME TO list_items_table;');
          }
          if (from < 3) {
            // Add canonical_item_id link to existing list items.
            await m.addColumn(listItemsTable, listItemsTable.canonicalItemId);
            // Create all grocery intelligence graph tables.
            await m.createTable(canonicalItemsTable);
            await m.createTable(itemAliasesTable);
            await m.createTable(correctionsTable);
            await m.createTable(storeAislesTable);
            await m.createTable(purchaseHistoryTable);
            await m.createTable(itemCooccurrenceTable);
            await m.createTable(scanArtifactsTable);
            await m.createTable(groceryVersionsTable);
          }
          if (from < 4) {
            // Add hot-query indexes (no data migration needed).
            await _createIndexes();
          }
          if (from < 5) {
            // Multi-currency: store the household-base amount and FX rate per
            // expense. Backfill base_amount = amount for existing rows so they
            // remain correct (they were single-currency at the group rate).
            await m.addColumn(expensesTable, expensesTable.baseAmount);
            await m.addColumn(expensesTable, expensesTable.fxRate);
            await customStatement(
                'UPDATE expenses_table SET base_amount = amount WHERE base_amount = 0;');
          }
          if (from < 6) {
            // Track which entity each outbox op mutates so the failed-changes
            // review UI can label/roll back ops. Nullable, no backfill needed.
            await m.addColumn(outboxOps, outboxOps.entityType);
            await m.addColumn(outboxOps, outboxOps.entityId);
          }
          if (from < 7) {
            // Persist the household list so group resolution works offline.
            await m.createTable(groupsCaches);
          }
          if (from < 8) {
            // Add FTS5 virtual table over alias_text for word-level prefix
            // search (e.g. "pad" → "Breast Pads", "corn" → "Corn Flakes").
            // Backfill the index from existing rows so upgrades work correctly.
            await createAliasFts();
            await customStatement(
                'INSERT INTO item_aliases_fts(rowid, alias_text) '
                'SELECT rowid, alias_text FROM item_aliases_table;');
          }
          if (from < 9) {
            // Store the French and Spanish canonical names so the suggestion
            // UI can show the item in the user's locale (es/fr markets are
            // shipped in the seed). Default ''; the next seed reingest (version
            // bump) backfills the values for global rows.
            await m.addColumn(canonicalItemsTable, canonicalItemsTable.nameFr);
            await m.addColumn(canonicalItemsTable, canonicalItemsTable.nameEs);
          }
          if (from < 10) {
            // Composite (group_id, alias_text) index so typed-autocomplete
            // prefix search seeks the group then range-scans the prefix in one
            // index pass instead of a full ~280k-row scan per keystroke.
            await customStatement(
                'CREATE INDEX IF NOT EXISTS idx_item_aliases_group_alias ON item_aliases_table(group_id, alias_text);');
          }
          if (from < 11) {
            // The global grocery brain moved to a prebuilt read-only reference
            // DB (GroceryReferenceDatabase). Evict the ~280k global rows this
            // install seeded into the main DB so they aren't double-counted with
            // the reference DB, and drop the now-unused main-DB FTS. Drop the
            // FTS triggers first so the bulk delete doesn't pay a per-row FTS
            // delete (the exact cost the whole change removes).
            await dropAliasFtsTriggers();
            await customStatement('DROP TABLE IF EXISTS item_aliases_fts;');
            await customStatement(
                "DELETE FROM item_aliases_table WHERE group_id = '__global__';");
            await customStatement(
                "DELETE FROM canonical_items_table WHERE is_global = 1 OR group_id = '__global__';");
            await customStatement(
                "DELETE FROM store_aisles_table WHERE group_id = '__global__';");
            // Reclaim the freed pages (one-time, at the upgrade open, before the
            // app is interactive).
            await customStatement('VACUUM;');
          }
          if (from < 12) {
            // Pre-promotion tally for checked-off words that never resolved to a
            // canonical item. Purely local; lets a repeatedly-bought novel word
            // ("fassi", a store brand, a family shorthand) earn its way into the
            // household's suggestions once it crosses the promotion threshold.
            await m.createTable(localItemSignalsTable);
            await customStatement(
                'CREATE INDEX IF NOT EXISTS idx_local_item_signals_group_id ON local_item_signals_table(group_id);');
          }
          if (from < 13) {
            // Offline coverage for the three features that shipped after the
            // offline pass: settlements gain a cache (so a queued one has
            // somewhere to live), and calendar/meal plans gain range-keyed
            // read caches so they render something offline instead of nothing.
            await m.createTable(settlementsCaches);
            await m.createTable(calendarCaches);
            await m.createTable(mealPlanCaches);
          }
          if (from < 14) {
            // Expense optimistic concurrency needs the server's updated_at as a
            // base. Nullable with no backfill: existing cached rows genuinely
            // have no known server version, and a null base means the edit
            // falls back to last-write-wins rather than conflicting falsely.
            await m.addColumn(expensesTable, expensesTable.updatedAt);
          }
          if (from < 15) {
            // Recipes moved from a public/private boolean to household scoping,
            // and the cache finally keeps tags. is_public is NOT NULL with no
            // default, so it has to go rather than linger — an insert that
            // omits it would fail. Rebuild, same as the from < 2 step above.
            //
            // Guarded because a partial database (migration tests build one,
            // and a half-created install could too) may not have the table at
            // all, and a cache migration should not be the thing that bricks
            // the app.
            final hasRecipes = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'recipes_table';",
            ).get();
            if (hasRecipes.isEmpty) {
              await m.createTable(recipesTable);
            } else {
              await customStatement('''
CREATE TABLE recipes_table__new (
  id TEXT NOT NULL PRIMARY KEY,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  prep_time INTEGER NOT NULL,
  cook_time INTEGER NOT NULL,
  servings INTEGER NOT NULL,
  image_url TEXT,
  visibility TEXT NOT NULL DEFAULT 'private',
  group_id TEXT,
  tags_json TEXT NOT NULL DEFAULT '[]',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
''');

              // Everything carries over as private regardless of the old flag.
              // The cache cannot know which household the server's own backfill
              // chose, and showing an unearned "shared" badge is the worse error
              // — the next sync writes the real value.
              await customStatement('''
INSERT INTO recipes_table__new (
  id, title, description, prep_time, cook_time, servings, image_url,
  visibility, group_id, tags_json, created_at, updated_at
)
SELECT id, title, description, prep_time, cook_time, servings, image_url,
       'private', NULL, '[]', created_at, updated_at
FROM recipes_table;
''');

              await customStatement('DROP TABLE recipes_table;');
              await customStatement(
                  'ALTER TABLE recipes_table__new RENAME TO recipes_table;');
            }
          }
          if (from < 16) {
            // Read-through cache of GET bodies for the offline fallback.
            await m.createTable(responseCaches);
          }
          if (from < 17) {
            // Who put each item on the list, for the "added by" row line.
            await m.addColumn(listItemsTable, listItemsTable.addedBy);
          }
          if (from < 18) {
            // Item notes are cached like every other field, so editing a line
            // (and undoing that edit) starts from the note it really has.
            // Existing rows read '' until the next refresh fills them in.
            await m.addColumn(listItemsTable, listItemsTable.note);
          }
          if (from < 19) {
            // Guarded like the recipes step: a partial database (migration
            // tests build one) may not have the table.
            final hasHistory = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'purchase_history_table';",
            ).get();
            if (hasHistory.isNotEmpty) {
              await _createPurchaseHistoryListItemIndex();
            }
          }
          if (from < 20) {
            // Each expense's splits, for "you owe" on the Money rows. Rows
            // cached before read null until the next list refresh. Guarded
            // like v19: migration tests build partial databases.
            final hasExpenses = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'expenses_table';",
            ).get();
            if (hasExpenses.isNotEmpty) {
              await m.addColumn(expensesTable, expensesTable.splitsJson);
            }
          }
          // A build of fix/060 from before it took in main's v21 numbered
          // the outbox's sent column v21, so a v21 database may have sent and
          // lack total_time: v21 and v22 each add their column when it is
          // missing, whatever the version says.
          Future<bool> hasColumn(String table, String column) async =>
              (await customSelect(
                'SELECT 1 FROM pragma_table_info(?) WHERE name = ?;',
                variables: [
                  Variable.withString(table),
                  Variable.withString(column)
                ],
              ).get())
                  .isNotEmpty;
          if (from < 22) {
            // v21: a recipe's total time as its source gave it. Rows cached
            // before read 0 until the next refresh. Guarded like v19, and
            // skipped when an earlier step here created the table whole.
            final hasRecipes = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'recipes_table';",
            ).get();
            if (hasRecipes.isNotEmpty &&
                !await hasColumn('recipes_table', 'total_time')) {
              await m.addColumn(recipesTable, recipesTable.totalTime);
            }
          }
          if (from < 22) {
            // Whether an op's key has gone out, kept apart from the retry
            // bookkeeping a Retry clears. An op attempted before counts as
            // sent unless the server refused it; a refused op gets a fresh
            // key, since its old one only answers with that refusal (or a
            // 409 once its body has changed).
            // Guarded like v19: migration tests build partial databases.
            final hasOutbox = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'outbox_ops';",
            ).get();
            // With sent already there, the pre-merge step has done all this.
            if (hasOutbox.isNotEmpty &&
                !await hasColumn('outbox_ops', 'sent')) {
              await m.addColumn(outboxOps, outboxOps.sent);
              // Refused as the app reads an answer (isOutboxRefusalStatus).
              final refusals = [
                for (var status = 400; status < 500; status++)
                  if (isOutboxRefusalStatus(status)) "'http:$status'",
              ].join(', ');
              await customStatement('''
              UPDATE outbox_ops SET idempotency_key =
                idempotency_key || ':' || lower(hex(randomblob(8)))
              WHERE idempotency_key IS NOT NULL
                AND last_error IN ($refusals)
            ''');
              await customStatement('''
              UPDATE outbox_ops SET sent = 1
              WHERE last_attempt_at IS NOT NULL
                AND (last_error IS NULL OR last_error NOT IN ($refusals))
            ''');
            }
          }
          if (from < 23) {
            // Who added an expense someone else paid (D-82). Rows cached
            // before read null until the next list refresh. Guarded like
            // v19: migration tests build partial databases.
            final hasExpenses = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'expenses_table';",
            ).get();
            if (hasExpenses.isNotEmpty &&
                !await hasColumn('expenses_table', 'created_by')) {
              await m.addColumn(expensesTable, expensesTable.createdBy);
            }
          }
          if (from < 24) {
            // What a list line is for: a planned meal, a chore's supplies
            // (plans/072 threads). Rows cached before read null until the
            // next list refresh. Guarded like v19: migration tests build
            // partial databases.
            final hasItems = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'list_items_table';",
            ).get();
            if (hasItems.isNotEmpty) {
              if (!await hasColumn('list_items_table', 'for_meal_plan_id')) {
                await m.addColumn(listItemsTable, listItemsTable.forMealPlanId);
              }
              if (!await hasColumn('list_items_table', 'for_chore_id')) {
                await m.addColumn(listItemsTable, listItemsTable.forChoreId);
              }
              await _createListItemLinkIndexes();
            }
          }
          if (from < 25) {
            // Which receipt ticked a list line (plans/072 thread 3). Guarded
            // like v19: migration tests build partial databases.
            final hasItems = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'list_items_table';",
            ).get();
            if (hasItems.isNotEmpty &&
                !await hasColumn('list_items_table', 'ticked_by_expense_id')) {
              await m.addColumn(
                  listItemsTable, listItemsTable.tickedByExpenseId);
            }
          }
          if (from < 26) {
            // Which expense covers a list line. Guarded like v19: migration
            // tests build partial databases.
            final hasItems = await customSelect(
              'SELECT 1 FROM sqlite_master '
              "WHERE type = 'table' AND name = 'list_items_table';",
            ).get();
            if (hasItems.isNotEmpty &&
                !await hasColumn('list_items_table', 'generated_expense_id')) {
              await m.addColumn(
                  listItemsTable, listItemsTable.generatedExpenseId);
            }
          }
        },
        beforeOpen: (details) async {
          await customStatement('pragma foreign_keys = ON;');
          // WAL lets interactive reads (watch streams, one-shot lookups) run
          // concurrently with a large background write that holds the writer —
          // e.g. the ~280k-row grocery seed and its FTS rebuild. On the default
          // rollback-journal mode the single serial connection stalls every
          // read behind that write, which is a big part of why adding to a list
          // felt frozen right after first launch. busy_timeout makes a
          // contended writer wait for the lock instead of failing outright.
          // Native only: the web (sqlite3 wasm) VFS does not support WAL.
          if (!kIsWeb) {
            await customStatement('pragma journal_mode = WAL;');
            await customStatement('pragma busy_timeout = 5000;');
          }
        },
      );

  Stream<List<ListsTableData>> watchListsByGroup(String groupId) {
    return (select(listsTable)..where((t) => t.groupId.equals(groupId)))
        .watch();
  }

  Future<List<ListsTableData>> getListsByGroupOnce(String groupId) {
    return (select(listsTable)..where((t) => t.groupId.equals(groupId))).get();
  }

  Future<String?> getListGroupId(String listId) async {
    final row = await (select(listsTable)..where((t) => t.id.equals(listId)))
        .getSingleOrNull();
    return row?.groupId;
  }

  Future<String?> getListType(String listId) async {
    final row = await (select(listsTable)..where((t) => t.id.equals(listId)))
        .getSingleOrNull();
    return row?.type;
  }

  Stream<List<ListItemsTableData>> watchItemsByList(String listId) {
    return (select(listItemsTable)..where((t) => t.listId.equals(listId)))
        .watch();
  }

  /// Marks the priced lines of [listId], or those among [itemIds], that no
  /// expense covers yet as covered by [expenseId]: what the server has just
  /// done with them, until its own copy is read again.
  Future<void> markListItemsCharged(String expenseId,
          {String? listId, Iterable<String> itemIds = const []}) =>
      (update(listItemsTable)
            ..where((t) =>
                (listId != null
                    ? t.listId.equals(listId)
                    : t.id.isIn(itemIds)) &
                t.priceCents.isNotNull() &
                t.generatedExpenseId.isNull()))
          .write(ListItemsTableCompanion(generatedExpenseId: Value(expenseId)));

  /// Frees the lines [expenseId] covered: it is deleted.
  Future<void> freeListItemsCharged(String expenseId) => (update(listItemsTable)
        ..where((t) => t.generatedExpenseId.equals(expenseId)))
      .write(const ListItemsTableCompanion(generatedExpenseId: Value(null)));

  Future<List<ListItemsTableData>> getItemsByListOnce(String listId) {
    return (select(listItemsTable)..where((t) => t.listId.equals(listId)))
        .get();
  }

  Future<void> deleteListsForGroupExcluding(
    String groupId,
    Set<String> keepIds,
  ) async {
    await (delete(listsTable)
          ..where((t) => t.groupId.equals(groupId) & t.id.isNotIn(keepIds)))
        .go();
  }

  Future<void> updateListName(String listId, String name) async {
    await (update(listsTable)..where((t) => t.id.equals(listId)))
        .write(ListsTableCompanion(name: Value(name)));
  }

  Future<void> upsertListsRows(Iterable<ListsTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(listsTable, rows.toList(growable: false));
    });
  }

  Future<void> upsertListItemsRows(
      Iterable<ListItemsTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(listItemsTable, rows.toList(growable: false));
    });
  }

  Future<void> deleteItemsForList(String listId) async {
    await (delete(listItemsTable)..where((t) => t.listId.equals(listId))).go();
  }

  Future<void> deleteListItemsByIds(List<String> ids) async {
    if (ids.isEmpty) return;
    await (delete(listItemsTable)..where((t) => t.id.isIn(ids))).go();
  }

  /// What this database has seen up to now: taken before asking the server
  /// for something, and handed to [answeredSince] and [isCurrent] when the
  /// answer comes.
  DatabaseMoment get moment => (answered: _answeredCount, user: _userCount);

  /// Changes the server has answered, newest last, with their count then. In
  /// memory: only a refresh that was under way at the time asks. Bounded.
  final List<({int at, OutboxOp op})> _answered = [];
  int _answeredCount = 0;
  int _userCount = 0;
  static const int _answeredCapacity = 2000;

  /// The changes that went out and left the outbox after [moment], oldest
  /// first. An answer asked for at [moment] may have been written before the
  /// server applied them, and nothing queued says so any more: whoever lays
  /// queued changes over that answer lays these over it too, or the refresh
  /// puts back what the person has just changed.
  List<OutboxOp> answeredSince(DatabaseMoment moment) => [
        for (final entry in _answered)
          if (entry.at > moment.answered) entry.op,
      ];

  /// False once the device was emptied after [moment] (a sign-out): what was
  /// asked for before belongs to the person who left.
  bool isCurrent(DatabaseMoment moment) => moment.user == _userCount;

  /// Keeps what [answeredSince] tells of [ops], which are leaving the outbox.
  /// One that never went out (an undone change) told the server nothing.
  void _noteAnswered(Iterable<OutboxOp> ops, {bool here = true}) {
    for (final op in ops) {
      if (!op.sent) continue;
      _answered.add((at: ++_answeredCount, op: op));
      if (here) _tellTabs({'op': op.toJson()});
    }
    if (_answered.length > _answeredCapacity) {
      _answered.removeRange(0, _answered.length - _answeredCapacity);
    }
  }

  /// The server's id for each temporary one that has synced, whichever tab
  /// sent the create. Repositories keep their own map of what they sent.
  final Map<String, String> syncedIds = {};

  /// Something made here as [from] is [to] on the server.
  void noteSyncedId(String from, String to) {
    syncedIds[from] = to;
    _tellTabs({'from': from, 'to': to});
  }

  // -- the web app open in several tabs --------------------------------------
  //
  // Tabs share the database and nothing else: one may send a change while
  // another waits for a refresh the server answered before it. What a tab
  // keeps in memory for such cases ([answeredSince], [syncedIds], a sign-out)
  // goes into one row, in the transaction it belongs to, and every
  // transaction begins with reading what other tabs added.

  /// Off where one app owns the database.
  static bool tabsShareDatabase = kIsWeb;
  static const String _tabsKey = 'tabs';
  static const int _tabsCapacity = 200;

  /// The number of the last entry read or written here.
  int _heard = 0;
  final List<Map<String, Object?>> _untold = [];

  void _tellTabs(Map<String, Object?> news) {
    if (tabsShareDatabase) _untold.add(news);
  }

  @override
  Future<T> transaction<T>(Future<T> Function() action,
      {bool requireNew = false}) {
    if (!tabsShareDatabase) {
      return super.transaction(action, requireNew: requireNew);
    }
    return super.transaction(() async {
      await hearOtherTabs();
      final result = await action();
      await _writeUntold();
      return result;
    }, requireNew: requireNew);
  }

  /// Takes in what other tabs of the app did to this database since. Every
  /// transaction starts with it.
  Future<void> hearOtherTabs() async {
    if (!tabsShareDatabase) return;
    final number = responseCaches.statusCode;
    final newest = await (selectOnly(responseCaches)
          ..addColumns([number])
          ..where(responseCaches.cacheKey.equals(_tabsKey)))
        .map((row) => row.read(number))
        .getSingleOrNull();
    if (newest == null || newest <= _heard) return;
    final row = await getResponseCache(_tabsKey);
    for (final entry in _tabNews(row)) {
      if ((entry['n'] as int) <= _heard) continue;
      if (entry['out'] == true) {
        _userCount++;
      } else if (entry['op'] case final Map op) {
        _noteAnswered([OutboxOp.fromJson(op.cast<String, dynamic>())],
            here: false);
      } else if (entry
          case {'from': final String from, 'to': final String to}) {
        syncedIds[from] = to;
      }
    }
    _heard = newest;
  }

  static List<Map<String, Object?>> _tabNews(ResponseCache? row) => [
        if (row != null)
          for (final entry in jsonDecode(row.bodyJson) as List)
            (entry as Map).cast<String, Object?>(),
      ];

  Future<void> _writeUntold() async {
    if (_untold.isEmpty) return;
    final row = await getResponseCache(_tabsKey);
    var number = row?.statusCode ?? 0;
    if (number < _heard) number = _heard;
    final news = [
      ..._tabNews(row),
      for (final entry in _untold) {...entry, 'n': ++number},
    ];
    _untold.clear();
    if (news.length > _tabsCapacity) {
      news.removeRange(0, news.length - _tabsCapacity);
    }
    await into(responseCaches).insert(
      ResponseCachesCompanion.insert(
        cacheKey: _tabsKey,
        statusCode: number,
        bodyJson: jsonEncode(news),
        // Not an answer of the server's (see lastSyncProvider).
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
      ),
      mode: InsertMode.insertOrReplace,
    );
    _heard = number;
  }

  Future<void> enqueueOutbox({
    required String id,
    required String type,
    required Map<String, dynamic> payload,
    String? idempotencyKey,
    String? entityType,
    String? entityId,
  }) async {
    // Never ahead of what is queued already: a device clock set back would
    // send a change before the create it is for.
    var createdAt = DateTime.now();
    final newest = await (selectOnly(outboxOps)
          ..addColumns([outboxOps.createdAt.max()]))
        .map((row) => row.read(outboxOps.createdAt.max()))
        .getSingle();
    if (newest != null && newest.isAfter(createdAt)) createdAt = newest;
    await into(outboxOps).insert(
      OutboxOpsCompanion.insert(
        id: id,
        type: type,
        payloadJson: jsonEncode(payload),
        idempotencyKey: Value(idempotencyKey),
        entityType: Value(entityType),
        entityId: Value(entityId),
        createdAt: createdAt,
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  /// Number of queued ops, reactive. Emits after every insert and delete, so
  /// a listener sees the enqueue of a user's change even when the coordinator
  /// drains it a moment later.
  Stream<int> watchOutboxCount() {
    return outboxOps.count().watchSingle();
  }

  /// Drops every queued op on [entityId], whatever its type.
  Future<void> deleteOutboxOpsForEntity(String entityId) async {
    await _dropOps(
        delete(outboxOps)..where((t) => t.entityId.equals(entityId)));
  }

  /// Queued ops whose payload names [id]: the temp id of something made
  /// offline that another thing waits on (a meal its recipe, a note the list
  /// it links to).
  Future<List<OutboxOp>> getOutboxOpsNaming(String id) =>
      (select(outboxOps)..where((t) => t.payloadJson.like('%$id%'))).get();

  /// Drops still-queued ops of [type] targeting [entityId]. Used to coalesce
  /// last-write-wins ops (e.g. pinwall note moves) so only the newest queued
  /// value survives.
  Future<void> deleteOutboxOpsByTypeAndEntity(
      String type, String entityId) async {
    await _dropOps(delete(outboxOps)
      ..where((t) => t.type.equals(type) & t.entityId.equals(entityId)));
  }

  /// Queue order: oldest first, then insertion order. `created_at` is stored
  /// in whole seconds, so a list created offline and the item added to it a
  /// moment later usually tie — without the rowid tiebreak SQLite may hand the
  /// item create to the drainer first, against a list the server doesn't have.
  static final List<OrderClauseGenerator<$OutboxOpsTable>> _outboxOrder = [
    (t) => OrderingTerm(expression: t.createdAt),
    (t) => OrderingTerm(expression: t.rowId),
  ];

  Future<List<OutboxOp>> getOutboxBatch({int limit = 50}) {
    return (select(outboxOps)
          ..orderBy(_outboxOrder)
          ..limit(limit))
        .get();
  }

  Future<List<OutboxOp>> getOutboxBatchByTypes(
    List<String> types, {
    int limit = 50,
    Duration minBackoff = const Duration(seconds: 5),
    int maxAttempts = 10,
  }) {
    final cutoff = clock.now().subtract(minBackoff);
    // An attempt the clock says is still to come was made before the device
    // clock was set back: it holds nothing up.
    final ahead = clock.now().add(const Duration(minutes: 1));
    // An op whose entity has an earlier op still backing off waits for it:
    // sent ahead, a later change of the same item (an untick after a tick
    // the server failed on) would land first and then be overwritten by the
    // retry.
    final waiting = alias(outboxOps, 'waiting');
    return (select(outboxOps)
          ..where((t) =>
              t.type.isIn(types) &
              t.attemptCount.isSmallerThanValue(maxAttempts) &
              (t.lastAttemptAt.isNull() |
                  t.lastAttemptAt.isSmallerThanValue(cutoff) |
                  t.lastAttemptAt.isBiggerThanValue(ahead)) &
              notExistsQuery(select(waiting)
                ..where((w) =>
                    w.entityId.equalsExp(t.entityId) &
                    w.entityType.isExp(t.entityType) &
                    w.type.isIn(types) &
                    w.attemptCount.isSmallerThanValue(maxAttempts) &
                    w.lastAttemptAt.isBiggerOrEqualValue(cutoff) &
                    w.lastAttemptAt.isSmallerOrEqualValue(ahead) &
                    (w.createdAt.isSmallerThan(t.createdAt) |
                        (w.createdAt.equalsExp(t.createdAt) &
                            w.rowId.isSmallerThan(t.rowId))))))
          ..orderBy(_outboxOrder)
          ..limit(limit))
        .get();
  }

  /// Returns a single outbox op by ID, or null if it no longer exists.
  Future<OutboxOp?> getOutboxOpById(String id) {
    return (select(outboxOps)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// All queued ops of [type], oldest first.
  ///
  /// Used by blob-backed refreshes to re-splice optimistic rows after
  /// overwriting a cache with server state: unlike the row-backed tables there
  /// is no per-entity merge, so a refresh that lands before the drain would
  /// otherwise erase a create the user can still see queued.
  Future<List<OutboxOp>> getOutboxOpsByType(String type) {
    return (select(outboxOps)
          ..where((t) => t.type.equals(type))
          ..orderBy(_outboxOrder))
        .get();
  }

  /// All queued ops of any of [types], in the order they were made.
  Future<List<OutboxOp>> getOutboxOpsByTypes(List<String> types) {
    return (select(outboxOps)
          ..where((t) => t.type.isIn(types))
          ..orderBy(_outboxOrder))
        .get();
  }

  /// Number of queued ops of [type] already targeting [entityId]. Used to skip
  /// the optimistic-concurrency base when an edit chains onto an unsynced one
  /// (the chain is all ours, so there's no reliable server base to compare).
  Future<int> pendingOpCountForEntity(String type, String entityId) async {
    final result = await customSelect(
      'SELECT COUNT(*) AS c FROM outbox_ops WHERE type = ? AND entity_id = ?',
      variables: [Variable<String>(type), Variable<String>(entityId)],
    ).getSingle();
    return (result.data['c'] as int?) ?? 0;
  }

  /// Records a failed drain attempt.
  ///
  /// [countsTowardFailure] must be false when the request never reached the
  /// server (offline, connection refused). Such an attempt still stamps
  /// `lastAttemptAt` so the 5s backoff applies, but it must not advance
  /// `attempt_count` — that counter gates [getOutboxBatchByTypes], so counting
  /// offline attempts dead-letters valid ops that the server never saw.
  Future<void> markOutboxAttempt(
    String id, {
    String? error,
    bool countsTowardFailure = true,
  }) async {
    await (update(outboxOps)..where((t) => t.id.equals(id))).write(
      OutboxOpsCompanion(
        lastAttemptAt: Value(clock.now()),
        attemptCount: const Value.absent(),
        lastError: Value(error),
        sent: const Value(true),
      ),
    );
    if (!countsTowardFailure) return;
    await customUpdate(
      'UPDATE outbox_ops SET attempt_count = attempt_count + 1 WHERE id = ?',
      variables: [Variable<String>(id)],
      updates: {outboxOps},
    );
  }

  /// Fails [id] for good. [sent]: its request went out and may have
  /// landed; otherwise whether it was sent is left as it was (an op parked
  /// behind a failed create was never sent).
  Future<void> markOutboxPermanentFailure(String id,
      {String? error, int threshold = 10, bool sent = false}) async {
    await (update(outboxOps)..where((t) => t.id.equals(id))).write(
      OutboxOpsCompanion(
        lastAttemptAt: Value(clock.now()),
        attemptCount: Value(threshold),
        lastError: Value(error),
        sent: sent ? const Value(true) : const Value.absent(),
      ),
    );
  }

  /// Fails [id] for good because the server refused it: nothing it wrote
  /// landed, and the server keeps that refusal under its key. It is retried
  /// under [idempotencyKey] instead, so a Retry asks again rather than
  /// replaying the refusal (or meeting a 409 once its body has changed).
  Future<void> markOutboxRefused(String id,
      {required String error,
      required String? idempotencyKey,
      int threshold = 10}) async {
    await (update(outboxOps)..where((t) => t.id.equals(id))).write(
      OutboxOpsCompanion(
        lastAttemptAt: Value(clock.now()),
        attemptCount: Value(threshold),
        lastError: Value(error),
        sent: const Value(false),
        idempotencyKey: Value(idempotencyKey),
      ),
    );
  }

  /// Notes whether the ops [ids] have gone out: set as their request
  /// leaves, so one still in flight counts as one the server may hold.
  ///
  /// Tells no stream: nothing on screen shows it, and a sync must redraw
  /// once per request, not once more as it leaves.
  Future<void> setOutboxSent(List<String> ids, {required bool sent}) async {
    if (ids.isEmpty) return;
    await customUpdate(
      'UPDATE outbox_ops SET sent = ? '
      'WHERE id IN (${List.filled(ids.length, '?').join(', ')})',
      variables: [
        Variable<bool>(sent),
        for (final id in ids) Variable<String>(id),
      ],
    );
  }

  /// Reads [ids] and marks them sent in one step, right before their request
  /// goes out: from here on they may land. What is no longer queued (undone
  /// a moment ago) is left out, so it is not sent after all. The ops come
  /// back as they were, [OutboxOp.sent] included.
  Future<List<OutboxOp>> claimOutboxOps(List<String> ids) =>
      transaction(() async {
        final ops = await (select(outboxOps)
              ..where((t) => t.id.isIn(ids))
              ..orderBy(_outboxOrder))
            .get();
        await setOutboxSent([
          for (final op in ops)
            if (!op.sent) op.id
        ], sent: true);
        return ops;
      });

  Future<void> deleteOutboxOp(String id) => deleteOutboxOps([id]);

  /// Drops [ids] from the outbox, noting those that went out (see
  /// [answeredSince]).
  Future<void> deleteOutboxOps(List<String> ids) async {
    if (ids.isEmpty) return;
    await _dropOps(delete(outboxOps)..where((t) => t.id.isIn(ids)));
  }

  Future<void> _dropOps(DeleteStatement<$OutboxOpsTable, OutboxOp> ops) async {
    // What other tabs are to hear is written with it.
    if (tabsShareDatabase) {
      await transaction(() async => _noteAnswered(await ops.goAndReturn()));
    } else {
      _noteAnswered(await ops.goAndReturn());
    }
  }

  /// Removes the optimistic local row for an [entityType]/[entityId] pair when
  /// a failed *create* is discarded — the server never accepted it, so the row
  /// is pure ghost data. Unknown/cache-backed types are a no-op.
  Future<void> deleteLocalEntity(String entityType, String entityId) async {
    switch (entityType) {
      case 'listItem':
        await (delete(listItemsTable)..where((t) => t.id.equals(entityId)))
            .go();
      case 'list':
        await _deleteLocalOnlyList(entityId);
      case 'expense':
        await (delete(expensesTable)..where((t) => t.id.equals(entityId))).go();
      case 'recipe':
        await (delete(recipesTable)..where((t) => t.id.equals(entityId))).go();
      // Blob-backed entities have no row to delete — splice them out of the
      // cached JSON instead. Without this, discarding a dead-lettered create
      // leaves a phantom the server will never have and the user can never
      // remove.
      case 'chore':
        await _spliceFromBlobCaches(
          entityId,
          idOf: (entry) =>
              entry['chore'] is Map ? entry['chore']['id'] as String? : null,
        );
      case 'settlement':
        await _spliceFromSettlementsCaches(entityId);
      case 'pinwallPost':
        await _spliceFromPinwallCaches(entityId);
    }
  }

  /// Drops a discarded pinwall note from every cached board, along with the
  /// edits and moves still queued against its temporary id — they target a
  /// note the server will never have.
  Future<void> _spliceFromPinwallCaches(String entityId) async {
    await (delete(outboxOps)..where((t) => t.entityId.equals(entityId))).go();
    final rows = await select(pinwallPostsCaches).get();
    for (final row in rows) {
      try {
        final decoded = jsonDecode(row.postsJson);
        if (decoded is! List) continue;
        final kept =
            decoded.where((e) => !(e is Map && e['id'] == entityId)).toList();
        if (kept.length == decoded.length) continue;
        await upsertPinwallPosts(
          groupId: row.groupId,
          postsJson: jsonEncode(kept),
        );
      } catch (_) {
        // Best-effort cleanup; a later refresh reconciles.
      }
    }
  }

  /// Drops a list created offline whose create was discarded: its row, its
  /// items, and every op still queued against its temporary id (its items'
  /// creates and edits), none of which can ever reach the server. Only
  /// temporary (`local-…`) ids, which appear nowhere but this list's own ops.
  Future<void> _deleteLocalOnlyList(String listId) async {
    if (!listId.startsWith('local-')) return;
    await transaction(() async {
      await (delete(listsTable)..where((t) => t.id.equals(listId))).go();
      await (delete(listItemsTable)..where((t) => t.listId.equals(listId)))
          .go();
      await (delete(outboxOps)
            ..where((t) =>
                t.entityId.equals(listId) | t.payloadJson.like('%$listId%')))
          .go();
    });
  }

  /// Removes any entry identified by [idOf] == [entityId] from every cached
  /// current-chores blob. Group-agnostic: the outbox op carries only the entity
  /// id, and a household count is small enough to scan.
  Future<void> _spliceFromBlobCaches(
    String entityId, {
    required String? Function(Map entry) idOf,
  }) async {
    final rows = await select(currentChoresCaches).get();
    for (final row in rows) {
      try {
        final decoded = jsonDecode(row.choresJson);
        if (decoded is! List) continue;
        final kept =
            decoded.where((e) => !(e is Map && idOf(e) == entityId)).toList();
        if (kept.length == decoded.length) continue;
        await upsertCurrentChores(
          groupId: row.groupId,
          choresJson: jsonEncode(kept),
        );
      } catch (_) {
        // Best-effort cleanup; a later refresh reconciles.
      }
    }
  }

  Future<void> _spliceFromSettlementsCaches(String entityId) async {
    final rows = await select(settlementsCaches).get();
    for (final row in rows) {
      try {
        final decoded = jsonDecode(row.settlementsJson);
        if (decoded is! List) continue;
        final kept =
            decoded.where((e) => !(e is Map && e['id'] == entityId)).toList();
        if (kept.length == decoded.length) continue;
        await upsertSettlements(
          groupId: row.groupId,
          settlementsJson: jsonEncode(kept),
        );
      } catch (_) {
        // Best-effort cleanup; a later refresh reconciles.
      }
    }
  }

  Future<int> outboxCount() async {
    final result = await customSelect(
      'SELECT COUNT(*) AS c FROM outbox_ops',
    ).getSingle();
    return (result.data['c'] as int?) ?? 0;
  }

  /// Ops still to send and dead-lettered ops (attempt_count >= maxAttempts,
  /// which only a person's retry sends again), leaving out [exceptTypes].
  Future<({int pending, int failed})> outboxCountsExcept(
    List<String> exceptTypes, {
    int maxAttempts = 10,
  }) async {
    final rows = await (selectOnly(outboxOps)
          ..addColumns([outboxOps.attemptCount])
          ..where(outboxOps.type.isNotIn(exceptTypes)))
        .get();
    final failed = rows
        .where((row) => row.read(outboxOps.attemptCount)! >= maxAttempts)
        .length;
    return (pending: rows.length - failed, failed: failed);
  }

  /// Queued ops, dead-lettered ops and unresolved conflicts, in one reactive
  /// query: it re-runs only when those tables change, so the sync banner
  /// follows the outbox without polling it.
  Stream<({int pending, int failed, int conflicts})> watchOutboxCounts(
      {int maxAttempts = 10}) {
    return customSelect(
      'SELECT '
      '(SELECT COUNT(*) FROM outbox_ops WHERE attempt_count < ?1) AS p, '
      '(SELECT COUNT(*) FROM outbox_ops WHERE attempt_count >= ?1) AS f, '
      '(SELECT COUNT(*) FROM conflicts WHERE resolved_at IS NULL) AS c',
      variables: [Variable.withInt(maxAttempts)],
      readsFrom: {outboxOps, conflicts},
    ).watchSingle().map((row) => (
          pending: row.read<int>('p'),
          failed: row.read<int>('f'),
          conflicts: row.read<int>('c'),
        ));
  }

  /// Ids of the still-queued ops (not dead-lettered). Compared before and
  /// after a drain pass, they tell whether the pass got anything through.
  Future<Set<String>> outboxPendingIds({int maxAttempts = 10}) async {
    final rows = await (selectOnly(outboxOps)
          ..addColumns([outboxOps.id])
          ..where(outboxOps.attemptCount.isSmallerThanValue(maxAttempts)))
        .get();
    return {for (final row in rows) row.read(outboxOps.id)!};
  }

  Future<int> outboxPendingCount({int maxAttempts = 10}) async {
    final result = await customSelect(
      'SELECT COUNT(*) AS c FROM outbox_ops WHERE attempt_count < ?',
      variables: [Variable.withInt(maxAttempts)],
    ).getSingle();
    return (result.data['c'] as int?) ?? 0;
  }

  /// All dead-lettered ops (attempt_count >= maxAttempts), newest first, for
  /// the failed-changes review surface.
  Future<List<OutboxOp>> getFailedOutboxOps({int maxAttempts = 10}) {
    return (select(outboxOps)
          ..where((t) => t.attemptCount.isBiggerOrEqualValue(maxAttempts))
          ..orderBy([
            (t) => OrderingTerm(
                expression: t.lastAttemptAt, mode: OrderingMode.desc)
          ]))
        .get();
  }

  /// Reactive view of dead-lettered ops, used by the per-row failed flag and
  /// the review sheet so the UI updates as the user retries/discards.
  Stream<List<OutboxOp>> watchFailedOutboxOps({int maxAttempts = 10}) {
    return (select(outboxOps)
          ..where((t) => t.attemptCount.isBiggerOrEqualValue(maxAttempts))
          ..orderBy([
            (t) => OrderingTerm(
                expression: t.lastAttemptAt, mode: OrderingMode.desc)
          ]))
        .watch();
  }

  /// Reactive view of still-queued ops (attempt_count < maxAttempts), oldest
  /// first — drives the "what is syncing" list in the sync-status sheet.
  Stream<List<OutboxOp>> watchPendingOutboxOps({int maxAttempts = 10}) {
    return (select(outboxOps)
          ..where((t) => t.attemptCount.isSmallerThanValue(maxAttempts))
          ..orderBy([
            (t) => OrderingTerm(expression: t.createdAt, mode: OrderingMode.asc)
          ]))
        .watch();
  }

  /// Name of a cached list item, or null when it is not in the local cache.
  /// Best-effort lookup used to label queued `updateItem` ops, whose payload
  /// carries only the item id and the patch.
  Future<String?> getListItemNameById(String id) async {
    final row = await (select(listItemsTable)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row?.name;
  }

  /// Re-arms dead-lettered ops for another drain pass: resets attempt_count to
  /// 0 and clears the backoff timestamp/error so [getOutboxBatchByTypes] picks
  /// them up again. Pass an [id] to re-arm a single op, or omit to re-arm all.
  Future<void> resetFailedOutboxOps({String? id, int maxAttempts = 10}) async {
    final query = update(outboxOps)
      ..where((t) => id != null
          ? t.id.equals(id)
          : t.attemptCount.isBiggerOrEqualValue(maxAttempts));
    await query.write(
      const OutboxOpsCompanion(
        attemptCount: Value(0),
        lastAttemptAt: Value(null),
        lastError: Value(null),
      ),
    );
  }

  Future<int> outboxFailedCount({int maxAttempts = 10}) async {
    final result = await customSelect(
      'SELECT COUNT(*) AS c FROM outbox_ops WHERE attempt_count >= ?',
      variables: [Variable.withInt(maxAttempts)],
    ).getSingle();
    return (result.data['c'] as int?) ?? 0;
  }

  // ---------------------------------------------------------------------------
  // Conflicts (edit conflicts surfaced by the server's 409-with-current-state)
  // ---------------------------------------------------------------------------

  Future<List<Conflict>> getConflicts() async {
    return (select(conflicts)..where((t) => t.resolvedAt.isNull())).get();
  }

  Stream<List<Conflict>> watchConflicts() {
    return (select(conflicts)..where((t) => t.resolvedAt.isNull())).watch();
  }

  Future<int> conflictCount() async {
    final result = await customSelect(
      'SELECT COUNT(*) AS c FROM conflicts WHERE resolved_at IS NULL',
    ).getSingle();
    return (result.data['c'] as int?) ?? 0;
  }

  Future<void> resolveConflict(String id) async {
    await (update(conflicts)..where((t) => t.id.equals(id))).write(
      ConflictsCompanion(resolvedAt: Value(DateTime.now())),
    );
  }

  Future<void> insertConflict(ConflictsCompanion entry) async {
    await into(conflicts).insert(entry, mode: InsertMode.insertOrReplace);
  }

  /// Clears every unresolved conflict recorded for the given op types.
  /// Used to sweep conflicts that should never have been recorded (ops whose
  /// endpoints have no edit-conflict semantics), which would otherwise pin the
  /// "needs your review" banner forever.
  Future<void> resolveConflictsByEntityTypes(List<String> types) async {
    await (update(conflicts)
          ..where((t) => t.entityType.isIn(types) & t.resolvedAt.isNull()))
        .write(ConflictsCompanion(resolvedAt: Value(DateTime.now())));
  }

  /// Points queued ops naming [oldId], a temp id, at the server id [newId]
  /// in their payload. Every create handler calls it once its create has
  /// landed.
  ///
  /// An op that waited for that create while it had failed for good
  /// (`waitsForQueuedCreate`) failed for good with it: a change to the thing
  /// itself (named in `entity_id`), or another thing naming it in its
  /// payload (a meal planned with a recipe made offline, a note linked to a
  /// list made offline). Each is re-armed here, so it goes out after a Retry
  /// of the create alone instead of staying failed behind a create the
  /// server has.
  Future<void> rewriteOutboxPayloadIds({
    required String oldId,
    required String newId,
  }) async {
    await (update(outboxOps)
          ..where((t) =>
              t.attemptCount.isBiggerOrEqualValue(kOutboxMaxAttempts) &
              (t.entityId.equals(oldId) | t.payloadJson.like('%$oldId%'))))
        .write(const OutboxOpsCompanion(
      attemptCount: Value(0),
      lastAttemptAt: Value(null),
      lastError: Value(null),
    ));
    // An order that went out naming the line by its temporary id reads
    // differently from here on, and the server refuses another body under a
    // key it knows: it goes out again under a new one.
    await customUpdate(
      'UPDATE outbox_ops SET payload_json = replace(payload_json, ?, ?), '
      "idempotency_key = CASE WHEN sent AND type = 'reorderItems' "
      "THEN 'reorderItems:' || lower(hex(randomblob(16))) "
      'ELSE idempotency_key END WHERE payload_json LIKE ?',
      variables: [
        Variable<String>(oldId),
        Variable<String>(newId),
        Variable<String>('%$oldId%'),
      ],
      updates: {outboxOps},
    );
  }

  /// Re-points the `entity_id` column of queued ops from a temp id to the
  /// server id, the column-side twin of [rewriteOutboxPayloadIds], which
  /// runs first. Without it, per-entity lookups ([pendingOpCountForEntity],
  /// "is a create still queued?") miss follow-up ops queued against the temp
  /// id before it synced.
  Future<void> rewriteOutboxEntityIds({
    required String oldId,
    required String newId,
  }) async {
    await (update(outboxOps)..where((t) => t.entityId.equals(oldId)))
        .write(OutboxOpsCompanion(entityId: Value(newId)));
  }

  /// Per meal and per chore, how many of the household's list lines are for
  /// it and how many of those are ticked (plans/072 threads), redone on
  /// every list write. Only lines with a link are read (two partial indexes).
  Stream<List<({String? meal, String? chore, int total, int ticked})>>
      watchListItemLinkTallies(String groupId) {
    return customSelect(
      'SELECT li.for_meal_plan_id AS meal, li.for_chore_id AS chore, '
      'COUNT(*) AS total, SUM(li.checked) AS ticked '
      'FROM list_items_table li JOIN lists_table l ON l.id = li.list_id '
      'WHERE l.group_id = ? '
      'AND (li.for_meal_plan_id IS NOT NULL OR li.for_chore_id IS NOT NULL) '
      'GROUP BY li.for_meal_plan_id, li.for_chore_id',
      variables: [Variable<String>(groupId)],
      readsFrom: {listItemsTable, listsTable},
    ).watch().map((rows) => [
          for (final row in rows)
            (
              meal: row.readNullable<String>('meal'),
              chore: row.readNullable<String>('chore'),
              total: row.read<int>('total'),
              ticked: row.readNullable<int>('ticked') ?? 0,
            ),
        ]);
  }

  /// Replaces the payload of the queued op [id].
  Future<void> setOutboxPayload(String id, Map<String, dynamic> payload) =>
      (update(outboxOps)..where((t) => t.id.equals(id))).write(
        OutboxOpsCompanion(payloadJson: Value(jsonEncode(payload))),
      );

  /// Updates the canonical link carried by a queued list-item create/add.
  /// Local grocery ids are deliberately kept out of the public list API when
  /// they are not UUIDs, but retaining them in the durable outbox lets temp-id
  /// reconciliation preserve the on-device intelligence link.
  Future<void> updatePendingListItemCanonicalId({
    required String entityId,
    required String? canonicalItemId,
  }) async {
    final rows = await (select(outboxOps)
          ..where((t) =>
              t.entityId.equals(entityId) &
              t.type.isIn(const ['createItem', 'addItemAmount']) &
              // One that went out may have reached the server, or is on its
              // way there: its retry must send the same body, or the server
              // refuses the key.
              t.sent.equals(false) &
              t.lastAttemptAt.isNull()))
        .get();
    for (final row in rows) {
      final decoded = jsonDecode(row.payloadJson);
      if (decoded is! Map<String, dynamic>) continue;
      if (canonicalItemId == null) {
        decoded.remove('canonicalItemId');
      } else {
        decoded['canonicalItemId'] = canonicalItemId;
      }
      await (update(outboxOps)..where((t) => t.id.equals(row.id))).write(
        OutboxOpsCompanion(payloadJson: Value(jsonEncode(decoded))),
      );
    }
  }

  Future<void> replaceTempItemId({
    required String tempId,
    required ListItem server,
    bool keepLocal = false,
    bool keepPosition = false,
  }) async {
    final local = await (select(listItemsTable)
          ..where((t) => t.id.equals(tempId)))
        .getSingleOrNull();
    await (delete(listItemsTable)..where((t) => t.id.equals(tempId))).go();
    if (keepLocal && local != null) {
      await upsertListItemsRows([
        local.toCompanion(false).copyWith(
              id: Value(server.id),
              listId: Value(server.listId),
              addedBy: Value(local.addedBy ?? server.addedBy),
              createdAt: Value(server.createdAt),
            ),
      ]);
      return;
    }
    await upsertListItemsRows([
      ListItemsTableCompanion(
        id: Value(server.id),
        listId: Value(server.listId),
        name: Value(server.name),
        quantity: Value(server.quantity),
        unit: Value(server.unit),
        checked: Value(server.checked),
        position: Value(
            keepPosition && local != null ? local.position : server.position),
        priceCents: Value(server.priceCents ?? local?.priceCents),
        canonicalItemId:
            Value(server.canonicalItemId ?? local?.canonicalItemId),
        // The optimistic row already knows who added it; keep that when the
        // server response predates the column or omits it.
        addedBy: Value(server.addedBy ?? local?.addedBy),
        // A response that leaves the note out (`omitempty`, an older
        // server) keeps the one the optimistic row carried.
        note: Value(server.note.isNotEmpty ? server.note : (local?.note ?? '')),
        createdAt: Value(server.createdAt),
        updatedAt: Value(server.updatedAt),
        // What the line is for (plans/072): the server's, else the one the
        // optimistic row carried (its meal or chore not synced yet, or a
        // server without links).
        forMealPlanId: Value(server.forMealPlanId ?? local?.forMealPlanId),
        forChoreId: Value(server.forChoreId ?? local?.forChoreId),
        tickedByExpenseId: Value(server.checked
            ? server.tickedByExpenseId ?? local?.tickedByExpenseId
            : null),
        generatedExpenseId: Value(server.generatedExpenseId),
      )
    ]);
  }

  /// Points every list line for [oldId] (a meal, chore or receipt's
  /// expense made on this device) at [newId], its server id, and answers
  /// the lines whose links the server has not been told, each with the
  /// field it names (`for_meal_plan_id`, `for_chore_id`,
  /// `ticked_by_expense_id`): all but those whose queued write still
  /// carries the link (the caller's [rewriteOutboxPayloadIds] has already
  /// moved it to [newId]); one sent, or whose link was withheld, gets it
  /// through an edit.
  Future<List<({String listId, String itemId, String field})>>
      adoptListItemLinkTarget({
    required String oldId,
    required String newId,
  }) async {
    final rows = await (select(listItemsTable)
          ..where((t) =>
              t.forMealPlanId.equals(oldId) |
              t.forChoreId.equals(oldId) |
              t.tickedByExpenseId.equals(oldId)))
        .get();
    if (rows.isEmpty) return const [];
    await (update(listItemsTable)..where((t) => t.forMealPlanId.equals(oldId)))
        .write(ListItemsTableCompanion(forMealPlanId: Value(newId)));
    await (update(listItemsTable)..where((t) => t.forChoreId.equals(oldId)))
        .write(ListItemsTableCompanion(forChoreId: Value(newId)));
    await (update(listItemsTable)
          ..where((t) => t.tickedByExpenseId.equals(oldId)))
        .write(ListItemsTableCompanion(tickedByExpenseId: Value(newId)));
    final queued = {
      for (final op in await getOutboxOpsByTypes(
          const ['createItem', 'addItemAmount', 'updateItem']))
        if (op.entityId != null && op.payloadJson.contains(newId)) op.entityId!,
    };
    return [
      for (final row in rows)
        if (!queued.contains(row.id))
          (
            listId: row.listId,
            itemId: row.id,
            field: row.forMealPlanId == oldId
                ? 'for_meal_plan_id'
                : row.forChoreId == oldId
                    ? 'for_chore_id'
                    : 'ticked_by_expense_id',
          ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Expenses + summary cache
  // ---------------------------------------------------------------------------

  Stream<List<ExpensesTableData>> watchExpensesByGroup(String groupId) {
    return (select(expensesTable)
          ..where((t) => t.groupId.equals(groupId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.date),
            (t) => OrderingTerm.desc(t.createdAt)
          ]))
        .watch();
  }

  Future<List<ExpensesTableData>> getExpensesByGroupOnce(String groupId) {
    return (select(expensesTable)..where((t) => t.groupId.equals(groupId)))
        .get();
  }

  Future<void> upsertExpensesRows(Iterable<ExpensesTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(expensesTable, rows.toList(growable: false));
    });
  }

  Future<void> clearExpensesForGroup(String groupId) async {
    await (delete(expensesTable)..where((t) => t.groupId.equals(groupId))).go();
  }

  Stream<FinanceSummary?> watchFinanceSummary(String groupId) {
    return (select(financeSummaries)..where((t) => t.groupId.equals(groupId)))
        .watchSingleOrNull();
  }

  Future<void> upsertFinanceSummary({
    required String groupId,
    required Map<String, dynamic> summaryJson,
  }) async {
    await into(financeSummaries).insert(
      FinanceSummariesCompanion(
        groupId: Value(groupId),
        summaryJson: Value(jsonEncode(summaryJson)),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Current chores cache
  // ---------------------------------------------------------------------------

  Stream<CurrentChoresCache?> watchCurrentChores(String groupId) {
    return (select(currentChoresCaches)
          ..where((t) => t.groupId.equals(groupId)))
        .watchSingleOrNull();
  }

  Future<CurrentChoresCache?> getCurrentChoresOnce(String groupId) {
    return (select(currentChoresCaches)
          ..where((t) => t.groupId.equals(groupId)))
        .getSingleOrNull();
  }

  Future<void> upsertCurrentChores({
    required String groupId,
    required String choresJson,
  }) async {
    await into(currentChoresCaches).insert(
      CurrentChoresCachesCompanion(
        groupId: Value(groupId),
        choresJson: Value(choresJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Settlements cache
  // ---------------------------------------------------------------------------

  Stream<SettlementsCache?> watchSettlements(String groupId) {
    return (select(settlementsCaches)..where((t) => t.groupId.equals(groupId)))
        .watchSingleOrNull();
  }

  Future<SettlementsCache?> getSettlementsOnce(String groupId) {
    return (select(settlementsCaches)..where((t) => t.groupId.equals(groupId)))
        .getSingleOrNull();
  }

  Future<void> upsertSettlements({
    required String groupId,
    required String settlementsJson,
  }) async {
    await into(settlementsCaches).insert(
      SettlementsCachesCompanion(
        groupId: Value(groupId),
        settlementsJson: Value(settlementsJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Calendar / meal-plan range caches
  // ---------------------------------------------------------------------------

  /// How many windows to retain per household. Paging a year back and forth
  /// should be instant without letting the cache grow unbounded.
  static const int kRangeCacheRetained = 24;

  Future<CalendarCache?> getCalendarRange(String groupId, String rangeKey) {
    return (select(calendarCaches)
          ..where(
              (t) => t.groupId.equals(groupId) & t.rangeKey.equals(rangeKey)))
        .getSingleOrNull();
  }

  /// Every cached calendar window of [groupId].
  Future<List<CalendarCache>> getCalendarRanges(String groupId) {
    return (select(calendarCaches)..where((t) => t.groupId.equals(groupId)))
        .get();
  }

  Future<void> upsertCalendarRange({
    required String groupId,
    required String rangeKey,
    required String eventsJson,
  }) async {
    await into(calendarCaches).insert(
      CalendarCachesCompanion(
        groupId: Value(groupId),
        rangeKey: Value(rangeKey),
        eventsJson: Value(eventsJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
    await _pruneRangeCache('calendar_caches', groupId);
  }

  /// Every cached meal-plan window of [groupId], oldest write first, so a
  /// meal seen in several windows ends on its newest copy.
  Future<List<MealPlanCache>> getMealPlanRanges(String groupId) {
    return (select(mealPlanCaches)
          ..where((t) => t.groupId.equals(groupId))
          ..orderBy([(t) => OrderingTerm.asc(t.updatedAt)]))
        .get();
  }

  Future<MealPlanCache?> getMealPlanRange(String groupId, String rangeKey) {
    return (select(mealPlanCaches)
          ..where(
              (t) => t.groupId.equals(groupId) & t.rangeKey.equals(rangeKey)))
        .getSingleOrNull();
  }

  Future<void> upsertMealPlanRange({
    required String groupId,
    required String rangeKey,
    required String plansJson,
  }) async {
    await into(mealPlanCaches).insert(
      MealPlanCachesCompanion(
        groupId: Value(groupId),
        rangeKey: Value(rangeKey),
        plansJson: Value(plansJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
    await _pruneRangeCache('meal_plan_caches', groupId);
  }

  /// Drops all but the [kRangeCacheRetained] most recently written windows for
  /// [groupId]. Table name is a compile-time constant from the two callers
  /// above, never user input.
  Future<void> _pruneRangeCache(String table, String groupId) async {
    await customUpdate(
      'DELETE FROM $table WHERE group_id = ? AND range_key NOT IN '
      '(SELECT range_key FROM $table WHERE group_id = ? '
      'ORDER BY updated_at DESC LIMIT ?)',
      variables: [
        Variable<String>(groupId),
        Variable<String>(groupId),
        Variable<int>(kRangeCacheRetained),
      ],
      updates: {calendarCaches, mealPlanCaches},
    );
  }

  // ---------------------------------------------------------------------------
  // Recipes cache
  // ---------------------------------------------------------------------------

  Stream<List<RecipesTableData>> watchRecipes() {
    return (select(recipesTable)
          ..orderBy([
            (t) => OrderingTerm.desc(t.updatedAt),
          ]))
        .watch();
  }

  Future<List<RecipesTableData>> getRecipesOnce() {
    return (select(recipesTable)
          ..orderBy([
            (t) => OrderingTerm.desc(t.updatedAt),
          ]))
        .get();
  }

  Future<void> upsertRecipesRows(Iterable<RecipesTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(recipesTable, rows.toList(growable: false));
    });
  }

  // ---------------------------------------------------------------------------
  // Pinwall cache
  // ---------------------------------------------------------------------------

  Stream<PinwallPostsCache?> watchPinwallPosts(String groupId) {
    return (select(pinwallPostsCaches)..where((t) => t.groupId.equals(groupId)))
        .watchSingleOrNull();
  }

  Future<PinwallPostsCache?> getPinwallPostsOnce(String groupId) {
    return (select(pinwallPostsCaches)..where((t) => t.groupId.equals(groupId)))
        .getSingleOrNull();
  }

  Future<void> upsertPinwallPosts({
    required String groupId,
    required String postsJson,
  }) async {
    await into(pinwallPostsCaches).insert(
      PinwallPostsCachesCompanion(
        groupId: Value(groupId),
        postsJson: Value(postsJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Hub caches (group + recent activity)
  // ---------------------------------------------------------------------------

  Stream<HubGroupCache?> watchHubGroup(String groupId) {
    return (select(hubGroupCaches)..where((t) => t.groupId.equals(groupId)))
        .watchSingleOrNull();
  }

  Future<HubGroupCache?> getHubGroupOnce(String groupId) {
    return (select(hubGroupCaches)..where((t) => t.groupId.equals(groupId)))
        .getSingleOrNull();
  }

  Future<void> upsertHubGroup({
    required String groupId,
    required String groupJson,
  }) async {
    await into(hubGroupCaches).insert(
      HubGroupCachesCompanion(
        groupId: Value(groupId),
        groupJson: Value(groupJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  /// Constant key for the single-row household-list cache.
  static const groupsCacheKey = 'me';

  Stream<GroupsCache?> watchGroupsList() {
    return (select(groupsCaches)
          ..where((t) => t.cacheKey.equals(groupsCacheKey)))
        .watchSingleOrNull();
  }

  Future<GroupsCache?> getGroupsListOnce() {
    return (select(groupsCaches)
          ..where((t) => t.cacheKey.equals(groupsCacheKey)))
        .getSingleOrNull();
  }

  Future<void> upsertGroupsList(String groupsJson) async {
    await into(groupsCaches).insert(
      GroupsCachesCompanion(
        cacheKey: const Value(groupsCacheKey),
        groupsJson: Value(groupsJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Stream<HubActivityCache?> watchHubActivities(String groupId) {
    return (select(hubActivityCaches)..where((t) => t.groupId.equals(groupId)))
        .watchSingleOrNull();
  }

  Future<HubActivityCache?> getHubActivitiesOnce(String groupId) {
    return (select(hubActivityCaches)..where((t) => t.groupId.equals(groupId)))
        .getSingleOrNull();
  }

  Future<void> upsertHubActivities({
    required String groupId,
    required String activitiesJson,
    required bool hadError,
  }) async {
    await into(hubActivityCaches).insert(
      HubActivityCachesCompanion(
        groupId: Value(groupId),
        activitiesJson: Value(activitiesJson),
        hadError: Value(hadError),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Response cache (offline fallback for GET requests)
  // ---------------------------------------------------------------------------

  /// Upper bound on cached responses. Paginated lists and per-chore assignment
  /// reads each get their own row, so a busy household accumulates a few
  /// hundred; the oldest are evicted once this is exceeded.
  static const int maxResponseCacheRows = 600;

  Future<ResponseCache?> getResponseCache(String cacheKey) {
    return (select(responseCaches)..where((t) => t.cacheKey.equals(cacheKey)))
        .getSingleOrNull();
  }

  Future<void> upsertResponseCache({
    required String cacheKey,
    required int statusCode,
    required String bodyJson,
  }) async {
    await into(responseCaches).insert(
      ResponseCachesCompanion(
        cacheKey: Value(cacheKey),
        statusCode: Value(statusCode),
        bodyJson: Value(bodyJson),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
    await _pruneResponseCache();
  }

  Future<void> _pruneResponseCache() async {
    final count = await responseCaches.count().getSingle();
    if (count <= maxResponseCacheRows) return;
    final overflow = count - maxResponseCacheRows;
    final stale = await (select(responseCaches)
          ..where((t) => t.cacheKey.equals(_tabsKey).not())
          ..orderBy([(t) => OrderingTerm.asc(t.updatedAt)])
          ..limit(overflow))
        .get();
    if (stale.isEmpty) return;
    await (delete(responseCaches)
          ..where((t) => t.cacheKey.isIn(stale.map((r) => r.cacheKey))))
        .go();
  }

  Future<void> clearAllUserData() {
    _userCount++;
    return transaction(() async {
      _untold.clear();
      _tellTabs({'out': true});
      await delete(hubActivityCaches).go();
      await delete(hubGroupCaches).go();
      await delete(groupsCaches).go();
      await delete(pinwallPostsCaches).go();
      await delete(currentChoresCaches).go();
      await delete(settlementsCaches).go();
      await delete(calendarCaches).go();
      await delete(mealPlanCaches).go();
      await delete(responseCaches).go();
      await delete(financeSummaries).go();
      await delete(expensesTable).go();
      await delete(listItemsTable).go();
      await delete(listsTable).go();
      await delete(recipesTable).go();
      await delete(outboxOps).go();
      await delete(conflicts).go();
      // Grocery graph — preserve global seed rows (is_global = true).
      await (delete(itemCooccurrenceTable)).go();
      await (delete(purchaseHistoryTable)).go();
      await (delete(scanArtifactsTable)).go();
      await (delete(correctionsTable)).go();
      await (delete(storeAislesTable)).go();
      await (delete(itemAliasesTable)
            ..where((t) => t.source.isNotValue('seed')))
          .go();
      await (delete(canonicalItemsTable)
            ..where((t) => t.isGlobal.equals(false)))
          .go();
      await (delete(groceryVersionsTable)).go();
      await (delete(localItemSignalsTable)).go();
    });
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — local (pre-promotion) novel-word signals
  // ---------------------------------------------------------------------------

  /// The pending signal for a household + normalised name, or null if this word
  /// has never been checked off unresolved before.
  Future<LocalItemSignalsTableData?> getLocalItemSignal({
    required String groupId,
    required String normalizedName,
  }) {
    return (select(localItemSignalsTable)
          ..where((t) =>
              t.groupId.equals(groupId) &
              t.normalizedName.equals(normalizedName)))
        .getSingleOrNull();
  }

  /// Upserts a pending novel-word signal (composite PK: group + normalised
  /// name). Callers read the current row, compute the new count, and write the
  /// full companion back.
  Future<void> upsertLocalItemSignal(LocalItemSignalsTableCompanion row) {
    return into(localItemSignalsTable).insertOnConflictUpdate(row);
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — canonical items
  // ---------------------------------------------------------------------------

  /// Exclusive upper bound for a `>= prefix AND < bound` range scan — the
  /// prefix with its last code unit incremented (e.g. "mil" → "mim"). Returns
  /// null only for the degenerate all-`0xFFFF` prefix, in which case callers
  /// fall back to a lower-bound-only scan. This is what lets an equality index
  /// on `alias_text` drive a prefix search: SQLite's `LIKE` is case-insensitive
  /// by default and therefore *cannot* use a BINARY index, so a bare
  /// `alias_text LIKE 'mil%'` degrades to a full scan of the ~280k-row seed on
  /// every keystroke. A range predicate is index-sargable and stays O(log n).
  static String? _prefixUpperBound(String prefix) {
    final units = prefix.codeUnits.toList();
    for (var i = units.length - 1; i >= 0; i--) {
      if (units[i] < 0xFFFF) {
        units[i] += 1;
        return String.fromCharCodes(units.sublist(0, i + 1));
      }
    }
    return null;
  }

  /// Prefix search over aliases for typed autocomplete (e.g. "mlch" → Milch).
  /// Driven by the `alias_text` index via a range scan (see [_prefixUpperBound]);
  /// includes household + global seed aliases. Alias text is stored already
  /// lowercased/normalised, and the composer lowercases the query, so a BINARY
  /// range comparison matches the same rows the old `LIKE 'prefix%'` did.
  Future<List<ItemAliasesTableData>> searchAliasPrefix({
    required String groupId,
    required String query,
    int limit = 40,
  }) async {
    if (query.isEmpty) return const [];
    final lower = query;
    final upper = _prefixUpperBound(lower);
    final mainRows = await (select(itemAliasesTable)
          ..where((t) {
            final range = upper == null
                ? t.aliasText.isBiggerOrEqualValue(lower)
                : t.aliasText.isBiggerOrEqualValue(lower) &
                    t.aliasText.isSmallerThanValue(upper);
            // The `__global__` disjunct is dead in production (the migration
            // evicted those rows; they live in the reference DB now) but lets
            // tests that seed global rows straight into the main DB keep working
            // without attaching a reference DB.
            return (t.groupId.equals(groupId) |
                    t.groupId.equals(kGlobalGroupId)) &
                t.deletedAt.isNull() &
                range;
          })
          ..orderBy([(t) => OrderingTerm.desc(t.weight)])
          ..limit(limit))
        .get();
    final refRows =
        _reference?.searchAliasPrefix(query: query, limit: limit) ?? const [];
    return _mergeAliasesByWeight(mainRows, refRows, limit);
  }

  /// Merges household (main) and global (ref) alias rows, household first on a
  /// weight tie (household corrections carry >= the seed weight), then by weight
  /// DESC, capped at [limit]. Household rows are passed first so the
  /// insertion-order tiebreak keeps a corrected mapping ahead of the seed —
  /// `List.sort` is not stable, so the index tiebreak is explicit.
  List<ItemAliasesTableData> _mergeAliasesByWeight(
    List<ItemAliasesTableData> household,
    List<ItemAliasesTableData> global,
    int limit,
  ) {
    final merged = [...household, ...global];
    final order = List<int>.generate(merged.length, (i) => i);
    order.sort((a, b) {
      final w = merged[b].weight.compareTo(merged[a].weight);
      return w != 0 ? w : a.compareTo(b);
    });
    final ordered = [for (final i in order) merged[i]];
    return ordered.length > limit ? ordered.sublist(0, limit) : ordered;
  }

  /// Word-level prefix search via FTS5 over alias text.
  ///
  /// Unlike [searchAliasPrefix] (which requires the query to match the *start*
  /// of the whole alias string), this method matches any *word* within the alias
  /// that starts with the query token. For example:
  ///   - "pad"  → matches "breast pads", "sanitary pad", "changing pad"
  ///   - "corn" → matches "corn flakes", "corn starch", "cornflakes" (no-space variant)
  ///   - "pring"→ matches "pringles" (curated brand alias on potato_chips)
  ///
  /// Multi-word queries (e.g. "breast pad") split into tokens and each word
  /// must prefix-match independently within the alias text.
  ///
  /// Returns alias rows ordered by weight DESC (same as [searchAliasPrefix]).
  /// Used by [GrocerySuggestionService] as a supplemental Tier 0 result when
  /// the whole-string prefix finds nothing or too few results.
  Future<List<ItemAliasesTableData>> searchAliasWordPrefix({
    required String groupId,
    required String query,
    int limit = 80,
  }) async {
    // The FTS5 word-prefix index lives only in the read-only reference DB (the
    // global seed/OFF aliases). Household correction rows are few and exact, so
    // they're covered by the whole-string [searchAliasPrefix] range scan on the
    // main DB; no FTS is maintained there.
    return _reference?.searchAliasWordPrefix(query: query, limit: limit) ??
        const [];
  }

  Future<List<CanonicalItemsTableData>> getCanonicalItemsByIds(
      Iterable<String> ids) async {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return const [];
    final mainRows = await (select(canonicalItemsTable)
          ..where((t) => t.id.isIn(list) & t.deletedAt.isNull()))
        .get();
    final seen = {for (final r in mainRows) r.id};
    final missing = list.where((id) => !seen.contains(id));
    final refRows = _reference?.getCanonicalItemsByIds(missing) ?? const [];
    return [...mainRows, ...refRows];
  }

  Future<CanonicalItemsTableData?> getCanonicalItemById(String id) async {
    final main = await (select(canonicalItemsTable)
          ..where((t) => t.id.equals(id))
          ..limit(1))
        .getSingleOrNull();
    if (main != null) return main;
    return _reference?.getCanonicalItemById(id);
  }

  Future<List<CanonicalItemsTableData>> getCanonicalItemsByGroup(
      String groupId) async {
    // Household + delta-synced canonical items from the main DB, unioned with
    // the global reference; a household/delta row shadows a ref row of the same
    // id. The `is_global` disjunct is dead in production (those rows moved to
    // the reference DB) but keeps tests that seed global rows into the main DB
    // working without a reference DB.
    final mainRows = await (select(canonicalItemsTable)
          ..where((t) =>
              (t.groupId.equals(groupId) | t.isGlobal.equals(true)) &
              t.deletedAt.isNull()))
        .get();
    final seen = {for (final r in mainRows) r.id};
    final refRows = _reference?.getAllCanonicalGlobal() ?? const [];
    return [...mainRows, ...refRows.where((r) => !seen.contains(r.id))];
  }

  Future<bool> hasCanonicalItemsByGroup(String groupId) async {
    final row = await (selectOnly(canonicalItemsTable)
          ..addColumns([canonicalItemsTable.id])
          ..where((canonicalItemsTable.groupId.equals(groupId) |
                  canonicalItemsTable.isGlobal.equals(true)) &
              canonicalItemsTable.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (row != null) return true;
    return _reference?.hasCanonicalItems() ?? false;
  }

  Future<void> upsertCanonicalItems(
      Iterable<CanonicalItemsTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(
          canonicalItemsTable, rows.toList(growable: false));
    });
  }

  /// Files what households hold under an item's server id under the id the app
  /// itself has for it now. A housemate's newer app can have bought a thing
  /// this one had no name for; it came as a row of the household's own, and
  /// would count apart from what is bought from here on. [localIds] gives the
  /// app's id for each server id.
  Future<void> adoptCanonicalIds(
      Map<String, String> Function() localIds) async {
    final rows = await (select(canonicalItemsTable)
          ..where((t) => t.id.like('________-____-5___-____-____________')))
        .get();
    if (rows.isEmpty) return;
    final known = localIds();
    for (final row in rows) {
      final id = known[row.id];
      if (id == null) continue;
      await transaction(() async {
        for (final (table, column) in const [
          ('list_items_table', 'canonical_item_id'),
          ('item_aliases_table', 'canonical_item_id'),
          ('store_aisles_table', 'canonical_item_id'),
          ('purchase_history_table', 'canonical_item_id'),
          ('corrections_table', 'resolved_canonical_item_id'),
        ]) {
          await customStatement(
              'UPDATE $table SET $column = ? WHERE $column = ?', [id, row.id]);
        }
        await customStatement(
            'UPDATE corrections_table SET corrected_value_json = '
            'replace(corrected_value_json, ?, ?) '
            'WHERE corrected_value_json LIKE ?',
            ['"${row.id}"', '"$id"', '%"${row.id}"%']);
        // Pairs are kept with the smaller id first.
        final pairs = await (select(itemCooccurrenceTable)
              ..where(
                  (t) => t.itemAId.equals(row.id) | t.itemBId.equals(row.id)))
            .get();
        for (final pair in pairs) {
          final ids = [
            for (final one in [pair.itemAId, pair.itemBId])
              one == row.id ? id : one
          ]..sort();
          await (delete(itemCooccurrenceTable)
                ..where((t) =>
                    t.groupId.equals(pair.groupId) &
                    t.itemAId.equals(pair.itemAId) &
                    t.itemBId.equals(pair.itemBId)))
              .go();
          await into(itemCooccurrenceTable).insert(
              pair.copyWith(itemAId: ids[0], itemBId: ids[1]),
              mode: InsertMode.insertOrReplace);
        }
        await (delete(canonicalItemsTable)..where((t) => t.id.equals(row.id)))
            .go();
      });
    }
  }

  /// Removes the catalogue a browser's database holds (see
  /// [insertGlobalGroceries]), a slice at a time so other writes get their
  /// turn. Household rows stay. Nothing on the web reads the full-text index
  /// earlier versions kept beside it, and it made every alias write slower.
  Future<void> clearGlobalGroceries() async {
    await dropAliasFtsTriggers();
    await customStatement('DROP TABLE IF EXISTS item_aliases_fts;');
    for (final (table, rows) in [
      ('item_aliases_table', "group_id = '$kGlobalGroupId'"),
      (
        'canonical_items_table',
        "group_id = '$kGlobalGroupId' OR is_global = 1"
      ),
      ('store_aisles_table', "group_id = '$kGlobalGroupId'"),
    ]) {
      while (await customUpdate(
            'DELETE FROM $table WHERE rowid IN '
            '(SELECT rowid FROM $table WHERE $rows LIMIT 10000)',
          ) >
          0) {}
    }
  }

  /// Writes one line of the web catalogue (lib/services/grocery_web_seed.dart).
  /// SQLite takes the JSON apart itself, in the database's worker.
  Future<void> insertGlobalGroceries(String kind, Uint8List json) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return customStatement(
      switch (kind) {
        'I' => '''
INSERT OR REPLACE INTO canonical_items_table
  (id, group_id, name_de, name_en, name_fr, name_es, category, default_unit,
   is_global, version, created_at, updated_at)
SELECT value->>0, '$kGlobalGroupId', value->>1, value->>2, value->>3,
  value->>4, value->>5, value->>6, 1, 0, ?2, ?2
FROM json_each(CAST(?1 AS TEXT))''',
        'A' => '''
INSERT INTO item_aliases_table
  (id, group_id, canonical_item_id, alias_text, lang, source, weight, version,
   created_at, updated_at)
SELECT lower(hex(randomblob(16))), '$kGlobalGroupId', item.value->>0,
  alias.value, lang.value->>0, item.value->>1, 1, 0, ?2, ?2
FROM json_each(CAST(?1 AS TEXT)) item, json_each(item.value, '\$[2]') lang,
  json_each(lang.value, '\$[1]') alias''',
        'S' => '''
INSERT INTO store_aisles_table
  (id, group_id, store_id, canonical_item_id, aisle, sort_order, confidence,
   version, created_at, updated_at)
SELECT lower(hex(randomblob(16))), '$kGlobalGroupId', value->>0, value->>1,
  value->>2, value->>3, value->>4, 0, ?2, ?2
FROM json_each(CAST(?1 AS TEXT))''',
        _ => throw ArgumentError.value(kind, 'kind'),
      },
      [json, now],
    );
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — aliases (hot lookup path)
  // ---------------------------------------------------------------------------

  Future<ItemAliasesTableData?> findAlias({
    required String groupId,
    required String aliasText,
  }) async {
    final main = await (select(itemAliasesTable)
          ..where((t) =>
              (t.groupId.equals(groupId) | t.groupId.equals(kGlobalGroupId)) &
              t.aliasText.equals(aliasText) &
              t.deletedAt.isNull())
          // What the household taught wins whatever the catalog weighs.
          ..orderBy([
            (t) => OrderingTerm.desc(t.groupId.equals(groupId)),
            (t) => OrderingTerm.desc(t.weight),
          ])
          ..limit(1))
        .getSingleOrNull();
    if (main != null && main.groupId == groupId) return main;
    final refList = _reference?.findAlias(aliasText) ?? const [];
    final ref = refList.isEmpty ? null : refList.first;
    if (main == null) return ref;
    if (ref == null) return main;
    return ref.weight > main.weight ? ref : main;
  }

  /// Batch form of [findAlias]: for each text in [aliasTexts], the top-weighted
  /// non-deleted household-or-global alias row. Returns a map keyed by
  /// alias_text; texts with no alias are absent.
  Future<Map<String, ItemAliasesTableData>> findAliasesByTexts({
    required String groupId,
    required Set<String> aliasTexts,
  }) async {
    if (aliasTexts.isEmpty) return const {};
    final mainRows = await (select(itemAliasesTable)
          ..where((t) =>
              (t.groupId.equals(groupId) | t.groupId.equals(kGlobalGroupId)) &
              t.aliasText.isIn(aliasTexts.toList()) &
              t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.weight)]))
        .get();
    final refRows = _reference?.findAliasesByTexts(aliasTexts) ?? const [];
    // Household rows first so putIfAbsent keeps a correction over the seed;
    // within each source the query already ordered by weight DESC.
    final out = <String, ItemAliasesTableData>{};
    for (final r in [...mainRows, ...refRows]) {
      out.putIfAbsent(r.aliasText, () => r);
    }
    return out;
  }

  /// Returns ALL non-deleted aliases (household + global) whose text exactly
  /// equals [aliasText]. Unlike [findAlias] (which returns only the
  /// top-weighted single row), this surfaces every canonical item a word maps
  /// to — e.g. "spaghetti" is both the canonical name of `spaghetti` and an
  /// alias of `egg_spaghetti`. The ensemble resolver needs every colliding
  /// candidate so the scorer can disambiguate, rather than silently taking
  /// whichever won an arbitrary weight tie.
  Future<List<ItemAliasesTableData>> findAliasesByText({
    required String groupId,
    required String aliasText,
  }) async {
    final mainRows = await (select(itemAliasesTable)
          ..where((t) =>
              (t.groupId.equals(groupId) | t.groupId.equals(kGlobalGroupId)) &
              t.aliasText.equals(aliasText) &
              t.deletedAt.isNull()))
        .get();
    final refRows = _reference?.findAliasesByText(aliasText) ?? const [];
    return [...mainRows, ...refRows];
  }

  /// Loads all non-deleted aliases for a household + global seed aliases.
  /// Used by the fuzzy resolver when no exact match is found.
  ///
  /// NOTE: with the full global seed this returns ~120k rows. Prefer
  /// [getAliasFuzzyCandidates] for the hot resolve path.
  Future<List<ItemAliasesTableData>> getItemAliasesForFuzzy(
      String groupId) async {
    final mainRows = await (select(itemAliasesTable)
          ..where((t) =>
              (t.groupId.equals(groupId) | t.groupId.equals(kGlobalGroupId)) &
              t.deletedAt.isNull()))
        .get();
    final refRows = _reference?.getItemAliasesForFuzzy() ?? const [];
    return [...mainRows, ...refRows];
  }

  /// Indexed prefilter for fuzzy resolution: only aliases that share the query's
  /// first character and are within ±2 in length. Uses the `alias_text` index
  /// for the prefix `LIKE`, cutting the candidate set from ~120k to typically a
  /// few hundred before edit-distance scoring runs in Dart.
  Future<List<ItemAliasesTableData>> getAliasFuzzyCandidates({
    required String groupId,
    required String query,
    int maxCandidates = 400,
  }) async {
    if (query.isEmpty) return const [];
    final lo = (query.length - 2).clamp(1, 1 << 30);
    final hi = query.length + 2;
    // First-character range scan (index-sargable) instead of `LIKE 'x%'`, which
    // can't use the BINARY `alias_text` index — see [searchAliasPrefix].
    final firstChar = query.substring(0, 1);
    final upper = _prefixUpperBound(firstChar);
    final mainRows = await (select(itemAliasesTable)
          ..where((t) {
            final range = upper == null
                ? t.aliasText.isBiggerOrEqualValue(firstChar)
                : t.aliasText.isBiggerOrEqualValue(firstChar) &
                    t.aliasText.isSmallerThanValue(upper);
            return (t.groupId.equals(groupId) |
                    t.groupId.equals(kGlobalGroupId)) &
                t.deletedAt.isNull() &
                t.aliasText.length.isBetweenValues(lo, hi) &
                range;
          })
          ..orderBy([(t) => OrderingTerm.desc(t.weight)])
          ..limit(maxCandidates))
        .get();
    final refRows = _reference?.getAliasFuzzyCandidates(
            query: query, maxCandidates: maxCandidates) ??
        const [];
    return _mergeAliasesByWeight(mainRows, refRows, maxCandidates);
  }

  Future<void> upsertItemAliases(
      Iterable<ItemAliasesTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(
          itemAliasesTable, rows.toList(growable: false));
    });
  }

  Future<void> incrementAliasWeight(String id) async {
    await customUpdate(
      'UPDATE item_aliases_table SET weight = weight + 1, updated_at = ? WHERE id = ?',
      variables: [
        Variable<DateTime>(DateTime.now()),
        Variable<String>(id),
      ],
      updates: {itemAliasesTable},
    );
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — corrections (append-only)
  // ---------------------------------------------------------------------------

  Future<void> insertCorrection(CorrectionsTableCompanion row) async {
    await into(correctionsTable).insert(row, mode: InsertMode.insertOrIgnore);
  }

  /// The words lessons: a word is this item ('alias'), or it is not
  /// ('reject').
  static const _wordKinds = ['alias', 'reject'];

  /// A lesson taken back stays in the log, marked, so every phone hears of it.
  static const withdrawnLesson = '"withdrawn":true';

  /// What the household last said about [word] (normalised), or null when it
  /// said nothing or took it back. The newest lesson wins.
  Future<CorrectionsTableData?> newestWordLesson({
    required String groupId,
    required String word,
  }) =>
      (select(correctionsTable)
            ..where((t) =>
                t.groupId.equals(groupId) &
                t.rawText.equals(word) &
                t.kind.isIn(_wordKinds) &
                (t.correctedValueJson.isNull() |
                    t.correctedValueJson.like('%$withdrawnLesson%').not()))
            ..orderBy([
              (t) => OrderingTerm.desc(t.createdAt),
              (t) => OrderingTerm.desc(t.rowId),
            ])
            ..limit(1))
          .getSingleOrNull();

  /// Every word the household gave a meaning that still stands: word to item.
  Future<Map<String, String>> taughtWords(String groupId) async {
    final lessons = await (select(correctionsTable)
          ..where((t) =>
              t.groupId.equals(groupId) &
              t.kind.isIn(_wordKinds) &
              (t.correctedValueJson.isNull() |
                  t.correctedValueJson.like('%$withdrawnLesson%').not()))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.rowId),
          ]))
        .get();
    final means = <String, String>{};
    for (final lesson in lessons) {
      final item = lesson.resolvedCanonicalItemId;
      item != null && lesson.kind == 'alias'
          ? means[lesson.rawText] = item
          : means.remove(lesson.rawText);
    }
    return means;
  }

  Future<CorrectionsTableData?> getCorrection(String id) =>
      (select(correctionsTable)..where((t) => t.id.equals(id)))
          .getSingleOrNull();

  Future<void> deleteCorrection(String id) =>
      (delete(correctionsTable)..where((t) => t.id.equals(id))).go();

  /// The household's notes about itself ('canonical' lessons: a staple it
  /// buys after all, a thing it does not need now) whose text starts with
  /// [prefix], oldest first.
  Selectable<CorrectionsTableData> householdNotes(
    String groupId, {
    required String prefix,
  }) =>
      select(correctionsTable)
        ..where((t) =>
            t.groupId.equals(groupId) &
            t.kind.equals('canonical') &
            t.rawText.like('$prefix%'))
        ..orderBy([
          (t) => OrderingTerm.asc(t.createdAt),
          (t) => OrderingTerm.asc(t.rowId),
        ]);

  /// Brings the household's alias for [word] in line with its newest lesson:
  /// one row for the item it means, none when it was taken back or refused.
  /// A word nobody taught anything about is left alone, unless its only
  /// lesson was just taken back ([forget]).
  Future<void> projectWord({
    required String groupId,
    required String word,
    bool forget = false,
  }) =>
      transaction(() async {
        final lessons = await (select(correctionsTable)
              ..where((t) =>
                  t.groupId.equals(groupId) &
                  t.rawText.equals(word) &
                  t.kind.isIn(_wordKinds)))
            .get();
        if (lessons.isEmpty && !forget) return;
        final newest = await newestWordLesson(groupId: groupId, word: word);
        final rows = await (select(itemAliasesTable)
              ..where(
                  (t) => t.groupId.equals(groupId) & t.aliasText.equals(word))
              ..orderBy([
                (t) => OrderingTerm.desc(t.version),
                (t) => OrderingTerm.desc(t.weight),
              ]))
            .get();
        final means =
            newest?.kind == 'alias' ? newest!.resolvedCanonicalItemId : null;
        final notThis =
            newest?.kind == 'reject' ? newest!.resolvedCanonicalItemId : null;
        final keep = means != null
            ? rows.firstOrNull
            : newest != null && notThis != null
                ? rows
                    .where((r) =>
                        r.deletedAt == null && r.canonicalItemId != notThis)
                    .firstOrNull
                : null;
        final gone = [
          for (final row in rows)
            if (row.id != keep?.id) row.id,
        ];
        if (gone.isNotEmpty) {
          await (delete(itemAliasesTable)..where((t) => t.id.isIn(gone))).go();
        }
        if (means == null) return;
        await upsertItemAliases([
          ItemAliasesTableCompanion.insert(
            id: keep?.id ?? newest!.id,
            groupId: groupId,
            canonicalItemId: means,
            aliasText: word,
            source: Value(newest!.source == 'local_promotion'
                ? 'local_promotion'
                : 'correction'),
            weight: Value(
                rows.fold(0, (most, r) => r.weight > most ? r.weight : most) +
                    (keep?.canonicalItemId == means ? 0 : 1)),
            version: Value(keep?.version ?? 0),
            createdAt: keep?.createdAt ?? newest.createdAt,
            updatedAt: newest.createdAt,
          ),
        ]);
      });

  /// The shopping lines of [groupId] that say [word] (normalised).
  Future<List<({String id, String? item})>> _linesSaying(
    String groupId,
    String word,
  ) async {
    final rows = await customSelect(
      '''SELECT li.id AS id, li.name AS name, li.canonical_item_id AS item
           FROM list_items_table li
           JOIN lists_table l ON l.id = li.list_id
          WHERE l.group_id = ? AND l.type = 'shopping'
          ORDER BY li.created_at DESC''',
      variables: [Variable.withString(groupId)],
      readsFrom: {listItemsTable, listsTable},
    ).get();
    return [
      for (final row in rows)
        if (normaliseText(row.read<String>('name')) == word)
          (id: row.read<String>('id'), item: row.readNullable<String>('item')),
    ];
  }

  /// The item the household's newest line saying [word] is linked to.
  Future<String?> itemOfWord({
    required String groupId,
    required String word,
  }) async =>
      (await _linesSaying(groupId, word))
          .map((line) => line.item)
          .nonNulls
          .firstOrNull;

  /// The lines of [groupId] that say [word] now mean [to]; with [only], just
  /// those that meant that.
  Future<void> relinkLines({
    required String groupId,
    required String word,
    required String? to,
    String? only,
  }) =>
      transaction(() async {
        final moved = [
          for (final line in await _linesSaying(groupId, word))
            if (line.item != to && (only == null || line.item == only)) line.id,
        ];
        if (moved.isEmpty) return;
        await (update(listItemsTable)..where((t) => t.id.isIn(moved)))
            .write(ListItemsTableCompanion(canonicalItemId: Value(to)));
        for (final id in moved) {
          await updatePendingListItemCanonicalId(
              entityId: id, canonicalItemId: to);
        }
      });

  /// The purchases of [item] that were of [word]: those ticked on a line
  /// saying it, and all of them when no line of the household calls anything
  /// else that. Newest first, at most [limit].
  Future<List<String>> purchasesOfWord({
    required String groupId,
    required String word,
    required String item,
    int limit = 1000,
  }) async {
    final lines = {
      for (final line in await _linesSaying(groupId, word)) line.id
    };
    if (lines.isEmpty) return const [];
    final others = await customSelect(
      '''SELECT li.id AS id FROM list_items_table li
           JOIN lists_table l ON l.id = li.list_id
          WHERE l.group_id = ? AND li.canonical_item_id = ?''',
      variables: [Variable.withString(groupId), Variable.withString(item)],
      readsFrom: {listItemsTable, listsTable},
    ).get();
    final onlyThisWord =
        others.every((row) => lines.contains(row.read<String>('id')));
    final bought = await (select(purchaseHistoryTable)
          ..where(
              (t) => t.groupId.equals(groupId) & t.canonicalItemId.equals(item))
          ..orderBy([(t) => OrderingTerm.desc(t.purchasedAt)]))
        .get();
    return [
      for (final row in bought)
        if (onlyThisWord || lines.contains(row.listItemId)) row.id,
    ].take(limit).toList();
  }

  /// [purchases] were of [to] all along (null: of nothing the household
  /// knows).
  Future<void> relinkPurchases(Iterable<String> purchases, String? to) async {
    final ids = purchases.toList();
    if (ids.isEmpty) return;
    _rewrites++;
    for (var i = 0; i < ids.length; i += 500) {
      await (update(purchaseHistoryTable)
            ..where((t) => t.id.isIn(ids.skip(i).take(500))))
          .write(PurchaseHistoryTableCompanion(canonicalItemId: Value(to)));
    }
  }

  /// Drops the ops of [type] on [entityId] no request has carried yet, and
  /// says how many.
  Future<int> dropUnsentOutbox({
    required String type,
    required String entityId,
  }) =>
      (delete(outboxOps)
            ..where((t) =>
                t.type.equals(type) &
                t.entityId.equals(entityId) &
                t.sent.equals(false)))
          .go();

  Future<void> upsertCorrections(
      Iterable<CorrectionsTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(
          correctionsTable, rows.toList(growable: false));
    });
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — store aisles
  // ---------------------------------------------------------------------------

  /// Returns the aisle for an item at a store. Household-specific overrides
  /// take precedence over the shipped global store layout (groupId desc orders
  /// a real group id ahead of '__global__').
  Future<StoreAislesTableData?> getStoreAisle({
    required String groupId,
    required String storeId,
    required String canonicalItemId,
  }) async {
    // A household aisle override (real group id in the main DB) wins over the
    // shipped global layout. `ORDER BY group_id DESC` keeps a real group ahead
    // of `__global__`; the `__global__` disjunct is dead in production (global
    // layouts live in the reference DB) but lets tests that seed global aisles
    // into the main DB resolve without a reference DB.
    final main = await (select(storeAislesTable)
          ..where((t) =>
              (t.groupId.equals(groupId) | t.groupId.equals(kGlobalGroupId)) &
              t.storeId.equals(storeId) &
              t.canonicalItemId.equals(canonicalItemId) &
              t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.groupId),
            (t) => OrderingTerm.desc(t.updatedAt),
          ])
          ..limit(1))
        .getSingleOrNull();
    if (main != null) return main;
    return _reference?.getStoreAisle(
        storeId: storeId, canonicalItemId: canonicalItemId);
  }

  /// Hard-deletes the shipped global store layout so a newer version can be
  /// re-ingested cleanly. Household-specific aisle overrides are untouched.
  Future<List<StoreAislesTableData>> getStoreAisles({
    required String groupId,
    String? storeId,
  }) async {
    // Callers that need both global and household layouts (e.g. scan_review)
    // query each group id separately and merge. A `__global__` request reads any
    // global rows still in the main DB (test seeding) unioned with the shipped
    // reference layout; a household request stays on the main DB.
    final mainRows = await (select(storeAislesTable)
          ..where((t) =>
              t.groupId.equals(groupId) &
              (storeId == null
                  ? const Constant(true)
                  : t.storeId.equals(storeId)) &
              t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.sortOrder)]))
        .get();
    if (groupId != kGlobalGroupId) return mainRows;
    final refRows = _reference?.getStoreAisles(storeId: storeId) ?? const [];
    final merged = [...mainRows, ...refRows];
    merged.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return merged;
  }

  Future<void> upsertStoreAisles(
      Iterable<StoreAislesTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(
          storeAislesTable, rows.toList(growable: false));
    });
  }

  /// Writes household aisle rows keyed by (group, store, item) rather than by
  /// row id: a local drag and the server's copy of it carry different ids, and
  /// keeping both left [getStoreAisle] choosing between stale duplicates.
  Future<void> upsertHouseholdStoreAisles(
      Iterable<StoreAislesTableCompanion> rows) async {
    final list = rows.toList(growable: false);
    if (list.isEmpty) return;
    await transaction(() async {
      for (final row in list) {
        final storeId = row.storeId.present ? row.storeId.value : null;
        await (delete(storeAislesTable)
              ..where((t) =>
                  t.groupId.equals(row.groupId.value) &
                  t.canonicalItemId.equals(row.canonicalItemId.value) &
                  (storeId == null
                      ? t.storeId.isNull()
                      : t.storeId.equals(storeId)) &
                  t.id.equals(row.id.value).not()))
            .go();
      }
      await batch((b) {
        b.insertAllOnConflictUpdate(storeAislesTable, list);
      });
    });
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — purchase history
  // ---------------------------------------------------------------------------

  Future<void> insertPurchaseHistory(PurchaseHistoryTableCompanion row) async {
    await into(purchaseHistoryTable)
        .insert(row, mode: InsertMode.insertOrIgnore);
  }

  Future<void> upsertPurchaseHistory(
      Iterable<PurchaseHistoryTableCompanion> rows) async {
    _rewrites++;
    await batch((b) {
      b.insertAllOnConflictUpdate(
          purchaseHistoryTable, rows.toList(growable: false));
    });
  }

  /// Whether [listItemId] already produced a purchase at or after [since]: a
  /// check, uncheck, re-check of one row is one purchase, not two.
  Future<bool> hasPurchaseForListItemSince({
    required String listItemId,
    required DateTime since,
  }) async {
    final row = await (select(purchaseHistoryTable)
          ..where((t) =>
              t.listItemId.equals(listItemId) &
              t.purchasedAt.isBiggerOrEqualValue(since))
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  /// The household's purchases at or after [since], across all lists — the
  /// items bought on the same trip.
  Future<List<PurchaseHistoryTableData>> getGroupPurchasesSince({
    required String groupId,
    required DateTime since,
  }) {
    return (select(purchaseHistoryTable)
          ..where((t) =>
              t.groupId.equals(groupId) &
              t.canonicalItemId.isNotNull() &
              t.purchasedAt.isBiggerOrEqualValue(since)))
        .get();
  }

  /// Returns all purchase-history rows for [groupId] that have a non-null
  /// [canonicalItemId], ordered newest-first. Used by [RestockService] to
  /// compute per-item purchase cadence without N+1 per-item queries.
  Future<List<PurchaseHistoryTableData>> getGroupPurchaseHistory({
    required String groupId,
    int limit = 500,
  }) {
    return (select(purchaseHistoryTable)
          ..where(
              (t) => t.groupId.equals(groupId) & t.canonicalItemId.isNotNull())
          ..orderBy([(t) => OrderingTerm.desc(t.purchasedAt)])
          ..limit(limit))
        .get();
  }

  /// What the household-prior scorer reads of [groupId]'s purchases, one
  /// entry per canonical item: how often it was ever bought, and the times
  /// it uses (its newest [perItem] purchases for cadence, and every purchase
  /// since [since] for decay and weekday). Aggregated in SQL, so a household
  /// two years in sends a few hundred entries across, not every purchase.
  Future<List<({String canonicalItemId, int count, List<DateTime> times})>>
      getGroupPurchaseTimesForPrior({
    required String groupId,
    required DateTime since,
    int perItem = 10,
  }) async {
    final rows = await customSelect(
      '''SELECT canonical_item_id, COUNT(*) AS purchase_count,
                group_concat(CASE WHEN prior_row_number <= ?2
                                    OR purchased_at >= ?3
                                  THEN purchased_at END) AS times
           FROM (
             SELECT canonical_item_id, purchased_at,
                    ROW_NUMBER() OVER (
                      PARTITION BY canonical_item_id
                      ORDER BY purchased_at DESC, id DESC
                    ) AS prior_row_number
               FROM purchase_history_table
              WHERE group_id = ?1 AND canonical_item_id IS NOT NULL
           )
          GROUP BY canonical_item_id''',
      variables: [
        Variable.withString(groupId),
        Variable.withInt(perItem),
        Variable.withDateTime(since),
      ],
      readsFrom: {purchaseHistoryTable},
    ).get();
    return [
      for (final row in rows)
        (
          canonicalItemId: row.read<String>('canonical_item_id'),
          count: row.read<int>('purchase_count'),
          times: [
            for (final seconds
                in (row.readNullable<String>('times') ?? '').split(','))
              if (seconds.isNotEmpty)
                DateTime.fromMillisecondsSinceEpoch(int.parse(seconds) * 1000),
          ],
        ),
    ];
  }

  /// What the restock model reads of [groupId]'s purchases, per item: the
  /// newest [perItem] and those around this time last year, with when it was
  /// first bought. One row per item, so a household two years in sends a few
  /// hundred rows across, not every purchase.
  Future<Map<String, ({DateTime first, List<Bought> bought})>>
      getPurchasesForRestock({
    required String groupId,
    required DateTime now,
    int perItem = 15,
  }) async {
    // Unit and record separators: no unit anyone writes holds them.
    final rows = await customSelect(
      '''SELECT canonical_item_id, MIN(purchased_at) AS first_at,
                group_concat(CASE WHEN n <= ?2
                                    OR purchased_at BETWEEN ?3 AND ?4
                                  THEN purchased_at || char(31) || quantity
                                       || char(31) || unit END,
                             char(30)) AS bought
           FROM (
             SELECT canonical_item_id, purchased_at, quantity, unit,
                    ROW_NUMBER() OVER (
                      PARTITION BY canonical_item_id
                      ORDER BY purchased_at DESC, id DESC
                    ) AS n
               FROM purchase_history_table
              WHERE group_id = ?1 AND canonical_item_id IS NOT NULL
           )
          GROUP BY canonical_item_id''',
      variables: [
        Variable.withString(groupId),
        Variable.withInt(perItem),
        Variable.withDateTime(now.subtract(const Duration(days: 460))),
        Variable.withDateTime(now.subtract(const Duration(days: 330))),
      ],
      readsFrom: {purchaseHistoryTable},
    ).get();
    DateTime at(int seconds) =>
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    return {
      for (final row in rows)
        row.read<String>('canonical_item_id'): (
          first: at(row.read<int>('first_at')),
          bought: [
            for (final record
                in (row.readNullable<String>('bought') ?? '').split('\x1e'))
              if (record.split('\x1f')
                  case [final time, final amount, final unit])
                (
                  at: at(int.parse(time)),
                  quantity: double.tryParse(amount) ?? 1,
                  unit: unit,
                ),
          ],
        ),
    };
  }

  /// What the household calls each item: the name on its newest list line,
  /// by canonical id.
  Future<Map<String, String>> getHouseholdWords(String groupId) async {
    final rows = await customSelect(
      // SQLite answers the bare name from the row that holds the maximum.
      '''SELECT li.canonical_item_id AS id, trim(li.name) AS name,
                MAX(li.created_at) AS newest
           FROM list_items_table li
           JOIN lists_table l ON l.id = li.list_id
          WHERE l.group_id = ? AND li.canonical_item_id IS NOT NULL
            AND trim(li.name) <> ''
          GROUP BY li.canonical_item_id''',
      variables: [Variable.withString(groupId)],
      readsFrom: {listItemsTable, listsTable},
    ).get();
    return {
      for (final row in rows) row.read<String>('id'): row.read<String>('name'),
    };
  }

  /// How often this run changed what a stored purchase was of, which neither
  /// their number nor the newest time shows.
  int _rewrites = 0;

  /// A value that changes whenever the household's purchase history does
  /// (new check-off, synced purchase, cleared data): count plus newest time.
  Future<String> getGroupPurchaseRevision(String groupId) =>
      _purchaseRevisionQuery(groupId).getSingle();

  Stream<String> watchGroupPurchaseRevision(String groupId) =>
      _purchaseRevisionQuery(groupId).watchSingle();

  Selectable<String> _purchaseRevisionQuery(String groupId) => customSelect(
        '''SELECT COUNT(*) AS n, COALESCE(MAX(purchased_at), 0) AS latest
             FROM purchase_history_table
            WHERE group_id = ?''',
        variables: [Variable.withString(groupId)],
        readsFrom: {purchaseHistoryTable},
      ).map((row) =>
          '${row.read<int>('n')}:${row.read<int>('latest')}:$_rewrites');

  /// Every spelling this household has used for groceries, with how often:
  /// names written on its lists, its own aliases and corrections, and the
  /// names of items it has bought. The scanner reads handwriting against this
  /// vocabulary first.
  Future<Map<String, int>> getHouseholdVocabulary(String groupId) async {
    final vocabulary = <String, int>{};
    void add(String text, int count) {
      final trimmed = text.trim();
      if (trimmed.isEmpty || count <= 0) return;
      vocabulary[trimmed] = (vocabulary[trimmed] ?? 0) + count;
    }

    final written = await customSelect(
      '''SELECT MIN(li.name) AS name, COUNT(*) AS uses
           FROM list_items_table li
           JOIN lists_table l ON l.id = li.list_id
          WHERE l.group_id = ?
          GROUP BY lower(trim(li.name))''',
      variables: [Variable.withString(groupId)],
      readsFrom: {listItemsTable, listsTable},
    ).get();
    for (final row in written) {
      add(row.read<String>('name'), row.read<int>('uses'));
    }

    final aliases = await (select(itemAliasesTable)
          ..where((t) => t.groupId.equals(groupId) & t.deletedAt.isNull()))
        .get();
    for (final alias in aliases) {
      add(alias.aliasText, alias.weight);
    }

    final bought = await getGroupPurchaseCountsForPrior(groupId: groupId);
    if (bought.isNotEmpty) {
      final items = await getCanonicalItemsByIds(bought.keys);
      for (final item in items) {
        final count = bought[item.id] ?? 0;
        add(item.nameDe, count);
        if (item.nameEn != item.nameDe) add(item.nameEn, count);
      }
    }
    return vocabulary;
  }

  /// The grocery items this household already keeps track of: bought
  /// before, linked from one of its lists, or named by its own aliases. A
  /// receipt only confirms purchases of these; it never introduces new ones.
  /// Who put what on the household's lists: each cached list item with the
  /// person who added it (its canonical id when it has one, and its name).
  Future<List<({String? canonicalId, String name, String addedBy})>>
      getListItemAdders(String groupId) async {
    final rows = await customSelect(
      '''SELECT li.canonical_item_id AS cid, li.name AS name, li.added_by AS by
           FROM list_items_table li
           JOIN lists_table l ON l.id = li.list_id
          WHERE l.group_id = ? AND li.added_by IS NOT NULL''',
      variables: [Variable.withString(groupId)],
      readsFrom: {listItemsTable, listsTable},
    ).get();
    return [
      for (final row in rows)
        (
          canonicalId: row.readNullable<String>('cid'),
          name: row.read<String>('name'),
          addedBy: row.read<String>('by'),
        ),
    ];
  }

  Future<Set<String>> getHouseholdCanonicalIds(String groupId) async {
    final rows = await customSelect(
      '''SELECT canonical_item_id AS id FROM purchase_history_table
          WHERE group_id = ? AND canonical_item_id IS NOT NULL
         UNION
         SELECT li.canonical_item_id FROM list_items_table li
           JOIN lists_table l ON l.id = li.list_id
          WHERE l.group_id = ? AND li.canonical_item_id IS NOT NULL
         UNION
         SELECT canonical_item_id FROM item_aliases_table
          WHERE group_id = ? AND deleted_at IS NULL''',
      variables: [
        Variable.withString(groupId),
        Variable.withString(groupId),
        Variable.withString(groupId),
      ],
      readsFrom: {
        purchaseHistoryTable,
        listItemsTable,
        listsTable,
        itemAliasesTable
      },
    ).get();
    return {for (final row in rows) row.read<String>('id')};
  }

  Future<Map<String, int>> getGroupPurchaseCountsForPrior({
    required String groupId,
  }) async {
    final rows = await customSelect(
      '''SELECT canonical_item_id, COUNT(*) AS purchase_count
           FROM purchase_history_table
          WHERE group_id = ? AND canonical_item_id IS NOT NULL
          GROUP BY canonical_item_id''',
      variables: [Variable.withString(groupId)],
      readsFrom: {purchaseHistoryTable},
    ).get();
    return {
      for (final row in rows)
        row.read<String>('canonical_item_id'): row.read<int>('purchase_count'),
    };
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — cooccurrence
  // ---------------------------------------------------------------------------

  Future<void> upsertCooccurrence(
      Iterable<ItemCooccurrenceTableCompanion> rows) async {
    await batch((b) {
      b.insertAllOnConflictUpdate(
          itemCooccurrenceTable, rows.toList(growable: false));
    });
  }

  Future<List<ItemCooccurrenceTableData>> getTopCooccurrences({
    required String groupId,
    required String itemId,
    int limit = 10,
  }) {
    return (select(itemCooccurrenceTable)
          ..where((t) =>
              t.groupId.equals(groupId) &
              (t.itemAId.equals(itemId) | t.itemBId.equals(itemId)))
          ..orderBy([(t) => OrderingTerm.desc(t.count)])
          ..limit(limit))
        .get();
  }

  /// Strongest bounded co-occurrence rows for one household.
  Future<List<ItemCooccurrenceTableData>> getGroupCooccurrences({
    required String groupId,
    int limit = 2000,
  }) {
    return (select(itemCooccurrenceTable)
          ..where((t) => t.groupId.equals(groupId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.count),
            (t) => OrderingTerm.desc(t.lastSeenAt),
            (t) => OrderingTerm.asc(t.itemAId),
            (t) => OrderingTerm.asc(t.itemBId),
          ])
          ..limit(limit))
        .get();
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — scan artifacts
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // Grocery graph — version tracking
  // ---------------------------------------------------------------------------

  Future<int> getGroceryVersion(String groupId) async {
    final row = await (select(groceryVersionsTable)
          ..where((t) => t.groupId.equals(groupId)))
        .getSingleOrNull();
    return row?.currentVersion ?? 0;
  }

  Future<void> setGroceryVersion(String groupId, int version) async {
    await into(groceryVersionsTable).insert(
      GroceryVersionsTableCompanion(
        groupId: Value(groupId),
        currentVersion: Value(version),
        updatedAt: Value(DateTime.now()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  // ---------------------------------------------------------------------------
  // Grocery graph — co-occurrence (Phase 6)
  // ---------------------------------------------------------------------------

  /// Increments the co-occurrence count for a canonical item pair.
  /// IDs are sorted so (A,B) and (B,A) hit the same row.
  Future<void> incrementCooccurrence({
    required String groupId,
    required String itemAId,
    required String itemBId,
  }) async {
    // Canonical ordering so (A,B) = (B,A).
    final a = itemAId.compareTo(itemBId) <= 0 ? itemAId : itemBId;
    final b = itemAId.compareTo(itemBId) <= 0 ? itemBId : itemAId;
    final now = DateTime.now();
    await customStatement(
      '''INSERT INTO item_cooccurrence_table
           (group_id, item_a_id, item_b_id, count, last_seen_at, version)
         VALUES (?, ?, ?, 1, ?, 0)
         ON CONFLICT(group_id, item_a_id, item_b_id) DO UPDATE
           SET count = count + 1,
               last_seen_at = excluded.last_seen_at,
               version = version + 1''',
      [groupId, a, b, now.millisecondsSinceEpoch ~/ 1000],
    );
  }

  /// Live per-list (open, total) item counts for a group — one grouped query
  /// driving the hub cards' "N left" label. Lists with no locally-synced items
  /// simply have no entry; callers fall back to the server's item_count.
  Stream<Map<String, ({int open, int total})>> watchItemCountsByGroup(
      String groupId) {
    final query = customSelect(
      'SELECT li.list_id AS list_id, '
      '  SUM(CASE WHEN li.checked = 0 THEN 1 ELSE 0 END) AS open_count, '
      '  COUNT(*) AS total_count '
      'FROM list_items_table li '
      'JOIN lists_table l ON l.id = li.list_id '
      'WHERE l.group_id = ? '
      'GROUP BY li.list_id',
      variables: [Variable.withString(groupId)],
      readsFrom: {listItemsTable, listsTable},
    );
    return query.watch().map((rows) => {
          for (final r in rows)
            r.read<String>('list_id'): (
              open: r.read<int>('open_count'),
              total: r.read<int>('total_count'),
            ),
        });
  }
}

QueryExecutor _openConnection() {
  if (kIsWeb) return openWebDatabase('mitlist_db');
  return driftDatabase(
    name: 'mitlist_db',
    native: const DriftNativeOptions(
      databaseDirectory: getApplicationSupportDirectory,
    ),
  );
}
