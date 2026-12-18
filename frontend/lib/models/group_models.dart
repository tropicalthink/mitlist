/// Group model representing a household or group.
class Group {
  final String id;
  final String name;
  final String? description;
  final bool? isPersonal;
  final int? memberCount;
  final String currency;
  final List<String> choreZones;

  /// The IANA zone the household's days are counted in (chore due dates,
  /// recurring expense days, the weekly summary). Null from a server that
  /// does not know household zones.
  final String? timeZone;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Only on `POST /groups/join`'s answer: the household's newest list that
  /// is not archived, where the joiner lands (D-79). Never cached.
  final String? openListId;

  const Group({
    required this.id,
    required this.name,
    this.description,
    this.isPersonal,
    this.memberCount,
    this.currency = 'USD',
    this.choreZones = const [],
    this.timeZone,
    required this.createdAt,
    required this.updatedAt,
    this.openListId,
  });

  factory Group.fromJson(Map<String, dynamic> json) {
    return Group(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      isPersonal: json['is_personal'] as bool?,
      memberCount: json['member_count'] as int?,
      currency: json['currency'] as String? ?? 'USD',
      choreZones: (json['chore_zones'] as List<dynamic>?)
              ?.map((z) => z as String)
              .toList() ??
          const [],
      timeZone: json['time_zone'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      openListId: switch (json['open_list_id']) {
        final String s when s.isNotEmpty => s,
        _ => null,
      },
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      if (isPersonal != null) 'is_personal': isPersonal,
      if (memberCount != null) 'member_count': memberCount,
      'currency': currency,
      'chore_zones': choreZones,
      if (timeZone != null) 'time_zone': timeZone,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}

/// Create group request payload.
class CreateGroupRequest {
  final String name;
  final String? description;
  final String currency;

  /// The household's IANA zone; [GroupService.createGroup] fills in the
  /// device's when this is null.
  final String? timeZone;

  const CreateGroupRequest({
    required this.name,
    this.description,
    this.currency = 'USD',
    this.timeZone,
  });

  factory CreateGroupRequest.fromJson(Map<String, dynamic> json) {
    return CreateGroupRequest(
      name: json['name'] as String,
      description: json['description'] as String?,
      currency: json['currency'] as String? ?? 'USD',
      timeZone: json['time_zone'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'description': description,
      'currency': currency,
      if (timeZone != null) 'time_zone': timeZone,
    };
  }
}

/// Update group request payload.
class UpdateGroupRequest {
  final String? name;
  final String? description;
  final String? currency;
  final List<String>? choreZones;
  final String? timeZone;

  const UpdateGroupRequest({
    this.name,
    this.description,
    this.currency,
    this.choreZones,
    this.timeZone,
  });

  factory UpdateGroupRequest.fromJson(Map<String, dynamic> json) {
    return UpdateGroupRequest(
      name: json['name'] as String?,
      description: json['description'] as String?,
      currency: json['currency'] as String?,
      choreZones: (json['chore_zones'] as List<dynamic>?)
          ?.map((z) => z as String)
          .toList(),
      timeZone: json['time_zone'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'description': description,
      'currency': currency,
      if (choreZones != null) 'chore_zones': choreZones,
      if (timeZone != null) 'time_zone': timeZone,
    };
  }
}

/// Join group request payload.
class JoinGroupRequest {
  final String code;

  const JoinGroupRequest({
    required this.code,
  });

  factory JoinGroupRequest.fromJson(Map<String, dynamic> json) {
    return JoinGroupRequest(
      code: json['code'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'code': code,
    };
  }
}

/// What an invite code opens, fetched before the recipient accepts.
class InvitePreview {
  final String code;
  final String groupId;
  final String groupName;
  final int memberCount;
  final DateTime expiresAt;
  final InviteStatus status;

  const InvitePreview({
    required this.code,
    required this.groupId,
    required this.groupName,
    required this.memberCount,
    required this.expiresAt,
    required this.status,
  });

  factory InvitePreview.fromJson(Map<String, dynamic> json) => InvitePreview(
        code: json['code'] as String,
        groupId: json['group_id'] as String,
        groupName: json['group_name'] as String,
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
        expiresAt: DateTime.parse(json['expires_at'] as String),
        status: InviteStatus.fromWire(json['status'] as String?),
      );
}

/// What an invite link shows someone who has no account yet
/// (`GET /invites/{code}/preview`, plans/048 stage 7): "Sam invited you to
/// Flat 3B". The code is the credential, so the server sends no ids, emails
/// or the code itself. [inviterName] is a first name, null when the inviter
/// is unknown or has left; [status] is [InviteStatus.valid] or
/// [InviteStatus.expired].
class PublicInvitePreview {
  final String householdName;
  final String? inviterName;
  final int memberCount;
  final InviteStatus status;

  const PublicInvitePreview({
    required this.householdName,
    this.inviterName,
    required this.memberCount,
    required this.status,
  });

  factory PublicInvitePreview.fromJson(Map<String, dynamic> json) {
    final inviter = (json['inviter_name'] as String?)?.trim();
    return PublicInvitePreview(
      householdName: json['household_name'] as String? ?? '',
      inviterName: inviter == null || inviter.isEmpty ? null : inviter,
      memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
      status: InviteStatus.fromWire(json['status'] as String?),
    );
  }
}

/// Whether an invite can still be accepted. Mirrors the backend's
/// `InviteStatus*` constants.
enum InviteStatus {
  valid,
  expired,
  alreadyMember;

  static InviteStatus fromWire(String? raw) => switch (raw) {
        'expired' => InviteStatus.expired,
        'already_member' => InviteStatus.alreadyMember,
        _ => InviteStatus.valid,
      };
}

/// Invite member request payload.
class InviteMemberRequest {
  final String role;

  const InviteMemberRequest({
    required this.role,
  });

  factory InviteMemberRequest.fromJson(Map<String, dynamic> json) {
    return InviteMemberRequest(
      role: json['role'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'role': role,
    };
  }
}

class GroupInvite {
  final String id;
  final String groupId;
  final String code;
  final DateTime expiresAt;
  final String? usedBy;
  final DateTime? usedAt;

  /// Four characters to say across a room (letters and the digits 2-9, no
  /// lookalikes), valid 48 hours and taken wherever [code] is; null from a
  /// server without `spoken_invites`.
  final String? spokenCode;

  /// When [spokenCode] stops working; [code] itself lasts until [expiresAt].
  final DateTime? spokenExpiresAt;

  const GroupInvite({
    required this.id,
    required this.groupId,
    required this.code,
    required this.expiresAt,
    required this.usedBy,
    required this.usedAt,
    this.spokenCode,
    this.spokenExpiresAt,
  });

  factory GroupInvite.fromJson(Map<String, dynamic> json) => GroupInvite(
        id: json['id'] as String,
        groupId: json['group_id'] as String,
        code: json['code'] as String,
        expiresAt: DateTime.parse(json['expires_at'] as String),
        usedBy: json['used_by'] as String?,
        usedAt: json['used_at'] != null
            ? DateTime.parse(json['used_at'] as String)
            : null,
        spokenCode: switch (json['spoken_code']) {
          final String s when s.trim().isNotEmpty => s.trim().toUpperCase(),
          _ => null,
        },
        spokenExpiresAt: switch (json['spoken_expires_at']) {
          final String s => DateTime.tryParse(s),
          _ => null,
        },
      );
}

class GroupMemberProfile {
  final String userId;
  final String displayName;
  final String role;

  /// True when this member bought the supporter pack. Rendered as a badge the
  /// rest of the household can see.
  final bool supporter;

  /// Set once the person was removed or left. The server keeps former members
  /// in the roster so their expenses, chores and posts still carry a name;
  /// pickers for new work must skip them (see [isActive]).
  final DateTime? leftAt;

  /// A temporary member's last day in the household (D-62), as a local
  /// date; null for someone staying. Once it is over the server ends the
  /// membership the way leaving does.
  final DateTime? leavesOn;

  const GroupMemberProfile({
    required this.userId,
    required this.displayName,
    required this.role,
    this.supporter = false,
    this.leftAt,
    this.leavesOn,
  });

  bool get isActive => leftAt == null;

  GroupMemberProfile copyWith({
    DateTime? leftAt,
    DateTime? leavesOn,
    bool clearLeavesOn = false,
  }) =>
      GroupMemberProfile(
        userId: userId,
        displayName: displayName,
        role: role,
        supporter: supporter,
        leftAt: leftAt ?? this.leftAt,
        leavesOn: clearLeavesOn ? null : leavesOn ?? this.leavesOn,
      );

  /// A "YYYY-MM-DD" day as a local date.
  static DateTime? parseDay(Object? value) {
    if (value is! String) return null;
    final day = DateTime.tryParse(value);
    return day == null ? null : DateTime(day.year, day.month, day.day);
  }

  factory GroupMemberProfile.fromJson(Map<String, dynamic> json) =>
      GroupMemberProfile(
        userId: json['user_id'] as String,
        displayName:
            json['display_name'] as String? ?? json['user_id'] as String,
        role: json['role'] as String? ?? 'member',
        supporter: json['supporter'] as bool? ?? false,
        leftAt: json['left_at'] == null
            ? null
            : DateTime.tryParse(json['left_at'] as String),
        leavesOn: parseDay(json['leaves_on']),
      );
}
