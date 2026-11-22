import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_screen_intro.dart';
import '../../../notifications/domain/registered_device.dart';
import '../providers/registered_devices_controller.dart';
import '../utils/last_seen_time.dart';

/// Lost Phone with `EYYE24_DEVICE_LIST_API` on: the devices registered to
/// the signed-in user's account, from `GET /devices`.
///
/// Shows only what the backend reports. There is no online-status field, so
/// a device is shown as Active / Inactive (`is_active`), never "Online".
/// Ringing and location tracking are not connected: their buttons are
/// disabled and say so.
class RegisteredDevicesView extends ConsumerWidget {
  const RegisteredDevicesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(registeredDevicesProvider);
    final controller = ref.read(registeredDevicesProvider.notifier);

    return AppScaffold(
      title: 'Lost Phone',
      body: RefreshIndicator(
        onRefresh: controller.load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            const AppScreenIntro(
              icon: Icons.phone_locked,
              iconBackground: AppColors.navySoft,
              iconColor: AppColors.navy,
              message:
                  'The devices registered to your account. A device is added '
                  'when you sign in on it.',
            ),
            const SizedBox(height: 16),
            const AppNotice(
              message:
                  'Ringing and location tracking are not available yet — no '
                  'device is contacted from this screen.',
            ),
            const SizedBox(height: 24),
            ..._content(state, controller),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    RegisteredDevicesState state,
    RegisteredDevicesController controller,
  ) {
    if (!state.hasLoaded) {
      if (state.error != null) {
        return [AppErrorView(message: state.error!, onRetry: controller.load)];
      }
      return const [
        Padding(padding: EdgeInsets.symmetric(vertical: 32), child: AppLoader()),
      ];
    }
    if (state.devices.isEmpty) {
      return const [
        AppFeaturePlaceholder(
          icon: Icons.phonelink_erase_rounded,
          title: 'No device found',
          message:
              'No devices are registered to your account yet. Devices you '
              'sign in on will appear here.',
          badgeLabel: null,
        ),
      ];
    }
    return [
      if (state.error != null) ...[
        AppNotice(
          tone: AppCardTone.warning,
          icon: Icons.error_outline_rounded,
          message: state.error!,
        ),
        AppButton(
          label: 'Retry',
          variant: AppButtonVariant.text,
          onPressed: controller.load,
        ),
        const SizedBox(height: 8),
      ],
      Text('Your devices', style: AppTextStyles.titleMedium),
      const SizedBox(height: 12),
      for (final device in state.devices) ...[
        RegisteredDeviceCard(
          device: device,
          isThisDevice: device.id == state.thisDeviceId,
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 10),
      const AppButton(
        label: 'Track Location',
        icon: Icons.my_location_rounded,
        onPressed: null,
      ),
      const SizedBox(height: 12),
      const AppButton(
        label: 'Ring Phone',
        icon: Icons.campaign_rounded,
        variant: AppButtonVariant.outlined,
        onPressed: null,
      ),
      const SizedBox(height: 8),
      Text(
        'Not available yet: tracking and ringing are not connected.',
        textAlign: TextAlign.center,
        style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
      ),
    ];
  }
}

/// One registered device: name, platform and app version, its `is_active`
/// status and when it was last seen.
class RegisteredDeviceCard extends StatelessWidget {
  const RegisteredDeviceCard({
    super.key,
    required this.device,
    required this.isThisDevice,
  });

  final RegisteredDevice device;
  final bool isThisDevice;

  @override
  Widget build(BuildContext context) {
    final platform = platformLabel(device.platform);
    final version = device.appVersion;
    final lastSeen = device.lastSeenAt;
    return AppCard(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconBadge(
                icon: device.platform == 'ios'
                    ? Icons.phone_iphone_rounded
                    : Icons.smartphone_rounded,
                background: AppColors.navySoft,
                foreground: AppColors.navy,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.deviceName ??
                          (device.platform == null
                              ? 'Unknown device'
                              : '$platform device'),
                      style: AppTextStyles.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      version == null ? platform : '$platform · App $version',
                      style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DeviceActivityLabel(isActive: device.isActive),
            ],
          ),
          if (isThisDevice) ...[
            const SizedBox(height: 10),
            const AppBadge(label: 'This device'),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Text('Last seen', style: AppTextStyles.bodySmall),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  lastSeen == null ? 'Not reported' : formatLastSeen(lastSeen),
                  textAlign: TextAlign.end,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Active" / "Inactive" from `is_active`, or "Status unknown" when the
/// backend did not report it. Deliberately not "Online": the backend has no
/// online-status field.
class DeviceActivityLabel extends StatelessWidget {
  const DeviceActivityLabel({super.key, required this.isActive});

  final bool? isActive;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (isActive) {
      true => ('Active', AppColors.success),
      false => ('Inactive', AppColors.textSecondary),
      null => ('Status unknown', AppColors.textSecondary),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: isActive == true ? color : null,
            border: Border.all(color: color, width: 1.5),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}

String platformLabel(String? platform) => switch (platform) {
  'android' => 'Android',
  'ios' => 'iOS',
  null => 'Unknown platform',
  final other => other,
};
