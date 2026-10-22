/// Authenticated user, as returned by `/auth/verify-otp` and `/me`.
///
/// All fields except [id] and [mobile] are nullable because the backend
/// allows them to be unset (e.g. a brand-new user has `name: null`).
class AuthUser {
  const AuthUser({
    required this.id,
    required this.mobile,
    this.name,
    this.email,
    this.mobileVerifiedAt,
    this.gender,
    this.status,
    this.ageGroup,
    this.relationship,
    this.profilePhoto,
  });

  final int id;
  final String? name;
  final String? email;
  final String mobile;
  final String? mobileVerifiedAt;

  /// Backend enum value (`male` / `female` / `other`), not a UI label.
  final String? gender;
  final String? status;

  /// Backend enum value (`child` / `teen` / `adult` / `senior`).
  final String? ageGroup;

  /// Backend enum value (`father`, `mother`, ... `guardian`, `other`).
  final String? relationship;

  /// The `profile_photo` value exactly as `/me` returns it. Never rewritten
  /// or joined onto a guessed storage URL here.
  final String? profilePhoto;

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String?,
    email: json['email'] as String?,
    mobile: json['mobile'] as String? ?? '',
    mobileVerifiedAt: json['mobile_verified_at'] as String?,
    gender: json['gender'] as String?,
    status: json['status'] as String?,
    ageGroup: json['age_group'] as String?,
    relationship: json['relationship'] as String?,
    profilePhoto: json['profile_photo'] is String
        ? json['profile_photo'] as String
        : null,
  );
}

/// Result of a successful `POST /auth/verify-otp`.
class VerifyOtpResult {
  const VerifyOtpResult({
    required this.accessToken,
    required this.tokenType,
    required this.isProfileComplete,
    required this.user,
  });

  final String accessToken;
  final String tokenType;
  final bool isProfileComplete;
  final AuthUser user;

  factory VerifyOtpResult.fromJson(Map<String, dynamic> json) => VerifyOtpResult(
    accessToken: json['access_token'] as String? ?? '',
    tokenType: json['token_type'] as String? ?? 'Bearer',
    isProfileComplete: json['is_profile_complete'] as bool? ?? false,
    user: AuthUser.fromJson(
      (json['user'] as Map).cast<String, dynamic>(),
    ),
  );
}

/// Result of `GET /me`.
class MeResult {
  const MeResult({required this.user, required this.isProfileComplete});

  final AuthUser user;
  final bool isProfileComplete;

  factory MeResult.fromJson(Map<String, dynamic> json) => MeResult(
    user: AuthUser.fromJson((json['user'] as Map).cast<String, dynamic>()),
    isProfileComplete: json['is_profile_complete'] as bool? ?? false,
  );
}

/// Result of `POST /auth/send-otp` or `POST /auth/resend-otp`.
class SendOtpResult {
  const SendOtpResult({required this.expiresIn, required this.resendAfter});

  final int expiresIn;
  final int resendAfter;

  factory SendOtpResult.fromJson(Map<String, dynamic> json) => SendOtpResult(
    expiresIn: (json['expires_in'] as num?)?.toInt() ?? 300,
    resendAfter: (json['resend_after'] as num?)?.toInt() ?? 60,
  );
}
