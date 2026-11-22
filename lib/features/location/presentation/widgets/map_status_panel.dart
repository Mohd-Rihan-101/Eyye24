import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../providers/location_providers.dart';
import '../providers/location_sharing_controller.dart';
import '../providers/location_sync_controller.dart';
import '../providers/location_tracking_controller.dart';
import '../utils/location_time.dart';
import '../utils/map_sharing_status.dart';
import '../utils/sync_status_text.dart';
import 'location_sharing_actions.dart';

/// The Map tab's compact status: this phone's tracking (with Start / Stop),
/// then GPS, permission, global sharing and this family's sharing as four
/// separate indicators — never merged into one claim. A warning appears
/// only when something stops this family from seeing new locations.
class MapStatusPanel extends ConsumerWidget {
  const MapStatusPanel({
    super.key,
    required this.familyId,
    required this.familyName,
  });

  final String familyId;
  final String familyName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracking = ref.watch(locationTrackingControllerProvider);
    final sharing = ref.watch(locationSharingControllerProvider);
    ref.watch(locationTickerProvider); // Keeps "sent X min ago" current.
    final sync = ref.watch(locationSyncControllerProvider);
    final lastSent = sync.lastSuccessAt;
    final now = ref.watch(locationClockProvider)();
    final controller = ref.read(locationTrackingControllerProvider.notifier);
    final status = MapSharingStatus.from(tracking, sharing.settings, familyId);

    final (icon, color, title, subtitle) = switch (status.tracking) {
      TrackingPhase.active => (
        Icons.share_location_rounded,
        AppColors.success,
        'Sharing live',
        // "Sent" only after the server acknowledged it.
        lastSent == null
            ? (sync.pendingCount > 0
                  ? 'Location saved — not sent yet'
                  : 'Waiting for the first GPS fix…')
            : 'Last sent ${formatUpdatedAgo(lastSent, now: now)}',
      ),
      TrackingPhase.paused => (
        Icons.pause_circle_outline_rounded,
        AppColors.warning,
        'Sharing paused',
        'Your circle sees your last known location.',
      ),
      TrackingPhase.onElsewhere => (
        Icons.phonelink_ring_rounded,
        AppColors.warning,
        'Not sharing from this phone',
        'Sharing is on for your account elsewhere.',
      ),
      TrackingPhase.off => (
        Icons.location_off_outlined,
        AppColors.textSecondary,
        'Not sharing',
        'Nothing is shared until you start.',
      ),
      TrackingPhase.checking => (
        Icons.location_searching_rounded,
        AppColors.textSecondary,
        'Checking…',
        'Loading your sharing status.',
      ),
      TrackingPhase.unknown => (
        Icons.cloud_off_rounded,
        AppColors.warning,
        'Status unavailable',
        tracking.statusError ?? 'Could not load your sharing status.',
      ),
    };

    final busy = tracking.isBusy || tracking.isLoadingStatus;
    final Widget action = switch (status.tracking) {
      TrackingPhase.active || TrackingPhase.paused => _ActionButton(
        label: 'Stop',
        destructive: true,
        busy: tracking.isBusy,
        onPressed: () => stopLocationSharing(context, ref),
      ),
      TrackingPhase.unknown => _ActionButton(
        label: 'Retry',
        busy: busy,
        onPressed: controller.refreshStatus,
      ),
      TrackingPhase.checking => const SizedBox.shrink(),
      _ => _ActionButton(
        label: 'Start',
        busy: busy,
        onPressed: () => startLocationSharing(context, ref),
      ),
    };

