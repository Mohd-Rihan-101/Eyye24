import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_screen_intro.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../special_ring/domain/safety_device.dart';
import '../../../special_ring/presentation/providers/devices_provider.dart';
import '../../../special_ring/presentation/widgets/device_widgets.dart';
import '../widgets/registered_devices_view.dart';

/// Local "Track Location" lifecycle for the selected device.
enum _TrackPhase { idle, locating, updated, unreachable }

/// Lost Phone: pick a device, see its last known location, track or ring it.
///
/// UI/local state only — no tracking or ring API exists yet. Devices and
/// their locations are sample data ([devicesProvider]); "Track Location"
/// and "Ring Phone" only change state on this screen, and the copy says so.
/// There is no map component in the app yet, so the location is shown as a
/// labelled panel rather than a fake map.
///
/// With `EYYE24_DEVICE_LIST_API` on, the screen instead lists the user's
/// real registered devices ([RegisteredDevicesView], `GET /devices`); the
/// sample preview below is then not shown.
class LostPhoneScreen extends ConsumerStatefulWidget {
  const LostPhoneScreen({super.key});

  @override
  ConsumerState<LostPhoneScreen> createState() => _LostPhoneScreenState();
}

class _LostPhoneScreenState extends ConsumerState<LostPhoneScreen> {
  String? _selectedId;
  _TrackPhase _track = _TrackPhase.idle;
  bool _ringing = false;
  Timer? _trackTimer;

  @override
  void dispose() {
    _trackTimer?.cancel();
    super.dispose();
  }

  void _select(SafetyDevice device) {
    _trackTimer?.cancel();
    setState(() {
      _selectedId = device.id;
      _track = _TrackPhase.idle;
      _ringing = false;
    });
  }

  void _trackLocation(SafetyDevice device) {
    setState(() => _track = _TrackPhase.locating);
    // Short local transition only — no network call is made.
    _trackTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(
        () => _track = device.isOnline
            ? _TrackPhase.updated
            : _TrackPhase.unreachable,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(deviceListApiEnabledProvider)) {
      return const RegisteredDevicesView();
    }
    final devices = ref.watch(devicesProvider);

    if (devices.isEmpty) {
      return const AppScaffold(
        title: 'Lost Phone',
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: AppFeaturePlaceholder(
              icon: Icons.phonelink_erase_rounded,
              title: 'No device found',
              message:
                  'There are no devices to locate yet. Devices linked to '
                  'your account will appear here.',
              badgeLabel: null,
            ),
          ),
        ),
      );
    }

    final selected = devices.where((d) => d.id == _selectedId).firstOrNull;

    return AppScaffold(
      title: 'Lost Phone',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppScreenIntro(
              icon: Icons.phone_locked,
              iconBackground: AppColors.navySoft,
              iconColor: AppColors.navy,
              message:
                  'See where a missing device was last seen, refresh its '
                  'location, or ring it to help you recover it.',
            ),
            const SizedBox(height: 16),
            const AppNotice(
              message:
                  'Preview with sample devices. Tracking and ringing are shown '
                  'on this screen only — no device is contacted yet.',
            ),
            const SizedBox(height: 24),
            Text('Choose a device', style: AppTextStyles.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final device in devices)
                  AppSelectableChip(
                    label: device.name,
                    selected: device.id == _selectedId,
                    onTap: () => _select(device),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            if (selected == null)
              const _NoSelectionCard()
            else ...[
              _SelectedDeviceCard(
                device: selected,
                locationRefreshed: _track == _TrackPhase.updated,
              ),
              const SizedBox(height: 12),
              ..._statusNotices(selected),
              const SizedBox(height: 4),
              AppButton(
                label: _track == _TrackPhase.updated
                    ? 'Refresh Location'
                    : 'Track Location',
                icon: Icons.my_location_rounded,
                isLoading: _track == _TrackPhase.locating,
                onPressed: () => _trackLocation(selected),
              ),
              const SizedBox(height: 12),
              AppButton(
                label: _ringing ? 'Stop Ringing' : 'Ring Phone',
                icon: _ringing
                    ? Icons.notifications_off_rounded
                    : Icons.campaign_rounded,
                variant: AppButtonVariant.outlined,
                onPressed: selected.isOnline
                    ? () => setState(() => _ringing = !_ringing)
                    : null,
              ),
              if (!selected.isOnline) ...[
                const SizedBox(height: 8),
                Text(
                  'Ringing is available when the device is online.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _statusNotices(SafetyDevice device) => [
    if (_track == _TrackPhase.updated)
      const Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: AppNotice(
          tone: AppCardTone.success,
          icon: Icons.check_circle_rounded,
          message: 'Location updated (preview).',
        ),
      ),
    if (_track == _TrackPhase.unreachable)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: AppNotice(
          tone: AppCardTone.warning,
          icon: Icons.wifi_off_rounded,
          message:
              "Couldn't reach ${device.name} — it is offline. Showing its "
              'last known location.',
        ),
      ),
    if (_ringing)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: AppNotice(
          tone: AppCardTone.blush,
          leading: const RingingPulse(),
          message: 'Ringing ${device.name} (preview)',
        ),
      ),
  ];
}

class _NoSelectionCard extends StatelessWidget {
  const _NoSelectionCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 20,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          const AppIconBadge(
            icon: Icons.touch_app_rounded,
            background: AppColors.surfaceAlt,
            foreground: AppColors.textSecondary,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Select a device above to see its last known location.',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectedDeviceCard extends StatelessWidget {
  const _SelectedDeviceCard({
    required this.device,
    required this.locationRefreshed,
  });

  final SafetyDevice device;
  final bool locationRefreshed;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIconBadge(
                icon: device.type.icon,
                background: AppColors.navySoft,
                foreground: AppColors.navy,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      style: AppTextStyles.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.type.label,
                      style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DeviceStatusLabel(isOnline: device.isOnline),
            ],
          ),
          const SizedBox(height: 14),
          _LocationPanel(location: device.lastKnownLocation),
          const SizedBox(height: 14),
          _InfoRow(
            icon: Icons.schedule_rounded,
            label: 'Last seen',
            value: locationRefreshed ? 'Just now' : device.lastSeen,
          ),
          if (device.batteryPercent != null) ...[
            const SizedBox(height: 10),
            _InfoRow(
              icon: device.batteryPercent! <= 15
                  ? Icons.battery_alert_rounded
                  : Icons.battery_std_rounded,
              label: 'Battery',
              value: '${device.batteryPercent}%',
              valueColor: device.batteryPercent! <= 15
                  ? AppColors.warning
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

/// Last known location shown as a labelled panel (no map component exists
/// in the app yet, so this deliberately isn't a fake map).
class _LocationPanel extends StatelessWidget {
  const _LocationPanel({required this.location});

  final String? location;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const AppIconBadge(
            icon: Icons.location_on_rounded,
            size: AppIconBadgeSize.small,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('LAST KNOWN LOCATION', style: AppTextStyles.labelSmall),
                const SizedBox(height: 3),
                Text(
                  location ?? 'Not available yet',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.textSecondary),
        const SizedBox(width: 10),
        Text(label, style: AppTextStyles.bodySmall),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}
