import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/brand_decor.dart';
import '../../../../core/demo/demo_mode.dart';
import '../../../family/presentation/providers/demo_family_controller.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../location/presentation/providers/location_consent_controller.dart';
import '../../../notifications/presentation/providers/inbox_sos_status_controller.dart';
import '../../../notifications/presentation/providers/notification_center_controller.dart';
import '../../../notifications/presentation/widgets/home_alert_banners.dart';
import '../../../safety_reminder/presentation/providers/safety_reminder_controller.dart';
import '../../../screen_time/presentation/providers/screen_time_providers.dart';
import '../../../screen_time/presentation/widgets/screen_time_entry_card.dart';
import '../../../sos/presentation/providers/own_active_sos_controller.dart';
import '../../../sos/presentation/providers/sos_api_providers.dart';
import '../../../sos/presentation/widgets/own_sos_resume_checker.dart';
import '../../../subscription/presentation/providers/plan_access_provider.dart';
import '../../../subscription/presentation/widgets/security_subscription_entry_card.dart';
import '../widgets/home_header.dart';
import '../widgets/home_hero_banner.dart';
import '../widgets/home_sos_card.dart';
import '../widgets/quick_action_tile.dart';
import '../widgets/safe_circle_summary_card.dart';
import '../widgets/safety_reminder_card.dart';
import '../widgets/safety_status_section.dart';

