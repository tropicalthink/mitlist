import 'dart:async' show unawaited;
import 'dart:collection' show ListBase;
import 'dart:convert';

import 'package:dio/dio.dart' show DioException;
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../models/expense_receipt_models.dart';
import '../models/finance_models.dart' as api;
import '../services/api_error_mapper.dart';
import '../services/finance_service.dart';
import '../services/response_cache_interceptor.dart';
import '../storage/app_database.dart';
import '../exceptions.dart';
import 'list_repository.dart' show ListRepository, UnsentSumChanges;
import 'outbox_drainer.dart';
import 'server_answers.dart';
import 'outbox_error_classifier.dart';
import '../utils/silent_failure.dart';
import '../utils/uuid_validation.dart';

class FinanceRepository {
  final AppDatabase _db;
  final FinanceService _remote;
  final Uuid _uuid;
  final bool _autoSync;

  /// Production hook for the sync session: told when a write queued an op,
  /// instead of draining right away. See [_afterLocalWrite].
  final void Function()? _onLocalWrite;

  /// The drain pass in flight, so a caller that needs its result (the
  /// receipt upload waiting for a server id) can await it instead of being
  /// turned away while another pass is already running.
  Future<void>? _draining;

  /// Temp id → server id for creates that synced during this session. A
  /// screen or sheet opened before the sync still holds the temp id; every
  /// follow-up write resolves through this so it targets the real row instead
  /// of queueing an op against an id the server has never heard of.
  final Map<String, String> _syncedIds = {};

  /// Households whose balances a drained op changed during the current pass.
  /// Their summary is re-fetched once at the end of the pass, so the balance
  /// card catches up with expenses recorded offline without a manual refresh.
  final Set<String> _summaryDirty = {};

  FinanceRepository({
    required AppDatabase db,
    required FinanceService remote,
    Uuid? uuid,
    bool autoSync = true,
    void Function()? onLocalWrite,
  })  : _db = db,
        _remote = remote,
        _uuid = uuid ?? const Uuid(),
        _autoSync = autoSync,
        _onLocalWrite = onLocalWrite;

  // ---------------------------------------------------------------------------
  // Read (cache-first)
  // ---------------------------------------------------------------------------

  Stream<List<api.Expense>> watchExpensesByGroup(String groupId) {
    return _db
        .watchExpensesByGroup(groupId)
        .map((rows) => rows.map(_toExpense).toList());
  }

  Future<List<api.Expense>> getExpensesByGroupOnce(String groupId) async {
    final rows = await _db.getExpensesByGroupOnce(groupId);
    return rows.map(_toExpense).toList();
  }

  Stream<api.FinanceSummary?> watchSummaryByGroup(String groupId) {
    return _db.watchFinanceSummary(groupId).map((row) {
      if (row == null) return null;
      try {
        return api.FinanceSummary.fromJson(
            (jsonDecode(row.summaryJson) as Map).cast<String, dynamic>());
      } catch (_) {
        return null;
      }
    });
  }

  /// The server id [id] ended up with if it was a temp id that has synced,
  /// otherwise [id] itself.
  String resolveId(String id) => _syncedIds[id] ?? _db.syncedIds[id] ?? id;

  /// True while [expenseId] exists only on this device (its create is still
  /// queued). Such an expense has no server-side splits or receipts yet.
  Future<bool> isPendingExpense(String expenseId) async =>
      await _db.pendingOpCountForEntity('createExpense', resolveId(expenseId)) >
      0;

