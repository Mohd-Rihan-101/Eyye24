import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../sos/presentation/providers/sos_location_upload_controller.dart';
import '../../domain/location_access.dart';
import '../providers/location_sharing_controller.dart';
import '../providers/location_tracking_controller.dart';
import '../widgets/tracking_status_card.dart';

/// Settings › Location sharing, live: this phone's tracking (with Start /
/// Stop), who can see it (global + per-family sharing, saved on the
/// server), and the system permission. Every switch shows the backend's
/// value and only flips once the backend accepted the change.
class LiveLocationSettingsView extends ConsumerStatefulWidget {
  const LiveLocationSettingsView({super.key});

  @override
  ConsumerState<LiveLocationSettingsView> createState() =>
      _LiveLocationSettingsViewState();
}

class _LiveLocationSettingsViewState
    extends ConsumerState<LiveLocationSettingsView> {
  @override
  void initState() {
    super.initState();
    // Fresh permission state (e.g. changed in system settings).
    Future.microtask(
      () =>
          ref.read(locationTrackingControllerProvider.notifier).recheckAccess(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sharing = ref.watch(locationSharingControllerProvider);
    final sharingController = ref.read(
      locationSharingControllerProvider.notifier,
    );
    final access = ref.watch(
      locationTrackingControllerProvider.select((s) => s.access),
    );
    final families = ref.watch(familyProvider).groups;
    final sharingSos = ref.watch(
      sosLocationUploadProvider.select(
        (s) => s.alerts.entries
            .where((alert) => alert.value.isRunning)
            .firstOrNull
            ?.key,
      ),
    );
    final settings = sharing.settings;
    final globalOn = settings?.sharingEnabled == true;

    return AppScaffold(
      title: 'Location sharing',
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            ref
                .read(locationTrackingControllerProvider.notifier)
                .refreshStatus(),
            sharingController.load(),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const TrackingStatusCard(),
            if (sharingSos != null) ...[
              const SizedBox(height: 10),
              const AppNotice(
                key: ValueKey('sos-sharing-settings-notice'),
                tone: AppCardTone.warning,
                icon: Icons.sos_rounded,
                message:
                    'Your active SOS is also sharing your live location with '
                    'the Safe Circle you alerted. It is separate: turning '
                    'sharing off on this page does not stop it.',
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context.push(
                    RoutePaths.sosAlertFor(
                      sharingSos.familyId,
                      sharingSos.sosId,
                    ),
                  ),
                  child: const Text('Open your SOS'),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text('Who can see my location', style: AppTextStyles.titleMedium),
            const SizedBox(height: 4),
            Text(
              'A Safe Circle member sees you only when sharing is on here AND '
              'for their circle. Each member decides for themselves.',
              style: AppTextStyles.bodySmall,
            ),
            const SizedBox(height: 10),
            if (sharing.isLoading && settings == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (settings == null)
              AppNotice(
                tone: AppCardTone.warning,
                icon: Icons.cloud_off_rounded,
                message:
                    sharing.loadError ?? 'Sharing settings are unavailable.',
              )
            else
              SettingsSection(
                children: [
                  SettingsSwitchTile(
                    icon: Icons.public_rounded,
                    title: 'Share my location',
                    subtitle: globalOn
                        ? 'On — for the circles turned on below'
                        : 'Off — no circle can see you',
                    iconBackground: AppColors.primaryLight,
                    iconColor: AppColors.primary,
                    value: globalOn,
                    onChanged:
                        sharing.saving.contains(LocationSharingState.globalKey)
                        ? null
                        : sharingController.setGlobalSharing,
                  ),
                  for (final family in families)
                    SettingsSwitchTile(
                      icon: Icons.groups_rounded,
                      title: family.name,
                      subtitle: !globalOn
                          ? 'Paused while "Share my location" is off'
                          : settings.isSharedWith(family.id)
                          ? 'This circle can see you'
                          : 'Hidden from this circle',
                      value: settings.isSharedWith(family.id),
                      onChanged: sharing.saving.contains(family.id)
                          ? null
                          : (on) => sharingController.setFamilySharing(
                              family.id,
                              on,
                            ),
                    ),
                ],
              ),
            if (sharing.actionError case final error?) ...[
              const SizedBox(height: 8),
              Text(
                error,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
              ),
            ],
            const SizedBox(height: 20),
            SettingsSection(
              title: 'Permission',
              children: [
                SettingsTile(
                  icon: Icons.my_location_rounded,
                  title: 'Device location permission',
                  subtitle: _accessLabel(access),
                  onTap: () => ref
                      .read(locationTrackingControllerProvider.notifier)
                      .openAppSettings(),
                ),
                if (access.status == LocationAccessStatus.serviceDisabled)
                  SettingsTile(
                    icon: Icons.location_disabled_rounded,
                    title: 'Turn on location services',
                    onTap: () => ref
                        .read(locationTrackingControllerProvider.notifier)
                        .openLocationSettings(),
                  ),
                SettingsTile(
                  icon: Icons.map_outlined,
                  title: 'Open the family map',
                  onTap: () => context.go(RoutePaths.map),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const AppNotice(
              message:
                  'Android may still pause sharing: if you force-stop EYYE24, '
                  'restart the phone, remove the permission, or a battery '
                  'saver stops background apps. Open EYYE24 to resume.',
            ),
          ],
        ),
      ),
    );
  }

  static String _accessLabel(LocationAccess access) => switch (access.status) {
    LocationAccessStatus.granted when access.precise => 'Allowed — precise',
    LocationAccessStatus.granted =>
      'Allowed — approximate only. Choose "Precise" in settings for an exact '
          'position.',
    LocationAccessStatus.denied => 'Not allowed yet',
    LocationAccessStatus.deniedForever =>
      'Blocked — tap to allow it in app settings',
    LocationAccessStatus.serviceDisabled =>
      'Location services are off on this phone',
    LocationAccessStatus.settingsBlocked =>
      'Allowed, but location settings are blocking updates — turn on '
          '"Google Location Accuracy"',
    LocationAccessStatus.unavailable => 'Unknown',
  };
}
