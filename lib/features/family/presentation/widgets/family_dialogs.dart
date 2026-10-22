import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../domain/family_member.dart';
import '../../../../core/theme/app_colors.dart';

/// A Cancel / [confirmLabel] dialog. Resolves to true only when confirmed.
Future<bool> showFamilyConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              confirmLabel,
              style: destructive
                  ? const TextStyle(color: AppColors.error)
                  : null,
            ),
          ),
        ],
      );
    },
  );
  return confirmed == true && context.mounted;
}

/// Confirmation for "Leave Group" (self) or "Remove Member" (someone else).
/// [onConfirmed] runs only when the user confirms: the real API call for a
/// backend member, or the local removal for a DEMO member.
Future<void> showRemoveOrLeaveConfirmation(
  BuildContext context, {
  required bool isSelf,
  required VoidCallback onConfirmed,
}) async {
  final confirmed = await showFamilyConfirmDialog(
    context,
    title: isSelf ? 'Leave Safe Circle?' : 'Remove member?',
    message: isSelf
        ? "You'll no longer be part of this Safe Circle."
        : "They'll no longer be part of this Safe Circle.",
    confirmLabel: isSelf ? 'Leave' : 'Remove',
    destructive: true,
  );
  if (confirmed) onConfirmed();
}

/// Manage Member Permission dialog with the documented levels (`view`,
/// `admin`, `emergency_only`). [onSave] receives the chosen level only when
/// Save is tapped with a level selected; Cancel does nothing.
Future<void> showManagePermissionDialog(
  BuildContext context,
  FamilyMember member, {
  required ValueChanged<PermissionLevel> onSave,
}) async {
  final saved = await showDialog<PermissionLevel>(
    context: context,
    builder: (dialogContext) {
      var selected = member.permissionLevel;
      return StatefulBuilder(
        builder: (dialogContext, setState) {
          return AlertDialog(
            title: const Text('Manage Permission'),
            content: Wrap(
              spacing: AppConstants.spacingSm,
              runSpacing: AppConstants.spacingSm,
              children: PermissionLevel.values.map((level) {
                return AppSelectableChip(
                  label: level.label,
                  selected: selected == level,
                  onTap: () => setState(() => selected = level),
                );
              }).toList(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(dialogContext).pop(selected),
                child: const Text('Save'),
              ),
            ],
          );
        },
      );
    },
  );

  if (!context.mounted || saved == null) return;
  onSave(saved);
}