  /// One-shot read of the cached balances (no stream subscription to manage).
  Future<api.FinanceSummary?> getSummaryOnce(String groupId) async {
    final row = await (_db.select(_db.financeSummaries)
          ..where((t) => t.groupId.equals(groupId)))
        .getSingleOrNull();
    if (row == null) return null;
    try {
      return api.FinanceSummary.fromJson(
          (jsonDecode(row.summaryJson) as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  /// The answer each household's expense rows are from, and what they were
  /// right after a refresh applied it, so a later refresh told "unchanged"
  /// (304) can see nothing here moved either and skip rewriting them
  /// (plans/064). The answer itself, as unchanged is only said of the last
  /// one received: one left out for crossing another was never applied.
  final Map<String, ({Object answer, int rows})> _applied = {};

  Future<int> refreshGroup(String groupId, {int limit = 50, int offset = 0}) =>
      _answers.refresh((asked) =>
          _refreshGroup(groupId, asked, limit: limit, offset: offset));

  Future<int> _refreshGroup(String groupId, Asked asked,
      {required int limit, required int offset}) async {
    // Only to compare with the rows as the refresh before this one left them:
    // a launch's first has none before it, and two years of expenses read for
    // nothing cost the frame that shows the first screen.
    final localRows = offset == 0 && _applied.containsKey(groupId)
        ? await _db.getExpensesByGroupOnce(groupId)
        : null;
    // Live only: the Drift table *is* the offline copy, so a stale cached body
    // must never replace it (it would drop expenses synced since).
    final answers = await Future.wait<Object>([
      ResponseCacheInterceptor.liveOnly(
          () => _remote.listExpenses(groupId, limit: limit, offset: offset)),
      // An unchanged summary is still written: one row, and it lays the
      // server's figures back over any optimistic ones a refused op left.
      if (offset == 0) _remote.getFinanceSummary(groupId),
    ]);
    final expenses = answers.first as List<api.Expense>;
    final summary = offset == 0 ? answers.last as api.FinanceSummary : null;
    // The server's answer is the one this device last applied, and nothing
    // was written here since: applying it again would change nothing.
    final applied = _applied[groupId];
    final unchanged = localRows != null &&
        identical(applied?.answer, expenses) &&
        applied?.rows == Object.hashAll(localRows);
    if (!unchanged) {
      // A server snapshot must not erase optimistic rows while their outbox
      // operations are still pending, nor resurrect rows the user deleted
      // offline. The merge reads only local state, so it runs inside the
      // transaction: a write queued mid-refresh can't fall between the read
      // and the replace.
      await _db.transaction(() async {
        final first = offset == 0;
        if (first
            ? !_answers.takes('expenses:$groupId', asked, answer: expenses)
            : !_db.isCurrent(asked.since)) {
          return;
        }
        final previous = await _db.getExpensesByGroupOnce(groupId);
        final kept = _keepSyncedDuring(asked, expenses, previous);
        final merged =
            await _mergePending(groupId, server: kept, previous: previous);
        if (!first) {
          await _db.upsertExpensesRows(merged.map(_toExpensesRow));
          return;
        }
        final mergedIds = {for (final expense in merged) expense.id};
        // A full page is only the newest part of the history (the server
        // lists newest first): rows past its end are still the server's.
        final oldest = expenses.length >= limit ? expenses.last : null;
        // Only what the answer changed is written: two years of a household
        // are 800 rows, and writing them all again at every launch took a
        // frame from the first screen.
        final stored = {for (final row in previous) row.id: row};
        await _db.deleteExpensesByIds([
          for (final row in previous)
            if (!mergedIds.contains(row.id) &&
                (oldest == null || !_listedAfter(row, oldest)))
              row.id,
        ]);
        await _db.upsertExpensesRows([
          for (final expense in merged)
            if (_toExpensesRow(expense) case final row
                when !_sameRow(stored[expense.id], row))
              row,
        ]);
        if (!identical(kept, expenses)) {
          // The rows are not what the answer says: "unchanged" since it still
          // has something to write.
          _applied.remove(groupId);
          return;
        }
        _applied[groupId] = (
          answer: expenses,
          rows: Object.hashAll(await _db.getExpensesByGroupOnce(groupId)),
        );
      });
    }
    if (summary != null) await _storeSummary(groupId, summary, asked);
    return expenses.length;
  }

  /// Whether [row] comes after [oldest] in the server's order: newest date
  /// first, then newest created first.
  static bool _listedAfter(ExpensesTableData row, api.Expense oldest) {
    final byDate = row.date.compareTo(oldest.date);
    return byDate < 0 ||
        (byDate == 0 && row.createdAt.isBefore(oldest.createdAt));
  }

  /// Household money the server gave, by when it was asked for.
  late final _answers = ServerAnswers(_db);

  Future<void> _storeSummary(
          String groupId, api.FinanceSummary summary, Asked asked) =>
      _db.transaction(() async {
        if (!_answers.takes('summary:$groupId', asked, answer: summary)) {
          return;
        }
        await _db.upsertFinanceSummary(
            groupId: groupId, summaryJson: summary.toJson());
      });

  /// [server] with each expense this device added, edited or deleted while
  /// that answer was on its way as the device has it since ([previous]): the
  /// synced row, or gone. The answer may be from before the change, and with
  /// the op gone nothing else would lay it back over it. One that holds a
  /// later version of the row knows it, and stands.
  List<api.Expense> _keepSyncedDuring(
    Asked asked,
    List<api.Expense> server,
    List<ExpensesTableData> previous,
  ) {
    final touched = {
      for (final op in _answers.answeredWhile(
          asked, const ['createExpense', 'updateExpense', 'deleteExpense']))
        if (op.entityId case final id?) resolveId(id),
    };
    if (touched.isEmpty) return server;
    final local = [
      for (final row in previous)
        if (touched.contains(row.id)) _toExpense(row),
    ];
    final versions = {for (final e in local) e.id: e.updatedAt};
    for (final expense in server) {
      final version = versions[expense.id];
      if (version != null && isLaterVersion(expense.updatedAt, version)) {
        touched.remove(expense.id);
      }
    }
    return keepTouched(server, local, touched, (e) => e.id);
  }

  /// How many of [groupId]'s cached expenses came from the server, which is
  /// where the next page starts. An expense whose create is still queued
  /// exists only on this device and holds no place in the server's list.
  Future<int> serverExpenseCount(String groupId) async {
    final queued = {
      for (final op in await _db.getOutboxOpsByType('createExpense'))
        if (op.entityId != null) op.entityId!,
    };
    final rows = await _db.getExpensesByGroupOnce(groupId);
    return rows.where((row) => !queued.contains(row.id)).length;
  }

  /// Server rows with the still-queued local writes laid back over them:
  /// queued creates are added, queued edits re-applied (on the fresh server
  /// version where there is one), and queued deletes filtered out.
  ///
  /// Only rows a pending op touches survive from [previous]; everything else
  /// comes from the server, so other members' edits and deletions land.
  Future<List<api.Expense>> _mergePending(
    String groupId, {
    required List<api.Expense> server,
    required List<ExpensesTableData> previous,
  }) async {
    final previousById = {for (final row in previous) row.id: row};
    final listed = hideTwins(
      server,
      await _db.getOutboxOpsByType('createExpense'),
      known: previousById.keys.toSet(),
      idOf: (e) => e.id,
      isTwin: (e, payload) {
        final request = payload['request'];
        return request is Map &&
            request['description'] == e.description &&
            request['amount'] == e.amount &&
            request['payer_id'] == e.payerId;
      },
    );
    final byId = {for (final expense in listed) expense.id: expense};
    final deleted = <String>{};
    for (final op in await _db.getOutboxOpsByType('deleteExpense')) {
      // Refused, it waits in the sync sheet; the expense stays as the server
      // holds it.
      if (outboxOpFailedForGood(op)) continue;
      final payload = _decode(op.payloadJson);
      final id = payload?['expenseId'];
      if (id is String) deleted.add(id);
    }
    final madeHere = <String>{};
    for (final op in await _db.getOutboxOpsByType('createExpense')) {
      final payload = _decode(op.payloadJson);
      final request = payload?['request'];
      final id = payload?['tempId'];
      if (request is! Map || id is! String) continue;
      madeHere.add(id);
      if (request['group_id'] != groupId) continue;
      try {
        byId[id] = _expenseFromCreate(
          id,
          request.cast<String, dynamic>(),
          createdAt: previousById[id]?.createdAt ?? op.createdAt,
        );
      } catch (_) {
        // Malformed ops are the drainer's problem.
      }
    }
    for (final op in await _db.getOutboxOpsByType('updateExpense')) {
      final payload = _decode(op.payloadJson);
      final id = payload?['expenseId'];
      final patch = payload?['patch'];
      if (id is! String || patch is! Map) continue;
      // Refused, it waits in the sync sheet; the expense shows as the
      // server holds it.
      if (!outboxChangeShows(op, madeHere: madeHere.contains(id))) continue;
      final stored = previousById[id];
      final old = byId[id] ?? (stored == null ? null : _toExpense(stored));
      if (old == null || old.groupId != groupId) continue;
      try {
        byId[id] = _applyExpensePatch(old, patch.cast<String, dynamic>());
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
    return byId.values
        .where((expense) =>
            expense.groupId == groupId && !deleted.contains(expense.id))
        .toList(growable: false);
  }

  /// [expense] (the server's) with every edit for it still on its way
  /// applied, oldest first.
  Future<api.Expense> _withQueuedEdits(api.Expense expense) async {
    var result = expense;
    for (final op in await _db.getOutboxOpsByType('updateExpense')) {
      final payload = _decode(op.payloadJson);
      final patch = payload?['patch'];
      if (payload?['expenseId'] != expense.id || patch is! Map) continue;
      if (!outboxChangeShows(op)) continue;
      try {
        result = _applyExpensePatch(result, patch.cast<String, dynamic>());
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
    return result;
  }

  api.Expense _expenseFromCreate(
    String id,
    Map<String, dynamic> request, {
    required DateTime createdAt,
  }) {
    final amount = (request['amount'] as num).toInt();
    return api.Expense(
      id: id,
      groupId: request['group_id'] as String,
      payerId: request['payer_id'] as String,
      amount: amount,
      baseAmount: (request['base_amount'] as num?)?.toInt() ?? amount,
      fxRate: (request['fx_rate'] as num?)?.toDouble() ?? 1.0,
      description: request['description'] as String,
      category: request['category'] as String? ?? 'other',
      currency: request['currency'] as String? ?? 'USD',
      notes: request['notes'] as String? ?? '',
      date: DateTime.parse(request['date'] as String),
      createdAt: createdAt,
      splits: _knownSplits(localExpenseSplits(
          expenseId: id, request: request, createdAt: createdAt)),
    );
  }

  api.Expense _applyExpensePatch(api.Expense old, Map<String, dynamic> patch) {
    final patched = api.Expense(
      id: old.id,
      groupId: old.groupId,
      payerId: patch['payer_id'] as String? ?? old.payerId,
      amount: (patch['amount'] as num?)?.toInt() ?? old.amount,
      baseAmount: _editedBaseAmount(old,
          amount: (patch['amount'] as num?)?.toInt(),
          baseAmount: (patch['base_amount'] as num?)?.toInt(),
          fxRate: (patch['fx_rate'] as num?)?.toDouble()),
      fxRate: (patch['fx_rate'] as num?)?.toDouble() ?? old.fxRate,
      description: patch['description'] as String? ?? old.description,
      category: patch['category'] as String? ?? old.category,
      currency: patch['currency'] as String? ?? old.currency,
      notes: patch['notes'] as String? ?? old.notes,
      date: patch['date'] == null
          ? old.date
          : DateTime.parse(patch['date'] as String),
      createdAt: old.createdAt,
      updatedAt: old.updatedAt,
      createdBy: old.createdBy,
    );
    if (patch['splits'] is List) {
      return _withSplits(
          patched,
          _knownSplits(localExpenseSplits(
            expenseId: old.id,
            request: {
              'amount': patched.amount,
              'base_amount': patched.baseAmount,
              'payer_id': patched.payerId,
              'split_mode': patch['split_mode'],
              'splits': patch['splits'],
            },
            createdAt: old.createdAt,
          )));
    }
    return _withSplits(patched, splitsAfterEdit(old, patched));
  }

  // ---------------------------------------------------------------------------
  // Expense detail (splits, receipts)
  // ---------------------------------------------------------------------------

  /// Splits for the detail sheet. An expense whose create is still queued has
  /// none on the server yet (`GET /expenses/{temp}/splits` would 404, or fail
  /// offline), so they are computed from the queued request with the same
  /// arithmetic the server will use.
  Future<List<api.Split>> loadExpenseSplits(String expenseId) async {
    final id = resolveId(expenseId);
    final create = await _pendingCreateOp('createExpense', id);
    if (create == null) {
      // An edit still queued: the server has the old splits, the row has
      // the edit's.
      if (await _db.pendingOpCountForEntity('updateExpense', id) > 0) {
        final queued = (await cachedExpense(id))?.splits;
        if (queued != null) return queued;
      }
      // The answer saved for this expense can be older than its row, which
      // every read of the list renews.
      final row = (await cachedExpense(id))?.splits;
      if (row == null) return _remote.listExpenseSplits(id);
      if (ResponseCacheInterceptor.inSavedOnly) return row;
      try {
        return await ResponseCacheInterceptor.liveOnly(
            () => _remote.listExpenseSplits(id));
      } catch (e) {
        if (_statusCode(e) != null) rethrow;
        return row;
      }
    }
    final request = _decode(create.payloadJson)?['request'];
    if (request is! Map) return const [];
    return localExpenseSplits(
      expenseId: id,
      request: request.cast<String, dynamic>(),
      createdAt: create.createdAt,
    );
  }

  /// The expense as this device holds it, queued edits included, or null
  /// when it is not cached. The edit sheet starts from it.
  Future<api.Expense?> cachedExpense(String expenseId) async {
    final row = await (_db.select(_db.expensesTable)
          ..where((t) => t.id.equals(resolveId(expenseId))))
        .getSingleOrNull();
    return row == null ? null : _toExpense(row);
  }

  /// Receipts for the detail sheet. An unsynced expense cannot carry one yet.
  Future<List<ExpenseReceipt>> loadExpenseReceipts({
    required String groupId,
    required String expenseId,
  }) async {
    final id = resolveId(expenseId);
    if (await _pendingCreateOp('createExpense', id) != null) return const [];
    return _remote.listExpenseReceipts(groupId: groupId, expenseId: id);
  }

  /// Pushes queued money writes now and returns the server id [expenseId]
  /// ended up with, or null while it is still only on this device.
  ///
  /// For the one flow that cannot wait for the sync session: attaching a
  /// scanned receipt needs the server id, and the image is not queued.
  Future<String?> syncExpenseNow(String expenseId) async {
    if (!await isPendingExpense(expenseId)) return resolveId(expenseId);
    await drainOutboxOnce();
    if (await isPendingExpense(expenseId)) return null;
    final id = resolveId(expenseId);
    return id == expenseId ? null : id;
  }

  /// Sends the queued expenses that paid for any of the list lines [lines] (a
  /// shopping trip's) and says whether one is still only on this device: until
  /// the server has it, it would charge those lines again.
  Future<UnsentSumChanges> sendExpensesFor(Set<String> lines) async {
    Future<List<OutboxOp>> queued() async => [
          for (final op in await _db.getOutboxOpsByType('createExpense'))
            if (_decode(op.payloadJson)?['request']
                case {'list_item_ids': final List paidFor}
                when paidFor.any(lines.contains))
              op,
        ];
    if ((await queued()).isEmpty) return UnsentSumChanges.none;
    await drainOutboxOnce();
    final left = await queued();
    if (left.isEmpty) return UnsentSumChanges.none;
    return left.any(outboxOpFailedForGood)
        ? UnsentSumChanges.failed
        : UnsentSumChanges.queued;
  }

  /// Whether [expenseId]'s create is still queued and may yet go out: it has
  /// not synced and has not failed for good.
  Future<bool> waitsToSync(String expenseId) async {
    final create =
        await _pendingCreateOp('createExpense', resolveId(expenseId));
    return create != null && !outboxOpFailedForGood(create);
  }

  /// Mirrors the server's `buildSplits` (both check contracts/splits):
  /// participants sorted by id, equal, share and percentage splits divided by
  /// [_apportion], and the payer's own share born settled. A split the server
  /// would refuse has no splits.
  static List<api.Split> localExpenseSplits({
    required String expenseId,
    required Map<String, dynamic> request,
    required DateTime createdAt,
  }) {
    final amount = (request['amount'] as num?)?.toInt() ?? 0;
    final total = (request['base_amount'] as num?)?.toInt() ?? amount;
    final payerId = request['payer_id'] as String? ?? '';
    final mode = (request['split_mode'] as String? ?? 'equal').toLowerCase();
    final custom = (request['splits'] as List?)
            ?.whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList() ??
        const <Map<String, dynamic>>[];
    final inputs = <Map<String, dynamic>>[
      if (custom.isNotEmpty)
        ...custom
      else
        for (final id in (request['split_user_ids'] as List?) ?? const [])
          {'user_id': id.toString()},
    ]..sort(
        (a, b) => (a['user_id'] as String).compareTo(b['user_id'] as String));
    if (inputs.isEmpty) return const [];

    int weightOf(Map<String, dynamic> input, String key) =>
        (input[key] as num?)?.toInt() ?? 0;
    final List<int> amounts;
    switch (mode) {
      case 'amount':
      case 'exact':
        amounts = [for (final i in inputs) weightOf(i, 'amount')];
      case 'shares':
      case 'percentage':
        final weights = [for (final i in inputs) weightOf(i, mode)];
        if (weights.any((w) => w <= 0)) return const [];
        amounts = apportion(total, weights);
      default:
        amounts = apportion(total, List.filled(inputs.length, 1));
    }
    if (amounts.any((a) => a <= 0)) return const [];

    return [
      for (var i = 0; i < inputs.length; i++)
        api.Split(
          id: 'local-$expenseId-$i',
          expenseId: expenseId,
          userId: inputs[i]['user_id'] as String,
          amount: amounts[i],
          isSettled: inputs[i]['user_id'] == payerId,
          createdAt: createdAt,
        ),
    ];
  }

  /// The server's `apportion`: [total] divided in proportion to positive
  /// [weights] by largest remainder, each part its exact share rounded down
  /// and the cents left over going to the parts rounding cut the most, the
  /// earlier part first on a tie.
  /// The products and the sum of weights can pass 64 bits, so they are
  /// [BigInt]s.
  static List<int> apportion(int total, List<int> weights) {
    final sum = weights.fold(BigInt.zero, (acc, w) => acc + BigInt.from(w));
    final products = [
      for (final w in weights) BigInt.from(total) * BigInt.from(w)
    ];
    final parts = [for (final p in products) (p ~/ sum).toInt()];
    final rems = [for (final p in products) p % sum];
    final left = total - parts.fold<int>(0, (acc, p) => acc + p);
    final order = List.generate(weights.length, (i) => i)
      ..sort((a, b) {
        final byRem = rems[b].compareTo(rems[a]);
        return byRem != 0 ? byRem : a - b;
      });
    for (final i in order.take(left)) {
      parts[i]++;
    }
    return parts;
  }

  /// The server's `rescaleSplits` (both check contracts/splits): an amount
  /// edit divides the new total over the same people in proportion to what
  /// they owed, equally when their shares differ by a cent at most. Null
  /// where the server refuses the edit (a share would come to nothing).
  static List<api.Split>? rescaleSplits(List<api.Split> splits, int total) {
    final out = splits.where((s) => s.amount > 0).toList()
      ..sort((a, b) => a.userId.compareTo(b.userId));
    if (out.isEmpty) return out;
    var lo = out.first.amount, hi = out.first.amount;
    for (final s in out) {
      if (s.amount < lo) lo = s.amount;
      if (s.amount > hi) hi = s.amount;
    }
    final parts =
        apportion(total, [for (final s in out) hi - lo <= 1 ? 1 : s.amount]);
    if (parts.any((p) => p <= 0)) return null;
    return [
      for (var i = 0; i < out.length; i++) _splitWith(out[i], amount: parts[i]),
    ];
  }

  /// What the server does to [before]'s splits when it becomes [after]: a
  /// new household-currency amount rescales them, and a new payer takes over
  /// the settled share. Null when [before]'s splits are not known.
  static List<api.Split>? splitsAfterEdit(
      api.Expense before, api.Expense after) {
    var splits = before.splits;
    if (splits == null) return null;
    if (after.baseAmount != before.baseAmount) {
      splits = rescaleSplits(splits, after.baseAmount);
      if (splits == null) return null;
    }
    if (after.payerId != before.payerId) {
      splits = [
        for (final s in splits)
          s.userId == before.payerId
              ? _splitWith(s, isSettled: false)
              : s.userId == after.payerId
                  ? _splitWith(s, isSettled: true)
                  : s,
      ];
    }
    return splits;
  }

  static api.Split _splitWith(api.Split s, {int? amount, bool? isSettled}) =>
      api.Split(
        id: s.id,
        expenseId: s.expenseId,
        userId: s.userId,
        amount: amount ?? s.amount,
        isSettled: isSettled ?? s.isSettled,
        createdAt: s.createdAt,
      );

  /// The household-currency amount the server stores for an edit that
  /// changes the amount without saying it: the new amount at the rate.
  static int _editedBaseAmount(api.Expense old,
      {int? amount, int? baseAmount, double? fxRate}) {
    if (baseAmount != null) return baseAmount;
    if (amount == null || amount == old.amount) return old.baseAmount;
    return (amount * (fxRate ?? old.fxRate)).round();
  }

  /// Splits a row can show: none known when the rule produced none.
  static List<api.Split>? _knownSplits(List<api.Split> splits) =>
      splits.isEmpty ? null : splits;

  static api.Expense _withSplits(api.Expense e, List<api.Split>? splits) =>
      api.Expense(
        id: e.id,
        groupId: e.groupId,
        payerId: e.payerId,
        amount: e.amount,
        baseAmount: e.baseAmount,
        fxRate: e.fxRate,
        description: e.description,
        category: e.category,
        currency: e.currency,
        notes: e.notes,
        date: e.date,
        createdAt: e.createdAt,
        updatedAt: e.updatedAt,
        splits: splits,
        createdBy: e.createdBy,
      );

  // ---------------------------------------------------------------------------
  // Settlements
  //
  // Recording, cancelling and answering a settlement all queue like any
  // other write and show at once. The server stays the authority on an
  // answer: a refused one puts the row back (see _syncRespondSettlement).
  //
  // A recorded settlement is `pending` until the counterparty confirms, and
  // pending settlements do not move any balance. The optimistic row therefore
  // appears in the settlements list and nowhere else.
  // ---------------------------------------------------------------------------

  Stream<List<api.Settlement>> watchSettlements(String groupId) {
    return _db
        .watchSettlements(groupId)
        .map((row) => _decodeSettlements(row?.settlementsJson));
  }

  Future<List<api.Settlement>> getSettlementsOnce(String groupId) async {
    final row = await _db.getSettlementsOnce(groupId);
    return _decodeSettlements(row?.settlementsJson);
  }

  /// Confirms or declines [settlementId] at once: the cached row takes the
  /// answer and a `respondSettlement` op queues for the sync session. The
  /// server still decides: if it refuses (someone cancelled the payment, or
  /// answered it first), the row is put back as it was and the op shows as
  /// failed, with a retry, in the sync status.
  Future<api.Settlement> respondToSettlementOfflineFirst(
    String groupId,
    String settlementId, {
    required bool approve,
  }) async {
    final answered = await _db.transaction(() async {
      final id = resolveId(settlementId);
      final before =
          (await getSettlementsOnce(groupId)).firstWhere((s) => s.id == id);
      final answered = _answered(before, approve: approve);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'respondSettlement',
        payload: {
          'groupId': groupId,
          'settlementId': id,
          'approve': approve,
          'before': before.toJson(),
        },
        idempotencyKey: 'respondSettlement:$id',
        entityType: 'settlement',
        entityId: id,
      );
      await _putSettlement(groupId, answered);
      return answered;
    });
    _afterLocalWrite();
    return answered;
  }

  static api.Settlement _answered(api.Settlement s, {required bool approve}) =>
      api.Settlement(
        id: s.id,
        groupId: s.groupId,
        fromUserId: s.fromUserId,
        toUserId: s.toUserId,
        amount: s.amount,
        status: approve
            ? api.SettlementStatus.confirmed
            : api.SettlementStatus.declined,
        createdBy: s.createdBy,
        respondedAt: DateTime.now(),
        createdAt: s.createdAt,
        uncounted: approve,
      );

  /// Replaces the cached row of [settlement] with it.
  Future<void> _putSettlement(String groupId, api.Settlement settlement) =>
      _editSettlements(
          groupId,
          (all) => [
                for (final s in all) s.id == settlement.id ? settlement : s,
              ]);

  /// Applies [change] to the cached settlements, which are one blob: read and
  /// written in one step, or a payment stored in between is lost.
  Future<void> _editSettlements(
    String groupId,
    List<api.Settlement> Function(List<api.Settlement> all) change,
  ) =>
      _db.transaction(() async {
        final next = change(await getSettlementsOnce(groupId));
        await _db.upsertSettlements(
          groupId: groupId,
          settlementsJson: jsonEncode([for (final s in next) s.toJson()]),
        );
      });

  /// Fetches settlements and persists them, re-splicing any still-queued local
  /// ones. Returns the cache instead of throwing when the network fails, so the
  /// tab keeps rendering offline.
  Future<List<api.Settlement>> loadSettlements(String groupId) async {
    try {
      await _refreshSettlements(groupId);
    } catch (_) {
      // Offline: what is saved stands.
    }
    return getSettlementsOnce(groupId);
  }

  Future<void> _refreshSettlements(String groupId) =>
      _answers.refresh((asked) async {
        // Live only, like refreshGroup: the blob is the offline copy.
        final fresh = await ResponseCacheInterceptor.liveOnly(
            () => _remote.listSettlements(groupId));
        await _db.transaction(() async {
          if (!_answers.takes('settlements:$groupId', asked, answer: fresh)) {
            return;
          }
          final touched = {
            for (final op in _answers.answeredWhile(asked, const [
              'createSettlement',
              'cancelSettlement',
              'respondSettlement',
            ]))
              if (op.entityId case final id?) resolveId(id),
          };
          final merged = await _withPendingSettlements(
              groupId,
              keepTouched(fresh, await getSettlementsOnce(groupId), touched,
                  (s) => s.id));
          await _db.upsertSettlements(
            groupId: groupId,
            settlementsJson: jsonEncode(merged.map((s) => s.toJson()).toList()),
          );
        });
      });

  /// Re-adds queued local settlements onto a server snapshot. Same reasoning as
  /// the chore cache: the blob is overwritten wholesale, so without this a
  /// refresh landing before the drain would erase a settlement the user just
  /// recorded while its op is still in the outbox.
  Future<List<api.Settlement>> _withPendingSettlements(
    String groupId,
    List<api.Settlement> server,
  ) async {
    final ops = await _db.getOutboxOpsByType('createSettlement');
    // Cancels and answers still on their way; a refused one (dead-lettered)
    // is not, so the payment shows as the server has it.
    final cancelled = <String>{
      for (final op in await _db.getOutboxOpsByType('cancelSettlement'))
        if (op.entityId != null && op.attemptCount < kOutboxMaxAttempts)
          op.entityId!,
    };
    final answers = <String, bool>{
      for (final op in await _db.getOutboxOpsByType('respondSettlement'))
        if (op.entityId != null && op.attemptCount < kOutboxMaxAttempts)
          op.entityId!: _decode(op.payloadJson)?['approve'] == true,
    };
    if (ops.isEmpty && cancelled.isEmpty && answers.isEmpty) return server;

    // A cancel or an answer still queued must not be undone by the server
    // snapshot.
    final listed = hideTwins(
      server,
      ops,
      known: {for (final s in await getSettlementsOnce(groupId)) s.id},
      idOf: (s) => s.id,
      isTwin: (s, payload) {
        final request = payload['request'];
        return request is Map &&
            request['amount'] == s.amount &&
            request['from_user_id'] == s.fromUserId &&
            request['to_user_id'] == s.toUserId;
      },
    );
    final merged = [
      for (final s in listed)
        if (!cancelled.contains(s.id))
          answers.containsKey(s.id) && s.status == api.SettlementStatus.pending
              ? _answered(s, approve: answers[s.id]!)
              : s,
    ];
    for (final op in ops) {
      try {
        final payload =
            (jsonDecode(op.payloadJson) as Map).cast<String, dynamic>();
        if (payload['groupId'] != groupId) continue;
        final local = api.Settlement.fromJson(
          (payload['settlement'] as Map).cast<String, dynamic>(),
        );
        if (cancelled.contains(local.id) ||
            merged.any((s) => s.id == local.id)) {
          continue;
        }
        merged.add(local);
      } catch (_) {
        // Malformed ops are the drainer's problem.
      }
    }
    return merged;
  }

  /// Queues a settlement and shows it immediately as pending.
  Future<api.Settlement> recordSettlementOfflineFirst({
    required String groupId,
    required api.CreateSettlementRequest req,
    required String createdBy,
  }) async {
    final local = api.Settlement(
      id: 'local-${_uuid.v4()}',
      groupId: groupId,
      fromUserId: req.fromUserId,
      toUserId: req.toUserId,
      amount: req.amount,
      status: api.SettlementStatus.pending,
      createdBy: createdBy,
      createdAt: DateTime.now(),
    );

    await _db.transaction(() async {
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'createSettlement',
        payload: {
          'groupId': groupId,
          'request': req.toJson(),
          'settlement': local.toJson(),
        },
        idempotencyKey: 'createSettlement:${local.id}',
        entityType: 'settlement',
        entityId: local.id,
      );
      await _editSettlements(groupId, (all) => [...all, local]);
    });
    _afterLocalWrite();
    return local;
  }

  /// Drops a queued settlement that has not synced yet (the offline "cancel").
  ///
  /// Cancelling a settlement the server cannot have must never send anything,
  /// so this removes the op and the optimistic row. One whose create went
  /// out unanswered may be on the server: the cancel is queued behind it.
  Future<void> cancelLocalSettlement(String groupId, String settlementId) =>
      cancelSettlementOfflineFirst(groupId, settlementId);

  /// Cancels one of the user's own settlements: removed from the list now,
  /// `DELETE` queued for the sync session. One that never synced is simply
  /// dropped — see [cancelLocalSettlement].
  Future<void> cancelSettlementOfflineFirst(
      String groupId, String settlementId) async {
    var queued = false;
    await _db.transaction(() async {
      // It may have reached the server after the screen read its local id.
      final id = resolveId(settlementId);
      await _editSettlements(
          groupId,
          (all) => [
                for (final s in all)
                  if (s.id != id) s
              ]);
      if (id.startsWith('local-')) {
        final create = await _pendingCreateOp('createSettlement', id);
        if (create == null || await dropCreateIfUnsent(_db, create)) return;
      }
      queued = true;
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'cancelSettlement',
        payload: {'groupId': groupId, 'settlementId': id},
        idempotencyKey: 'cancelSettlement:$id',
        entityType: 'settlement',
        entityId: id,
      );
    });
    if (queued) _afterLocalWrite();
  }

  List<api.Settlement> _decodeSettlements(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => api.Settlement.fromJson(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // Writes (offline-first with outbox)
  // ---------------------------------------------------------------------------

  Future<api.Expense> createExpenseOfflineFirst(
      api.CreateExpenseRequest req) async {
    final tempId = _uuid.v4();
    final now = DateTime.now();

    final local = api.Expense(
      id: tempId,
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      baseAmount: req.baseAmount,
      fxRate: req.fxRate,
      description: req.description,
      category: req.category,
      currency: req.currency,
      notes: req.notes,
      date: req.date,
      createdAt: now,
      // Who owes what shows at once, by the rule the server will apply.
      splits: _knownSplits(localExpenseSplits(
          expenseId: tempId, request: req.toJson(), createdAt: now)),
    );

    await _db.transaction(() async {
      await _db.upsertExpensesRows([_toExpensesRow(local)]);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'createExpense',
        payload: {'tempId': tempId, 'request': req.toJson()},
        idempotencyKey: 'createExpense:$tempId',
        entityType: 'expense',
        entityId: tempId,
      );
    });

    _afterLocalWrite();
    return local;
  }

  Future<ExpensesTableData?> _expenseRow(String id) =>
      (_db.select(_db.expensesTable)..where((t) => t.id.equals(id)))
          .getSingleOrNull();

  Future<api.Expense> updateExpenseOfflineFirst(
      String requestedId, api.UpdateExpenseRequest req) async {
    api.Expense? edited;
    // Read and written in one step, by the id the expense has by then: it may
    // reach the server, or a refresh may land, between the two.
    await _db.transaction(() async {
      final expenseId = resolveId(requestedId);
      final row = await _expenseRow(expenseId);
      // Optimistic-concurrency base: the server updated_at this edit was based
      // on. Skipped when an edit is already queued for this expense — that
      // chain is all ours, so there is no foreign server base to guard against
      // — and when the row has no known server version (created locally, or
      // cached before the column existed), where the edit falls back to
      // last-write-wins.
      final hasPendingEdit =
          await _db.pendingOpCountForEntity('updateExpense', expenseId) > 0;
      final expectedUpdatedAt = hasPendingEdit ? null : row?.updatedAt;
      // The expense as the server has it (and the balance counts it) until the
      // edit syncs: the row before the first queued edit of a synced expense.
      final before = hasPendingEdit ||
              row == null ||
              await _pendingCreateOp('createExpense', expenseId) != null
          ? null
          : _toExpense(row);
      if (row != null) {
        // The server rescales (or replaces) the splits as it applies the edit;
        // the row shows its answer now.
        await _db.upsertExpensesRows([
          _toExpensesRow(
              edited = _applyExpensePatch(_toExpense(row), req.toJson())),
        ]);
      }
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'updateExpense',
        payload: {
          'expenseId': expenseId,
          if (row != null) 'groupId': row.groupId,
          'patch': req.toJson(),
          if (expectedUpdatedAt != null)
            'expectedUpdatedAt': expectedUpdatedAt.toUtc().toIso8601String(),
          if (before != null) 'before': before.toJson(),
        },
        idempotencyKey: 'updateExpense:$expenseId:${_uuid.v4()}',
        entityType: 'expense',
        entityId: expenseId,
      );
    });

    _afterLocalWrite();

    return edited ?? (throw const NotFoundException('Expense not found'));
  }

  Future<void> deleteExpenseOfflineFirst(String requestedId) async {
    var queued = false;
    await _db.transaction(() async {
      final expenseId = resolveId(requestedId);
      final unsyncedCreate = await _pendingCreateOp('createExpense', expenseId);
      final row = await _expenseRow(expenseId);
      // The expense as the server has it until the delete syncs: what a queued
      // edit kept of it, else the row itself.
      final before = (await _serverCopiesOfQueuedEdits())[expenseId] ??
          (row == null || unsyncedCreate != null ? null : _toExpense(row));
      await (_db.delete(_db.expensesTable)
            ..where((t) => t.id.equals(expenseId)))
          .go();
      // Edits queued for it are moot either way.
      await _db.deleteOutboxOpsByTypeAndEntity('updateExpense', expenseId);
      if (unsyncedCreate != null &&
          await dropCreateIfUnsent(_db, unsyncedCreate)) {
        // The server cannot have it, so there is nothing to DELETE: dropping
        // the queued create is the whole delete. A create that went out (its
        // POST in flight right now, or unanswered) stays, and the delete below
        // follows it under the temp id.
        return;
      }
      queued = true;
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'deleteExpense',
        payload: {
          'expenseId': expenseId,
          if (row != null) 'groupId': row.groupId,
          if (before != null) 'before': before.toJson(),
        },
        idempotencyKey: 'deleteExpense:$expenseId',
        entityType: 'expense',
        entityId: expenseId,
      );
    });

    if (queued) _afterLocalWrite();
  }

  /// The server's copy of each expense with a queued edit, as the first of
  /// its edits kept it, by id.
  Future<Map<String, api.Expense>> _serverCopiesOfQueuedEdits(
      {String type = 'updateExpense'}) async {
    final out = <String, api.Expense>{};
    for (final op in await _db.getOutboxOpsByType(type)) {
      final payload = _decode(op.payloadJson);
      final id = payload?['expenseId'];
      final before = payload?['before'];
      if (id is! String || before is! Map || out.containsKey(id)) continue;
      try {
        out[id] = api.Expense.fromJson(before.cast<String, dynamic>());
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
    return out;
  }

  /// What the household's balance still counts in place of this device's
  /// changes that have not synced: each expense with a queued edit or delete
  /// as the server has it, and each payment with a queued answer as it was
  /// before. Ops queued by an older app version kept no copy and are left
  /// out.
  Future<
      ({
        Map<String, api.Expense> expenses,
        Map<String, api.Settlement> settlements
      })> countedBeforeQueuedChanges(String groupId) async {
    final expenses = {
      ...await _serverCopiesOfQueuedEdits(),
      ...await _serverCopiesOfQueuedEdits(type: 'deleteExpense'),
    }..removeWhere((_, e) => e.groupId != groupId);
    final settlements = <String, api.Settlement>{};
    for (final op in await _db.getOutboxOpsByType('respondSettlement')) {
      final payload = _decode(op.payloadJson);
      final before = payload?['before'];
      if (payload?['groupId'] != groupId || before is! Map) continue;
      try {
        final s = api.Settlement.fromJson(before.cast<String, dynamic>());
        settlements.putIfAbsent(s.id, () => s);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
    return (expenses: expenses, settlements: settlements);
  }

  /// The still-queued create op of [type] for [entityId], if any.
  Future<OutboxOp?> _pendingCreateOp(String type, String entityId) async {
    for (final op in await _db.getOutboxOpsByType(type)) {
      if (op.entityId == entityId) return op;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Recurring expenses
  //
  // The server list is kept in ResponseCaches under a key of our own (no new
  // table), and queued creates / edits / deletes are laid over it on every
  // read, the same re-splice the settlements blob uses. Optimistic rows carry
  // `local-` ids until their create drains.
  // ---------------------------------------------------------------------------

  static const List<String> _recurringOpTypes = [
    'createRecurringExpense',
    'updateRecurringExpense',
    'deleteRecurringExpense',
  ];

  static String _recurringCacheKey(String groupId) =>
      'finance:recurring-expenses:$groupId';

  Future<void> _refreshRecurring(String groupId) =>
      _answers.refresh((asked) async {
        // Live only: our stored list is spliced on every sync, so it is newer
        // than the last raw response the API client may have kept.
        final fresh = await ResponseCacheInterceptor.liveOnly(
            () => _remote.listRecurringExpenses(groupId));
        await _db.transaction(() async {
          if (!_answers.takes('recurring:$groupId', asked, answer: fresh)) {
            return;
          }
          final touched = {
            for (final op in _answers.answeredWhile(asked, _recurringOpTypes))
              if (op.entityId case final id?) resolveId(id),
          };
          final cached = await _readRecurringCache(groupId) ?? const [];
          await _writeRecurringCache(
              groupId,
              hideTwins(
                keepTouched(fresh, cached, touched, (r) => r.id),
                await _db.getOutboxOpsByType('createRecurringExpense'),
                known: {for (final r in cached) r.id},
                idOf: (r) => r.id,
                isTwin: (r, payload) {
                  final made = payload['recurring'];
                  return made is Map &&
                      made['description'] == r.description &&
                      made['amount'] == r.amount &&
                      made['payer_id'] == r.payerId;
                },
              ));
        });
      });

  /// The household's recurring rules: fresh from the server when reachable,
  /// the last stored list otherwise, with queued local changes applied.
  /// Throws only when there is nothing at all to show.
  Future<List<api.RecurringExpense>> loadRecurringExpenses(
      String groupId) async {
    try {
      await _refreshRecurring(groupId);
    } catch (_) {
      if (await _readRecurringCache(groupId) == null) {
        try {
          // Never stored here yet (first offline visit after an update):
          // the API client's last raw response is still better than nothing.
          final last = await _remote.listRecurringExpenses(groupId);
          return await _db
              .transaction(() => _withPendingRecurring(groupId, last));
        } catch (_) {
          // Nothing cached anywhere. Rules added on this device still show
          // instead of an error page.
          if (!await _hasPendingRecurring(groupId)) rethrow;
        }
      }
    }
    return await getRecurringExpensesOnce(groupId) ?? const [];
  }

  /// Cache-only read, for painting before the network answers.
  Future<List<api.RecurringExpense>?> getRecurringExpensesOnce(
          String groupId) =>
      // In one step: a change that syncs between the two reads would be in
      // neither the stored list nor the queue.
      _db.transaction(() async {
        final cached = await _readRecurringCache(groupId);
        if (cached == null && !await _hasPendingRecurring(groupId)) return null;
        return _withPendingRecurring(groupId, cached ?? const []);
      });

  Future<api.RecurringExpense> createRecurringExpenseOfflineFirst(
      api.CreateRecurringExpenseRequest req) async {
    final local = api.RecurringExpense(
      id: 'local-${_uuid.v4()}',
      groupId: req.groupId,
      payerId: req.payerId,
      amount: req.amount,
      description: req.description,
      category: req.category,
      currency: req.currency ?? 'USD',
      frequency: req.frequency,
      nextDue: req.nextDue,
      isActive: req.isActive,
      createdAt: DateTime.now(),
      splitMode: req.splitMode,
      splitInputs: req.splitInputs,
    );
    await _db.enqueueOutbox(
      id: _uuid.v4(),
      type: 'createRecurringExpense',
      payload: {
        'groupId': req.groupId,
        'tempId': local.id,
        'request': req.toJson(),
        'recurring': local.toJson(),
      },
      idempotencyKey: 'createRecurringExpense:${local.id}',
      entityType: 'recurringExpense',
      entityId: local.id,
    );
    _afterLocalWrite();
    return local;
  }

  Future<void> updateRecurringExpenseOfflineFirst(
    String groupId,
    String requestedId,
    api.UpdateRecurringExpenseRequest req,
  ) async {
    await _db.transaction(() async {
      final id = resolveId(requestedId);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'updateRecurringExpense',
        payload: {'groupId': groupId, 'id': id, 'patch': req.toJson()},
        idempotencyKey: 'updateRecurringExpense:$id:${_uuid.v4()}',
        entityType: 'recurringExpense',
        entityId: id,
      );
    });
    _afterLocalWrite();
  }

  Future<void> deleteRecurringExpenseOfflineFirst(
      String groupId, String requestedId) async {
    var queued = false;
    await _db.transaction(() async {
      final id = resolveId(requestedId);
      final unsyncedCreate =
          await _pendingCreateOp('createRecurringExpense', id);
      await _db.deleteOutboxOpsByTypeAndEntity('updateRecurringExpense', id);
      if (unsyncedCreate != null &&
          await dropCreateIfUnsent(_db, unsyncedCreate)) {
        return;
      }
      queued = true;
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: 'deleteRecurringExpense',
        payload: {'groupId': groupId, 'id': id},
        idempotencyKey: 'deleteRecurringExpense:$id',
        entityType: 'recurringExpense',
        entityId: id,
      );
    });
    if (queued) _afterLocalWrite();
  }

  Future<bool> _hasPendingRecurring(String groupId) async {
    for (final type in _recurringOpTypes) {
      for (final op in await _db.getOutboxOpsByType(type)) {
        if (_decode(op.payloadJson)?['groupId'] == groupId) return true;
      }
    }
    return false;
  }

  Future<List<api.RecurringExpense>> _withPendingRecurring(
    String groupId,
    List<api.RecurringExpense> base,
  ) async {
    final ops = await _db.getOutboxOpsByTypes(_recurringOpTypes);
    if (ops.isEmpty) return base;

    final byId = {for (final r in base) r.id: r};
    for (final op in ops) {
      final payload = _decode(op.payloadJson);
      if (payload == null || payload['groupId'] != groupId) continue;
      try {
        switch (op.type) {
          case 'createRecurringExpense':
            final local = api.RecurringExpense.fromJson(
                (payload['recurring'] as Map).cast<String, dynamic>());
            byId[local.id] = local;
          case 'updateRecurringExpense':
            final id = payload['id'] as String;
            // Refused, it waits in the sync sheet; the rule shows as the
            // server holds it.
            if (!outboxChangeShows(op, madeHere: id.startsWith('local-'))) {
              continue;
            }
            final old = byId[id];
            if (old == null) continue;
            byId[id] = _applyRecurringPatch(
                old, (payload['patch'] as Map).cast<String, dynamic>());
          case 'deleteRecurringExpense':
            // Refused, it waits in the sync sheet; the rule stays.
            if (!outboxOpFailedForGood(op)) byId.remove(payload['id']);
        }
      } catch (_) {
        // Malformed ops are the drainer's problem.
      }
    }
    return byId.values.toList(growable: false);
  }

  api.RecurringExpense _applyRecurringPatch(
      api.RecurringExpense old, Map<String, dynamic> patch) {
    return api.RecurringExpense(
      id: old.id,
      groupId: old.groupId,
      payerId: patch['payer_id'] as String? ?? old.payerId,
      amount: (patch['amount'] as num?)?.toInt() ?? old.amount,
      description: patch['description'] as String? ?? old.description,
      category: patch['category'] as String? ?? old.category,
      currency: patch['currency'] as String? ?? old.currency,
      frequency: patch['frequency'] as String? ?? old.frequency,
      nextDue: patch['next_due'] == null
          ? old.nextDue
          : DateTime.parse(patch['next_due'] as String).toLocal(),
      isActive: patch['is_active'] as bool? ?? old.isActive,
      createdAt: old.createdAt,
      splitMode: patch['split_mode'] as String? ?? old.splitMode,
      splitInputs: patch['split_inputs'] is List
          ? _recurringSplitInputs(patch['split_inputs'] as List)
          : old.splitInputs,
    );
  }

  static List<api.RecurringSplitInput> _recurringSplitInputs(List raw) => raw
      .whereType<Map>()
      .map((m) => api.RecurringSplitInput.fromJson(m.cast<String, dynamic>()))
      .toList();

  Future<List<api.RecurringExpense>?> _readRecurringCache(
      String groupId) async {
    final row = await _db.getResponseCache(_recurringCacheKey(groupId));
    if (row == null) return null;
    try {
      final decoded = jsonDecode(row.bodyJson);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((m) => api.RecurringExpense.fromJson(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeRecurringCache(
      String groupId, List<api.RecurringExpense> items) {
    return _db.upsertResponseCache(
      cacheKey: _recurringCacheKey(groupId),
      statusCode: 200,
      bodyJson: jsonEncode(items.map((r) => r.toJson()).toList()),
    );
  }

  /// Applies [change] to the stored server list, when there is one.
  Future<void> _editRecurringCache(
    String groupId,
    List<api.RecurringExpense> Function(List<api.RecurringExpense>) change,
  ) =>
      _db.transaction(() async {
        final cached = await _readRecurringCache(groupId) ?? const [];
        await _writeRecurringCache(groupId, change(cached));
      });

  // ---------------------------------------------------------------------------
  // Drain
  // ---------------------------------------------------------------------------

  /// Called after a write has queued an op (always after its transaction).
  /// Production passes [_onLocalWrite], which only opens the sync session;
  /// without it (tests, direct constructions) the op drains right away.
  void _afterLocalWrite() {
    if (!_autoSync) return;
    final onLocalWrite = _onLocalWrite;
    if (onLocalWrite != null) {
      onLocalWrite();
    } else {
      unawaited(drainOutboxOnce());
    }
  }

  /// Runs one drain pass, or joins the one already running.
  Future<void> drainOutboxOnce() {
    final running = _draining;
    if (running != null) return running;
    final pass = _drainPass().whenComplete(() => _draining = null);
    _draining = pass;
    return pass;
  }

  Future<void> _drainPass() async {
    await OutboxDrainer(_db).drain(
      types: const [
        'createExpense',
        'updateExpense',
        'deleteExpense',
        'createSettlement',
        'cancelSettlement',
        'respondSettlement',
        ..._recurringOpTypes,
      ],
      handlers: {
        'createExpense': (op, payload) async {
          final ready = await _withTripLinesToSend(op, payload);
          if (ready == null) return;
          await _syncCreateExpense(op.id, ready, op.idempotencyKey);
        },
        'updateExpense': (op, payload) async {
          if (await _waitsForCreate(
              op, 'createExpense', payload['expenseId'])) {
            return;
          }
          await _syncUpdateExpense(op.id, payload, op.idempotencyKey);
        },
        'deleteExpense': (op, payload) async {
          if (await _waitsForCreate(
              op, 'createExpense', payload['expenseId'])) {
            return;
          }
          await _syncDeleteExpense(op.id, payload, op.idempotencyKey);
        },
        'createSettlement': (op, payload) =>
            _syncCreateSettlement(op.id, payload, op.idempotencyKey),
        'cancelSettlement': (op, payload) async {
          if (await _waitsForCreate(
              op, 'createSettlement', payload['settlementId'])) {
            return;
          }
          await _syncCancelSettlement(op.id, payload, op.idempotencyKey);
        },
        'respondSettlement': (op, payload) =>
            _syncRespondSettlement(op.id, payload, op.idempotencyKey),
        'createRecurringExpense': (op, payload) =>
            _syncCreateRecurring(op.id, payload, op.idempotencyKey),
        'updateRecurringExpense': (op, payload) async {
          if (await _waitsForCreate(
              op, 'createRecurringExpense', payload['id'])) {
            return;
          }
          await _syncUpdateRecurring(op.id, payload, op.idempotencyKey);
        },
        'deleteRecurringExpense': (op, payload) async {
          if (await _waitsForCreate(
              op, 'createRecurringExpense', payload['id'])) {
            return;
          }
          await _syncDeleteRecurring(op.id, payload, op.idempotencyKey);
        },
      },
      onSecondAnswer: _readAgain,
    );
    await _refreshDirtySummaries();
  }

  /// [op] changes something whose create is still in the outbox, which is
  /// only reached when the server refused that create for good (a create
  /// that may yet go through is sent first, and stops the run when it
  /// fails). Sent now, [op] would name the thing by an id only this device
  /// knows, and the server's "not found" would read as "a housemate deleted
  /// it" and take it off this device, while its create still waits for the
  /// person's Retry. So it is parked beside the create, and Retry sends
  /// both in order.
  Future<bool> _waitsForCreate(
          OutboxOp op, String createType, Object? id) async =>
      id is String &&
      await waitsForQueuedCreate(_db, op, createType: createType, entityId: id);

  /// Reads what [op], answered on a second try, is about.
  Future<void> _readAgain(OutboxOp op) async {
    final id = op.entityId;
    final groupId = _decode(op.payloadJson)?['groupId'] ??
        (id == null ? null : await _expenseRow(resolveId(id)))?.groupId;
    if (groupId is! String) return;
    unawaited(_answers.readAgain(() => _recurringOpTypes.contains(op.type)
        ? _refreshRecurring(groupId)
        : op.type.endsWith('Settlement')
            ? _refreshSettlements(groupId)
            : refreshGroup(groupId)));
  }

  /// Re-fetches the balances of households a drained op changed. Best-effort:
  /// the next screen load refreshes them anyway.
  Future<void> _refreshDirtySummaries() async {
    if (_summaryDirty.isEmpty) return;
    final groups = {..._summaryDirty};
    _summaryDirty.clear();
    for (final groupId in groups) {
      try {
        await _answers.refresh((asked) async {
          final summary = await _remote.getFinanceSummary(groupId);
          await _db.transaction(() async {
            await _storeSummary(groupId, summary, asked);
            await _markPaymentsCounted(groupId);
          });
        });
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
  }

  /// The balances just read count every answer that reached the server.
  Future<void> _markPaymentsCounted(String groupId) async {
    final settlements = await getSettlementsOnce(groupId);
    if (!settlements.any((s) => s.uncounted)) return;
    final queued = {
      for (final op in await _db.getOutboxOpsByType('respondSettlement'))
        op.entityId,
    };
    await _db.upsertSettlements(
      groupId: groupId,
      settlementsJson: jsonEncode([
        for (final s in settlements)
          (queued.contains(s.id) ? s : s.withUncounted(false)).toJson(),
      ]),
    );
  }

  /// Sends a queued settlement, then swaps the optimistic row for the server's.
  ///
  /// The server assigns the real id and is the authority on status, so the
  /// local `local-` row is replaced rather than merged — that is also what
  /// makes the counterparty's confirm/decline reachable, since those act on a
  /// server id.
  Future<void> _syncCreateSettlement(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final groupId = payload['groupId'] as String?;
    final requestRaw = payload['request'];
    final localRaw = payload['settlement'];
    if (groupId == null || requestRaw is! Map || localRaw is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final localId = localRaw['id'] as String?;
    final json = requestRaw.cast<String, dynamic>();

    final created = await _remote.createGroupSettlement(
      groupId,
      api.CreateSettlementRequest(
        groupId: groupId,
        fromUserId: json['from_user_id'] as String,
        toUserId: json['to_user_id'] as String,
        amount: (json['amount'] as num).toInt(),
      ),
      idempotencyKey: idempotencyKey,
    );
    await _db.transaction(() async {
      // Known from the moment this is written: whoever writes next resolves
      // to the server's id.
      if (localId != null) {
        _db.noteSyncedId(localId, created.id, also: _syncedIds);
      }
      // Dropped while the POST was in flight (a sign-out, or another tab that
      // sent it too): nothing here is this answer's to change any more.
      if (await _db.getOutboxOpById(opId) == null) return;
      // Cancelled since its create went out unanswered: the queued cancel
      // follows, under the server id from here on.
      final cancelled = localId != null &&
          await _db.pendingOpCountForEntity('cancelSettlement', localId) > 0;
      await _editSettlements(
          groupId,
          (all) => [
                for (final s in all)
                  if (s.id != localId && s.id != created.id) s,
                if (!cancelled) created,
              ]);
      if (localId != null) {
        await _db.rewriteOutboxPayloadIds(oldId: localId, newId: created.id);
        await _db.rewriteOutboxEntityIds(oldId: localId, newId: created.id);
      }
      await _db.deleteOutboxOp(opId);
    });
  }

  /// Sends a queued confirm or decline. The server's answer replaces the
  /// row and the balances refresh after the pass. A payment answered
  /// meanwhile (409) drops the op and shows the server's row. A refusal puts
  /// the row back as it was before the tap, then fails the op so the sync
  /// status shows it with a retry.
  Future<void> _syncRespondSettlement(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final groupId = payload['groupId'] as String?;
    final settlementId = payload['settlementId'] as String?;
    final before = payload['before'];
    if (groupId == null || settlementId == null || before is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final approve = payload['approve'] == true;
    final api.Settlement answered;
    try {
      answered = approve
          ? await _remote.confirmSettlement(settlementId,
              idempotencyKey: idempotencyKey)
          : await _remote.declineSettlement(settlementId,
              idempotencyKey: idempotencyKey);
    } catch (e) {
      if (_isNotFound(e)) {
        // Its sender cancelled it meanwhile: there is nothing to answer.
        _summaryDirty.add(groupId);
        await _db.transaction(() async {
          await _db.upsertSettlements(
            groupId: groupId,
            settlementsJson: jsonEncode([
              for (final s in await getSettlementsOnce(groupId))
                if (s.id != settlementId) s.toJson(),
            ]),
          );
          await _db.deleteOutboxOp(opId);
        });
        return;
      }
      if (_statusCode(e) == 409) {
        // Answered already (on the person's other phone, say) or cancelled
        // meanwhile: nothing is left to answer, so the op is dropped and the
        // payment shows as the server has it.
        await _db.deleteOutboxOp(opId);
        _summaryDirty.add(groupId);
        await loadSettlements(groupId);
        return;
      }
      if (classifyOutboxError(e) == OutboxErrorDisposition.permanent) {
        await _putSettlement(
            groupId, api.Settlement.fromJson(before.cast<String, dynamic>()));
      }
      rethrow;
    }
    _summaryDirty.add(groupId);
    await _db.transaction(() async {
      // Counted once the balances are read again, at the end of this pass.
      await _putSettlement(groupId, answered.withUncounted(approve));
      await _db.deleteOutboxOp(opId);
    });
  }

  Future<void> _syncCancelSettlement(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final settlementId = payload['settlementId'] as String?;
    if (settlementId == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final groupId = payload['groupId'];
    try {
      await _ignoringNotFound(() => _remote.cancelSettlement(settlementId,
          idempotencyKey: idempotencyKey));
    } catch (e) {
      if (_statusCode(e) != 409) rethrow;
      // The other person answered it before the cancel went out: the payment
      // stands, so the cancel is dropped and their answer shows.
      await _db.deleteOutboxOp(opId);
      if (groupId is String) {
        _summaryDirty.add(groupId);
        await loadSettlements(groupId);
      }
      return;
    }
    if (groupId is String) {
      _summaryDirty.add(groupId);
    }
    await _db.transaction(() async {
      if (groupId is String) {
        // Back on screen if a refusal had put it there before a Retry.
        await _editSettlements(
            groupId,
            (all) => [
                  for (final s in all)
                    if (s.id != settlementId) s
                ]);
      }
      await _db.deleteOutboxOp(opId);
    });
  }

  /// [payload] of the create [op] with the shopping trip's lines the server
  /// can know, or null when the expense has to wait for some of them: the
  /// server marks only lines it has, with a price, as paid for, and charges
  /// any other again at the list's next "Generate expense". A line whose
  /// create failed for good does not hold the money back; it is left out, on
  /// the op too, so its id changing later never changes the body under the
  /// op's key.
  Future<Map<String, dynamic>?> _withTripLinesToSend(
      OutboxOp op, Map<String, dynamic> payload) async {
    final request = payload['request'];
    final lines = request is Map ? request['list_item_ids'] : null;
    if (request is! Map || lines is! List || lines.isEmpty) return payload;
    // It may be on the server already: what went out is what goes again.
    if (outboxOpMayHaveLanded(op)) return payload;
    final notThere = <String>{};
    for (final change in await _db.getOutboxOpsByTypes(
        const ['createItem', 'addItemAmount', 'updateItem'])) {
      final about = jsonDecode(change.payloadJson) as Map;
      final edit = change.type == 'updateItem';
      final line = about[edit ? 'itemId' : 'tempId'];
      if (!lines.contains(line)) continue;
      final patch = about['patch'];
      if (edit && !(patch is Map && patch.containsKey('price_cents'))) {
        continue;
      }
      if (!outboxOpFailedForGood(change)) {
        await holdOutboxOp(_db, op);
        return null;
      }
      if (!edit) notThere.add(line as String);
    }
    if (notThere.isEmpty) return payload;
    final ready = {
      ...payload,
      'request': {
        ...request,
        'list_item_ids': [
          for (final line in lines)
            if (!notThere.contains(line)) line,
        ],
      },
    };
    await _db.setOutboxPayload(op.id, ready);
    return ready;
  }

  Future<void> _syncCreateExpense(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final tempId = payload['tempId'] as String?;
    final requestRaw = payload['request'];
    if (tempId == null || requestRaw is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }

    final req = api.CreateExpenseRequest(
      groupId: requestRaw['group_id'] as String,
      payerId: requestRaw['payer_id'] as String,
      amount: requestRaw['amount'] as int,
      baseAmount: requestRaw['base_amount'] == null
          ? requestRaw['amount'] as int
          : requestRaw['base_amount'] as int,
      fxRate: (requestRaw['base_amount'] == null)
          ? 1.0
          : (requestRaw['fx_rate'] as num?)?.toDouble() ?? 1.0,
      description: requestRaw['description'] as String,
      category: requestRaw['category'] as String? ?? 'other',
      currency: requestRaw['currency'] as String? ?? 'USD',
      notes: requestRaw['notes'] as String? ?? '',
      date: DateTime.parse(requestRaw['date'] as String),
      splitUserIds: ((requestRaw['split_user_ids'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      splitMode: requestRaw['split_mode'] as String? ?? 'equal',
      // Exact / shares / percent splits ride along; dropping them would
      // record a custom split as an equal one.
      splits: ((requestRaw['splits'] as List?) ?? const [])
          .whereType<Map>()
          .map((s) => api.CreateExpenseSplitRequest(
                userId: s['user_id'] as String,
                amount: (s['amount'] as num?)?.toInt(),
                shares: (s['shares'] as num?)?.toInt(),
                percentage: (s['percentage'] as num?)?.toInt(),
              ))
          .toList(),
      // A shopping trip's lines (plans/072), see [_withTripLinesToSend].
      listItemIds: [
        for (final id
            in (requestRaw['list_item_ids'] as List?) ?? const <Object?>[])
          if (id is String && isApiUuid(id)) id,
      ],
    );

    final answered =
        await _remote.createExpense(req, idempotencyKey: idempotencyKey);
    // A server that predates splits in its answer: the app's own copy of
    // its split rule says the same.
    final created = answered.splits != null
        ? answered
        : _withSplits(
            answered,
            _knownSplits(localExpenseSplits(
                expenseId: answered.id,
                request: requestRaw.cast<String, dynamic>(),
                createdAt: answered.createdAt)));
    _summaryDirty.add(created.groupId);

    await _db.transaction(() async {
      // Known from the moment this is written: whoever writes next resolves
      // to the server's id.
      _db.noteSyncedId(tempId, created.id, also: _syncedIds);
      // Dropped while the POST was in flight (a sign-out, or another tab that
      // sent it too): nothing here is this answer's to change any more.
      if (await _db.getOutboxOpById(opId) == null) return;
      await (_db.delete(_db.expensesTable)..where((t) => t.id.equals(tempId)))
          .go();
      // Follow-up ops queued against the temp id now target the real one.
      await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: created.id);
      await _db.rewriteOutboxEntityIds(oldId: tempId, newId: created.id);
      // The list lines its receipt ticked now name the expense the server
      // knows (plans/072 thread 3), in one step with the create leaving the
      // outbox: nothing would point them at it later.
      await ListRepository.adoptLinkTarget(_db,
          oldId: tempId, newId: created.id);
      // The lines it paid for are not charged on another trip.
      await _db.markListItemsCharged(created.id, itemIds: req.listItemIds);
      await _db.deleteOutboxOp(opId);
      // Deleted since its create went out unanswered: the queued delete
      // follows, so the row stays gone.
      if (await _db.pendingOpCountForEntity('deleteExpense', created.id) > 0) {
        return;
      }
      // Edits still queued keep showing until they drain too.
      await _db.upsertExpensesRows(
          [_toExpensesRow(await _withQueuedEdits(created))]);
    });
  }

  Future<void> _syncUpdateExpense(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final expenseId = payload['expenseId'] as String?;
    final patch = payload['patch'];
    if (expenseId == null || patch is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }

    final fromPatch =
        api.UpdateExpenseRequest.fromJson(patch.cast<String, dynamic>());
    final req = api.UpdateExpenseRequest(
      payerId: fromPatch.payerId,
      amount: fromPatch.amount,
      baseAmount: fromPatch.baseAmount,
      fxRate: fromPatch.fxRate,
      description: fromPatch.description,
      category: fromPatch.category,
      currency: fromPatch.currency,
      notes: fromPatch.notes,
      date: fromPatch.date,
      splitMode: fromPatch.splitMode,
      splits: fromPatch.splits,
      // Carried on the op, not in the patch: the base belongs to the queued
      // edit, and "keep mine" rewrites it to the server's current value.
      expectedUpdatedAt: payload['expectedUpdatedAt'] == null
          ? null
          : DateTime.parse(payload['expectedUpdatedAt'] as String),
    );

    final api.Expense updated;
    try {
      updated = await _remote.updateExpense(expenseId, req,
          idempotencyKey: idempotencyKey);
    } catch (e) {
      if (!_isNotFound(e)) rethrow;
      // A housemate deleted it meanwhile: there is nothing left to edit.
      await _db.transaction(() async {
        final row = await (_db.select(_db.expensesTable)
              ..where((t) => t.id.equals(expenseId)))
            .getSingleOrNull();
        if (row != null) _summaryDirty.add(row.groupId);
        await (_db.delete(_db.expensesTable)
              ..where((t) => t.id.equals(expenseId)))
            .go();
        await _db.deleteOutboxOp(opId);
      });
      return;
    }
    _summaryDirty.add(updated.groupId);
    await _db.transaction(() async {
      // Settled by another tab that sent it too. A later edit answered in the
      // same second does not look newer below.
      if (await _db.getOutboxOpById(opId) == null) return;
      await _db.deleteOutboxOp(opId);
      // Deleted since, here or (a refresh says) by a housemate, or read again
      // since in a newer version: this answer brings nothing back.
      final row = await _expenseRow(expenseId);
      if (row == null || isLaterVersion(row.updatedAt, updated.updatedAt)) {
        return;
      }
      final next = await _withQueuedEdits(updated);
      await _db.upsertExpensesRows([
        // A server that predates splits in its answer: the row's own stand.
        // The edits made here already rescaled them, the queued ones included.
        _toExpensesRow(updated.splits != null
            ? next
            : _withSplits(next, _toExpense(row).splits)),
      ]);
    });
  }

  Future<void> _syncCreateRecurring(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final groupId = payload['groupId'] as String?;
    final tempId = payload['tempId'] as String?;
    final raw = payload['request'];
    if (groupId == null || tempId == null || raw is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final json = raw.cast<String, dynamic>();
    final created = await _remote.createRecurringExpense(
      api.CreateRecurringExpenseRequest(
        groupId: json['group_id'] as String,
        payerId: json['payer_id'] as String,
        amount: (json['amount'] as num).toInt(),
        description: json['description'] as String,
        category: json['category'] as String? ?? 'other',
        currency: json['currency'] as String?,
        frequency: json['frequency'] as String? ?? 'monthly',
        nextDue: DateTime.parse(json['next_due'] as String),
        isActive: json['is_active'] as bool? ?? true,
        splitMode: json['split_mode'] as String? ?? 'payer_only',
        splitInputs:
            _recurringSplitInputs((json['split_inputs'] as List?) ?? const []),
        anchorDay: (json['anchor_day'] as num?)?.toInt(),
      ),
      idempotencyKey: idempotencyKey,
    );
    await _db.transaction(() async {
      _db.noteSyncedId(tempId, created.id, also: _syncedIds);
      // As in [_syncCreateExpense].
      if (await _db.getOutboxOpById(opId) == null) return;
      await _editRecurringCache(
          groupId,
          (items) => [
                for (final r in items)
                  if (r.id != tempId && r.id != created.id) r,
                created,
              ]);
      await _db.rewriteOutboxPayloadIds(oldId: tempId, newId: created.id);
      await _db.rewriteOutboxEntityIds(oldId: tempId, newId: created.id);
      await _db.deleteOutboxOp(opId);
    });
  }

  Future<void> _syncUpdateRecurring(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final groupId = payload['groupId'] as String?;
    final id = payload['id'] as String?;
    final patch = payload['patch'];
    if (groupId == null || id == null || patch is! Map) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    final json = patch.cast<String, dynamic>();
    final api.RecurringExpense updated;
    try {
      updated = await _remote.updateRecurringExpense(
        id,
        api.UpdateRecurringExpenseRequest(
          payerId: json['payer_id'] as String?,
          amount: (json['amount'] as num?)?.toInt(),
          description: json['description'] as String?,
          category: json['category'] as String?,
          currency: json['currency'] as String?,
          frequency: json['frequency'] as String?,
          nextDue: json['next_due'] == null
              ? null
              : DateTime.parse(json['next_due'] as String),
          isActive: json['is_active'] as bool?,
          splitMode: json['split_mode'] as String?,
          splitInputs: json['split_inputs'] is List
              ? _recurringSplitInputs(json['split_inputs'] as List)
              : null,
        ),
        idempotencyKey: idempotencyKey,
      );
    } catch (e) {
      if (!_isNotFound(e)) rethrow;
      // A housemate deleted the rule meanwhile: nothing left to edit.
      await _db.transaction(() async {
        await _editRecurringCache(
            groupId,
            (items) => [
                  for (final r in items)
                    if (r.id != id) r
                ]);
        await _db.deleteOutboxOp(opId);
      });
      return;
    }
    await _db.transaction(() async {
      // Another tab sent it too and has gone on: a later edit may be answered
      // by now, and this one would put the rule back to before it.
      if (await _db.getOutboxOpById(opId) == null) return;
      await _editRecurringCache(
          groupId,
          (items) => [
                for (final r in items) r.id == id ? updated : r,
              ]);
      await _db.deleteOutboxOp(opId);
    });
  }

  Future<void> _syncDeleteRecurring(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final groupId = payload['groupId'] as String?;
    final id = payload['id'] as String?;
    if (groupId == null || id == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    await _ignoringNotFound(() =>
        _remote.deleteRecurringExpense(id, idempotencyKey: idempotencyKey));
    await _db.transaction(() async {
      await _editRecurringCache(
          groupId,
          (items) => [
                for (final r in items)
                  if (r.id != id) r
              ]);
      await _db.deleteOutboxOp(opId);
    });
  }

  /// Runs a queued delete, treating "already gone" as done: a replay after a
  /// lost response, or someone else deleting it first, both end where the
  /// user wanted.
  Future<void> _ignoringNotFound(Future<void> Function() call) async {
    try {
      await call();
    } catch (e) {
      if (!_isNotFound(e)) rethrow;
    }
  }

  static bool _isNotFound(Object e) => _statusCode(e) == 404;

  static int? _statusCode(Object e) {
    final cause = e is ApiException ? e.cause : e;
    return cause is DioException ? cause.response?.statusCode : null;
  }

  static Map<String, dynamic>? _decode(String payloadJson) {
    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } on FormatException {
      // Not in the expected format: nothing to read.
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Conflict resolution (mirrors ListRepository)
  // ---------------------------------------------------------------------------

  /// "Use theirs": overwrite the local row with the server's version.
  Future<void> resolveConflictAcceptServer(Conflict conflict) async {
    try {
      final server = (jsonDecode(conflict.serverPayloadJson) as Map)
          .cast<String, dynamic>();
      var theirs = api.Expense.fromJson(server);
      final before = _decode(conflict.localPayloadJson)?['before'];
      if (theirs.splits == null && before is Map) {
        // A server that sends no splits with a conflict: what they were
        // before my edit, moved to the new amount. Without any the row could
        // not say what I owe until the next read.
        theirs = _withSplits(
            theirs,
            splitsAfterEdit(
                api.Expense.fromJson(before.cast<String, dynamic>()), theirs));
      }
      await _db.transaction(() async {
        // Deleted here since: that is the person's last word on it.
        if (await _expenseRow(theirs.id) == null) return;
        await _db.upsertExpensesRows(
            [_toExpensesRow(await _withQueuedEdits(theirs))]);
      });
      _summaryDirty.add(theirs.groupId);
    } catch (_) {
      // If the server payload can't be parsed, still clear the conflict.
    }
    await _db.resolveConflict(conflict.id);
    // The balance counts their version, which may not have been read since.
    unawaited(_refreshDirtySummaries());
  }

  /// "Keep mine": re-apply the local edit on top of the server's version by
  /// re-enqueueing the op with the server's current updated_at as the base, so
  /// it no longer conflicts.
  Future<void> resolveConflictKeepLocal(Conflict conflict) async {
    try {
      if (conflict.entityType == 'updateExpense') {
        final local = (jsonDecode(conflict.localPayloadJson) as Map)
            .cast<String, dynamic>();
        final server = (jsonDecode(conflict.serverPayloadJson) as Map)
            .cast<String, dynamic>();
        local['expectedUpdatedAt'] = server['updated_at'];
        await _db.enqueueOutbox(
          id: _uuid.v4(),
          type: 'updateExpense',
          payload: local,
          // A key of its own: the server answered the conflicting edit's key
          // with the 409 and replays that answer to it.
          idempotencyKey: 'keepMine:${conflict.id}',
          entityType: 'expense',
          entityId: local['expenseId'] as String?,
        );
      }
    } catch (_) {
      // Best-effort; the conflict is cleared regardless so it doesn't linger.
    }
    await _db.resolveConflict(conflict.id);
    _afterLocalWrite();
  }

  Future<void> _syncDeleteExpense(
      String opId, Map<String, dynamic> payload, String? idempotencyKey) async {
    final expenseId = payload['expenseId'] as String?;
    if (expenseId == null) {
      await _db.deleteOutboxOp(opId);
      return;
    }
    await _ignoringNotFound(
        () => _remote.deleteExpense(expenseId, idempotencyKey: idempotencyKey));
    final groupId = payload['groupId'];
    if (groupId is String) _summaryDirty.add(groupId);
    await _db.transaction(() async {
      // Back on screen if a refusal had put it there before a Retry.
      await (_db.delete(_db.expensesTable)
            ..where((t) => t.id.equals(expenseId)))
          .go();
      await _db.freeListItemsCharged(expenseId);
      await _db.deleteOutboxOp(opId);
    });
  }

  // ---------------------------------------------------------------------------
  // Mapping
  // ---------------------------------------------------------------------------

  ExpensesTableCompanion _toExpensesRow(api.Expense e) {
    return ExpensesTableCompanion(
      id: Value(e.id),
      groupId: Value(e.groupId),
      payerId: Value(e.payerId),
      amount: Value(e.amount),
      baseAmount: Value(e.baseAmount),
      fxRate: Value(e.fxRate),
      description: Value(e.description),
      category: Value(e.category),
      currency: Value(e.currency),
      notes: Value(e.notes),
      date: Value(e.date),
      createdAt: Value(e.createdAt),
      updatedAt: Value(e.updatedAt),
      splitsJson: Value(e.splits == null
          ? null
          : jsonEncode([for (final s in e.splits!) s.toJson()])),
      createdBy: Value(e.createdBy),
    );
  }

  /// Whether writing [row] would leave [stored] as it is. The database keeps
  /// times to the second, in no zone.
  static bool _sameRow(ExpensesTableData? stored, ExpensesTableCompanion row) {
    if (stored == null) return false;
    DateTime kept(DateTime at) => DateTime.fromMillisecondsSinceEpoch(
        at.millisecondsSinceEpoch ~/ 1000 * 1000);
    final updatedAt = row.updatedAt.value;
    return stored ==
        stored.copyWithCompanion(row.copyWith(
          date: Value(kept(row.date.value)),
          createdAt: Value(kept(row.createdAt.value)),
          updatedAt: Value(updatedAt == null ? null : kept(updatedAt)),
        ));
  }

  api.Expense _toExpense(ExpensesTableData row) {
    return api.Expense(
      id: row.id,
      groupId: row.groupId,
      payerId: row.payerId,
      amount: row.amount,
      baseAmount: row.baseAmount,
      fxRate: row.fxRate,
      description: row.description,
      category: row.category,
      currency: row.currency,
      notes: row.notes,
      date: row.date,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      splits: _splitsFrom(row.splitsJson),
      createdBy: row.createdBy,
    );
  }

  /// The shares a row holds, one list per text: Money reads every expense of
  /// the household several times as it opens and again after each change.
  static List<api.Split>? _splitsFrom(String? json) {
    if (json == null) return null;
    final known = _splitsRead[json];
    if (known != null || _splitsRead.containsKey(json)) return known;
    if (_splitsRead.length >= 4000) _splitsRead.clear();
    return _splitsRead[json] = json.startsWith('[') ? _KeptSplits(json) : null;
  }

  static final Map<String, List<api.Split>?> _splitsRead = {};
}

/// An expense's shares as its row keeps them, read when somebody asks: every
/// start reads two years of expenses and shows a dozen.
class _KeptSplits extends ListBase<api.Split> {
  _KeptSplits(this._json);

  final String _json;

  late final List<api.Split> _splits = [
    for (final s in jsonDecode(_json) as List)
      api.Split.fromJson(s as Map<String, dynamic>),
  ];

  @override
  int get length => _splits.length;

  @override
  api.Split operator [](int index) => _splits[index];

  @override
  set length(int _) => throw UnsupportedError('these are kept');

  @override
  void operator []=(int index, api.Split value) =>
      throw UnsupportedError('these are kept');
}
