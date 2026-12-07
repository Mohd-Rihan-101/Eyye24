import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_otp_input.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../providers/account_deletion_controller.dart';
import 'profile_screen.dart' show maskMobile;

/// Delete Account, step 2: the user enters the OTP sent to their registered
/// number and confirms. Opening this screen sends nothing; the DELETE
/// request goes out only from the Confirm Delete Account button.
///
/// The session is cleared only after the backend confirms the deletion
/// (see [AccountDeletionController.deleteAccount]); then the app returns to
/// Login. Any failure keeps the user here, signed in.
class DeleteAccountOtpScreen extends ConsumerStatefulWidget {
  const DeleteAccountOtpScreen({super.key});

  @override
  ConsumerState<DeleteAccountOtpScreen> createState() =>
      _DeleteAccountOtpScreenState();
}

class _DeleteAccountOtpScreenState
    extends ConsumerState<DeleteAccountOtpScreen> {
  /// Held only in this widget's memory while the screen is open.
  String _code = '';

  Future<void> _confirm() async {
    final notifier = ref.read(accountDeletionProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    FocusScope.of(context).unfocus();

    final deleted = await notifier.deleteAccount(_code);
    if (!deleted) return;

    router.go(RoutePaths.authMobileNumber);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Your EYYE24 account has been deleted.')),
      );
  }

  Future<void> _resend() async {
    final messenger = ScaffoldMessenger.of(context);
    final sent = await ref.read(accountDeletionProvider.notifier).sendOtp();
    if (!sent) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'A new verification code has been requested for your '
            'registered mobile number.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(accountDeletionProvider);
    final mobile = ref.watch(authSessionProvider.select((s) => s.user?.mobile));

    return PopScope(
      // Leaving mid-request would hide whether the account was deleted.
      canPop: !state.isDeleting,
      child: AppScaffold(
        title: 'Verify Your Identity',
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const AppIconBadge(
              icon: Icons.verified_user_outlined,
              size: AppIconBadgeSize.large,
              background: AppColors.errorSoft,
              foreground: AppColors.error,
            ),
            const SizedBox(height: 16),
            Text(
              'Enter the verification code sent to your registered mobile '
              'number to confirm account deletion.',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
            if (mobile != null && mobile.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                maskMobile(mobile),
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Semantics(
              label: 'Verification code',
              child: AppOtpInput(
                length: accountDeletionOtpLength,
                errorText: state.deleteError,
                onChanged: (code) => setState(() => _code = code),
                // Deletion is never sent automatically: the user must tap
                // Confirm Delete Account.
                onCompleted: (code) => setState(() => _code = code),
              ),
            ),
            const SizedBox(height: 24),
            AppButton(
              label: 'Confirm Delete Account',
              variant: AppButtonVariant.destructive,
              isLoading: state.isDeleting,
              onPressed: state.isBusy ? null : _confirm,
            ),
            const SizedBox(height: 16),
            Text(
              "Didn't receive the code?",
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            Center(
              child: TextButton(
                style: TextButton.styleFrom(
                  disabledForegroundColor: AppColors.textSecondary,
                ),
                onPressed: state.canSendOtp ? _resend : null,
                child: Text(
                  state.isSendingOtp
                      ? 'Sending OTP...'
                      : state.resendCooldownSeconds > 0
                      ? 'Resend OTP in ${state.resendCooldownSeconds}s'
                      : 'Resend OTP',
                ),
              ),
            ),
            if (state.sendError != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  state.sendError!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
