import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/demo_badge.dart';
import '../../domain/family_member.dart';
import '../providers/demo_family_controller.dart';
import '../providers/family_controller.dart';
import '../providers/family_management_providers.dart';
import '../providers/family_providers.dart';
import '../utils/family_messages.dart';
import '../widgets/family_dialogs.dart';

/// Route `extra` for [RoutePaths.familyMemberDetail]: the member and the
/// family they belong to (needed by every member API).
class MemberDetailArgs {
  const MemberDetailArgs({required this.familyId, required this.member});

  final String familyId;
  final FamilyMember member;
}

/// Member Detail (docs/UI_UX_PLAN.md, Flow 4).
///
/// Layout is an implementation PROPOSAL — not a client-approved design.
///
/// For a backend member of [familyId]: Manage Permission
/// (`PATCH .../members/{id}`), Remove Member (`DELETE .../members/{id}`) and
/// Transfer Ownership (`POST .../transfer-ownership`), each reported only
/// after the backend answers. Which actions are offered follows the
/// signed-in user's role as the backend reports it ([FamilyRole]); the
/// backend still decides. For a DEMO member (on-device data from
/// [demoFamilyProvider]) permission and removal apply locally only.
class MemberDetailScreen extends ConsumerWidget {
  const MemberDetailScreen({super.key, required this.member, this.familyId});

  final FamilyMember member;

  /// The member's family. Null only for a legacy route without one; member
  /// actions then explain how to reach them instead of being sent.
  final String? familyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A demo member is re-read from its provider so a permission change
    // shows immediately.
    final demo = ref.watch(demoFamilyProvider).byMemberId(this.member.id);
    final isDemo = demo != null;
    final id = familyId;

    // A backend member is re-read from the latest members list, so a change
    // made here (or a removal) shows as soon as the list is fetched again.
    final members = !isDemo && id != null
        ? ref.watch(familyMembersProvider(id))
        : null;
    final latest = members?.value;
    final current = latest?.where((m) => m.id == this.member.id).firstOrNull;
    final isGone = latest != null && current == null && !members!.isLoading;
    final member = demo?.toMember() ?? current ?? this.member;
    final mobile = isDemo ? demo.maskedMobile : member.mobileNumber;

    final group = id == null ? null : ref.watch(familyProvider).groupById(id);
    final role = group == null
        ? const FamilyRole()
        : FamilyRole.of(group, members: latest);
    final actions = ref.watch(familyActionProvider);
    final busyPermission =
        id != null &&
        actions.isBusy(FamilyActionKeys.permission(id, member.id));
    final busyRemove =
        id != null && actions.isBusy(FamilyActionKeys.remove(id, member.id));
    final busyTransfer =
        id != null && actions.isBusy(FamilyActionKeys.transfer(id));

    void snack(String message) => showFamilySnackBar(context, message);

    /// Reports a backend action's result; true when it was done.
    bool report(FamilyActionResult result, String success) {
      if (!context.mounted) return false;
      switch (result.outcome) {
        case FamilyActionOutcome.done:
          snack(result.message ?? success);
          return true;
        case FamilyActionOutcome.sessionExpired:
          snack('Your session has expired. Please log in again.');
          context.go(RoutePaths.authMobileNumber);
        case FamilyActionOutcome.invalid:
        case FamilyActionOutcome.failed:
          if (result.message != null) snack(result.message!);
        case FamilyActionOutcome.busy:
          break;
      }
      return false;
    }

    void noFamily() => snack(
      'Open this member from their Safe Circle dashboard to manage them.',
    );

    void managePermission() => showManagePermissionDialog(
      context,
      member,
      onSave: (level) async {
        if (isDemo) {
          ref.read(demoFamilyProvider.notifier).setPermission(demo.id, level);
          snack('Permission updated for this demo member.');
          return;
        }
        if (id == null) return noFamily();
        final result = await ref
            .read(familyActionProvider.notifier)
            .updateMemberPermission(
              familyId: id,
              member: member,
              permission: level,
            );
        report(result, 'Permission changed to ${level.label}.');
      },
    );

    void remove() => showRemoveOrLeaveConfirmation(
      context,
      isSelf: false,
      onConfirmed: () async {
        final navigator = Navigator.of(context);
        if (isDemo) {
          snack('Demo member removed from this device.');
          ref.read(demoFamilyProvider.notifier).remove(demo.id);
          if (navigator.canPop()) navigator.pop();
          return;
        }
        if (id == null) return noFamily();
        final result = await ref
            .read(familyActionProvider.notifier)
            .removeMember(familyId: id, member: member);
        if (report(result, '${member.displayName} was removed.') &&
            navigator.canPop()) {
          navigator.pop();
        }
      },
    );

