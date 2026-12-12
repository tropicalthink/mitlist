import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/section_models.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';

/// A household's sections (`/groups/{id}/sections`, plans/064).
class SectionService {
  SectionService(this._dio);

  final Dio _dio;

  static Future<SectionService> connect([Ref? ref]) async =>
      SectionService(resolveDio(ref));

  Future<List<HouseholdSection>> list(String groupId) => _call(() async {
        final r = await _dio.get('/groups/$groupId/sections');
        final raw = (r.data is Map ? r.data['sections'] : null) as List?;
        return [
          for (final s in raw ?? const [])
            if (s is Map) HouseholdSection.fromJson(s.cast<String, dynamic>())
        ];
      });

  Future<void> create(String groupId, String name) => _call(
      () => _dio.post('/groups/$groupId/sections', data: {'name': name}));

  Future<void> rename(String groupId, String sectionId, String name) =>
      _call(() => _dio.patch('/groups/$groupId/sections/$sectionId',
          data: {'name': name}));

  Future<void> delete(String groupId, String sectionId) =>
      _call(() => _dio.delete('/groups/$groupId/sections/$sectionId'));

  Future<void> join(String groupId, String sectionId) => _call(
      () => _dio.post('/groups/$groupId/sections/$sectionId/members/me'));

  Future<void> leave(String groupId, String sectionId) => _call(
      () => _dio.delete('/groups/$groupId/sections/$sectionId/members/me'));

  /// Puts a list in a section, or the whole household's for null.
  Future<void> placeList(String listId, String? sectionId) => _call(
      () => _dio.put('/lists/$listId/section', data: {'section_id': sectionId}));

  Future<T> _call<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on DioException catch (e) {
      throw apiException(e);
    }
  }
}
