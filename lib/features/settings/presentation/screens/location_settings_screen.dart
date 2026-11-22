import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../location/presentation/providers/location_consent_controller.dart';
import '../../../location/presentation/providers/location_permission_controller.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../../location/presentation/providers/tracking_mode_controller.dart';
import '../../../location/presentation/screens/live_location_settings_view.dart';

/// Location Sharing settings.
///
/// With live location on ([locationApiEnabledProvider], the default) this is
/// [LiveLocationSettingsView]: real tracking, sharing and permission state.
/// Otherwise it edits the same local choices the Location Setup flow makes
/// ([locationConsentProvider], [trackingModeProvider]). Real location
/// tracking is not built yet: no OS location permission is requested and no
/// position leaves the device, and this screen says so rather than implying
/// that a switch starts or stops tracking.
class LocationSettingsScreen extends ConsumerWidget {
  const LocationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(locationApiEnabledProvider)) {
      return const LiveLocationSettingsView();
    }
    return const _LocalLocationSettings();
  }
}

/// The pre-Phase-1 local-only screen, kept for builds with
/// `EYYE24_LOCATION_API=false`.
class _LocalLocationSettings extends ConsumerWidget {
  const _LocalLocationSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharing =
        ref.watch(locationConsentProvider) == LocationConsentState.consented;
    final mode = ref.watch(trackingModeProvider);
    final permission = ref.watch(locationPermissionProvider);

    return AppScaffold(
      title: 'Location sharing',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SettingsSection(
            children: [
              SettingsSwitchTile(
                icon: Icons.share_location_rounded,
                title: 'Share my location with my Safe Circle',
                subtitle: sharing ? 'Sharing is on' : 'Sharing is off',
                iconBackground: AppColors.primaryLight,
                iconColor: AppColors.primary,
                value: sharing,
                onChanged: (value) => ref
                    .read(locationConsentProvider.notifier)
                    .setConsented(value),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text('Tracking mode', style: AppTextStyles.titleMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppSelectableChip(
                label: 'Always',
                selected: mode == TrackingMode.always,
                onTap: () => ref
                    .read(trackingModeProvider.notifier)
                    .select(TrackingMode.always),
              ),
              AppSelectableChip(
                label: 'Emergency only',
                selected: mode == TrackingMode.emergencyOnly,
                onTap: () => ref
                    .read(trackingModeProvider.notifier)
                    .select(TrackingMode.emergencyOnly),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(switch (mode) {
            TrackingMode.always =>
              'Your Safe Circle can see your location at any time.',
            TrackingMode.emergencyOnly =>
              'Your location is shared only during an SOS alert.',
            TrackingMode.undetermined => 'No tracking mode chosen yet.',
          }, style: AppTextStyles.bodySmall),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Permission',
            children: [
              SettingsTile(
                icon: Icons.my_location_rounded,
                title: 'Device location permission',
                subtitle: switch (permission) {
                  LocationPermissionChoice.granted =>
                    'Chosen in setup — not yet requested from the system',
                  LocationPermissionChoice.skipped => 'Skipped in setup',
                  LocationPermissionChoice.undetermined => 'Not set up yet',
                },
              ),
              SettingsTile(
                icon: Icons.playlist_add_check_rounded,
                title: 'Run location setup again',
                onTap: () => context.push(RoutePaths.locationPermission),
              ),
              SettingsTile(
                icon: Icons.map_outlined,
                title: 'Open the map',
                onTap: () => context.go(RoutePaths.map),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const AppNotice(
            message:
                'Live location tracking is not connected yet. These choices '
                'are kept in the app for this session; they do not grant or '
                'revoke the system location permission, and no location is '
                'sent from this device.',
          ),
        ],
      ),
    );
  }
}
