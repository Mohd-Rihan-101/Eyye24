import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../providers/account_deletion_controller.dart';
import '../widgets/delete_account_widgets.dart';

/// Delete Account, step 1: explains what deletion is meant to cover. Continue
/// opens the confirmation sheet, which requests the deletion OTP; once the
/// backend accepts that request, the OTP screen (`DeleteAccountOtpScreen`)
/// takes over. Nothing is deleted here.
class DeleteAccountScreen extends ConsumerWidget {
  const DeleteAccountScreen({super.key});

  /// What the deletion process is intended to cover. This is not a promise
  /// of what the backend removes: its behaviour is not known yet.
  static const List<(IconData, String)> affectedData = [
    (Icons.person_outline_rounded, 'Personal profile information'),
    (Icons.phone_iphone_rounded, 'Mobile number associated with the account'),
    (Icons.groups_outlined, 'Family-related account information'),
    (
      Icons.location_on_outlined,
      'Location history and associated personal location data',
    ),
    (Icons.devices_other_rounded, 'Registered device information'),
  ];

  void _cancel(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.profile);
    }
  }

  Future<void> _continue(BuildContext context) async {
    final otpSent = await showDeleteAccountConfirmation(context);
    if (otpSent != true || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'A verification code has been requested for your registered '
            'mobile number.',
          ),
        ),
      );
    context.push(RoutePaths.profileDeleteAccountVerify);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps the deletion state (e.g. a rate-limit cooldown) alive between
    // the confirmation sheet and the OTP screen.
    ref.watch(accountDeletionProvider);

    return AppScaffold(
      title: 'Delete Account',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                const AppIconBadge(
                  icon: Icons.delete_forever_outlined,
                  size: AppIconBadgeSize.large,
                  background: AppColors.errorSoft,
                  foreground: AppColors.error,
                ),
                const SizedBox(height: 16),
                Text(
                  'Deleting your EYYE24 account will permanently remove your '
                  'account and associated personal information, subject to '
                  'applicable data-retention requirements.',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Semantics(
                    header: true,
                    child: Text(
                      'What deletion may affect'.toUpperCase(),
                      style: AppTextStyles.labelSmall,
                    ),
                  ),
                ),
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  radius: 20,
                  child: Column(
                    children: [
                      for (final (icon, label) in affectedData)
                        _AffectedDataRow(icon: icon, label: label),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'This describes what the deletion process is intended to '
                    'cover. Some information may be kept where the law '
                    'requires it.',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
                const SizedBox(height: 20),
                const AppNotice(
                  icon: Icons.warning_amber_rounded,
                  tone: AppCardTone.warning,
                  message:
                      'This action may be permanent and cannot be undone once '
                      'deletion is completed.',
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Cancel',
                    variant: AppButtonVariant.outlined,
                    onPressed: () => _cancel(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    label: 'Continue',
                    variant: AppButtonVariant.destructive,
                    onPressed: () => _continue(context),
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

class _AffectedDataRow extends StatelessWidget {
  const _AffectedDataRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          AppIconBadge(
            icon: icon,
            size: AppIconBadgeSize.small,
            background: AppColors.navySoft,
            foreground: AppColors.navy,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: AppTextStyles.bodyMedium)),
        ],
      ),
    );
  }
}
