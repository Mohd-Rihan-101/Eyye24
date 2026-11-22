import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/family_invitation.dart';
import '../../domain/family_member.dart';
import '../providers/family_controller.dart';
import '../providers/family_invitation_providers.dart';

/// Invite Member screen (docs/UI_UX_PLAN.md, Flow 4), opened from a Safe
/// Circle's "+ Add Member".
///
/// Layout is an implementation PROPOSAL — not a client-approved design.
///
/// Sends the real `POST /families/{id}/invitations` (the backend sends the
/// SMS). Success is only reported once the backend has confirmed it; the
/// request is never retried automatically.
class InviteMemberScreen extends ConsumerStatefulWidget {
  const InviteMemberScreen({super.key, this.familyId});

  /// The family being invited to; null falls back to the user's first
  /// family.
  final String? familyId;

  @override
  ConsumerState<InviteMemberScreen> createState() => _InviteMemberScreenState();
}

class _InviteMemberScreenState extends ConsumerState<InviteMemberScreen> {
  final _nameController = TextEditingController();
  final _mobileController = TextEditingController();
  FamilyRelationship? _relationship;
  PermissionLevel? _permissionLevel;

  @override
  void dispose() {
    _nameController.dispose();
    _mobileController.dispose();
    super.dispose();
  }

  void _edited() => ref.read(familyInviteProvider.notifier).clearErrors();

  Future<void> _handleSendInvite() async {
    FocusScope.of(context).unfocus();
    final familyId =
        widget.familyId ?? ref.read(familyProvider).primaryGroup?.id;
    final result = await ref
        .read(familyInviteProvider.notifier)
        .send(
          familyId: familyId,
          name: _nameController.text,
          mobile: _mobileController.text,
          relationship: _relationship,
          permission: _permissionLevel,
        );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (result.outcome) {
      case InviteOutcome.sent:
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                result.sent?.message ?? 'Invitation sent to ${result.mobile}.',
              ),
            ),
          );
        if (context.canPop()) context.pop();
      case InviteOutcome.sessionExpired:
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Your session has expired. Please log in again.'),
            ),
          );
        context.go(RoutePaths.authMobileNumber);
      case InviteOutcome.invalid:
      case InviteOutcome.failed:
      case InviteOutcome.busy:
        break; // Errors are rendered from state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final invite = ref.watch(familyInviteProvider);
    final id = widget.familyId;
    final families = ref.watch(familyProvider);
    final group = id == null ? families.primaryGroup : families.groupById(id);

    return AppScaffold(
      title: 'Invite Member',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              group == null
                  ? 'They will get an SMS invitation and can accept it in '
                        'the EYYE24 app.'
                  : 'Invite someone to ${group.name}. They will get an SMS '
                        'invitation and can accept it in the EYYE24 app.',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppConstants.spacingLg),

            AppTextField(
              controller: _nameController,
              label: 'Name',
              hintText: "Enter member's full name",
              keyboardType: TextInputType.name,
              enabled: !invite.isSending,
              errorText: invite.fieldErrors['name'],
              onChanged: (_) => _edited(),
            ),
            const SizedBox(height: AppConstants.spacingLg),

            AppTextField(
              controller: _mobileController,
              label: 'Mobile number',
              hintText: '10-digit mobile number',
              keyboardType: TextInputType.phone,
              enabled: !invite.isSending,
              errorText: invite.fieldErrors['mobile'],
              onChanged: (_) => _edited(),
            ),
            const SizedBox(height: AppConstants.spacingLg),

            Text('Relationship', style: AppTextStyles.titleLarge),
            const SizedBox(height: AppConstants.spacingSm),
            Wrap(
              spacing: AppConstants.spacingSm,
              runSpacing: AppConstants.spacingSm,
              children: [
                for (final option in FamilyRelationship.values)
                  AppSelectableChip(
                    label: option.label,
                    selected: _relationship == option,
                    onTap: () {
                      if (invite.isSending) return;
                      _edited();
                      setState(() => _relationship = option);
                    },
                  ),
              ],
            ),
            _FieldError(invite.fieldErrors['relationship']),
            const SizedBox(height: AppConstants.spacingLg),

            Text('Permission level', style: AppTextStyles.titleLarge),
            const SizedBox(height: AppConstants.spacingSm),
            Wrap(
              spacing: AppConstants.spacingSm,
              runSpacing: AppConstants.spacingSm,
              children: [
                for (final level in PermissionLevel.values)
                  AppSelectableChip(
                    label: level.label,
                    selected: _permissionLevel == level,
                    onTap: () {
                      if (invite.isSending) return;
                      _edited();
                      setState(() => _permissionLevel = level);
                    },
                  ),
              ],
            ),
            _FieldError(invite.fieldErrors['permission']),
            if (invite.error != null) ...[
              const SizedBox(height: AppConstants.spacingMd),
              Text(
                invite.error!,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.error,
                ),
              ),
            ],

            const SizedBox(height: AppConstants.spacingXl),
            AppButton(
              label: 'Send Invite',
              isLoading: invite.isSending,
              onPressed: _handleSendInvite,
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.message);

  final String? message;

  @override
  Widget build(BuildContext context) {
    final message = this.message;
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacingSm),
      child: Text(
        message,
        style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
      ),
    );
  }
}
