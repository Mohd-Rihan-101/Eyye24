import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/demo/demo_mode.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/demo_badge.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../profile/presentation/widgets/delete_account_widgets.dart';
import '../../../profile/presentation/widgets/logout_action.dart';
import '../../domain/legal_document.dart';
import '../providers/demo_data.dart';

/// Settings home (docs/UI_UX_PLAN.md, Flow 13). Every row opens a real
/// screen; nothing here is a placeholder.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demoMode = ref.watch(demoModeProvider);

    return AppScaffold(
      title: 'Settings',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SettingsSection(
            title: 'Account',
            children: [
              SettingsTile(
                icon: Icons.badge_outlined,
                title: 'Edit profile',
                onTap: () => context.push(RoutePaths.profileEdit),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Preferences',
            children: [
              SettingsTile(
                icon: Icons.notifications_none_rounded,
                title: 'Notifications',
                subtitle: 'Family invitations, SOS alerts, reminders',
                onTap: () => context.push(RoutePaths.settingsNotifications),
              ),
              SettingsTile(
                icon: Icons.location_on_outlined,
                title: 'Location sharing',
                subtitle: 'Sharing, tracking mode and permission status',
                onTap: () => context.push(RoutePaths.settingsLocation),
              ),
              SettingsTile(
                icon: Icons.groups_outlined,
                title: 'Safe Circle',
                subtitle: 'Your families and members',
                onTap: () => context.go(RoutePaths.safeCircle),
              ),
              SettingsTile(
                icon: Icons.alarm_rounded,
                title: 'Safety reminder',
                subtitle: 'Check-in interval',
                onTap: () => context.push(RoutePaths.safetyReminder),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Privacy & device',
            children: [
              SettingsTile(
                icon: Icons.lock_outline_rounded,
                title: 'Privacy & security',
                subtitle: 'Guardian contacts and account protection',
                onTap: () => context.push(RoutePaths.settingsPrivacy),
              ),
              SettingsTile(
                icon: Icons.phonelink_setup_rounded,
                title: 'App permissions',
                subtitle: 'What this app can access on your device',
                onTap: () => context.push(RoutePaths.settingsPermissions),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Support',
            children: [
              SettingsTile(
                icon: Icons.help_outline_rounded,
                title: 'Help & support',
                onTap: () => context.push(RoutePaths.settingsHelp),
              ),
              SettingsTile(
                icon: Icons.rate_review_outlined,
                title: 'Send feedback',
                onTap: () => context.push(RoutePaths.settingsFeedback),
              ),
              SettingsTile(
                icon: Icons.info_outline_rounded,
                title: 'About EYYE24',
                onTap: () => context.push(RoutePaths.settingsAbout),
              ),
              for (final document in const [
                LegalDocument.terms,
                LegalDocument.privacy,
              ])
                SettingsTile(
                  icon: Icons.description_outlined,
                  title: document.title,
                  onTap: () => context.push(
                    RoutePaths.settingsLegalFor(document.name),
                  ),
                ),
            ],
          ),
          if (demoMode) ...[
            const SizedBox(height: 20),
            const _DemoDataSection(),
          ],
          const SizedBox(height: 20),
          SettingsSection(
            children: [
              SettingsTile(
                icon: Icons.logout_rounded,
                title: 'Log Out',
                destructive: true,
                onTap: () => confirmAndLogout(context, ref),
              ),
              const DeleteAccountTile(),
            ],
          ),
        ],
      ),
    );
  }
}

/// Demo/testing utility — only present while demo features are compiled in.
class _DemoDataSection extends ConsumerWidget {
  const _DemoDataSection();

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset demo data?'),
        content: const Text(
          'This removes demo invitations and members, SOS demo runs and '
          'feedback saved on this device. Your real '
          'account, families and settings are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Reset',
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    resetDemoData(ref);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Demo data cleared.')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(demoDataSummaryProvider);
    final parts = [
      if (summary.invitations > 0)
        '${summary.invitations} demo invitation'
            '${summary.invitations == 1 ? '' : 's'}',
      if (summary.sosRuns > 0)
        '${summary.sosRuns} SOS demo run${summary.sosRuns == 1 ? '' : 's'}',
      if (summary.feedback > 0) '${summary.feedback} feedback',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 8),
          child: Align(alignment: Alignment.centerLeft, child: DemoBadge()),
        ),
        const AppNotice(
          message:
              'Demo build: SOS and the map '
              'run on this device only. Nothing in a demo is sent to other '
              'people or to the server.',
        ),
        const SizedBox(height: 10),
        SettingsSection(
          children: [
            SettingsTile(
              icon: Icons.restart_alt_rounded,
              title: 'Reset demo data',
              subtitle: parts.isEmpty
                  ? 'No demo data on this device'
                  : parts.join(' · '),
              iconBackground: AppColors.warningSoft,
              iconColor: AppColors.warning,
              onTap: () => _reset(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}
