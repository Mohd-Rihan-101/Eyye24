import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../widgets/delete_account_widgets.dart';

/// Delete Account: explains what deletion is meant to cover, then asks for
/// confirmation.
///
/// UI only. There is no account-deletion API yet, so confirming sends no
/// request, deletes nothing, keeps the session, and says the feature is not
/// available. When the API arrives, replace the body of [_requestDeletion]
/// (and add a loading state on Continue there); the screens stay as they are.
class DeleteAccountScreen extends StatelessWidget {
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
    final confirmed = await showDeleteAccountConfirmation(context);
    if (confirmed != true || !context.mounted) return;
    _requestDeletion(context);
  }

  /// Placeholder until the backend provides an account-deletion API.
  void _requestDeletion(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text(accountDeletionUnavailableMessage)),
      );
  }

  @override
  Widget build(BuildContext context) {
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
