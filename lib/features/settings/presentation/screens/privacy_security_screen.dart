import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../profile/presentation/screens/profile_screen.dart';
import '../../../subscription/presentation/providers/subscription_flow_controller.dart';
import '../../domain/legal_document.dart';

/// Shown for an action whose backend does not exist yet — an explanation,
/// never a fake success.
Future<void> showUnavailableDialog(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// Privacy & Security (docs/UI_UX_PLAN.md, Flow 13): guardian contacts, the
/// guardian-verified account actions, and the legal pages.
class PrivacySecurityScreen extends ConsumerWidget {
  const PrivacySecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authSessionProvider.select((s) => s.user));
    final flow = ref.watch(subscriptionFlowProvider);
    final guardiansSet =
        flow.firstGuardian != null && flow.secondGuardian != null;

    return AppScaffold(
      title: 'Privacy & security',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SettingsSection(
            title: 'Account',
            children: [
              SettingsTile(
                icon: Icons.phone_iphone_rounded,
                title: 'Signed in with',
                subtitle: user == null ? 'Not signed in' : maskMobile(user.mobile),
              ),
              SettingsTile(
                icon: Icons.sim_card_outlined,
                title: 'Change mobile number',
                subtitle: 'Not available yet',
                onTap: () => showUnavailableDialog(
                  context,
                  title: 'Change mobile number',
                  message:
                      'Changing your number needs OTP re-verification on the '
                      'server, which is not available yet. Your number has '
                      'not been changed.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Uninstall protection',
            children: [
              SettingsTile(
                icon: Icons.verified_user_outlined,
                title: 'Guardian contacts',
                subtitle: guardiansSet
                    ? '2 guardians entered on this device'
                    : 'Add 2 guardian numbers',
                iconBackground: AppColors.primaryLight,
                iconColor: AppColors.primary,
                onTap: () =>
                    context.push(RoutePaths.securityUninstallProtection),
              ),
              SettingsTile(
                icon: Icons.no_accounts_outlined,
                title: 'Deactivate account',
                subtitle: 'Needs guardian verification',
                onTap: () => showUnavailableDialog(
                  context,
                  title: 'Deactivate account',
                  message:
                      'Deactivation is confirmed with an OTP sent to your '
                      'guardians. That verification is not connected yet, so '
                      'nothing has been deactivated.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const AppNotice(
            message:
                'Guardian numbers are kept in the app for now and are not '
                'saved to the server yet. EYYE24 can protect deactivation '
                'inside the app; it cannot stop the app being removed from '
                'the device by the operating system.',
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Your data',
            children: [
              SettingsTile(
                icon: Icons.location_on_outlined,
                title: 'Location sharing',
                onTap: () => context.push(RoutePaths.settingsLocation),
              ),
              SettingsTile(
                icon: Icons.phonelink_setup_rounded,
                title: 'App permissions',
                onTap: () => context.push(RoutePaths.settingsPermissions),
              ),
              for (final document in LegalDocument.values)
                SettingsTile(
                  icon: Icons.description_outlined,
                  title: document.title,
                  onTap: () => context.push(
                    RoutePaths.settingsLegalFor(document.name),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
