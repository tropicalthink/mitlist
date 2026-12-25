import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import '../models/list_models.dart';
import '../models/list_item_photo_models.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';
import 'group_id_validator.dart';
import 'outbox_request.dart';
import 'response_cache_interceptor.dart';
import '../utils/app_memory.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// Header naming this app run on the list writes it has already applied on
/// the device ([ListService.sendListOps]).
const String listSyncClientHeader = 'X-Mitlist-Client-Id';

/// This app run's [listSyncClientHeader]. The list events those writes publish
/// carry it back as `client_id`, so the app skips them instead of refetching
/// what it already shows. New on every run: it only has to tell this run's
/// echoes apart, and it identifies nothing beyond them.
String get listSyncClientId =>
    AppMemory.of(#listSyncClientId, () => const Uuid().v4());

/// One list of [ListService.syncLists].
typedef SyncedList = ({ItemList list, List<ListItem>? items, bool later});

/// What the server answered one [ListOp]: [value] when it went through (the
/// item it returns, else null), otherwise [error], the exception the op's own
/// request would have thrown.
typedef ListOpOutcome = ({Object? value, Object? error});

/// One queued list item write as [ListService.sendListOps] sends it: the
/// request it would be on its own, so the server runs (and, by its
/// idempotency key, replays) exactly that request.
class ListOp {
  ListOp._(
      this.method, this.path, this.body, this.idempotencyKey, this._sendAlone,
      {bool returnsItem = false, bool returnsBody = false})
      : _returnsItem = returnsItem,
        _returnsBody = returnsBody;

  ListOp.createItem(String listId, CreateListItemRequest req,
      {String? idempotencyKey})
      : this._('POST', '/lists/$listId/items', req.toJson(), idempotencyKey,
            (s) => s.createItem(listId, req, idempotencyKey: idempotencyKey),
            returnsItem: true);

  ListOp.updateItem(String listId, String itemId, UpdateListItemRequest req,
      {String? idempotencyKey})
      : this._(
            'PATCH',
            '/lists/$listId/items/$itemId',
            req.toJson(),
            idempotencyKey,
            (s) => s.updateItem(listId, itemId, req,
                idempotencyKey: idempotencyKey),
            returnsItem: true);

  ListOp.deleteItem(String listId, String itemId, {String? idempotencyKey})
      : this._('DELETE', '/lists/$listId/items/$itemId', null, idempotencyKey,
            (s) async {
          await s.deleteItem(listId, itemId, idempotencyKey: idempotencyKey);
          return null;
        });

  ListOp.addItemAmount(String listId, AddListItemAmountRequest req,
      {String? idempotencyKey})
      : this._('POST', '/lists/$listId/items/add', req.toJson(), idempotencyKey,
            (s) => s.addItemAmount(listId, req, idempotencyKey: idempotencyKey),
            returnsItem: true);

  /// Its value is the server's answer: `deleted_ids` names every item it
  /// removed (a server before that answers only `deleted`).
  ListOp.clearItems(String listId,
      {required bool onlyChecked, String? idempotencyKey})
      : this._(
            'POST',
            '/lists/$listId/items/clear',
            {'only_checked': onlyChecked},
            idempotencyKey,
            (s) => s.clearItems(listId,
                onlyChecked: onlyChecked, idempotencyKey: idempotencyKey),
            returnsBody: true);

  ListOp.reorderItems(String listId, ReorderItemsRequest req,
      {String? idempotencyKey})
      : this._('POST', '/lists/$listId/reorder', req.toJson(), idempotencyKey,
            (s) async {
          await s.reorderItems(listId, req, idempotencyKey: idempotencyKey);
          return null;
        });

  final String method;
  final String path;
  final Map<String, dynamic>? body;
  final String? idempotencyKey;
  final Future<Object?> Function(ListService service) _sendAlone;
  final bool _returnsItem;
  final bool _returnsBody;

  /// Sends this op as its own request; resolves to the item it returns, or
  /// null.
  Future<Object?> sendAlone(ListService service) => _sendAlone(service);

  Map<String, dynamic> toJson() => {
        'method': method,
        'path': path,
        if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
        if (body != null) 'body': body,
      };

  ListOpOutcome _outcome(Map<String, dynamic> result) {
    final status = result['status'] as int? ?? 0;
    final body = result['body'];
    if (status >= 200 && status < 300) {
      return (
        value: body is! Map
            ? null
            : _returnsItem
                ? ListItem.fromJson(body.cast<String, dynamic>())
                : _returnsBody
                    ? body.cast<String, dynamic>()
                    : null,
        error: null,
      );
    }
    final request = RequestOptions(method: method, path: path, data: this.body);
    final retryAfter = result['retry_after'] as String?;
    return (
      value: null,
      error: apiException(DioException.badResponse(
        statusCode: status,
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: status,
          data: body,
          headers: Headers.fromMap({
            if (retryAfter != null) 'retry-after': [retryAfter],
          }),
        ),
      )),
    );
  }
}