    final warning = _warning(context, ref, status);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                  ),
                  Text(
                    subtitle,
                    style: AppTextStyles.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            action,
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _gpsChip(status.device),
            _permissionChip(status.device),
            _StatusChip(
              key: const ValueKey('chip-global-sharing'),
              icon: Icons.public_rounded,
              label: switch (status.globalSharing) {
                true => 'Sharing on',
                false => 'Sharing off',
                null => 'Sharing —',
              },
              ok: status.globalSharing,
            ),
            _StatusChip(
              key: const ValueKey('chip-family-sharing'),
              icon: Icons.groups_rounded,
              label: switch (status.familySharing) {
                true => 'Visible to this family',
                false => 'Hidden from this family',
                null => 'Family sharing —',
              },
              ok: status.familySharing,
            ),
          ],
        ),
        if (warning != null) ...[const SizedBox(height: 10), warning],
        if (syncLine(sync) case final line?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              key: const ValueKey('sync-status'),
              children: [
                Icon(line.$1, size: 16, color: line.$3),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    line.$2,
                    style: AppTextStyles.bodySmall.copyWith(color: line.$3),
                  ),
                ),
              ],
            ),
          ),
        if (tracking.actionError ?? tracking.uploadError case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error,
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
            ),
          ),
      ],
    );
  }

  Widget? _warning(
    BuildContext context,
    WidgetRef ref,
    MapSharingStatus status,
  ) {
    final controller = ref.read(locationTrackingControllerProvider.notifier);
    if (status.hiddenFromThisFamily) {
      final reason = status.globalSharing == false
          ? '"Share my location" is off'
          : 'sharing with this family is off';
      return _WarningBox(
        message: '$familyName can\'t see your new location: $reason.',
        actionLabel: 'Sharing settings',
        onAction: () => context.push(RoutePaths.settingsLocation),
      );
    }
    if (status.tracking != TrackingPhase.paused) return null;
    return switch (status.device) {
      DeviceLocationState.gpsOff => _WarningBox(
        message: 'Location (GPS) is turned off on this phone.',
        actionLabel: 'Turn on location',
        onAction: controller.openLocationSettings,
      ),
      DeviceLocationState.permissionDenied => _WarningBox(
        message: 'EYYE24 no longer has location permission.',
        actionLabel: 'Allow in settings',
        onAction: controller.openAppSettings,
      ),
      DeviceLocationState.settingsBlocked => _WarningBox(
        message:
            'Location is on, but this phone\'s location settings are blocking '
            'updates. Turn on "Google Location Accuracy".',
        actionLabel: 'Location settings',
        onAction: controller.openLocationSettings,
      ),
      _ => _WarningBox(
        message: 'Sharing stopped on this phone.',
        actionLabel: 'Check again',
        onAction: controller.recheckAccess,
      ),
    };
  }

  static Widget _gpsChip(DeviceLocationState device) => _StatusChip(
    key: const ValueKey('chip-gps'),
    icon: Icons.gps_fixed_rounded,
    label: switch (device) {
      DeviceLocationState.gpsOff => 'GPS off',
      DeviceLocationState.settingsBlocked => 'GPS blocked',
      DeviceLocationState.unknown => 'GPS —',
      _ => 'GPS on',
    },
    ok: switch (device) {
      DeviceLocationState.gpsOff ||
      DeviceLocationState.settingsBlocked => false,
      DeviceLocationState.unknown => null,
      _ => true,
    },
  );

  /// Permission can only be read while location services are on.
  static Widget _permissionChip(DeviceLocationState device) => _StatusChip(
    key: const ValueKey('chip-permission'),
    icon: Icons.verified_user_outlined,
    label: switch (device) {
      DeviceLocationState.ready ||
      DeviceLocationState.settingsBlocked => 'Precise',
      DeviceLocationState.approximateOnly => 'Approximate only',
      DeviceLocationState.permissionDenied => 'Permission denied',
      _ => 'Permission —',
    },
    ok: switch (device) {
      DeviceLocationState.ready || DeviceLocationState.settingsBlocked => true,
      DeviceLocationState.approximateOnly ||
      DeviceLocationState.permissionDenied => false,
      _ => null,
    },
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool busy;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? AppColors.error : AppColors.primary;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: AppColors.textOnPrimary,
        minimumSize: const Size(72, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        visualDensity: VisualDensity.compact,
      ),
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    super.key,
    required this.icon,
    required this.label,
    required this.ok,
  });

  final IconData icon;
  final String label;

  /// Green when true, amber when false, grey when unknown.
  final bool? ok;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (ok) {
      true => (AppColors.success, AppColors.successSoft),
      false => (AppColors.warning, AppColors.warningSoft),
      null => (AppColors.textSecondary, AppColors.surfaceAlt),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.bodySmall.copyWith(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _WarningBox extends StatelessWidget {
  const _WarningBox({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 2),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      // Message first, action underneath: fits narrow phones and large
      // text without squeezing either.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.visibility_off_outlined,
                  size: 18,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onAction, child: Text(actionLabel)),
          ),
        ],
      ),
    );
  }
}
