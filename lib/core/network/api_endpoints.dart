/// Centralized API endpoint paths, relative to [AppConfig.apiBaseUrl].
///
/// Sources: OTP Authentication API documentation; Profile API documentation
/// ([profile]); FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt (families, members,
/// invitations, join codes and join requests — all 21).
abstract final class ApiEndpoints {
  static const String sendOtp = '/auth/send-otp';
  static const String resendOtp = '/auth/resend-otp';
  static const String verifyOtp = '/auth/verify-otp';
  static const String me = '/me';
  static const String logout = '/auth/logout';

  /// `POST` multipart/form-data: create/update the signed-in user's profile,
  /// including the optional `profile_photo` file (there is no separate
  /// photo-upload endpoint).
  static const String profile = '/profile';

  /// `GET`: the signed-in user's families. `POST` JSON `{name, type}`:
  /// create a family.
  static const String families = '/families';

  /// `GET`: one family's details. `PATCH` JSON `{name?, type?}`: update it
  /// (Owner/Admin).
  static String family(String familyId) =>
      '$families/${Uri.encodeComponent(familyId)}';

  /// `GET`: the members of one family.
  static String familyMembers(String familyId) => '${family(familyId)}/members';

  /// `PATCH` JSON `{permission}`: change a member's permission. `DELETE`:
  /// remove the member. Both Owner/Admin. [memberId] is the membership ID
  /// (`member_id`), not the account ID.
  static String familyMember(String familyId, String memberId) =>
      '${familyMembers(familyId)}/${Uri.encodeComponent(memberId)}';

  /// `POST`, no body: the signed-in user leaves the family (not the Owner).
  static String familyLeave(String familyId) => '${family(familyId)}/leave';

  /// `POST` JSON `{member_id}`: hand ownership to another active member
  /// (Owner only).
  static String familyTransferOwnership(String familyId) =>
      '${family(familyId)}/transfer-ownership';

  // Join Code (FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt APIs 14-21).

  /// `POST` JSON `{join_code}`: look up a code. Does NOT join.
  static const String validateJoinCode = '$families/join-code/validate';

  /// `POST` JSON `{join_code, relationship}`: create a pending join request.
  static const String joinFamily = '$families/join';

  /// `GET`: pending join requests (Owner/Admin).
  static String familyJoinRequests(String familyId) =>
      '${family(familyId)}/join-requests';

  /// `POST`, no body: approve a pending join request (Owner/Admin).
  static String approveJoinRequest(String familyId, String memberId) =>
      '${familyJoinRequests(familyId)}/${Uri.encodeComponent(memberId)}/approve';

  /// `POST`, no body: reject a pending join request (Owner/Admin).
  static String rejectJoinRequest(String familyId, String memberId) =>
      '${familyJoinRequests(familyId)}/${Uri.encodeComponent(memberId)}/reject';

  /// `GET`: the family's Join Code. `PATCH` JSON `{enabled}`: turn it on or
  /// off. Both Owner/Admin.
  static String familyJoinCode(String familyId) =>
      '${family(familyId)}/join-code';

  /// `POST`, no body: issue a new Join Code; the old one stops working
  /// immediately (Owner/Admin).
  static String regenerateJoinCode(String familyId) =>
      '${familyJoinCode(familyId)}/regenerate';

  // Family invitations (FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt APIs 5, 7-9).

  /// `POST` JSON `{mobile, relationship, permission}`: invite someone to a
  /// family (Owner/Admin). The backend sends the SMS.
  static String familyInvitations(String familyId) =>
      '${family(familyId)}/invitations';

  /// `GET`: invitations addressed to the signed-in user's verified mobile.
  static const String myFamilyInvitations = '/family-invitations';

  /// `POST`, no body: accept one of the signed-in user's invitations.
  static String acceptFamilyInvitation(String invitationId) =>
      '$myFamilyInvitations/${Uri.encodeComponent(invitationId)}/accept';

  /// `POST`, no body: reject one of the signed-in user's invitations.
  static String rejectFamilyInvitation(String invitationId) =>
      '$myFamilyInvitations/${Uri.encodeComponent(invitationId)}/reject';

  /// `POST` JSON `{status}`: the signed-in user's safety check-in for one
  /// family (FCM-apis.txt API 12; PROPOSED contract, behind
  /// `EYYE24_SAFETY_CHECK_API`).
  static String familySafetyCheck(String familyId) =>
      '$families/${Uri.encodeComponent(familyId)}/safety-check';

