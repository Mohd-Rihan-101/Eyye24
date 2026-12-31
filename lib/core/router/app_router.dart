import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/providers/auth_session_controller.dart';
import '../../features/auth/presentation/providers/auth_session_state.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/otp_verification_screen.dart';

import '../../features/auth/presentation/screens/profile_setup_screen.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';

import '../../features/family/domain/family_member.dart';
import '../../features/family_contact/domain/family_contact.dart';
import '../../features/family_contact/presentation/screens/family_contacts_screen.dart';
import '../../features/family/presentation/screens/create_family_screen.dart';
import '../../features/family/presentation/screens/edit_family_screen.dart';
import '../../features/family/presentation/screens/join_code_screen.dart';
import '../../features/family/presentation/screens/join_requests_screen.dart';
import '../../features/family/presentation/screens/family_add_member_screen.dart';
import '../../features/family/presentation/screens/family_dashboard_screen.dart';
import '../../features/family/presentation/screens/family_invitation_sent_screen.dart';
import '../../features/family/presentation/screens/family_members_screen.dart';
import '../../features/family/presentation/providers/family_members_draft.dart';
import '../../features/family/presentation/screens/family_setup_create_screen.dart';
import '../../features/family/presentation/screens/family_setup_join_screen.dart';
import '../../features/family/presentation/screens/family_setup_screen.dart';
import '../../features/family/presentation/screens/invite_member_screen.dart';
import '../../features/family/presentation/screens/member_detail_screen.dart';
import '../../features/family/presentation/screens/pending_invitations_screen.dart';
import '../../features/family/presentation/screens/safe_circle_screen.dart';
import '../../features/home/presentation/screens/home_screen.dart';
import '../../features/location/presentation/screens/location_consent_screen.dart';
import '../../features/location/presentation/screens/location_permission_screen.dart';
import '../../features/location/presentation/screens/family_map_screen.dart';
import '../../features/location/presentation/screens/tracking_mode_screen.dart';
import '../../features/lost_phone/presentation/screens/lost_phone_screen.dart';
import '../../features/lost_phone/presentation/screens/member_track_screen.dart';
import '../../features/notifications/presentation/screens/notification_center_screen.dart';
import '../../features/notifications/presentation/notification_tap_router.dart'
    show notificationPayloadId;
import '../../features/profile/presentation/screens/delete_account_otp_screen.dart';
import '../../features/profile/presentation/screens/delete_account_screen.dart';
import '../../features/profile/presentation/screens/edit_profile_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/safety_reminder/presentation/screens/safety_reminder_screen.dart';
import '../../features/screen_time/presentation/screens/screen_time_screen.dart';
import '../../features/settings/domain/legal_document.dart';
import '../../features/settings/presentation/screens/about_screen.dart';
import '../../features/settings/presentation/screens/feedback_screen.dart';
import '../../features/settings/presentation/screens/help_support_screen.dart';
import '../../features/settings/presentation/screens/location_settings_screen.dart';
import '../../features/settings/presentation/screens/notification_settings_screen.dart';
import '../../features/settings/presentation/screens/permissions_screen.dart';
import '../../features/settings/presentation/screens/privacy_security_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../../features/sos/presentation/screens/active_sos_screen.dart';
import '../../features/sos/presentation/screens/sos_alert_screen.dart';
import '../../features/sos/presentation/screens/sos_live_screen.dart';
import '../../features/special_ring/presentation/screens/special_ring_screen.dart';
import '../../features/subscription/presentation/screens/choose_plan_screen.dart';
import '../../features/subscription/presentation/screens/confirmed_payment_success_screen.dart';
import '../../features/subscription/presentation/screens/demo_payment_success_screen.dart';
import '../../features/subscription/presentation/screens/payment_screen.dart';
import '../../features/subscription/presentation/screens/plan_status_screen.dart';
import '../../features/subscription/presentation/providers/plan_access_provider.dart';
import '../../features/subscription/presentation/widgets/plan_route_guard.dart';
import '../../features/subscription/presentation/screens/uninstall_protection_screen.dart';
import 'app_shell.dart';
import 'route_paths.dart';

/// Bridges [authSessionProvider] status changes to go_router's
/// `refreshListenable`, so the [redirect] guard below re-runs whenever the
/// session flips (most importantly: logout).
class _AuthRedirectNotifier extends ChangeNotifier {
  _AuthRedirectNotifier(Ref ref) {
    ref.listen<AuthSessionStatus>(
      authSessionProvider.select((s) => s.status),
      (previous, next) {
        if (previous != next) notifyListeners();
      },
    );
  }
}

final _authRedirectNotifierProvider = Provider<_AuthRedirectNotifier>((ref) {
  final notifier = _AuthRedirectNotifier(ref);
  ref.onDispose(notifier.dispose);
  return notifier;
});

