import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/settings_tile.dart';

/// Shown when the user confirms deletion. There is no account-deletion API
/// yet (docs/DEVELOPMENT_CONTEXT.md, "Backend items to request"), so this
/// says so instead of pretending the account was deleted.
const String accountDeletionUnavailableMessage =
    'Account deletion is not available yet. Please try again later.';

/// The "Delete Account" row. Shared by the Profile tab and Settings, the same
/// way the Log Out row is, so both screens behave identically.
class DeleteAccountTile extends StatelessWidget {
  const DeleteAccountTile({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: Icons.delete_outline_rounded,
      title: 'Delete Account',
      subtitle: 'Permanently delete your account and associated data.',
      destructive: true,
      onTap: () => context.push(RoutePaths.profileDeleteAccount),
    );
  }
}

/// Final "are you sure" step. Completes with `true` only when the user taps
/// Confirm Delete Account; dismissing the sheet or tapping Cancel gives
/// `false`/`null`.
Future<bool?> showDeleteAccountConfirmation(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const DeleteAccountConfirmSheet(),
  );
}

class DeleteAccountConfirmSheet extends StatelessWidget {
  const DeleteAccountConfirmSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIconBadge(
              icon: Icons.delete_forever_outlined,
              size: AppIconBadgeSize.large,
              background: AppColors.errorSoft,
              foreground: AppColors.error,
            ),
            const SizedBox(height: 14),
            Semantics(
              header: true,
              child: Text(
                'Are you sure you want to delete your account?',
                style: AppTextStyles.titleLarge,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Please make sure you understand the consequences before '
              'proceeding.',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            AppButton(
              label: 'Confirm Delete Account',
              variant: AppButtonVariant.destructive,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: 4),
            AppButton(
              label: 'Cancel',
              variant: AppButtonVariant.text,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
