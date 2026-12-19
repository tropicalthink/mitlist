import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import '../models/group_models.dart';
import '../models/member_claim_models.dart';
import 'api_client.dart';
import 'api_error_mapper.dart';
import 'auth_service.dart' show refusedUnknownField;
import 'device_time_zone.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Service for managing groups/households.
class GroupService {
  final Dio _dio;
  final Logger _logger = Logger();

  GroupService._(this._dio);

  /// Creates an instance of GroupService.
  static Future<GroupService> create([Ref? ref]) async {
    final dio = resolveDio(ref);
    return GroupService._(dio);
  }

  /// Creates a new group.
  ///
  /// A household starts in the creator's time zone: the device's, unless the
  /// request names one.
  Future<Group> createGroup(CreateGroupRequest request) async {
    try {
      final timeZone = request.timeZone ?? await deviceTimeZone();
      final body = {
        ...request.toJson(),
        if (timeZone != null) 'time_zone': timeZone,
      };
      Response<dynamic> response;
      try {
        response = await _dio.post('/groups', data: body);
      } on DioException catch (e) {
        // A server without household time zones (v1.0.5) refuses the field;
        // there the household simply has none.
        if (timeZone == null || !refusedUnknownField(e)) rethrow;
        response = await _dio.post('/groups', data: body..remove('time_zone'));
      }
      return Group.fromJson(response.data);
    } on DioException catch (e) {
      _logger.e('Create group failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Lists all groups for the current user.
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async {
    try {
      final response = await _dio.get(
        '/groups',
        queryParameters: {
          'limit': limit,
          'offset': offset,
        },
      );
      final data = response.data;
      if (data is! List) return [];
      return data.map((json) => Group.fromJson(json)).toList();
    } on DioException catch (e) {
      _logger.e('List groups failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Gets a specific group by ID.
  Future<Group> getGroup(String groupId) async {
    try {
      final response = await _dio.get('/groups/$groupId');
      return Group.fromJson(response.data);
    } on DioException catch (e) {
      _logger.e('Get group failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Updates a group.
  Future<Group> updateGroup(String groupId, UpdateGroupRequest request) async {
    try {
      final response = await _dio.patch(
        '/groups/$groupId',
        data: request.toJson(),
      );
      return Group.fromJson(response.data);
    } on DioException catch (e) {
      _logger.e('Update group failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Deletes a group.
  Future<void> deleteGroup(String groupId) async {
    try {
      await _dio.delete('/groups/$groupId');
    } on DioException catch (e) {
      _logger.e('Delete group failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Describes the household behind an invite code without joining it, so
  /// the accept page can show what the user is saying yes to.
  Future<InvitePreview> previewInvite(String code) async {
    try {
      final response = await _dio.get(
        '/groups/invites/${Uri.encodeComponent(code.trim().toUpperCase())}',
      );
      return InvitePreview.fromJson(response.data);
    } on DioException catch (e) {
      _logger.e('Preview invite failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The signed-out version of [previewInvite], for the welcome screen an
  /// invite link opens before the person has an account: household name,
  /// size, the inviter's first name and whether the code still works. Public
  /// and rate-limited on the server; unknown codes are a 404.
  Future<PublicInvitePreview> previewInvitePublic(String code) async {
    try {
      final response = await _dio.get(
        '/invites/${Uri.encodeComponent(code.trim().toUpperCase())}/preview',
      );
      return PublicInvitePreview.fromJson(
          (response.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Public invite preview failed: ${e.response?.statusCode}');
      throw apiException(e);
    }
  }

  /// Joins a group with an invite code.
  Future<Group> joinGroup(JoinGroupRequest request) async {
    try {
      final response = await _dio.post(
        '/groups/join',
        data: request.toJson(),
      );
      return Group.fromJson(response.data);
    } on DioException catch (e) {
      _logger.e('Join group failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<GroupInvite> inviteMember(
      String groupId, InviteMemberRequest request) async {
    try {
      final response =
          await _dio.post('/groups/$groupId/members', data: request.toJson());
      return GroupInvite.fromJson(
          (response.data as Map).cast<String, dynamic>());
    } on DioException catch (e) {
      _logger.e('Invite member failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The roster including former members (those carry `leftAt`), so that
  /// history involving someone who left still resolves to a name. Callers
  /// that offer people for new work filter on [GroupMemberProfile.isActive].
  Future<List<GroupMemberProfile>> listMembers(String groupId) async {
    try {
      final response = await _dio.get(
        '/groups/$groupId/members',
        queryParameters: {'include_former': 'true'},
      );
      final data = response.data;
      if (data is! List) return [];
      return data
          .map((json) => GroupMemberProfile.fromJson(
              (json as Map).cast<String, dynamic>()))
          .toList();
    } on DioException catch (e) {
      _logger.e('List members failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Sets a temporary member's last day in the household, or clears it
  /// (null) so they stay. Answers the day the server saved. Only a server
  /// that reports `member_stay` has the route (serverFeaturesProvider).
  Future<DateTime?> setMemberStay(
    String groupId,
    String userId,
    DateTime? leavesOn,
  ) async {
    final path = '/groups/$groupId/members/$userId/stay';
    try {
      final response = leavesOn == null
          ? await _dio.delete(path)
          : await _dio.put(path, data: {
              'leaves_on': leavesOn.toIso8601String().substring(0, 10),
            });
      final data = response.data;
      return data is Map
          ? GroupMemberProfile.parseDay(data['leaves_on'])
          : null;
    } on DioException catch (e) {
      _logger.e('Set member stay failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  Future<void> removeMember(String groupId, String userId) async {
    try {
      await _dio.delete('/groups/$groupId/members/$userId');
    } on DioException catch (e) {
      _logger.e('Remove member failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Puts a member removed in the last 24 hours back, with their first
  /// move-in day (D-82). Only a server with `household_seniority`.
  Future<void> restoreMember(String groupId, String userId) async {
    try {
      await _dio.post('/groups/$groupId/members/$userId/restore');
    } on DioException catch (e) {
      _logger.e('Restore member failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Says [userId], who moved in before the reader, moved out (D-82): their
  /// last day is set a week ahead unless they say they still live here.
  /// Answers the day the server set.
  Future<DateTime?> askMovedOut(String groupId, String userId) async {
    try {
      final response =
          await _dio.post('/groups/$groupId/members/$userId/moved-out');
      final data = response.data;
      return data is Map
          ? GroupMemberProfile.parseDay(data['leaves_on'])
          : null;
    } on DioException catch (e) {
      _logger.e('Ask moved out failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// Takes a "Moved out" back: the person asked about saying they still live
  /// here, or the one who asked withdrawing it.
  Future<void> cancelMovedOut(String groupId, String userId) async {
    try {
      await _dio.delete('/groups/$groupId/members/$userId/moved-out');
    } on DioException catch (e) {
      _logger.e('Cancel moved out failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The household's open "That was me" claims and the guests the reader may
  /// say were them (D-83). Only a server with `member_merge`.
  Future<MemberClaims> memberClaims(String groupId) async {
    try {
      final response = await _dio.get('/groups/$groupId/claims');
      final data = response.data;
      return data is Map<String, dynamic>
          ? MemberClaims.fromJson(data)
          : const MemberClaims();
    } on DioException catch (e) {
      _logger.e('Member claims failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// What saying [guestId] was someone would move, and the guest's balance.
  Future<MemberClaimPreview> memberClaimPreview(
      String groupId, String guestId) async {
    try {
      final response =
          await _dio.get('/groups/$groupId/members/$guestId/claim');
      return MemberClaimPreview.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      _logger.e('Member claim preview failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// "That was me": the reader says [guestId] was them.
  Future<MemberClaim> claimMember(String groupId, String guestId) async {
    try {
      final response =
          await _dio.post('/groups/$groupId/members/$guestId/claim');
      return MemberClaim.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      _logger.e('Claim member failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// A housemate says yes: the guest becomes the claimer.
  Future<void> confirmMemberClaim(String groupId, String guestId) async {
    try {
      await _dio.post('/groups/$groupId/members/$guestId/claim/confirm');
    } on DioException catch (e) {
      _logger.e('Confirm member claim failed: ${e.response?.data}');
      throw apiException(e);
    }
  }

  /// The claimer takes it back, or anyone else says no.
  Future<void> refuseMemberClaim(String groupId, String guestId) async {
    try {
      await _dio.delete('/groups/$groupId/members/$guestId/claim');
    } on DioException catch (e) {
      _logger.e('Refuse member claim failed: ${e.response?.data}');
      throw apiException(e);
    }
  }
}