/// Central [GoRouter] configuration.
///
/// Starts at Splash, which restores any stored session (see
/// [AuthSessionController.restore]) before deciding Login / Profile Setup /
/// Home. The [redirect] below is a safety net, not the primary navigator:
/// Splash/OTP/Logout each navigate explicitly on their own success paths;
/// this only guards against an unauthenticated session reaching a
/// non-`/auth/*` route (e.g. a stale back-stack entry after logout).
///
/// Subscriptions are deliberately NOT a route guard: buying a plan is
/// optional. Splash/OTP/Profile Setup land a Safe Circle admin with no
/// active plan on Choose Plan once per launch
/// (`PlanPromptController.landingRoute`), and the user can close it to use
/// Home — no route, deep link or emergency feature is ever held behind the
/// plans.
///
/// The plan PURCHASE routes are admin-only ([planRouteRedirectFor]): a
/// non-admin, a user without a circle, or a role still unknown is sent to
/// Plan Status. A payment already under way always stays reachable for
/// recovery. [PlanRouteGuard] re-applies the rule while a screen is open.
///
/// The 4 main tabs (Home / Safe Circle / Map / Profile) are wrapped in a
/// [StatefulShellRoute] so each tab keeps its own navigation stack/state
/// alive when switching tabs - see [AppShell]. This tab set is a PROPOSAL,
/// marked [CONFIRM] in docs/UI_UX_PLAN.md (Section B / G4).
final goRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ref.watch(_authRedirectNotifierProvider);
  return GoRouter(
    initialLocation: RoutePaths.authSplash,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final status = ref.read(authSessionProvider).status;
      final isAuthRoute = state.matchedLocation.startsWith('/auth/');
      if (status == AuthSessionStatus.unauthenticated && !isAuthRoute) {
        return RoutePaths.authMobileNumber;
      }
      return planRouteRedirectFor(ref, state.matchedLocation);
    },
    routes: [
      GoRoute(
        path: RoutePaths.authSplash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: RoutePaths.authWelcome,
        redirect: (context, state) => RoutePaths.authMobileNumber,
      ),
      GoRoute(
        path: RoutePaths.authMobileNumber,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: RoutePaths.authOtp,
        builder: (context, state) => const OtpVerificationScreen(),
      ),
      GoRoute(
        path: RoutePaths.authProfileSetup,
        builder: (context, state) => const ProfileSetupScreen(),
      ),
      GoRoute(
        path: RoutePaths.familySetup,
        builder: (context, state) => const FamilySetupScreen(),
      ),
      GoRoute(
        path: RoutePaths.familySetupCreate,
        builder: (context, state) => const FamilySetupCreateScreen(),
      ),
      GoRoute(
        path: RoutePaths.familySetupJoin,
        builder: (context, state) => const FamilySetupJoinScreen(),
      ),
      GoRoute(
        path: RoutePaths.familySetupMembers,
        builder: (context, state) => FamilyMembersScreen(
          familyId: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: RoutePaths.familySetupAddMember,
        builder: (context, state) => FamilyAddMemberScreen(
          familyId: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: RoutePaths.familySetupInvitationSent,
        builder: (context, state) => FamilyInvitationSentScreen(
          invitation: state.extra as SentFamilyInvitation,
        ),
      ),
      GoRoute(
        path: RoutePaths.familyCreate,
        builder: (context, state) => const CreateFamilyScreen(),
      ),
      GoRoute(
        path: RoutePaths.familyInvite,
        builder: (context, state) => InviteMemberScreen(
          familyId: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: RoutePaths.familyDashboard,
        builder: (context, state) => FamilyDashboardScreen(
          familyId: state.extra is String
              ? state.extra as String
              : notificationPayloadId(state.uri.queryParameters['family_id']),
          missedCheckInUserId: notificationPayloadId(
            state.uri.queryParameters['missed_user_id'],
          ),
        ),
      ),
      GoRoute(
        path: RoutePaths.familyMemberDetail,
        builder: (context, state) => switch (state.extra) {
          MemberDetailArgs(:final familyId, :final member) =>
            MemberDetailScreen(member: member, familyId: familyId),
          _ => MemberDetailScreen(member: state.extra as FamilyMember),
        },
      ),
      GoRoute(
        path: RoutePaths.familyEdit,
        builder: (context, state) => EditFamilyScreen(
          familyId: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: RoutePaths.familyJoinRequests,
        builder: (context, state) => JoinRequestsScreen(
          familyId: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: RoutePaths.familyJoinCode,
        builder: (context, state) => JoinCodeScreen(
          familyId: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: RoutePaths.familyJoin,
        builder: (context, state) => const JoinFamilyScreen(),
      ),
      GoRoute(
        path: RoutePaths.familyInvitations,
        builder: (context, state) => PendingInvitationsScreen(
          highlightInvitationId: state.uri.queryParameters['invitation_id'],
        ),
      ),
      GoRoute(
        path: RoutePaths.locationPermission,
        builder: (context, state) => const LocationPermissionScreen(),
      ),
      GoRoute(
        path: RoutePaths.locationTrackingMode,
        builder: (context, state) => const TrackingModeScreen(),
      ),
      GoRoute(
        path: RoutePaths.locationConsent,
        builder: (context, state) => const LocationConsentScreen(),
      ),
      GoRoute(
        path: RoutePaths.securityUninstallProtection,
        builder: (context, state) => const UninstallProtectionScreen(),
      ),
      GoRoute(
        path: RoutePaths.securityPlans,
        builder: (context, state) => const PlanRouteGuard(
          location: RoutePaths.securityPlans,
          child: ChoosePlanScreen(),
        ),
      ),
      GoRoute(
        path: RoutePaths.securityPayment,
        builder: (context, state) => const PlanRouteGuard(
          location: RoutePaths.securityPayment,
          child: PaymentScreen(),
        ),
      ),
      GoRoute(
        path: RoutePaths.securityDemoPaymentSuccess,
        builder: (context, state) => const PlanRouteGuard(
          location: RoutePaths.securityDemoPaymentSuccess,
          child: DemoPaymentSuccessScreen(),
        ),
      ),
      GoRoute(
        path: RoutePaths.securityPaymentConfirmed,
        builder: (context, state) => const PlanRouteGuard(
          location: RoutePaths.securityPaymentConfirmed,
          child: ConfirmedPaymentSuccessScreen(),
        ),
      ),
      GoRoute(
        path: RoutePaths.securityPlanStatus,
        builder: (context, state) => const PlanStatusScreen(),
      ),
      GoRoute(
        path: RoutePaths.specialRing,
        builder: (context, state) => const SpecialRingScreen(),
      ),
      GoRoute(
        path: RoutePaths.lostPhone,
        builder: (context, state) => const LostPhoneScreen(),
        routes: [
          GoRoute(
            // RoutePaths.lostPhoneTrack.
            path: 'track',
            builder: (context, state) => MemberTrackScreen(
              contact: state.extra is FamilyContact
                  ? state.extra! as FamilyContact
                  : null,
            ),
          ),
        ],
      ),
      GoRoute(
        path: RoutePaths.contactCall,
        builder: (context, state) =>
            const FamilyContactsScreen(action: ContactAction.call),
      ),
      GoRoute(
        path: RoutePaths.contactWhatsApp,
        builder: (context, state) =>
            const FamilyContactsScreen(action: ContactAction.whatsapp),
      ),
      GoRoute(
        path: RoutePaths.safetyReminder,
        builder: (context, state) => const SafetyReminderScreen(),
      ),
      GoRoute(
        path: RoutePaths.screenTime,
        builder: (context, state) => const ScreenTimeScreen(),
      ),
      GoRoute(
        path: RoutePaths.notifications,
        builder: (context, state) => const NotificationCenterScreen(),
      ),
      GoRoute(
        path: RoutePaths.sos,
        builder: (context, state) => const SosRouteScreen(),
      ),
      GoRoute(
        path: RoutePaths.sosActive,
        builder: (context, state) => const ActiveSosScreen(),
      ),
      GoRoute(
        path: RoutePaths.sosAlert,
        builder: (context, state) => SosAlertScreen(
          familyId: state.pathParameters['familyId']!,
          sosId: state.pathParameters['sosId']!,
        ),
      ),
      GoRoute(
        path: RoutePaths.profileEdit,
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: RoutePaths.profileDeleteAccount,
        builder: (context, state) => const DeleteAccountScreen(),
      ),
      GoRoute(
        path: RoutePaths.profileDeleteAccountVerify,
        builder: (context, state) => const DeleteAccountOtpScreen(),
      ),
      GoRoute(
        path: RoutePaths.settings,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsNotifications,
        builder: (context, state) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsLocation,
        builder: (context, state) => const LocationSettingsScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsPrivacy,
        builder: (context, state) => const PrivacySecurityScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsPermissions,
        builder: (context, state) => const PermissionsScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsHelp,
        builder: (context, state) => const HelpSupportScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsFeedback,
        builder: (context, state) => const FeedbackScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsAbout,
        builder: (context, state) => const AboutScreen(),
      ),
      GoRoute(
        path: RoutePaths.settingsLegal,
        builder: (context, state) => LegalDocumentScreen(
          document: LegalDocument.fromName(state.pathParameters['document']),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.safeCircle,
                builder: (context, state) => const SafeCircleScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.map,
                builder: (context, state) => const FamilyMapScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.profile,
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
