import 'package:flutter/foundation.dart' show kDebugMode; // TEMPORARY debug FCM token
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../../notifications/data/local_notification_presenter.dart';
import '../../../notifications/domain/push_message.dart';
import '../../../notifications/presentation/providers/push_notification_controller.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../notifications/presentation/providers/push_notification_state.dart';
import '../../../notifications/presentation/providers/server_notification_preferences_controller.dart';
import '../../../notifications/presentation/utils/notification_time.dart';
import '../../../notifications/presentation/widgets/debug_fcm_token_tile.dart'; // TEMPORARY
import '../../../safety_reminder/presentation/widgets/safety_alert_settings_section.dart';
import '../providers/app_preferences_controller.dart';

/// Notification Preferences (docs/UI_UX_PLAN.md, Flow 13).
///
/// Two separate things are shown and never mixed up:
///  * the real state of this device — the OS notification permission and
///    whether the push token is registered — read from
///    [pushNotificationControllerProvider];
///  * the user's category preferences. Saved on this device only, unless
///    the preferences API is on (`notificationPreferencesRemoteDataSourceProvider`):
///    then the categories with a [NotificationPreference.serverKey] show and
///    save the server's value (shown only once the server confirms it), and
///    the others stay on this device. The screen says which is which.
class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final push = ref.watch(pushNotificationControllerProvider);
    final preferences = ref.watch(appPreferencesProvider);
    final controller = ref.read(appPreferencesProvider.notifier);
    final serverMode =
        ref.watch(notificationPreferencesRemoteDataSourceProvider) != null;
    final server = serverMode
        ? ref.watch(serverNotificationPreferencesProvider)
        : const ServerNotificationPreferencesState();

    Widget toggle(
      NotificationPreference preference, {
      required IconData icon,
      required String title,
      required String subtitle,
      Color background = AppColors.navySoft,
      Color color = AppColors.navy,
    }) {
      final key = serverMode ? preference.serverKey : null;
      if (key == null) {
        return SettingsSwitchTile(
          icon: icon,
          title: title,
          subtitle: subtitle,
          iconBackground: background,
          iconColor: color,
          value: preferences.isEnabled(preference),
          onChanged: (value) => controller.setNotification(preference, value),
        );
      }
      // Synced with the server: its value only, never the local one.
      final serverValue = server.values?[key];
      return SettingsSwitchTile(
        icon: icon,
        title: title,
        subtitle: serverValue != null
            ? subtitle
            : server.isLoading
            ? 'Loading from your account…'
            : 'Not available from the server',
        iconBackground: background,
        iconColor: color,
        value: serverValue ?? false,
        onChanged: serverValue == null || server.isSaving
            ? null
            : (value) => ref
                  .read(serverNotificationPreferencesProvider.notifier)
                  .setEnabled(key, value),
      );
    }

    return AppScaffold(
      title: 'Notifications',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SettingsSection(
            title: 'This device',
            children: [
              SettingsTile(
                icon: Icons.notifications_active_outlined,
                title: 'System permission',
                subtitle: _permissionLabel(push.permission),
              ),
              SettingsTile(
                icon: Icons.cloud_sync_outlined,
                title: 'Delivery to this device',
                subtitle: _deliveryLabel(push.tokenSync),
              ),
              // Notification status (F6): read-only checks of this phone.
              // The token itself is never shown — only whether one exists.
              SettingsTile(
                icon: Icons.phone_android_outlined,
                title: 'Android notifications for EYYE24',
                subtitle: switch (push.appNotificationsEnabled) {
                  true => 'On',
                  false => 'Off',
                  null => 'Not checked',
                },
              ),
              SettingsTile(
                icon: Icons.sos_rounded,
                title: 'SOS alert sound (channel)',
                subtitle: switch (push.sosChannel) {
                  SosChannelCheck.ok => 'On',
                  SosChannelCheck.blocked => 'Turned off in phone settings',
                  SosChannelCheck.missing => 'Not set up yet — reopen EYYE24',
                  SosChannelCheck.unknown => 'Not checked',
                },
              ),
              SettingsTile(
                icon: Icons.key_outlined,
                title: 'Notification token',
                subtitle: switch (push.hasToken) {
                  true => 'Present on this phone',
                  false => 'Missing',
                  null => 'Not checked',
                },
              ),
              SettingsTile(
                icon: Icons.history_rounded,
                title: 'Last registered with the server',
                subtitle: push.lastRegisteredAt == null
                    ? 'Not recorded on this phone'
                    : formatNotificationTime(push.lastRegisteredAt!.toLocal()),
              ),
              // TEMPORARY debug-only FCM token viewer — see the file header.
              if (kDebugMode) const DebugFcmTokenTile(),
            ],
          ),
          const _DeliveryHealthRefresher(),
          const SizedBox(height: 12),
          AppButton(
            key: const ValueKey('notification-register-again'),
            label: 'Register again',
            variant: AppButtonVariant.outlined,
            isLoading: push.isRegistering,
            onPressed: push.isRegistering
                ? null
                : () => ref
                      .read(pushNotificationControllerProvider.notifier)
                      .registerAgain(),
          ),
          const SizedBox(height: 8),
          AppButton(
            key: const ValueKey('notification-test-sos'),
            label: 'Show a test SOS notification',
            variant: AppButtonVariant.outlined,
            onPressed: () async {
              await ref
                  .read(pushNotificationControllerProvider.notifier)
                  .showTestSosNotification();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Test shown on this phone only. Nobody was alerted.',
                    ),
                  ),
                );
            },
          ),
          if (push.hasDeliveryProblem) ...[
            const SizedBox(height: 8),
            AppButton(
              key: const ValueKey('notification-open-app-settings'),
              label: 'Open app settings',
              variant: AppButtonVariant.outlined,
              onPressed: () =>
                  ref.read(deviceLocationServiceProvider).openAppSettings(),
            ),
          ],
          if (push.permission == PushPermissionStatus.denied) ...[
            const SizedBox(height: 10),
            const AppNotice(
              tone: AppCardTone.warning,
              message:
                  'Notifications are turned off for EYYE24 in your device '
                  'settings. Turn them on there to see alerts — the switches '
                  'below cannot change a system permission.',
            ),
          ],
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Notify me about',
            children: [
              toggle(
                NotificationPreference.sosAlerts,
                icon: Icons.sos_rounded,
                title: 'SOS alerts',
                subtitle: 'Emergency alerts from your Safe Circle',
                background: AppColors.sosEmergencyBackground,
                color: AppColors.sosEmergency,
              ),
              toggle(
                NotificationPreference.familyInvitations,
                icon: Icons.group_add_rounded,
                title: 'Family invitations',
                subtitle: 'When someone invites you to a Safe Circle',
                background: AppColors.primaryLight,
                color: AppColors.primary,
              ),
              toggle(
                NotificationPreference.safetyReminders,
                icon: Icons.alarm_rounded,
                title: 'Safety reminders',
                subtitle: 'Check-in prompts',
                background: AppColors.warningSoft,
                color: AppColors.warning,
              ),
              toggle(
                NotificationPreference.general,
                icon: Icons.notifications_rounded,
                title: 'General updates',
                subtitle: 'Account and app updates',
              ),
            ],
          ),
          if (!preferences.isEnabled(NotificationPreference.sosAlerts)) ...[
            const SizedBox(height: 10),
            const AppNotice(
              tone: AppCardTone.warning,
              icon: Icons.warning_amber_rounded,
              message:
                  'SOS alerts are switched off. You may miss an emergency '
                  'alert from a family member.',
            ),
          ],
          if (serverMode && server.error != null) ...[
            const SizedBox(height: 10),
            AppNotice(
              key: const ValueKey('server-preferences-error'),
              tone: AppCardTone.warning,
              icon: Icons.error_outline_rounded,
              message: server.error!,
            ),
            if (server.values == null && !server.isLoading)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => ref
                      .read(serverNotificationPreferencesProvider.notifier)
                      .load(),
                  child: const Text('Retry'),
                ),
              ),
          ],
          const SizedBox(height: 10),
          AppNotice(
            message: serverMode
                ? 'Family invitations and Safety reminders are saved to your '
                      'account. SOS alerts and General updates are saved on '
                      'this device only and do not change which '
                      'notifications are sent to you.'
                : 'These preferences are saved on this device only. Until '
                      'they are synced with the server, switching a category '
                      'off does not stop those notifications from arriving.',
          ),
          // Only the switches the server offers; nothing when there are none.
          const SafetyAlertSettingsSection(),
          const SizedBox(height: 20),
          SettingsSection(
            children: [
              SettingsTile(
                icon: Icons.inbox_outlined,
                title: 'Open Notification Center',
                onTap: () => context.push(RoutePaths.notifications),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _permissionLabel(PushPermissionStatus status) => switch (status) {
  PushPermissionStatus.granted => 'Allowed',
  PushPermissionStatus.provisional => 'Allowed (delivered quietly)',
  PushPermissionStatus.denied => 'Not allowed',
  PushPermissionStatus.notDetermined => 'Not requested yet',
};

String _deliveryLabel(DeviceTokenSyncStatus status) => switch (status) {
  DeviceTokenSyncStatus.registered => 'This device is registered',
  DeviceTokenSyncStatus.awaitingBackendContract =>
    'Not active yet — waiting for server support',
  DeviceTokenSyncStatus.failed =>
    'Could not register this device — it will retry',
  DeviceTokenSyncStatus.idle => 'Not set up yet',
};

/// Re-reads the phone's notification settings each time this screen opens
/// (the user may just have changed them). No prompt, no server call.
class _DeliveryHealthRefresher extends ConsumerStatefulWidget {
  const _DeliveryHealthRefresher();

  @override
  ConsumerState<_DeliveryHealthRefresher> createState() =>
      _DeliveryHealthRefresherState();
}

class _DeliveryHealthRefresherState
    extends ConsumerState<_DeliveryHealthRefresher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(pushNotificationControllerProvider.notifier).refreshDeliveryHealth();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
