import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';

/// Asks for confirmation, then runs the real logout
/// ([AuthSessionController.logout]: push-token cleanup hooks, the backend
/// logout request, and clearing the stored session) and returns to Login.
///
/// Shared by the Profile tab and Settings so both behave identically.
Future<void> confirmAndLogout(BuildContext context, WidgetRef ref) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Log out?'),
      content: const Text(
        'You will need your mobile number and a new OTP to sign in again. '
        'This device will stop receiving your notifications.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text(
            'Log Out',
            style: TextStyle(color: AppColors.error),
          ),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final router = GoRouter.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );
  try {
    await ref.read(authSessionProvider.notifier).logout();
  } catch (_) {
    // The logout request failed (e.g. offline). The stored session is
    // cleared locally either way, so the user is still signed out here.
  }
  // Replaces the whole stack, which also dismisses the progress dialog.
  router.go(RoutePaths.authMobileNumber);
}
