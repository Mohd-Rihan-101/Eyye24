import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../providers/account_deletion_controller.dart';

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

/// "Are you sure" step. Send OTP requests the deletion OTP from the backend
/// while the sheet stays open with a loading state. Completes with `true`
/// only once the backend accepted the request; Cancel, dismissing the
/// sheet, or a failed request gives `false`/`null`.
Future<bool?> showDeleteAccountConfirmation(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    enableDrag: false,
    builder: (_) => const DeleteAccountConfirmSheet(),
  );
}

class DeleteAccountConfirmSheet extends ConsumerWidget {
  const DeleteAccountConfirmSheet({super.key});

  Future<void> _sendOtp(BuildContext context, WidgetRef ref) async {
    final sent = await ref.read(accountDeletionProvider.notifier).sendOtp();
    if (sent && context.mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountDeletionProvider);
    final error = state.sendError;

    return PopScope(
      canPop: !state.isSendingOtp,
      child: SafeArea(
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
                'To protect your account, we will send a verification OTP to '
                'your registered mobile number. You must verify this OTP '
                'before your account can be deleted.',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              AppButton(
                label: state.resendCooldownSeconds > 0
                    ? 'Send OTP (${state.resendCooldownSeconds}s)'
                    : 'Send OTP',
                variant: AppButtonVariant.destructive,
                isLoading: state.isSendingOtp,
                onPressed: state.canSendOtp
                    ? () => _sendOtp(context, ref)
                    : null,
              ),
              const SizedBox(height: 4),
              AppButton(
                label: 'Cancel',
                variant: AppButtonVariant.text,
                onPressed: state.isSendingOtp
                    ? null
                    : () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