  // SOS (FCM-apis.txt APIs 10, 14-16; PROPOSED contract, behind
  // `EYYE24_SOS_API`).

  /// `POST` JSON `{message?, latitude?, longitude?}`: raise an SOS alert.
  static String familySos(String familyId) =>
      '$families/${Uri.encodeComponent(familyId)}/sos';

  /// `GET`: one SOS alert of the family.
  static String familySosAlert(String familyId, String sosId) =>
      '${familySos(familyId)}/${Uri.encodeComponent(sosId)}';

  /// `POST` `{}`: acknowledge an SOS alert.
  static String familySosAcknowledge(String familyId, String sosId) =>
      '${familySosAlert(familyId, sosId)}/acknowledge';

  /// `POST` JSON `{resolution_note?}`: resolve an SOS alert.
  static String familySosResolve(String familyId, String sosId) =>
      '${familySosAlert(familyId, sosId)}/resolve';

  // Push devices (FCM-apis.txt, "already working"). Only the paths are
  // documented — the request/response bodies are not, see
  // docs/FCM_BACKEND_CONTRACT.md.

  /// `POST`: register this installation's FCM token for the signed-in user.
  static const String devicesRegister = '/devices/register';

  /// `GET`: the signed-in user's registered devices.
  static const String devices = '/devices';

  /// `DELETE`: remove one of the signed-in user's devices.
  static String device(String deviceId) =>
      '$devices/${Uri.encodeComponent(deviceId)}';

  // Live location, Phase 1 (EYYE24_Location_Tracking_Phase1 Postman
  // collection). The routes are deployed (they answer 401 without a token);
  // response bodies are not documented, see LocationRemoteDataSource.

  /// `GET`: the signed-in user's latest saved location (may be null).
  static const String myLocation = '/locations/me';

  /// `GET`: tracking status. `PATCH` JSON
  /// `{tracking_enabled, sharing_enabled, history_enabled}`.
  static const String myLocationStatus = '/locations/me/status';

  /// `POST` JSON `{device_id, event_uuid, latitude, longitude, accuracy,
  /// speed, heading, battery_level, recorded_at}`.
  static const String locationUpdate = '/locations/update';

  /// `POST` JSON `{device_id, locations: [{event_uuid, latitude, longitude,
  /// accuracy, speed, heading, battery_level, recorded_at}, ...]}`: offline
  /// backlog (EYYE24_Location_Tracking_Phases_2_3 Postman collection). The
  /// response body, batch limit and per-event acknowledgement are not
  /// documented; see LocationSyncController.
  static const String locationBatch = '/locations/batch';

  /// `GET`: global + per-family sharing. `PATCH` JSON `{sharing_enabled}`.
  static const String locationSharing = '/locations/sharing';

  /// `PUT` JSON `{sharing_enabled}`: the signed-in user's sharing with one
  /// family.
  static String familyLocationSharing(String familyId) =>
      '${family(familyId)}/location-sharing';

  /// `GET`: locations of the family members visible to the signed-in user.
  static String familyLocations(String familyId) =>
      '${family(familyId)}/locations';

  /// `GET`: one member's latest location. [userId] is the member's ACCOUNT
  /// id (`user.id`), not the membership id (`member_id`).
  static String familyMemberLocation(String familyId, String userId) =>
      '${family(familyId)}/members/${Uri.encodeComponent(userId)}/location';

  /// `GET`: one member's tracking status (`last_recorded_at`, `is_stale`).
  /// [userId] is the member's account id.
  static String familyMemberTrackingStatus(String familyId, String userId) =>
      '${family(familyId)}/members/${Uri.encodeComponent(userId)}'
      '/tracking-status';

  // Notification inbox (FCM-apis.txt APIs 4-9, 13). PROPOSED contract: the
  // routes exist on the server (they answer 401 without a token) but the
  // backend has not confirmed they are implemented and tested.

  /// `GET ?per_page=&page=&unread_only=`: paginated inbox.
  static const String notifications = '/notifications';
  static const String notificationsUnreadCount = '/notifications/unread-count';
  static const String notificationsReadAll = '/notifications/read-all';

  /// `GET` / `PATCH`: the signed-in user's notification preferences.
  static const String notificationPreferences = '/notifications/preferences';

  /// `PATCH`: mark one notification read.
  static String notificationRead(String id) =>
      '$notifications/${Uri.encodeComponent(id)}/read';

  /// `POST`: acknowledge an actionable notification (e.g. SOS).
  static String notificationAcknowledge(String id) =>
      '$notifications/${Uri.encodeComponent(id)}/acknowledge';
}
