import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/location_access.dart';
import '../providers/location_providers.dart';
import '../providers/location_sync_controller.dart';
import '../providers/location_sync_state.dart';
import '../providers/location_tracking_controller.dart';
import '../providers/location_tracking_state.dart';
import '../utils/location_time.dart';
import '../utils/sync_status_text.dart';
import 'location_sharing_actions.dart';

/// The in-app tracking indicator: whether this phone is sharing its live
/// location right now, when it last sent one, and the one-tap Start / Stop
/// sharing action. Used on the Map tab and in Location settings.
class TrackingStatusCard extends ConsumerWidget {
  const TrackingStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracking = ref.watch(locationTrackingControllerProvider);
    ref.watch(locationTickerProvider); // Keeps "Last sent … ago" current.
    final sync = ref.watch(locationSyncControllerProvider);
    final now = ref.watch(locationClockProvider)();
    final controller = ref.read(locationTrackingControllerProvider.notifier);

    final (tone, icon, title, detail) = _describe(tracking, sync, now);
    final onDark = tone == AppCardTone.navy;

    return AppCard(
      tone: tone,
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: 22,
                color: onDark ? AppColors.textOnDark : AppColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontSize: 15.5,
                        color: onDark ? AppColors.textOnDark : null,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: AppTextStyles.bodySmall.copyWith(
                        height: 1.4,
                        color: onDark ? AppColors.textOnDarkMuted : null,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (tracking.actionError case final error?) ...[
            const SizedBox(height: 10),
            Text(
              error,
              style: AppTextStyles.bodySmall.copyWith(
                color: onDark ? AppColors.textOnDark : AppColors.error,
              ),
            ),
          ],
          const SizedBox(height: 14),
          ..._actions(context, ref, tracking, controller),
        ],
      ),
    );
  }

  List<Widget> _actions(
    BuildContext context,
    WidgetRef ref,
    LocationTrackingState tracking,
    LocationTrackingController controller,
  ) {
    if (tracking.isRunning || tracking.isPaused) {
      return [
        if (tracking.isPaused) ...[
          _accessFix(tracking.access, controller),
          const SizedBox(height: 8),
        ],
        AppButton(
          label: 'Stop sharing',
          icon: Icons.location_off_rounded,
          variant: AppButtonVariant.destructive,
          isLoading: tracking.isBusy,
          onPressed: tracking.isBusy
              ? null
              : () => stopLocationSharing(context, ref),
        ),
      ];
    }
    final serverOnElsewhere =
        tracking.serverTrackingEnabled && !tracking.consentedOnThisDevice;
    return [
      AppButton(
        label: tracking.statusError != null && tracking.server == null
            ? 'Retry'
            : 'Start sharing my location',
        icon: Icons.my_location_rounded,
        isLoading: tracking.isBusy || tracking.isLoadingStatus,
        onPressed: tracking.isBusy || tracking.isLoadingStatus
            ? null
            : tracking.statusError != null && tracking.server == null
            ? controller.refreshStatus
            : () => startLocationSharing(context, ref),
      ),
      if (serverOnElsewhere) ...[
        const SizedBox(height: 8),
        AppButton(
          label: 'Turn off for my account',
          variant: AppButtonVariant.text,
          onPressed: tracking.isBusy
              ? null
              : () => stopLocationSharing(context, ref),
        ),
      ],
    ];
  }

  Widget _accessFix(
    LocationAccess access,
    LocationTrackingController controller,
  ) {
    return switch (access.status) {
      LocationAccessStatus.serviceDisabled ||
      LocationAccessStatus.settingsBlocked => AppButton(
        label: access.status == LocationAccessStatus.settingsBlocked
            ? 'Open location settings'
            : 'Turn on location',
        variant: AppButtonVariant.outlined,
        onPressed: controller.openLocationSettings,
      ),
      LocationAccessStatus.deniedForever ||
      LocationAccessStatus.denied => AppButton(
        label: 'Allow location in settings',
        variant: AppButtonVariant.outlined,
        onPressed: controller.openAppSettings,
      ),
      _ => AppButton(
        label: 'Check again',
        variant: AppButtonVariant.outlined,
        onPressed: controller.recheckAccess,
      ),
    };
  }

  static (AppCardTone, IconData, String, String) _describe(
    LocationTrackingState tracking,
    LocationSyncState sync,
    DateTime now,
  ) {
    if (tracking.isRunning) {
      // "Sent" only after the server acknowledged it (Phase 2 queue).
      final last = sync.lastSuccessAt;
      final sent = last == null
          ? (sync.pendingCount > 0
                ? 'Location saved — not sent yet.'
                : 'Waiting for the first GPS fix…')
          : 'Last sent ${formatUpdatedAgo(last, now: now)}.';
      final approximate = tracking.access.isGranted && !tracking.access.precise
          ? ' Approximate location only.'
          : '';
      final problem = tracking.uploadError != null
          ? '\n${tracking.uploadError}'
          : switch (syncLine(sync)) {
              (_, final text, _) => '\n$text',
              null => '',
            };
      return (
        AppCardTone.navy,
        Icons.share_location_rounded,
        'Sharing your live location',
        '$sent$approximate$problem',
      );
    }
    if (tracking.isPaused) {
      final reason = switch (tracking.access.status) {
        LocationAccessStatus.serviceDisabled =>
          'Location services are turned off on this phone.',
        LocationAccessStatus.settingsBlocked =>
          "Location is on, but this phone's location settings are not "
              'letting EYYE24 receive updates. In Location settings, turn on '
              '"Google Location Accuracy", then tap Check again.',
        LocationAccessStatus.denied || LocationAccessStatus.deniedForever =>
          'EYYE24 no longer has location permission.',
        _ => 'Open EYYE24 to resume sharing.',
      };
      return (
        AppCardTone.warning,
        Icons.location_disabled_rounded,
        'Sharing is paused',
        '$reason Your Safe Circle sees your last known location until it '
            'resumes.',
      );
    }
    if (tracking.isLoadingStatus && tracking.server == null) {
      return (
        AppCardTone.surface,
        Icons.location_searching_rounded,
        'Checking location sharing…',
        'Loading your status from EYYE24.',
      );
    }
    if (tracking.server == null && tracking.statusError != null) {
      return (
        AppCardTone.warning,
        Icons.cloud_off_rounded,
        'Sharing status unavailable',
        tracking.statusError!,
      );
    }
    if (tracking.serverTrackingEnabled) {
      return (
        AppCardTone.cream,
        Icons.phonelink_ring_rounded,
        'Not sharing from this phone',
        'Location sharing is on for your account, but this phone is not '
            'sending its location. Start sharing here, or turn it off.',
      );
    }
    return (
      AppCardTone.blush,
      Icons.location_on_outlined,
      'You are not sharing your location',
      'Share your live location with your Safe Circle so they know you are '
          'safe. Nothing is shared until you start.',
    );
  }
}