/// EYYE24 Home/Dashboard — the central hub tab.
///
/// Section order: header → branded hero → Emergency SOS → safety status →
/// Safe Circle → quick actions → safety reminder → additional guidance.
/// Vertically scrollable; the bottom navigation stays fixed by the shell.
///
/// Visual language follows the eyye24.com website (see `AppColors`): white
/// surfaces, near-black type, red/coral primary, gradient/circle
/// decoration, cream + navy accents. Layout is an implementation PROPOSAL
/// based on docs/UI_UX_PLAN.md (Section B / Home flow), not a
/// client-approved design.
///
/// SOS has no backend yet: in demo mode the card opens the local SOS demo
/// flow (which sends nothing), otherwise it is an honest placeholder. The Quick
/// Actions (Special Ring, Lost Phone, Call, WhatsApp) and Safety Reminder
/// open their own screens, which are UI/local-state only — nothing here
/// performs a real emergency/alert/tracking operation. Safe Circle uses the
/// backend-loaded [familyProvider] state (no invented members); the Safety
/// Status module uses the real, local [locationConsentProvider] state (no
/// invented "Safe" live status); the Safety Reminder card reflects the
/// local [safetyReminderProvider] state.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  void _showComingNext(BuildContext context, String feature) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('$feature is coming next — not connected yet.')),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final family = ref.watch(familyProvider);
    final setupComplete =
        ref.watch(locationConsentProvider) == LocationConsentState.consented;
    final reminder = ref.watch(safetyReminderProvider);
    final demoMode = ref.watch(demoModeProvider);
    final sosLive = ref.watch(sosApiEnabledProvider);
    final primaryId = family.primaryGroup?.id;
    final demoMemberCount = !demoMode || primaryId == null
        ? 0
        : ref.watch(
            demoFamilyProvider.select((all) => all.membersOf(primaryId).length),
          );
    final unreadNotifications = ref.watch(
      notificationCenterProvider.select((s) => s.unreadCount),
    );
    // Only an SOS the server confirmed is still active, never just a record;
    // or the user's OWN SOS that the server has not said is over.
    final hasActiveSos =
        ref.watch(unreadActiveSosCountProvider) > 0 ||
        ref.watch(ownActiveSosProvider).isNotEmpty;

    return AppScaffold(
      showAppBar: false,
      body: SingleChildScrollView(
        padding: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HomeHeader(
                onProfileTap: () => context.go(RoutePaths.profile),
                onNotificationsTap: () =>
                    context.push(RoutePaths.notifications),
                unreadCount: unreadNotifications,
                hasActiveSos: hasActiveSos,
              ),
              const SizedBox(height: 20),
              // Re-checks the user's own SOS with the server on app resume
              // (no size of its own).
              const OwnSosResumeChecker(child: SizedBox.shrink()),
              // Your SOS / active SOS / "notifications are off": nothing
              // unless needed.
              const HomeAlertBanners(),

              const HomeHeroBanner(),
              const SizedBox(height: 16),

              // EYYE24_SOS_API on: the real SOS flow. Otherwise, demo mode:
              // the full SOS flow, which sends nothing; else the honest
              // "not connected" notice.
              HomeSosCard(
                statusLabel: sosLive
                    ? 'Alerts your Safe Circle'
                    : demoMode
                    ? 'Demo — no real alert is sent'
                    : 'Not connected yet',
                onPressed: sosLive || demoMode
                    ? () => context.push(RoutePaths.sos)
                    : () => _showComingNext(context, 'SOS alerts'),
              ),
              const SizedBox(height: 16),

              SafetyStatusSection(
                setupComplete: setupComplete,
                onContinueSetup: () =>
                    context.push(RoutePaths.locationPermission),
              ),
              const SizedBox(height: 32),

              SafeCircleSummaryCard(
                group: family.primaryGroup,
                demoMemberCount: demoMemberCount,
                isLoading: family.isListLoading,
                errorMessage: family.listError,
                onRetry: ref.read(familyProvider.notifier).loadFamilies,
                // The card is a one-family summary; "View all" opens the
                // Safe Circle tab, which lists every family.
                onViewAll: () => context.go(RoutePaths.safeCircle),
                onCreate: () => context.push(RoutePaths.familyCreate),
                onJoin: () => context.push(RoutePaths.familySetupJoin),
              ),
              const SizedBox(height: 32),

              Text('Quick Actions', style: AppTextStyles.titleLarge),
              const SizedBox(height: 12),
              // IntrinsicHeight (not a bare stretch) because a stretched Row
              // inside a scroll view would get unbounded height.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: QuickActionTile(
                        icon: Icons.campaign_rounded,
                        label: 'Special Ring',
                        subtitle: 'Find a device',
                        iconBackground: AppColors.primaryLight,
                        iconColor: AppColors.primary,
                        prominent: true,
                        onTap: () => context.push(RoutePaths.specialRing),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: QuickActionTile(
                        icon: Icons.phone_locked,
                        label: 'Lost Phone',
                        subtitle: 'Track your phone',
                        iconBackground: AppColors.navySoft,
                        iconColor: AppColors.navy,
                        prominent: true,
                        onTap: () => context.push(RoutePaths.lostPhone),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: QuickActionTile(
                        icon: Icons.call_rounded,
                        label: 'Call',
                        subtitle: 'Contact family',
                        iconBackground: AppColors.accentYellow,
                        iconColor: AppColors.navy,
                        onTap: () => context.push(RoutePaths.contactCall),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: QuickActionTile(
                        icon: Icons.chat_rounded,
                        label: 'WhatsApp',
                        subtitle: 'Message family',
                        iconBackground: AppColors.successSoft,
                        iconColor: AppColors.success,
                        onTap: () =>
                            context.push(RoutePaths.contactWhatsApp),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ScreenTimeEntryCard(
                isDemo: ref.watch(screenTimeUsesSampleDataProvider),
                onTap: () => context.push(RoutePaths.screenTime),
              ),
              const SizedBox(height: 32),

              SafetyReminderCard(
                reminder: reminder,
                onSetReminder: () => context.push(RoutePaths.safetyReminder),
              ),
              // Leads to the plans: Safe Circle admins only (hidden while
              // the role is unknown).
              if (ref.watch(planAccessProvider) == PlanAccess.admin) ...[
                const SizedBox(height: 16),
                SecuritySubscriptionEntryCard(
                  onTap: () =>
                      context.push(RoutePaths.securityUninstallProtection),
                ),
              ],
              const SizedBox(height: 32),

              const _StayPreparedSection(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Static, honest safety-hygiene tips — not live data, not a checklist tied
/// to any real backend state. Rendered on a deep-navy surface (the
/// website's dark contrast color) so it reads as distinct guidance.
class _StayPreparedSection extends StatelessWidget {
  const _StayPreparedSection();

  static const _tips = [
    'Keep your Safe Circle updated',
    'Review your emergency settings',
    'Keep location access enabled',
  ];

  @override
  Widget build(BuildContext context) {
    return AppCard(
      tone: AppCardTone.navy,
      radius: 28,
      padding: const EdgeInsets.all(22),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: -48,
            right: -48,
            child: BrandRing(
              size: 120,
              color: Colors.white.withValues(alpha: 0.08),
              strokeWidth: 14,
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Stay Prepared',
                style: AppTextStyles.titleLarge.copyWith(
                  color: AppColors.textOnDark,
                ),
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < _tips.length; i++) ...[
                if (i != 0) const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: AppColors.accentYellow,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _tips[i],
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textOnDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
