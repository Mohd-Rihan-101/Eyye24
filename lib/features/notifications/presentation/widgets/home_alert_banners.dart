import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../data/local_notification_presenter.dart';
import '../../domain/push_message.dart';
import '../providers/inbox_sos_status_controller.dart';
import '../providers/notification_center_controller.dart';
import '../providers/push_notification_controller.dart';
import '../providers/push_notification_state.dart';

/// The two small Home banners, shown only when there is something to act
/// on; otherwise nothing at all. Neither blocks Home: they sit in the
/// scrolling content and can be ignored.
///
///  * **Active SOS**: the newest unread inbox SOS whose alert the server
///    confirmed is still active (the same check as the Home bell, see
///    [unreadActiveSosProvider]). Gone once it is resolved or read. A tap
///    marks that record read (the user tapped it) and opens the existing
///    SOS alert screen; acknowledging stays a button there.
///  * **Notifications are off**: this phone cannot show or receive alerts
///    ([PushNotificationState.hasDeliveryProblem]). A tap opens Settings ›
///    Notifications, which shows the details and the fixes.
class HomeAlertBanners extends ConsumerWidget {
  const HomeAlertBanners({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(unreadActiveSosProvider);
    final push = ref.watch(pushNotificationControllerProvider);
    final problem = push.hasDeliveryProblem ? _problemText(push) : null;
    if (active.isEmpty && problem == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (active.isNotEmpty)
            _Banner(
              key: const ValueKey('home-active-sos-banner'),
              icon: Icons.sos_rounded,
              background: AppColors.sosEmergency,
              foreground: AppColors.textOnPrimary,
              title: active.length == 1
                  ? 'Active emergency alert'
                  : '${active.length} active emergency alerts',
              message: 'A Safe Circle member needs help. Tap to open.',
              onTap: () {
                final newest = active.first;
                ref
                    .read(notificationCenterProvider.notifier)
                    .markRead(newest.record.id);
                context.push(
                  RoutePaths.sosAlertFor(
                    newest.alert.familyId,
                    newest.alert.sosId,
                  ),
                );
              },
            ),
          if (active.isNotEmpty && problem != null) const SizedBox(height: 10),
          if (problem != null)
            _Banner(
              key: const ValueKey('home-notifications-off-banner'),
              icon: Icons.notifications_off_outlined,
              background: AppColors.warningSoft,
              foreground: AppColors.textPrimary,
              iconColor: AppColors.warning,
              title: 'You may miss SOS alerts',
              message: problem,
              onTap: () => context.push(RoutePaths.settingsNotifications),
            ),
        ],
      ),
    );
  }

  /// Fixed text for the most important problem.
  static String _problemText(PushNotificationState push) {
    if (push.permission == PushPermissionStatus.denied ||
        push.appNotificationsEnabled == false) {
      return 'Notifications are off for EYYE24, so SOS alerts from your '
          'Safe Circle cannot be shown. Tap to fix.';
    }
    if (push.sosChannel == SosChannelCheck.blocked) {
      return 'SOS alerts are turned off in this phone\'s settings. Tap to '
          'fix.';
    }
    return 'This phone is not registered for alerts yet. Tap to try again.';
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.title,
    required this.message,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final Color? iconColor;
  final String title;
  final String message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return Semantics(
      button: true,
      label: '$title. $message',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: background,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: iconColor ?? foreground, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.titleMedium.copyWith(
                          color: foreground,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        message,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: foreground,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
