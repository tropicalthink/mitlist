import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import '../models/finance_models.dart';
import '../models/expense_receipt_models.dart';
import '../models/group_models.dart' show FormerHousehold;
import 'api_client.dart';
import 'api_error_mapper.dart';
import 'group_id_validator.dart';
import 'outbox_request.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Marks an answer a read handed back because the server said it had not
/// changed since that answer (304): a caller that already applied it may skip
/// applying it again.
final _unchangedAnswers = Expando<bool>('unchanged');

bool isUnchangedAnswer(Object answer) => _unchangedAnswers[answer] ?? false;

class FinanceService {
  final Dio _dio;
  final Logger _logger = Logger();
  FinanceService._(this._dio);

  /// The last tagged answer of each read, by path and query: a server that
  /// sends an ETag is asked again with it and may answer 304 (plans/064).
  final Map<String, ({String etag, Object answer})> _tagged = {};

  /// GETs [path], asking with the tag of the last answer when the server
  /// gave one. On 304 it returns that answer, marked unchanged; otherwise it
  /// decodes the new one and keeps it with its tag.
  Future<T> _getTagged<T extends Object>(String path,
      Map<String, dynamic> query, T Function(Object? data) decode) async {
    final key = '$path?${Uri(queryParameters: {
          for (final e in query.entries) e.key: '${e.value}'
        }).query}';
    final known = _tagged[key];
    final r = await _dio.get(path,
        queryParameters: query,
        options: Options(
          headers: {if (known != null) 'If-None-Match': known.etag},
          validateStatus: (s) => s != null && s >= 200 && s < 300 || s == 304,
        ));
    if (r.statusCode == 304 && known != null && known.answer is T) {
      final answer = known.answer as T;
      _unchangedAnswers[answer] = true;
      return answer;
    }
    final answer = decode(r.data);
    final etag = r.headers.value('etag');
    if (etag != null && etag.isNotEmpty) {
      _tagged[key] = (etag: etag, answer: answer);
    } else {
      _tagged.remove(key);
    }
    return answer;
  }

  static Future<FinanceService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return FinanceService._(dio);
  }

  /// Releases the server-side digest of this user's added expenses so
  /// housemates get their one summary notification right after the entry
  /// session ends. Fire-and-forget: failure only means the server's fallback
  /// window delivers the digest a little later, so errors are logged and
  /// swallowed.
  Future<void> flushExpenseNotifications(String groupId) async {
    try {
      await _dio.post('/notifications/flush', data: {
        'group_id': groupId,
        'type': 'expense_created',
      });
    } on DioException catch (e) {
      _logger.w('Flush expense notifications failed: ${e.response?.data}');
    }
  }

  Future<Expense> createExpense(CreateExpenseRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/expenses',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return Expense.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Create expense failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<Expense>> listExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    ensureValidGroupId(groupId);
    try {
      return await _getTagged<List<Expense>>(
          '/expenses',
          {'group_id': groupId, 'limit': limit, 'offset': offset},
          (data) => data is List
              ? data.map((j) => Expense.fromJson(j)).toList()
              : <Expense>[]);
    } on DioException catch (e) {
      _logger.e('List expenses failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The households the reader has left where their money still is
  /// (D-82), with the people they have money with there. An older server
  /// has no such list: none.
  Future<List<FormerHousehold>> listFormerHouseholds() async {
    try {
      final response = await _dio.get('/finance/former-households');
      final data = response.data;
      if (data is! List) return const [];
      return [
        for (final json in data)
          if (json is Map)
            FormerHousehold.fromJson(json.cast<String, dynamic>()),
      ];
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 404 || status == 405) return const [];
      _logger.e('List former households failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<FinanceSummary> getFinanceSummary(String groupId) async {
    ensureValidGroupId(groupId);
    try {
      return await _getTagged<FinanceSummary>(
          '/finance/summary', {'group_id': groupId}, (data) {
        if (data is! Map) throw ApiException('Unexpected response format');
        return FinanceSummary.fromJson(data.cast<String, dynamic>());
      });
    } on DioException catch (e) {
      _logger.e('Get finance summary failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<Expense>> exportExpensesJson(String groupId) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio
          .get('/finance/export/json', queryParameters: {'group_id': groupId});
      final data = r.data;
      if (data is! List) return [];
      return data.map((j) => Expense.fromJson(j)).toList();
    } on DioException catch (e) {
      _logger.e('Export expenses JSON failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<String> exportExpensesCsv(String groupId) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio
          .get('/finance/export/csv', queryParameters: {'group_id': groupId});
      return r.data?.toString() ?? '';
    } on DioException catch (e) {
      _logger.e('Export expenses CSV failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Expense> updateExpense(String id, UpdateExpenseRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.patch('/expenses/$id',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return Expense.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Update expense failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteExpense(String id, {String? idempotencyKey}) async {
    try {
      await _dio.delete('/expenses/$id',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete expense failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<ExpenseReceipt>> listExpenseReceipts({
    required String groupId,
    required String expenseId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get(
        '/expenses/$expenseId/receipts',
        queryParameters: {'group_id': groupId},
      );
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((e) =>
              ExpenseReceipt.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List expense receipts failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> attachExpenseReceipt({
    required String groupId,
    required String expenseId,
    required String attachmentId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.post(
        '/expenses/$expenseId/receipts',
        data: {
          'group_id': groupId,
          'attachment_id': attachmentId,
        },
      );
    } on DioException catch (e) {
      _logger.e('Attach expense receipt failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> detachExpenseReceipt({
    required String groupId,
    required String expenseId,
    required String attachmentId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.delete(
        '/expenses/$expenseId/receipts/$attachmentId',
        queryParameters: {'group_id': groupId},
      );
    } on DioException catch (e) {
      _logger.e('Detach expense receipt failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<Split>> listExpenseSplits(String expenseId) async {
    try {
      final r = await _dio.get('/expenses/$expenseId/splits');
      final data = r.data;
      if (data is! List) throw ApiException('Unexpected response format');
      return data
          .cast<dynamic>()
          .map((e) => Split.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List splits failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Every settlement of the household, newest first. Read a page at a time
  /// to the end: a pending one older than the newest page must still reach
  /// the person who confirms it.
  Future<List<Settlement>> listSettlements(String groupId) async {
    ensureValidGroupId(groupId);
    const pageSize = 200;
    final all = <Settlement>[];
    final seen = <String>{};
    for (var offset = 0;; offset += pageSize) {
      final page = await _listSettlementsPage(groupId, pageSize, offset);
      all.addAll(page.where((s) => seen.add(s.id)));
      if (page.length < pageSize) return all;
    }
  }

  Future<List<Settlement>> _listSettlementsPage(
      String groupId, int limit, int offset) async {
    try {
      final r = await _dio.get('/finance/settlements', queryParameters: {
        'group_id': groupId,
        'limit': limit,
        'offset': offset,
      });
      final data = r.data;
      if (data is! List) throw ApiException('Unexpected response format');
      return data
          .whereType<Map>()
          .map((e) => Settlement.fromJson(e.cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List settlements failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Settlement> confirmSettlement(String settlementId,
          {String? idempotencyKey}) =>
      _respondToSettlement(settlementId, 'confirm', idempotencyKey);

  Future<Settlement> declineSettlement(String settlementId,
          {String? idempotencyKey}) =>
      _respondToSettlement(settlementId, 'decline', idempotencyKey);

  Future<Settlement> _respondToSettlement(
      String settlementId, String action, String? idempotencyKey) async {
    try {
      final r = await _dio.post('/finance/settlements/$settlementId/$action',
          options: outboxOptions(idempotencyKey));
      final data = r.data;
      if (data is! Map) throw ApiException('Unexpected response format');
      return Settlement.fromJson(data.cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Settlement $action failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Cancels (deletes) a settlement — the creator's own pending one,
  /// or any settlement when called by a group admin.
  Future<void> cancelSettlement(String settlementId,
      {String? idempotencyKey}) async {
    try {
      await _dio.delete('/finance/settlements/$settlementId',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Cancel settlement failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Settlement> createGroupSettlement(
      String groupId, CreateSettlementRequest req,
      {String? idempotencyKey}) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.post(
        '/finance/settlements',
        data: CreateSettlementRequest(
          groupId: groupId,
          fromUserId: req.fromUserId,
          toUserId: req.toUserId,
          amount: req.amount,
        ).toJson(),
        options: outboxOptions(idempotencyKey),
      );
      final data = r.data;
      if (data is! Map) throw ApiException('Unexpected response format');
      return Settlement.fromJson(data.cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create group settlement failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  // Recurring expenses
  Future<RecurringExpense> createRecurringExpense(
      CreateRecurringExpenseRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/recurring-expenses',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      final data = r.data;
      if (data is! Map) throw ApiException('Unexpected response format');
      return RecurringExpense.fromJson(data.cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create recurring expense failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<RecurringExpense>> listRecurringExpenses(String groupId,
      {int limit = 50, int offset = 0}) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get('/recurring-expenses', queryParameters: {
        'group_id': groupId,
        'limit': limit,
        'offset': offset
      });
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((j) =>
              RecurringExpense.fromJson((j as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List recurring expenses failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<RecurringExpense> updateRecurringExpense(
      String id, UpdateRecurringExpenseRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.patch('/recurring-expenses/$id',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      final data = r.data;
      if (data is! Map) throw ApiException('Unexpected response format');
      return RecurringExpense.fromJson(data.cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Update recurring expense failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteRecurringExpense(String id,
      {String? idempotencyKey}) async {
    try {
      await _dio.delete('/recurring-expenses/$id',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete recurring expense failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Fetches a live advisory exchange rate from → to.
  ///
  /// Returns the rate when the server has one, or null when the feature is
  /// disabled, the provider is unreachable, or any error occurs. The caller
  /// must treat null as "no rate available — let the user enter it manually."
  /// This method never throws; errors are swallowed and null is returned.
  /// [date] is the expense's calendar day, so a backdated expense gets that
  /// day's rate; servers that predate it ignore the parameter.
  Future<double?> fetchAdvisoryFxRate(String from, String to,
      {DateTime? date}) async {
    try {
      final r = await _dio.get(
        '/fx/rate',
        queryParameters: {
          'from': from,
          'to': to,
          if (date != null)
            'date': '${date.year.toString().padLeft(4, '0')}-'
                '${date.month.toString().padLeft(2, '0')}-'
                '${date.day.toString().padLeft(2, '0')}',
        },
      );
      final data = r.data;
      if (data is! Map) return null;
      if (data['available'] != true) return null;
      final rate = data['rate'];
      if (rate is num && rate > 0) return rate.toDouble();
      return null;
    } catch (_) {
      // Any network / parse / auth error → degrade to manual entry.
      return null;
    }
  }
}
