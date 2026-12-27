import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../domain/safety_alert_setting.dart';
import '../providers/safety_alert_settings_controller.dart';

/// Settings → Notifications: the loud safety alert switches. Shows only the
/// switches the server returned, and nothing at all when there are none
/// (feature off, or an older backend) or while they load.
class SafetyAlertSettingsSection extends ConsumerWidget {
  const SafetyAlertSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(safetyAlertSettingsProvider);
    if (settings.hasError && !settings.isLoading) {
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const AppNotice(
              key: ValueKey('safety-alert-settings-load-error'),
              tone: AppCardTone.warning,
              icon: Icons.error_outline_rounded,
              message: 'Could not load your safety check-in alert settings.',
            ),
            TextButton(
              key: const ValueKey('safety-alert-settings-retry'),
              onPressed: () => ref.invalidate(safetyAlertSettingsProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    final state = settings.value;
    if (state == null || state.values.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSection(
            title: 'Safety check-in alerts',
            children: [
              for (final setting in SafetyAlertSetting.values)
                if (state.values[setting] case final value?)
                  _tile(ref, setting, value, state.isSaving),
            ],
          ),
          if (state.saveError case final error?) ...[
            const SizedBox(height: 10),
            AppNotice(
              key: const ValueKey('safety-alert-settings-save-error'),
              tone: AppCardTone.warning,
              icon: Icons.error_outline_rounded,
              message: error,
            ),
          ],
        ],
      ),
    );
  }

  Widget _tile(
    WidgetRef ref,
    SafetyAlertSetting setting,
    bool value,
    bool isSaving,
  ) {
    final (icon, title, subtitle) = switch (setting) {
      SafetyAlertSetting.ringMyPhone => (
        Icons.ring_volume_rounded,
        'Ring my phone when I miss a check-in',
        'Rings 10 minutes before your Safe Circle is alerted',
      ),
      SafetyAlertSetting.loudMissedCheckIn => (
        Icons.campaign_rounded,
        'Alert me loudly when a circle member misses a check-in',
        'When off, the alert still arrives at normal volume',
      ),
      SafetyAlertSetting.atNight => (
        Icons.bedtime_outlined,
        'Allow loud alerts at night',
        'From 10 PM to 7 AM, India time',
      ),
    };
    return SettingsSwitchTile(
      key: ValueKey('safety-alert-${setting.wireValue}'),
      icon: icon,
      title: title,
      subtitle: subtitle,
      iconBackground: AppColors.warningSoft,
      iconColor: AppColors.warning,
      value: value,
      onChanged: isSaving
          ? null
          : (enabled) => ref
                .read(safetyAlertSettingsProvider.notifier)
                .setEnabled(setting, enabled),
    );
  }
}
