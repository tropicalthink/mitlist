import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../utils/uuid_validation.dart';
import '../services/api_client.dart';
import '../services/response_cache_interceptor.dart';
import '../services/scan/resolution/string_sim.dart' show normaliseText;
import '../services/sse_service.dart';
import '../storage/app_database.dart';

/// Syncs the grocery graph with the backend and handles SSE invalidation.
///
/// Pull strategy: the client stores a per-group `version` cursor in Drift's
/// `grocery_versions` table. On each sync it calls
/// `GET /groups/{id}/grocery/graph?since_version=N` and upserts the delta.
class GroceryRepository {
  final AppDatabase _db;
  final Dio _dio;
  final Logger _log = Logger();

  SseService? _sseService;
  StreamSubscription<SseEvent>? _sseSub;
  String? _sseGroupId;

  /// The pull running per household, and the version owed by calls that came
  /// in while it ran (null: unknown, pull again whatever the cursor says).
  final Map<String, Future<void>> _pulls = {};
  final Map<String, int?> _owed = {};

  GroceryRepository({required AppDatabase db, required Dio dio})
      : _db = db,
        _dio = dio;

  static Future<GroceryRepository> create(AppDatabase db, [Ref? ref]) async {
    final dio = resolveDio(ref);
    return GroceryRepository(db: db, dio: dio);
  }

  // ---------------------------------------------------------------------------
  // SSE attachment
  // ---------------------------------------------------------------------------

  void attachSse(SseService sseService, String groupId) {
    if (_sseService == sseService && _sseGroupId == groupId) return;
    _sseSub?.cancel();
    _sseService = sseService;
    _sseGroupId = groupId;
    sseService.connect(groupId);
    _sseSub = sseService.events.listen(_handleSseEvent);
  }

  void detachSse() {
    _sseSub?.cancel();
    _sseSub = null;
    _sseService = null;
    _sseGroupId = null;
  }

  Future<void> _handleSseEvent(SseEvent event) async {
    final groupId = _sseGroupId;
    if (groupId == null || event.groupId != groupId) return;
    if (event.isResync) {
      await pullDelta(groupId);
      return;
    }
    if (event.type != 'grocery:graph_updated') return;
    // Every drained purchase announces a version; one a pull already fetched
    // needs no request.
    final version = (event.payload['version'] as num?)?.toInt();
    if (version != null && version <= await _db.getGroceryVersion(groupId)) {
      return;
    }
    await pullDelta(groupId, upTo: version);
  }

  // ---------------------------------------------------------------------------
  // Delta sync
  // ---------------------------------------------------------------------------

  /// Pull and apply all graph rows newer than the stored cursor.
  ///
  /// One pull runs per household: a call while one runs joins it, and the
  /// pull goes round once more afterwards unless the cursor already reached
  /// [upTo], the version the caller knows exists.
  Future<void> pullDelta(String groupId, {int? upTo}) {
    final running = _pulls[groupId];
    if (running != null) {
      final owed = _owed[groupId];
      _owed[groupId] = !_owed.containsKey(groupId)
          ? upTo
          : (owed == null || upTo == null ? null : max(owed, upTo));
      return running;
    }
    return _pulls[groupId] = _pullWhileOwed(groupId);
  }

  Future<void> _pullWhileOwed(String groupId) async {
    try {
      while (true) {
        await _pullPages(groupId);
        final cursor = await _db.getGroceryVersion(groupId);
        if (!_owed.containsKey(groupId)) return;
        final owed = _owed.remove(groupId);
        if (owed != null && owed <= cursor) return;
      }
    } catch (e) {
      _log.w('Grocery graph pull error: $e');
    } finally {
      _owed.remove(groupId);
      _pulls.remove(groupId)?.ignore();
    }
  }

  Future<void> _pullPages(String groupId) async {
    try {
      const maxPages = 20;
      for (var page = 0; page < maxPages; page++) {
        final sinceVersion = await _db.getGroceryVersion(groupId);
        final r = await _dio.get(
          '/groups/$groupId/grocery/graph',
          queryParameters: {'since_version': sinceVersion},
          options: _uncached(),
        );
        final data = r.data as Map<String, dynamic>;
        await _applyDelta(groupId, data);
        if (data['has_more'] != true) return;
      }
      _log.w('Grocery graph pull stopped after max page limit');
    } on DioException catch (e) {
      _log.w('Grocery graph pull failed: ${e.response?.statusCode}');
    } catch (e) {
      _log.w('Grocery graph pull error: $e');
    }
  }

