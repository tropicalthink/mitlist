/// User model representing a user in the system.
class User {
  final String id;
  final String email;
  final String firstName;
  final String lastName;
  final bool isActive;
  final bool isVerified;
  final bool isGuest;

  /// Opt-out for the post-sign-up tips emails. Account-level, unlike the
  /// per-household notification preferences.
  final bool tipsEmailsEnabled;

  /// The app language the server has on record for email (`en`, `de`, ...);
  /// null until the app has reported one.
  final String? language;
  final String? avatarUrl;

  /// False for an account a Google or Apple sign-in made: it has no password
  /// to change. An older server does not say, so it reads as true.
  final bool hasPassword;

  /// False while a guest made with no name carries the server's placeholder
  /// ("Happy Otter", D-79): ask for a name before housemates see it. An
  /// older server does not say, so it reads as true.
  final bool hasName;
  final DateTime createdAt;
  final DateTime updatedAt;

  const User({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.isActive,
    required this.isVerified,
    required this.isGuest,
    this.tipsEmailsEnabled = true,
    this.language,
    this.avatarUrl,
    this.hasPassword = true,
    this.hasName = true,
    required this.createdAt,
    required this.updatedAt,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String,
      email: json['email'] as String,
      firstName: json['first_name'] as String,
      lastName: json['last_name'] as String,
      isActive: json['is_active'] as bool,
      isVerified: json['is_verified'] as bool,
      isGuest: json['is_guest'] as bool,
      // Older servers do not send the flag; treat that as the default (on).
      tipsEmailsEnabled: json['tips_emails_enabled'] as bool? ?? true,
      language: json['language'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      hasPassword: json['has_password'] as bool? ?? true,
      hasName: json['has_name'] as bool? ?? true,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'first_name': firstName,
      'last_name': lastName,
      'is_active': isActive,
      'is_verified': isVerified,
      'is_guest': isGuest,
      'tips_emails_enabled': tipsEmailsEnabled,
      if (language != null) 'language': language,
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      'has_password': hasPassword,
      'has_name': hasName,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  String get fullName => '$firstName $lastName';
}

/// Token pair returned by authentication endpoints.
/// Whose place a hand-over's code opens: what the other device shows before
/// anyone goes on there.
class HandoverView {
  const HandoverView({
    required this.userId,
    required this.name,
    required this.isGuest,
    required this.households,
  });

  factory HandoverView.fromJson(Map<String, dynamic> json) => HandoverView(
        userId: json['user_id'] as String? ?? '',
        name: (json['name'] as String? ?? '').trim(),
        isGuest: json['is_guest'] == true,
        households: [
          for (final h in json['households'] as List? ?? const []) h as String,
        ],
      );

  final String userId;
  final String name;
  final bool isGuest;
  final List<String> households;
}

class TokenPair {
  final String accessToken;
  final String refreshToken;
  final User? user;

  /// The pending email claim a guest conversion answers with; its code
  /// proves that conversion only.
  final String? claim;

  /// Nobody new: asked for a guest, the device turned out to have someone
  /// signed in after all (AuthService.createGuest).
  final bool cameBack;

  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    this.user,
    this.claim,
    this.cameBack = false,
  });

  factory TokenPair.fromJson(Map<String, dynamic> json) {
    return TokenPair(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String? ?? '',
      user: json['user'] != null ? User.fromJson(json['user']) : null,
      claim: json['claim'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'access_token': accessToken,
      'refresh_token': refreshToken,
      if (user != null) 'user': user!.toJson(),
    };
  }
}

/// What `POST /auth/register` answered. Normally the address must be proven
/// first (`verification_required`, no session). A server with no email
/// provider cannot send the code, so it creates the account verified and
/// answers like a login instead: then [session] holds the issued tokens.
class RegistrationResult {
  final bool verificationRequired;
  final TokenPair? session;

  /// The reference to the claim this sign-up made. The code step sends it
  /// back with a resend and with the code, so neither can reach another
  /// sign-up on the same address.
  final String? claim;

  const RegistrationResult({
    required this.verificationRequired,
    this.session,
    this.claim,
  });

  factory RegistrationResult.fromJson(Map<String, dynamic> json) {
    if (json['access_token'] is String) {
      return RegistrationResult(
        verificationRequired: false,
        session: TokenPair.fromJson(json),
      );
    }
    return RegistrationResult(
      verificationRequired: json['verification_required'] as bool? ?? true,
      claim: json['claim'] as String?,
    );
  }
}

/// Login request payload.
class LoginRequest {
  final String email;
  final String password;

  const LoginRequest({
    required this.email,
    required this.password,
  });

  factory LoginRequest.fromJson(Map<String, dynamic> json) {
    return LoginRequest(
      email: json['email'] as String,
      password: json['password'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      'password': password,
    };
  }
}

/// Registration request payload.
class RegisterRequest {
  final String email;
  final String password;
  final String firstName;
  final String lastName;

  /// The household invite the person came with: an invite-only server
  /// (`SIGNUP_MODE=invite`) lets a new account in only with a working one.
  final String? inviteCode;

  const RegisterRequest({
    required this.email,
    required this.password,
    required this.firstName,
    required this.lastName,
    this.inviteCode,
  });

  factory RegisterRequest.fromJson(Map<String, dynamic> json) {
    return RegisterRequest(
      email: json['email'] as String,
      password: json['password'] as String,
      firstName: json['first_name'] as String,
      lastName: json['last_name'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      'password': password,
      'first_name': firstName,
      'last_name': lastName,
      if (inviteCode != null && inviteCode!.trim().isNotEmpty)
        'invite_code': inviteCode!.trim(),
    };
  }
}

/// Update user request payload.
class UpdateUserRequest {
  final String? firstName;
  final String? lastName;
  final String? avatarUrl;
  final bool? tipsEmailsEnabled;

  /// The app's UI language, reported so server email matches it.
  final String? language;

  /// The device's IANA time zone: households nobody gave a zone follow the
  /// zone most of their members' devices report.
  final String? timeZone;

  const UpdateUserRequest({
    this.firstName,
    this.lastName,
    this.avatarUrl,
    this.tipsEmailsEnabled,
    this.language,
    this.timeZone,
  });

  factory UpdateUserRequest.fromJson(Map<String, dynamic> json) {
    return UpdateUserRequest(
      firstName: json['first_name'] as String?,
      lastName: json['last_name'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      tipsEmailsEnabled: json['tips_emails_enabled'] as bool?,
      language: json['language'] as String?,
      timeZone: json['time_zone'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (firstName != null) 'first_name': firstName,
      if (lastName != null) 'last_name': lastName,
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      if (tipsEmailsEnabled != null) 'tips_emails_enabled': tipsEmailsEnabled,
      if (language != null) 'language': language,
      if (timeZone != null) 'time_zone': timeZone,
    };
  }
}

/// Change password request payload.
class ChangePasswordRequest {
  final String oldPassword;
  final String newPassword;

  const ChangePasswordRequest({
    required this.oldPassword,
    required this.newPassword,
  });

  factory ChangePasswordRequest.fromJson(Map<String, dynamic> json) {
    return ChangePasswordRequest(
      oldPassword: json['old_password'] as String,
      newPassword: json['new_password'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'old_password': oldPassword,
      'new_password': newPassword,
    };
  }
}

/// Convert guest request payload.
class ConvertGuestRequest {
  final String email;
  final String password;
  final String firstName;
  final String lastName;

  const ConvertGuestRequest({
    required this.email,
    required this.password,
    required this.firstName,
    required this.lastName,
  });

  factory ConvertGuestRequest.fromJson(Map<String, dynamic> json) {
    return ConvertGuestRequest(
      email: json['email'] as String,
      password: json['password'] as String,
      firstName: json['first_name'] as String,
      lastName: json['last_name'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'email': email,
      'password': password,
      'first_name': firstName,
      'last_name': lastName,
    };
  }
}