class ListService {
  final Dio _dio;
  final Logger _logger = Logger();
  ListService._(this._dio);
  static Future<ListService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return ListService._(dio);
  }

  /// Sends [ops] in one request (`POST /lists/ops`) as this app run
  /// ([listSyncClientId]). The server runs them in order and answers each as
  /// its own request would have; it stops after an op to retry later, so the
  /// outcomes can end before the ops do (the rest did not run). Throws
  /// [ApiException] when the request itself failed; a server that predates
  /// the route answers 404 or 405.
  Future<List<ListOpOutcome>> sendListOps(List<ListOp> ops) async {
    try {
      final r = await _dio.post(
        '/lists/ops',
        data: {
          'ops': [for (final op in ops) op.toJson()],
        },
        options: Options(headers: {listSyncClientHeader: listSyncClientId}),
      );
      final results = r.data is Map ? (r.data as Map)['results'] : null;
      if (results is! List) {
        throw DioException.badResponse(
            statusCode: r.statusCode ?? 0,
            requestOptions: r.requestOptions,
            response: r);
      }
      return [
        for (var i = 0; i < results.length && i < ops.length; i++)
          ops[i]._outcome((results[i] as Map).cast<String, dynamic>()),
      ];
    } on DioException catch (e) {
      _logger.e('Send list ops failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ItemList> createList(CreateListRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/lists',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return ItemList.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Create list failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Every list of [groupId] that is not archived, each with its items unless
  /// the device holds them as they are: [held] are the sums of its lists' tags
  /// ([AppDatabase.listTagSums]). [SyncedList.later] marks one whose items
  /// were too many for this answer. Null from a server without the route.
  Future<List<SyncedList>?> syncLists(
      String groupId, Iterable<int> held) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get(
        '/lists/sync',
        queryParameters: {
          'group_id': groupId,
          if (held.isNotEmpty)
            'held': held.map((sum) => sum.toRadixString(36)).join(','),
        },
        // What it answers is written to the database, and each question is
        // another address.
        options: Options(extra: {ResponseCacheInterceptor.noCacheExtra: true}),
      );
      return [
        for (final list in (r.data as Map)['lists'] as List)
          (
            list: ItemList.fromJson((list as Map).cast<String, dynamic>()),
            items: list['items'] == null
                ? null
                : _parseItemsResponse(list['items']),
            later: list['later'] == true,
          ),
      ];
    } on DioException catch (e) {
      // "sync" read as a list's id, by a server that predates it.
      if (const {400, 404, 405}.contains(e.response?.statusCode)) return null;
      _logger.e('Sync lists failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<ItemList>> listLists(String groupId,
      {int limit = 50, int offset = 0}) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get('/lists', queryParameters: {
        'group_id': groupId,
        'limit': limit,
        'offset': offset
      });
      final data = r.data;
      if (data is! List) return [];
      return data.map((j) => ItemList.fromJson(j)).toList();
    } on DioException catch (e) {
      _logger.e('List lists failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ShoppingLocation> createShoppingLocation(
    CreateShoppingLocationRequest req, {
    String? idempotencyKey,
  }) async {
    try {
      final r = await _dio.post('/shopping-locations',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return ShoppingLocation.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Create shopping location failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<ShoppingLocation>> listShoppingLocations(String groupId) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get(
        '/shopping-locations',
        queryParameters: {'group_id': groupId},
      );
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((e) =>
              ShoppingLocation.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List shopping locations failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Product> createProduct(CreateProductRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/products',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return Product.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Create product failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<Product>> listProducts(String groupId, {String? search}) async {
    ensureValidGroupId(groupId);
    try {
      final params = <String, dynamic>{'group_id': groupId};
      if (search != null && search.isNotEmpty) {
        params['search'] = search;
      }
      final r = await _dio.get('/products', queryParameters: params);
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((e) => Product.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List products failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> recordGroceryPurchases(
      String groupId, List<Map<String, dynamic>> events,
      {String? idempotencyKey}) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.post(
        '/groups/$groupId/grocery/purchases',
        data: {'events': events},
        options: outboxOptions(idempotencyKey),
      );
    } on DioException catch (e) {
      _logger.e('Record grocery purchases failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ItemList> getList(String id) async {
    try {
      final r = await _dio.get('/lists/$id');
      return ItemList.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Get list failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteList(String id, {String? idempotencyKey}) async {
    try {
      await _dio.delete('/lists/$id', options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete list failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> archiveList(String id, {String? idempotencyKey}) async {
    try {
      await _dio.post('/lists/$id/archive',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Archive list failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ItemList> updateList(String id, UpdateListRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.patch('/lists/$id',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return ItemList.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Update list failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Schedules (or clears, with null) the list's one-time household reminder.
  /// Returns the updated list.
  Future<ItemList> setListReminder(String id, DateTime? remindAt,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.put(
        '/lists/$id/reminder',
        data: {'remind_at': remindAt?.toUtc().toIso8601String()},
        options: outboxOptions(idempotencyKey),
      );
      return ItemList.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Set list reminder failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ListItem> createItem(String listId, CreateListItemRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/lists/$listId/items',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return ListItem.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Create item failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<ListItem>> listItems(String listId,
      {int limit = 50, int offset = 0}) async {
    try {
      final r = await _dio.get('/lists/$listId/items',
          queryParameters: {'limit': limit, 'offset': offset});
      return _parseItemsResponse(r.data);
    } on DioException catch (e) {
      _logger.e('List items failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<ListItem> updateItem(
      String listId, String itemId, UpdateListItemRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.patch('/lists/$listId/items/$itemId',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return ListItem.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Update item failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> deleteItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    try {
      await _dio.delete('/lists/$listId/items/$itemId',
          options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Delete item failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Puts a deleted item back (the list screen's undo): same id, position,
  /// checked state and photos. Idempotent. A server that predates the route
  /// answers 404 or 405; see [ListRepository.restoreItemsOfflineFirst].
  Future<ListItem> restoreItem(String listId, String itemId,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/lists/$listId/items/$itemId/restore',
          options: outboxOptions(idempotencyKey));
      return ListItem.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Restore item failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> reorderItems(String listId, ReorderItemsRequest req,
      {String? idempotencyKey}) async {
    try {
      await _dio.post('/lists/$listId/reorder',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
    } on DioException catch (e) {
      _logger.e('Reorder items failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Map<String, dynamic>> getCostSummary(String listId) async {
    try {
      final r = await _dio.get('/lists/$listId/cost-summary');
      return Map<String, dynamic>.from(r.data as Map);
    } on DioException catch (e) {
      _logger.e('Get cost summary failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Map<String, dynamic>> generateExpense(
    String listId, {
    String? description,
  }) async {
    try {
      final r = await _dio.post(
        '/lists/$listId/generate-expense',
        data: {if (description != null) 'description': description},
      );
      // 200 instead of 201: the server already recorded these items (another
      // phone pressed it first) and answers that expense.
      return Map<String, dynamic>.from(r.data as Map)
        ..['already_recorded'] = r.statusCode == 200;
    } on DioException catch (e) {
      _logger.e('Generate expense failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<Map<String, dynamic>> getShoppingTrip(
    List<String> listIds, {
    String? groupId,
  }) async {
    try {
      final params = <String, dynamic>{
        'list_id': listIds,
      };
      if (groupId != null) params['group_id'] = groupId;
      final r = await _dio.get('/shopping/trip', queryParameters: params);
      return Map<String, dynamic>.from(r.data as Map);
    } on DioException catch (e) {
      _logger.e('Get shopping trip failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Tells the household this person is shopping [listIds] in [groupId]
  /// (`PUT /shopping/now`): "Sam is shopping now" on those lists. Said
  /// again while the trip is open; the server forgets it 15 minutes after
  /// the last word. Throws on failure; callers treat it as best effort.
  Future<void> shopNow(String groupId, List<String> listIds) async {
    await _dio.put('/shopping/now', data: {
      'group_id': groupId,
      'list_ids': listIds,
    });
  }

  /// The trip is over (`DELETE /shopping/now`).
  Future<void> doneShopping(String groupId) async {
    await _dio.delete('/shopping/now', queryParameters: {'group_id': groupId});
  }

  Future<Map<String, dynamic>> clearItems(
    String listId, {
    bool onlyChecked = false,
    String? idempotencyKey,
  }) async {
    try {
      final r = await _dio.post(
        '/lists/$listId/items/clear',
        data: {'only_checked': onlyChecked},
        options: outboxOptions(idempotencyKey),
      );
      return Map<String, dynamic>.from(r.data as Map);
    } on DioException catch (e) {
      _logger.e('Clear list items failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Releases the server-side item-added digest for this list so housemates
  /// get their one summary notification right after the adding session ends.
  /// Fire-and-forget: failure only means the server's idle-window fallback
  /// delivers the digest a little later, so errors are logged and swallowed.
  Future<void> flushListNotifications(String listId) async {
    try {
      await _dio.post('/lists/$listId/notifications/flush');
    } on DioException catch (e) {
      _logger.w('Flush list notifications failed: ${e.response?.data}');
    }
  }

  /// Tells the server the reader opened the list, which follows it in a big
  /// household, and answers their "Notify me" for it (plans/067). Null when
  /// it cannot say: offline, or an older server without the route.
  Future<ListFollow?> listOpened(String listId) async {
    try {
      final r = await _dio.post('/lists/$listId/notifications/opened');
      return ListFollow.fromJson(Map<String, dynamic>.from(r.data as Map));
    } on DioException catch (e) {
      _logger.w('List opened failed: ${e.response?.statusCode}');
      return null;
    }
  }

  /// Sets the reader's "Notify me" for the list.
  Future<ListFollow> setListNotify(String listId, bool notify) async {
    try {
      final r = await _dio
          .put('/lists/$listId/notifications/follow', data: {'notify': notify});
      return ListFollow.fromJson(Map<String, dynamic>.from(r.data as Map));
    } on DioException catch (e) {
      throw apiException(e);
    }
  }

  Future<ListItem> addItemAmount(String listId, AddListItemAmountRequest req,
      {String? idempotencyKey}) async {
    try {
      final r = await _dio.post('/lists/$listId/items/add',
          data: req.toJson(), options: outboxOptions(idempotencyKey));
      return ListItem.fromJson(r.data);
    } on DioException catch (e) {
      _logger.e('Add item amount failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Batch photo hydration: photos for every item in [listId] in one request,
  /// keyed by item id. Items without photos are absent from the map.
  Future<Map<String, List<ListItemPhoto>>> listAllItemPhotos({
    required String groupId,
    required String listId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get(
        '/lists/$listId/item-photos',
        queryParameters: {'group_id': groupId},
      );
      final data = r.data;
      if (data is! Map) return {};
      return data.map((itemId, photos) => MapEntry(
            itemId as String,
            photos is List
                ? photos
                    .map((e) => ListItemPhoto.fromJson(
                        (e as Map).cast<String, dynamic>()))
                    .toList()
                : <ListItemPhoto>[],
          ));
    } on DioException catch (e) {
      _logger.e('List all item photos failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<List<ListItemPhoto>> listItemPhotos({
    required String groupId,
    required String itemId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get(
        '/lists/items/$itemId/photos',
        queryParameters: {'group_id': groupId},
      );
      final data = r.data;
      if (data is! List) return [];
      return data
          .map(
              (e) => ListItemPhoto.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List item photos failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> attachItemPhoto({
    required String groupId,
    required String itemId,
    required String attachmentId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.post(
        '/lists/items/$itemId/photos',
        data: {'group_id': groupId, 'attachment_id': attachmentId},
      );
    } on DioException catch (e) {
      _logger.e('Attach item photo failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> detachItemPhoto({
    required String groupId,
    required String itemId,
    required String attachmentId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.delete(
        '/lists/items/$itemId/photos/$attachmentId',
        queryParameters: {'group_id': groupId},
      );
    } on DioException catch (e) {
      _logger.e('Detach item photo failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  static List<ListItem> _parseItemsResponse(dynamic data) {
    if (data is List) {
      return data.map((dynamic e) {
        final m = Map<String, dynamic>.from(e as Map);
        return ListItem.fromJson(m);
      }).toList();
    }
    if (data is Map<String, dynamic>) {
      final raw = data['items'] ?? data['data'];
      if (raw is List) {
        return raw.map((dynamic e) {
          final m = Map<String, dynamic>.from(e as Map);
          return ListItem.fromJson(m);
        }).toList();
      }
    }
    return [];
  }
}
