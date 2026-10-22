import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../notifications/domain/push_message.dart';
import '../../../notifications/presentation/providers/push_notification_controller.dart';

/// App Permissions: what EYYE24 can access on this device.
///
/// A status is shown as a fact only where the app can actually read it
/// (notifications). For everything else the row says how the permission is
/// used and whether the feature that needs it is built yet — it never
/// reports "Allowed"/"Denied" that the app has no way to know.
class PermissionsScreen extends ConsumerWidget {
  const PermissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifications = ref.watch(
      pushNotificationControllerProvider.select((s) => s.permission),
    );
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      _ => 'this device',
    };

    return AppScaffold(
      title: 'App permissions',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SettingsSection(
            title: 'In use',
            children: [
              SettingsTile(
                icon: Icons.notifications_none_rounded,
                title: 'Notifications',
                subtitle: 'Family invitations and SOS alerts',
                trailing: _Status(
                  switch (notifications) {
                    PushPermissionStatus.granted ||
                    PushPermissionStatus.provisional => 'Allowed',
                    PushPermissionStatus.denied => 'Not allowed',
                    PushPermissionStatus.notDetermined => 'Not asked',
                  },
                  positive: notifications.canShowNotifications,
                ),
              ),
              const SettingsTile(
                icon: Icons.photo_library_outlined,
                title: 'Photos',
                subtitle: 'Only when you choose a profile photo',
                trailing: _Status('Asked when used'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const SettingsSection(
            title: 'Needed by upcoming features',
            children: [
              SettingsTile(
                icon: Icons.location_on_outlined,
                title: 'Location',
                subtitle: 'Live location for your Safe Circle and SOS',
                trailing: _Status('Not requested'),
              ),
              SettingsTile(
                icon: Icons.contacts_outlined,
                title: 'Contacts',
                subtitle: 'Picking family members to invite',
                trailing: _Status('Not requested'),
              ),
              SettingsTile(
                icon: Icons.call_outlined,
                title: 'Phone',
                subtitle: 'Calling a family member from the app',
                trailing: _Status('Not requested'),
              ),
              SettingsTile(
                icon: Icons.battery_charging_full_rounded,
                title: 'Battery optimisation',
                subtitle: 'Reliable background tracking and Special Ring',
                trailing: _Status('Not requested'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AppNotice(
            message:
                'Permissions are granted and removed in your $platform '
                'settings (Apps → EYYE24 → Permissions). EYYE24 does not '
                'request the permissions marked "Not requested" in this '
                'build.',
          ),
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.label, {this.positive = false});

  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    // Width-capped so a long status wraps instead of squeezing the title
    // off a narrow screen.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 96),
      child: Text(
        label,
        textAlign: TextAlign.end,
        style: AppTextStyles.bodySmall.copyWith(
          fontWeight: FontWeight.w600,
          color: positive ? AppColors.success : AppColors.textSecondary,
        ),
      ),
    );
  }
}
