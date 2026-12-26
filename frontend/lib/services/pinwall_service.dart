import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';

import '../models/pinwall_media_models.dart';
import '../models/pinwall_models.dart';
import 'api_client.dart';
import 'auth_service.dart' show refusedUnknownField;
import 'group_id_validator.dart';
import 'outbox_request.dart';
import 'response_cache_interceptor.dart';

class PinwallService {
  final Dio _dio;
  final Logger _logger = Logger();

  PinwallService._(this._dio);

  static Future<PinwallService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return PinwallService._(dio);
  }

  Future<List<PinwallPost>> listPosts(
    String groupId, {
    int limit = 50,
    int offset = 0,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get(
        '/pinwall/posts',
        queryParameters: {
          'group_id': groupId,
          'limit': limit,
          'offset': offset
        },
        // The pinwall keeps its own Drift cache with queued writes laid on
        // top. A stale offline copy of this response would overwrite it with
        // an older board (notes synced since missing, deletions undone), so
        // offline this fails and callers keep showing the cache instead.
        options: Options(extra: {ResponseCacheInterceptor.liveOnlyExtra: true}),
      );
      final data = r.data;
      if (data is! List) return [];
      return data
          .map((e) => PinwallPost.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List pinwall posts failed: ${e.response?.data}');
      rethrow;
    }
  }

  Future<PinwallPost> createPost(
    String groupId, {
    required String content,
    DateTime? remindAt,
    String? linkedEntityType,
    String? linkedEntityId,
    String? color,
    String? idempotencyKey,
  }) async {
    ensureValidGroupId(groupId);
    final body = {
      'group_id': groupId,
      'content': content,
      if (remindAt != null) 'remind_at': remindAt.toUtc().toIso8601String(),
    };
    final linked = {
      if (linkedEntityType != null) 'linked_entity_type': linkedEntityType,
      if (linkedEntityId != null) 'linked_entity_id': linkedEntityId,
    };
    Future<Response<dynamic>> post(Map<String, dynamic> data, String? key) =>
        _dio.post('/pinwall/posts', data: data, options: outboxOptions(key));
    String? keyed(String suffix) =>
        idempotencyKey == null ? null : '$idempotencyKey:$suffix';
    // A server up to v1.1.2 takes no colour with a new note and refuses the
    // note over it: sent again without, under a key of its own (see below).
    // The colour is offered first every time, also to a server that refused
    // one: a note sent a second time then takes the way it took the first
    // time, whatever was learned or updated in between, and is one note.
    Future<Response<dynamic>> withLink() async {
      if (color == null) return post({...body, ...linked}, idempotencyKey);
      try {
        return await post({...body, ...linked, 'color': color}, idempotencyKey);
      } on DioException catch (e) {
        if (!refusedUnknownField(e)) rethrow;
        return post({...body, ...linked}, keyed('plain'));
      }
    }

    try {
      Response<dynamic> r;
      try {
        r = await withLink();
      } on DioException catch (e) {
        // A v1.0.5 server knows no linked entity and refuses the whole note
        // over it; the note itself still goes up there, without the link.
        // That server keeps its refusal under the key and refuses the key
        // for another body, so the unlinked note gets a key of its own.
        if (linked.isEmpty || !refusedUnknownField(e)) rethrow;
        r = await post(body, keyed('unlinked'));
      }
      return PinwallPost.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Create pinwall post failed: ${e.response?.data}');
      rethrow;
    }
  }

  Future<void> deletePost(String groupId, String postId,
      {String? idempotencyKey}) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.delete(
        '/pinwall/posts/$postId',
        queryParameters: {'group_id': groupId},
        options: outboxOptions(idempotencyKey),
      );
    } on DioException catch (e) {
      _logger.e('Delete pinwall post failed: ${e.response?.data}');
      rethrow;
    }
  }

  /// Edits a note's content, presentation and reminder. Absent fields are
  /// left unchanged on the server; an empty-string color/size clears the
  /// choice back to the default, and a [reminder] with no time clears the
  /// reminder. Only a server that reports `pinwall_reminder_edit` takes
  /// [reminder]; an older one refuses the whole edit. Returns the updated
  /// post.
  Future<PinwallPost> updatePost(
    String groupId,
    String postId, {
    String? content,
    String? color,
    String? size,
    PinwallReminderEdit? reminder,
    String? idempotencyKey,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.put(
        '/pinwall/posts/$postId',
        data: {
          'group_id': groupId,
          if (content != null) 'content': content,
          if (color != null) 'color': color,
          if (size != null) 'size': size,
          if (reminder != null)
            'remind_at': reminder.at?.toUtc().toIso8601String(),
        },
        options: outboxOptions(idempotencyKey),
      );
      return PinwallPost.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Update pinwall post failed: ${e.response?.data}');
      rethrow;
    }
  }

  /// Persists a note's placement on the shared cork board. Coordinates are in
  /// the board's fixed logical space. Returns the updated post.
  Future<PinwallPost> updatePostPosition(
    String groupId,
    String postId, {
    required double x,
    required double y,
    String? idempotencyKey,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.put(
        '/pinwall/posts/$postId/position',
        data: {'group_id': groupId, 'x': x, 'y': y},
        options: outboxOptions(idempotencyKey),
      );
      return PinwallPost.fromJson((r.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Update pinwall post position failed: ${e.response?.data}');
      rethrow;
    }
  }

  Future<void> attachPostAttachment({
    required String groupId,
    required String postId,
    required String attachmentId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.post(
        '/pinwall/posts/$postId/attachments',
        data: {
          'group_id': groupId,
          'attachment_id': attachmentId,
        },
      );
    } on DioException catch (e) {
      _logger.e('Attach pinwall media failed: ${e.response?.data}');
      rethrow;
    }
  }

  Future<List<PinwallMediaItem>> listPostAttachments({
    required String groupId,
    required String postId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      final r = await _dio.get(
        '/pinwall/posts/$postId/attachments',
        queryParameters: {'group_id': groupId},
      );
      final data = r.data;
      if (data is! List) return const [];
      return data
          .map((e) =>
              PinwallMediaItem.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List pinwall media failed: ${e.response?.data}');
      rethrow;
    }
  }

  Future<void> detachPostAttachment({
    required String groupId,
    required String postId,
    required String attachmentId,
  }) async {
    ensureValidGroupId(groupId);
    try {
      await _dio.delete(
        '/pinwall/posts/$postId/attachments/$attachmentId',
        queryParameters: {'group_id': groupId},
      );
    } on DioException catch (e) {
      _logger.e('Detach pinwall media failed: ${e.response?.data}');
      rethrow;
    }
  }
}
