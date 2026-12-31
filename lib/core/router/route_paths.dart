/// Centralized route path constants.
abstract final class RoutePaths {
  static const String home = '/';

  static const String authSplash = '/auth/splash';
  static const String authWelcome = '/auth/welcome';

  /// Mobile-only Login; existing path retained.
  static const String authMobileNumber = '/auth/mobile';
  static const String authOtp = '/auth/otp';
  static const String authProfileSetup = '/auth/profile-setup';

  /// Onboarding Create-or-Join Family step (after Profile). Separate from the
  /// Safe Circle tab's /family/create flow.
  static const String familySetup = '/family/setup';
  static const String familySetupCreate = '/family/setup/create';
  static const String familySetupJoin = '/family/setup/join';
  static const String familySetupMembers = '/family/setup/members';
  static const String familySetupAddMember = '/family/setup/members/add';
  static const String familySetupInvitationSent =
      '/family/setup/members/invitation-sent';

  /// Bottom navigation tabs.
  ///
  /// PROPOSAL - this 4-tab set is marked [CONFIRM] in
  /// docs/UI_UX_PLAN.md (Section B / G4); not client-approved.
  static const String safeCircle = '/safe-circle';
  static const String map = '/map';
  static const String profile = '/profile';

  /// Family/Safe Circle drill-in screens (pushed on top of the shell, not
  /// bottom-nav tabs).
  static const String familyCreate = '/family/create';
  static const String familyInvite = '/family/invite';
  static const String familyDashboard = '/family/dashboard';

  /// [familyDashboard] for one family by URL (`family_id`), e.g. from a
  /// tapped notification, where `extra` cannot be used. The optional
  /// `missed_user_id` points out the member who missed a safety check-in.
  static String familyDashboardFor(
    String familyId, {
    String? missedCheckInUserId,
  }) =>
      '$familyDashboard?family_id=${Uri.encodeQueryComponent(familyId)}'
      '${missedCheckInUserId == null ? '' : '&missed_user_id=${Uri.encodeQueryComponent(missedCheckInUserId)}'}';
  static const String familyMemberDetail = '/family/member';

  /// Owner/Admin screens of one family; `extra` is the family ID.
  static const String familyEdit = '/family/edit';
  static const String familyJoinRequests = '/family/join-requests';
  static const String familyJoinCode = '/family/join-code';

  /// Join a family with a Join Code, from the Safe Circle tab (onboarding
  /// uses [familySetupJoin]).
  static const String familyJoin = '/family/join';

  /// The signed-in user's pending invitations (accept / reject). The
  /// optional `invitation_id` query parameter highlights one invitation —
  /// e.g. the one a tapped notification was about.
  static const String familyInvitations = '/family/invitations';
  static String familyInvitationsFor(String? invitationId) =>
      invitationId == null
      ? familyInvitations
      : '$familyInvitations?invitation_id=${Uri.encodeQueryComponent(invitationId)}';

  /// Location Setup flow: Permission, Tracking Mode, and Consent are all
  /// implemented. Consent continues to the existing Home route.
  static const String locationPermission = '/location/permission';
  static const String locationTrackingMode = '/location/tracking-mode';
  static const String locationConsent = '/location/consent';

  /// Security & Subscription flow: Uninstall Protection -> Choose Plan
  /// (`GET /plans`) -> Payment -> demo or confirmed Payment Success, which
  /// returns to Home.
  static const String securityUninstallProtection =
      '/security/uninstall-protection';
  static const String securityPlans = '/security/plans';
  static const String securityPayment = '/security/payment';

  /// After a LOCAL DEMO payment (no real money): clearly labelled as demo.
  static const String securityDemoPaymentSuccess =
      '/security/demo-payment-success';

  /// After a Razorpay (TEST MODE) payment the BACKEND verified and whose
  /// subscription it reports active. Never reached from a client callback
  /// alone.
  static const String securityPaymentConfirmed = '/security/payment-confirmed';

  /// Plan status for users who may not manage the plan (not a Safe Circle
  /// admin, no circle, or role unknown): fixed text, the user's own plan
  /// read-only, never a purchase. Where the plan routes redirect them.
  static const String securityPlanStatus = '/security/plan-status';

  /// Home Quick Actions and Safety Reminder (UI/local state only — no
  /// backend yet). Pushed on top of the shell, not bottom-nav tabs.
  static const String specialRing = '/special-ring';
  static const String lostPhone = '/lost-phone';

  /// One member's live location, pushed from Lost Phone. The member is the
  /// route's `extra` (a `FamilyContact`).
  static const String lostPhoneTrack = '$lostPhone/track';
  static const String contactCall = '/contact/call';
  static const String contactWhatsApp = '/contact/whatsapp';

  /// Safety Reminder settings and check-in (server-backed:
  /// `GET/PUT /safety-reminder`). Also opened by a `safety_reminder_due`
  /// notification, on top of Home.
  static const String safetyReminder = '/safety-reminder';

  /// Screen Time dashboard, from Home Quick Actions. Android: Usage Access;
  /// iPhone: Apple's Screen Time report. Nothing is blocked.
  static const String screenTime = '/screen-time';

  /// Notification Center, opened from the Home header bell. Pushed on top of
  /// the shell, not a bottom-nav tab.
  static const String notifications = '/notifications';

  /// SOS flow, opened from Home: the local demo, or the real alert when
  /// `EYYE24_SOS_API` is on.
  static const String sos = '/sos';

  /// The active SOS alerts of all the user's Safe Circles, opened from the
  /// Notification Center when the SOS API is on.
  static const String sosActive = '/sos/active';

  /// One SOS alert (details / acknowledge / resolve). Only reachable when
  /// `EYYE24_SOS_API` is on.
  static const String sosAlert = '/sos/alerts/:familyId/:sosId';
  static String sosAlertFor(String familyId, String sosId) =>
      '/sos/alerts/${Uri.encodeComponent(familyId)}/'
      '${Uri.encodeComponent(sosId)}';

  /// Profile tab drill-ins. Pushed on top of the shell.
  static const String profileEdit = '/profile/edit';

  /// Delete Account information + confirmation (which requests the OTP).
  static const String profileDeleteAccount = '/profile/delete-account';

  /// Delete Account OTP entry; the DELETE request is sent from here.
  static const String profileDeleteAccountVerify =
      '/profile/delete-account/verify';
  static const String settings = '/settings';
  static const String settingsNotifications = '/settings/notifications';
  static const String settingsLocation = '/settings/location';
  static const String settingsPrivacy = '/settings/privacy';
  static const String settingsPermissions = '/settings/permissions';
  static const String settingsHelp = '/settings/help';
  static const String settingsFeedback = '/settings/feedback';
  static const String settingsAbout = '/settings/about';

  /// `:document` is a `LegalDocument` name (terms / privacy / disclaimer).
  static const String settingsLegal = '/settings/legal/:document';
  static String settingsLegalFor(String document) =>
      '/settings/legal/$document';
}
