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

  /// When they first moved in (D-82): a rejoin keeps it. Who moved in first
  /// decides; ties go by user id. Null from a server without
  /// `household_seniority`.
  final DateTime? firstJoinedAt;

  /// A guest's last visit; null for an account, or from an older server. A
  /// guest unseen for a week is usually one person's lost session.
  final DateTime? lastSeenAt;

  /// What the reader may do with this member, as the server says (D-82):
  /// remove them at once (they moved in later, or are a guest unseen for a
  /// week), ask whether they moved out (they moved in earlier), or put a
  /// former member back within a day of their removal.
  final bool canRemove;
  final bool canAskMovedOut;
  final bool canRestore;

  /// Who said this member moved out, and when: their [leavesOn] is then
  /// someone else's word, which they can take back with "I still live
  /// here". Null when the day is their own, or there is none.
  final String? leaveRequestedBy;
  final DateTime? leaveRequestedAt;

  const GroupMemberProfile({
    required this.userId,
    required this.displayName,
    required this.role,
    this.supporter = false,
    this.leftAt,
    this.leavesOn,
    this.firstJoinedAt,
    this.lastSeenAt,
    this.canRemove = false,
    this.canAskMovedOut = false,
    this.canRestore = false,
    this.leaveRequestedBy,
    this.leaveRequestedAt,
  });

  bool get isActive => leftAt == null;

  /// Whether someone else said they moved out and the day still stands.
  bool get isAskedAbout => leaveRequestedBy != null && leavesOn != null;

  GroupMemberProfile copyWith({
    DateTime? leftAt,
    bool clearLeftAt = false,
    DateTime? leavesOn,
    bool clearLeavesOn = false,
    String? leaveRequestedBy,
    bool clearLeaveRequest = false,
    bool? canRemove,
    bool? canAskMovedOut,
    bool? canRestore,
  }) =>
      GroupMemberProfile(
        userId: userId,
        displayName: displayName,
        role: role,
        supporter: supporter,
        leftAt: clearLeftAt ? null : leftAt ?? this.leftAt,
        leavesOn: clearLeavesOn ? null : leavesOn ?? this.leavesOn,
        firstJoinedAt: firstJoinedAt,
        lastSeenAt: lastSeenAt,
        canRemove: canRemove ?? this.canRemove,
        canAskMovedOut: canAskMovedOut ?? this.canAskMovedOut,
        canRestore: canRestore ?? this.canRestore,
        leaveRequestedBy: clearLeaveRequest
            ? null
            : leaveRequestedBy ?? this.leaveRequestedBy,
        leaveRequestedAt: clearLeaveRequest ? null : leaveRequestedAt,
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
        firstJoinedAt: _time(json['first_joined_at']),
        lastSeenAt: _time(json['last_seen_at']),
        canRemove: json['can_remove'] == true,
        canAskMovedOut: json['can_ask_moved_out'] == true,
        canRestore: json['can_restore'] == true,
        leaveRequestedBy: switch (json['leave_requested_by']) {
          final String id when id.isNotEmpty => id,
          _ => null,
        },
        leaveRequestedAt: _time(json['leave_requested_at']),
      );

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
}

/// A household the reader has left (or was removed from) where their money
/// still is (D-82): they keep reading the expenses and payments they are in
/// and can settle up, and see nothing else of it.
class FormerHousehold {
  const FormerHousehold({
    required this.id,
    required this.name,
    required this.currency,
    this.leftAt,
    this.people = const {},
  });

  final String id;
  final String name;
  final String currency;
  final DateTime? leftAt;

  /// The people they have money with there, by user id: their names.
  final Map<String, String> people;

  factory FormerHousehold.fromJson(Map<String, dynamic> json) =>
      FormerHousehold(
        id: (json['group_id'] ?? json['id']) as String,
        people: {
          for (final p in (json['people'] as List?) ?? const [])
            if (p is Map && p['user_id'] is String)
              p['user_id'] as String: p['display_name'] as String? ?? '',
        },
        name: json['name'] as String? ?? '',
        currency: json['currency'] as String? ?? 'USD',
        leftAt: switch (json['left_at']) {
          final String s => DateTime.tryParse(s),
          _ => null,
        },
      );
}