    Future<void> transfer() async {
      if (id == null) return noFamily();
      final confirmed = await showFamilyConfirmDialog(
        context,
        title: 'Transfer ownership?',
        message:
            '${member.displayName} will become the owner of this Safe '
            'Circle. You will stay a member, and only the new owner can '
            'transfer it again.',
        confirmLabel: 'Transfer',
        destructive: true,
      );
      if (!confirmed) return;
      final result = await ref
          .read(familyActionProvider.notifier)
          .transferOwnership(familyId: id, member: member);
      report(result, '${member.displayName} is now the owner.');
    }

    final isActive = member.status == null || member.isActive;
    final showManage = !isGone && (isDemo || role.mayManage) && !member.isOwner;
    final showRemove = showManage && !member.isCurrentUser;
    final showTransfer =
        !isDemo &&
        !isGone &&
        role.mayTransferOwnership &&
        !member.isCurrentUser &&
        !member.isOwner &&
        isActive;

    return AppScaffold(
      title: 'Member Detail',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Column(
                children: [
                  const CircleAvatar(
                    radius: 40,
                    backgroundColor: AppColors.surfaceAlt,
                    child: Icon(
                      Icons.person_outline,
                      size: 40,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppConstants.spacingMd),
                  Text(
                    member.isCurrentUser
                        ? '${member.displayName} (You)'
                        : member.displayName,
                    style: AppTextStyles.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                  if (member.permissionLabel != null ||
                      member.isOwner ||
                      isDemo) ...[
                    const SizedBox(height: AppConstants.spacingSm),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (member.isOwner) const AppBadge(label: 'Owner'),
                        if (member.permissionLabel != null)
                          AppBadge(label: member.permissionLabel!),
                        if (isDemo) const DemoBadge(label: 'DEMO MEMBER'),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppConstants.spacingXl),

            if (isDemo) ...[
              const AppNotice(
                tone: AppCardTone.warning,
                icon: Icons.science_outlined,
                message:
                    'This member exists on this device only, for '
                    'demonstration. They are not a real member of your Safe '
                    'Circle on the server.',
              ),
              const SizedBox(height: AppConstants.spacingMd),
            ],
            if (isGone) ...[
              const AppNotice(
                tone: AppCardTone.warning,
                message: 'This person is no longer a member of this Safe Circle.',
              ),
              const SizedBox(height: AppConstants.spacingMd),
            ],
            if (member.relationshipLabel != null) ...[
              Text('Relationship', style: AppTextStyles.bodySmall),
              Text(member.relationshipLabel!, style: AppTextStyles.bodyLarge),
              const SizedBox(height: AppConstants.spacingMd),
            ],
            if (mobile != null) ...[
              Text('Mobile number', style: AppTextStyles.bodySmall),
              Text(mobile, style: AppTextStyles.bodyLarge),
              const SizedBox(height: AppConstants.spacingMd),
            ],
            if (member.statusLabel != null && !member.isActive && !isDemo) ...[
              Text('Status', style: AppTextStyles.bodySmall),
              Text(member.statusLabel!, style: AppTextStyles.bodyLarge),
              const SizedBox(height: AppConstants.spacingMd),
            ],

            const SizedBox(height: AppConstants.spacingLg),
            if (showManage) ...[
              AppButton(
                label: 'Manage Permission',
                variant: AppButtonVariant.outlined,
                isLoading: busyPermission,
                onPressed: managePermission,
              ),
              const SizedBox(height: AppConstants.spacingMd),
            ],
            if (showTransfer) ...[
              AppButton(
                label: 'Transfer Ownership',
                variant: AppButtonVariant.outlined,
                isLoading: busyTransfer,
                onPressed: transfer,
              ),
              const SizedBox(height: AppConstants.spacingMd),
            ],
            if (showRemove)
              AppButton(
                label: 'Remove Member',
                variant: AppButtonVariant.destructive,
                isLoading: busyRemove,
                onPressed: remove,
              )
            else if (member.isCurrentUser)
              Text(
                "This is you — leave the group from the Safe Circle dashboard.",
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              )
            else if (member.isOwner && !isGone)
              Text(
                'The owner can only be changed by the owner, through Transfer '
                'Ownership.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