  @visibleForTesting
  Future<void> applyDeltaForTesting(
    String groupId,
    Map<String, dynamic> delta,
  ) =>
      _applyDelta(groupId, delta);

  Future<void> _applyDelta(String groupId, Map<String, dynamic> delta) async {
    final maxVersion = (delta['max_version'] as num?)?.toInt() ?? 0;
    if (maxVersion == 0) return;

    final now = DateTime.now();
    // The household's rows already include the global ones.
    final localItems = await _db.getCanonicalItemsByGroup(groupId);
    final reverse = {for (final it in localItems) apiCanonicalId(it.id): it.id};
    String mapId(String id) => reverse[id] ?? id;

    // Canonical items.
    final rawItems = delta['canonical_items'] as List? ?? [];
    if (rawItems.isNotEmpty) {
      final items = rawItems.cast<Map<String, dynamic>>().where((j) {
        return !reverse.containsKey(j['id'] as String);
      }).map((j) {
        final createdAt = _parseDate(j['created_at']) ?? now;
        final updatedAt = _parseDate(j['updated_at']) ?? now;
        return CanonicalItemsTableCompanion.insert(
          id: j['id'] as String,
          groupId: j['group_id'] as String,
          nameDe: Value(j['name_de'] as String? ?? ''),
          nameEn: Value(j['name_en'] as String? ?? ''),
          category: Value(j['category'] as String? ?? ''),
          defaultUnit: Value(j['default_unit'] as String? ?? ''),
          isGlobal: Value(j['is_global'] as bool? ?? false),
          version: Value(j['version'] as int? ?? 0),
          createdAt: createdAt,
          updatedAt: updatedAt,
          deletedAt: Value(_parseDate(j['deleted_at'])),
        );
      }).toList();
      await _db.upsertCanonicalItems(items);
    }

    // Item aliases.
    final rawAliases = delta['item_aliases'] as List? ?? [];
    if (rawAliases.isNotEmpty) {
      final aliases = rawAliases.cast<Map<String, dynamic>>().map((j) {
        final createdAt = _parseDate(j['created_at']) ?? now;
        final updatedAt = _parseDate(j['updated_at']) ?? now;
        return ItemAliasesTableCompanion.insert(
          id: j['id'] as String,
          groupId: j['group_id'] as String,
          canonicalItemId: mapId(j['canonical_item_id'] as String),
          aliasText: normaliseText(j['alias_text'] as String),
          lang: Value(j['lang'] as String? ?? 'de'),
          source: Value(j['source'] as String? ?? 'seed'),
          weight: Value(j['weight'] as int? ?? 1),
          version: Value(j['version'] as int? ?? 0),
          createdAt: createdAt,
          updatedAt: updatedAt,
          deletedAt: Value(_parseDate(j['deleted_at'])),
        );
      }).toList();
      await _db.upsertItemAliases(aliases);
    }

    // Corrections.
    final rawCorrections = delta['corrections'] as List? ?? [];
    if (rawCorrections.isNotEmpty) {
      final corrections = rawCorrections.cast<Map<String, dynamic>>().map((j) {
        final createdAt = _parseDate(j['created_at']) ?? now;
        return CorrectionsTableCompanion.insert(
          id: j['id'] as String,
          groupId: j['group_id'] as String,
          kind: j['kind'] as String? ?? 'alias',
          userId: Value(j['user_id'] as String?),
          scope: Value(j['scope'] as String? ?? 'household'),
          rawText: Value(normaliseText(j['raw_text'] as String? ?? '')),
          resolvedCanonicalItemId: Value(
            j['resolved_canonical_item_id'] == null
                ? null
                : mapId(j['resolved_canonical_item_id'] as String),
          ),
          correctedValueJson: Value(switch (j['corrected_value']) {
            final Map<String, dynamic> value => jsonEncode({
                ...value,
                if (value['from'] case final String from) 'from': mapId(from),
              }),
            _ => null,
          }),
          source: Value(j['source'] as String? ?? 'client'),
          version: Value(j['version'] as int? ?? 0),
          createdAt: createdAt,
          appliedAt: Value(_parseDate(j['applied_at'])),
        );
      }).toList();
      await _db.upsertCorrections(corrections);
    }

    // What a housemate corrected holds here at once: one alias per word, and
    // the lines that say it follow.
    final words = {
      for (final j in [...rawCorrections, ...rawAliases])
        if (j is Map &&
            j['group_id'] == groupId &&
            const {'alias', 'reject', null}.contains(j['kind']))
          normaliseText((j['raw_text'] ?? j['alias_text']) as String? ?? ''),
    }..remove('');
    for (final j in rawCorrections.cast<Map<String, dynamic>>()) {
      final value = j['corrected_value'];
      final taught = j['resolved_canonical_item_id'];
      if (j['kind'] != 'alias' ||
          taught is! String ||
          value is! Map ||
          value['withdrawn'] != true) {
        continue;
      }
      await _db.relinkLines(
        groupId: groupId,
        word: normaliseText(j['raw_text'] as String? ?? ''),
        only: mapId(taught),
        to: value['from'] is String ? mapId(value['from'] as String) : null,
      );
    }
    for (final word in words) {
      await _db.projectWord(groupId: groupId, word: word);
      final lesson = await _db.newestWordLesson(groupId: groupId, word: word);
      final item = lesson?.resolvedCanonicalItemId;
      if (item == null) continue;
      final means = lesson!.kind == 'alias';
      await _db.relinkLines(
        groupId: groupId,
        word: word,
        to: means ? item : null,
        only: means ? null : item,
      );
    }

    // Store aisles.
    final rawAisles = delta['store_aisles'] as List? ?? [];
    if (rawAisles.isNotEmpty) {
      final aisles = rawAisles.cast<Map<String, dynamic>>().map((j) {
        final createdAt = _parseDate(j['created_at']) ?? now;
        final updatedAt = _parseDate(j['updated_at']) ?? now;
        return StoreAislesTableCompanion.insert(
          id: j['id'] as String,
          groupId: j['group_id'] as String,
          canonicalItemId: mapId(j['canonical_item_id'] as String),
          // Shipped layouts come back as a slug in store_key.
          storeId: Value(j['store_id'] as String? ?? j['store_key'] as String?),
          aisle: Value(j['aisle'] as String? ?? ''),
          sortOrder: Value(j['sort_order'] as int? ?? 99),
          confidence: Value((j['confidence'] as num?)?.toDouble() ?? 1.0),
          version: Value(j['version'] as int? ?? 0),
          createdAt: createdAt,
          updatedAt: updatedAt,
          deletedAt: Value(_parseDate(j['deleted_at'])),
        );
      }).toList();
      await _db.upsertHouseholdStoreAisles(aisles);
    }

    final rawPurchases = delta['purchase_history'] as List? ?? [];
    if (rawPurchases.isNotEmpty) {
      final purchases = rawPurchases.cast<Map<String, dynamic>>().map((j) {
        final rawCanonicalId = j['canonical_item_id'] as String?;
        return PurchaseHistoryTableCompanion.insert(
          id: j['id'] as String,
          groupId: groupId,
          canonicalItemId: Value(
            rawCanonicalId == null ? null : mapId(rawCanonicalId),
          ),
          // The server does not know which line a purchase was ticked on. This
          // device does for its own, and needs it: it is how a line ticked
          // again counts once.
          listItemId: Value.absentIfNull(j['list_item_id'] as String?),
          quantity: Value((j['quantity'] as num?)?.toDouble() ?? 1),
          unit: Value(j['unit'] as String? ?? ''),
          version: Value((j['version'] as num?)?.toInt() ?? 0),
          purchasedAt: _parseDate(j['purchased_at']) ?? now,
        );
      });
      await _db.upsertPurchaseHistory(purchases);
    }

    final rawCooccurrences = delta['item_cooccurrence'] as List? ?? [];
    if (rawCooccurrences.isNotEmpty) {
      final cooccurrences =
          rawCooccurrences.cast<Map<String, dynamic>>().map((j) {
        return ItemCooccurrenceTableCompanion.insert(
          groupId: groupId,
          itemAId: mapId(j['item_a_id'] as String),
          itemBId: mapId(j['item_b_id'] as String),
          count: Value((j['count'] as num?)?.toInt() ?? 0),
          lastSeenAt: _parseDate(j['last_seen_at']) ?? now,
          version: Value((j['version'] as num?)?.toInt() ?? 0),
        );
      });
      await _db.upsertCooccurrence(cooccurrences);
    }

    await _db.setGroceryVersion(groupId, maxVersion);
    _log.d('Grocery graph applied delta maxVersion=$maxVersion');
  }

