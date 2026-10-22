import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../domain/safety_device.dart';

extension SafetyDeviceTypeIcon on SafetyDeviceType {
  IconData get icon => switch (this) {
    SafetyDeviceType.phone => Icons.smartphone_rounded,
    SafetyDeviceType.tablet => Icons.tablet_android_rounded,
    SafetyDeviceType.watch => Icons.watch_rounded,
  };
}

/// Icon + short text, the small metadata unit on device cards.
class DeviceMeta extends StatelessWidget {
  const DeviceMeta({
    super.key,
    required this.icon,
    required this.label,
    this.color = AppColors.textSecondary,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(fontSize: 12, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Green "Online" / muted "Offline" indicator.
class DeviceStatusLabel extends StatelessWidget {
  const DeviceStatusLabel({super.key, required this.isOnline});

  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final color = isOnline ? AppColors.success : AppColors.textSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          isOnline ? 'Online' : 'Offline',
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

/// Battery level; turns to the warning color when low.
class DeviceBatteryMeta extends StatelessWidget {
  const DeviceBatteryMeta({super.key, required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    final low = percent <= 15;
    return DeviceMeta(
      icon: low ? Icons.battery_alert_rounded : Icons.battery_std_rounded,
      label: '$percent%',
      color: low ? AppColors.warning : AppColors.textSecondary,
    );
  }
}

/// Selectable device row: type icon, name, status, last seen and battery.
class DeviceCard extends StatelessWidget {
  const DeviceCard({
    super.key,
    required this.device,
    required this.selected,
    required this.onTap,
  });

  final SafetyDevice device;
  final bool selected;

  /// Null disables selection (e.g. while another device is ringing).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: AppCard(
        tone: selected ? AppCardTone.blush : AppCardTone.surface,
        radius: 20,
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          children: [
            AppIconBadge(
              icon: device.type.icon,
              background: selected ? AppColors.surface : AppColors.navySoft,
              foreground: selected ? AppColors.primary : AppColors.navy,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    device.name,
                    style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    device.type.label,
                    style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      DeviceStatusLabel(isOnline: device.isOnline),
                      DeviceMeta(
                        icon: Icons.schedule_rounded,
                        label: device.lastSeen,
                      ),
                      if (device.batteryPercent != null)
                        DeviceBatteryMeta(percent: device.batteryPercent!),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 22,
              color: selected ? AppColors.primary : AppColors.borderStrong,
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft expanding ring behind an icon — the local "ringing" indicator.
class RingingPulse extends StatefulWidget {
  const RingingPulse({super.key, this.size = 20});

  final double size;

  @override
  State<RingingPulse> createState() => _RingingPulseState();
}

class _RingingPulseState extends State<RingingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => Transform.scale(
              scale: 1 + _controller.value * 0.9,
              child: Opacity(opacity: 1 - _controller.value, child: child),
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary.withValues(alpha: 0.25),
              ),
            ),
          ),
          Icon(
            Icons.notifications_active_rounded,
            size: widget.size,
            color: AppColors.primary,
          ),
        ],
      ),
    );
  }
}