  // ---------------------------------------------------------------------------
  // Lessons
  // ---------------------------------------------------------------------------

  /// Whether the server takes a lesson's own id and takes one back; unknown
  /// until it was asked. An older one refuses the fields.
  bool? _takesLessonIds;

  /// Sends what [LearningService] queued. A lesson the server refuses is
  /// dropped: it holds on this device, and there is nothing a person could do
  /// about it. Anything else throws, so the outbox tries again.
  Future<void> sendLesson(
    Map<String, dynamic> lesson, {
    required String idempotencyKey,
  }) async {
    final groupId = lesson['group_id'] as String;
    try {
      switch (lesson['action']) {
        case 'aisles':
          await _dio.patch(
            '/groups/$groupId/grocery/aisles',
            data: {'aisles': lesson['aisles']},
          );
        case 'teach':
          await _teach(groupId, lesson, idempotencyKey);
        case 'withdraw':
          await _withdraw(groupId, lesson, idempotencyKey);
      }
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == null || !const {400, 403, 404, 405, 422}.contains(status)) {
        rethrow;
      }
      _log.w('Grocery lesson refused: $status');
    }
  }

  Future<void> _teach(
    String groupId,
    Map<String, dynamic> lesson,
    String key,
  ) async {
    final stub = lesson['canonical_item'] as Map?;
    // An older server keeps an item's row only with an alias, and answers a
    // row that names one it does not hold with an error.
    final body = {
      'raw_text': lesson['word'],
      'kind': lesson['kind'],
      'scope': 'household',
      if (stub != null) ...{
        'canonical_item_id': stub['id'],
        'canonical_item': stub,
      },
      'lang': 'und',
    };
    if (_takesLessonIds != false) {
      try {
        await _postCorrection(groupId, key, {
          ...body,
          'id': lesson['id'],
          if (lesson['from'] != null) 'from': lesson['from'],
          if (lesson['purchases'] != null) 'purchases': lesson['purchases'],
        });
        _takesLessonIds = true;
        return;
      } on DioException catch (e) {
        if (e.response?.statusCode != 400 || _takesLessonIds == true) rethrow;
        _takesLessonIds = false;
      }
    }
    if (lesson['kind'] != 'alias') body.remove('canonical_item');
    if (lesson['kind'] == 'reject') body.remove('canonical_item_id');
    await _postCorrection(groupId, '$key:plain', body);
  }

  /// An older server cannot take a lesson back, so it is told what the word
  /// meant before, or that it does not mean that.
  Future<void> _withdraw(
    String groupId,
    Map<String, dynamic> lesson,
    String key,
  ) async {
    if (_takesLessonIds != false) {
      try {
        await _dio.delete(
          '/groups/$groupId/grocery/corrections/${lesson['id']}',
          options: Options(headers: {'Idempotency-Key': key}),
        );
        return;
      } on DioException catch (e) {
        if (!const {404, 405}.contains(e.response?.statusCode)) rethrow;
      }
    }
    if (lesson['kind'] != 'alias') return;
    final from = lesson['from_item'] as Map?;
    await _postCorrection(groupId, '$key:plain', {
      'raw_text': lesson['word'],
      'kind': from == null ? 'reject' : 'alias',
      'scope': 'household',
      'canonical_item_id': from?['id'] ?? lesson['canonical_item_id'],
      if (from != null) 'canonical_item': from,
      'lang': 'und',
    });
  }

  Future<void> _postCorrection(
    String groupId,
    String key,
    Map<String, dynamic> body,
  ) =>
      _dio.post(
        '/groups/$groupId/grocery/corrections',
        // A correction adds weight to an alias each time it lands, so a
        // resent one must count once.
        options: Options(headers: {'Idempotency-Key': key}),
        data: body,
      );

  /// Resolves the canonical grocery categories needed by the list facade in
  /// one local query. Unknown ids and uncategorised household items are left
  /// out so callers can render their neutral fallback without inventing data.
  Future<Map<String, String>> getCanonicalCategories(
    Iterable<String> canonicalItemIds,
  ) async {
    final ids = canonicalItemIds.toSet();
    if (ids.isEmpty) return const {};
    final rows = await _db.getCanonicalItemsByIds(ids);
    return {
      for (final row in rows)
        if (row.category.trim().isNotEmpty) row.id: row.category.trim(),
    };
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// A delta is applied once, so a stored copy would never be read back.
  static Options _uncached() =>
      Options(extra: {ResponseCacheInterceptor.noCacheExtra: true});

  static DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    try {
      return DateTime.parse(raw as String);
    } catch (_) {
      return null;
    }
  }
}

/// Value object carrying a single drag-to-reorder aisle feedback event.
class AisleFeedbackEntry {
  final String id;
  final String canonicalItemId;
  final String? storeId;
  final String aisle;
  final int sortOrder;

  const AisleFeedbackEntry({
    required this.id,
    required this.canonicalItemId,
    this.storeId,
    required this.aisle,
    required this.sortOrder,
  });
}
