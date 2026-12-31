import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/demo/demo_mode.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/demo_badge.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../domain/family_member.dart';
import '../providers/demo_family_controller.dart';
import '../providers/family_controller.dart';
import '../providers/family_management_providers.dart';
import '../providers/family_providers.dart';
import '../utils/family_messages.dart';
import '../widgets/family_dialogs.dart';
import '../widgets/member_list_tile.dart';
import 'member_detail_screen.dart';

/// Family Dashboard / Group Detail (docs/UI_UX_PLAN.md, Flow 4).
///
/// Layout is an implementation PROPOSAL — not a client-approved design.
///
/// Shows a family from the backend-loaded list (or, when it isn't in the
/// list yet, from `GET /families/{id}`) and its members from
/// `GET /families/{id}/members` (never fake data). "+ Add Member" sends a
/// real invitation; Edit, Join requests and Join Code are offered to an
/// Owner/Admin ([FamilyRole]); Leave Group calls `POST .../leave` (an Owner
/// is asked to transfer ownership first). The backend decides every action.
class FamilyDashboardScreen extends ConsumerWidget {
  const FamilyDashboardScreen({
    super.key,
    this.familyId,
    this.missedCheckInUserId,
  });

  /// The family to show; null falls back to the user's first family.
  final String? familyId;

  /// Account id of a member who missed a safety check-in (from a tapped
  /// `safety_check_missed` notification). Only picks which loaded member
  /// the notice names; nothing from the notification is shown.
  final String? missedCheckInUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(familyProvider);
    final id = familyId;
    var group = id == null ? state.primaryGroup : state.groupById(id);

    if (group == null && state.isListLoading) {
      return const AppScaffold(title: 'Safe Circle', body: AppLoader());
    }

    if (group == null && id != null) {
      final detail = ref.watch(familyDetailProvider(id));
      if (detail.isLoading) {
        return const AppScaffold(title: 'Safe Circle', body: AppLoader());
      }
      group = detail.value;
    }

    if (group == null) {
      // Defensive fallback — guard against navigating here directly, or the
      // family no longer being in the user's list.
      return AppScaffold(
        title: 'Safe Circle',
        body: AppErrorView(
          message: 'No Safe Circle found yet.',
          onRetry: () => context.go(RoutePaths.safeCircle),
        ),
      );
    }

    final groupId = group.id;
    final membersCount = group.membersCount;
    final typeLabel = group.typeLabel;
    final demoMode = ref.watch(demoModeProvider);
    final demo = demoMode
        ? ref.watch(demoFamilyProvider)
        : const <DemoInvitation>[];
    final demoMembers = demo.membersOf(group.id);
    final demoInvitations = demo.openOf(group.id);
    final role = FamilyRole.of(
      group,
      members: ref.watch(familyMembersProvider(groupId)).value,
    );
    final leaving = ref.watch(
      familyActionProvider.select(
        (s) => s.isBusy(FamilyActionKeys.leave(groupId)),
      ),
    );
    final currentGroup = group;

    Future<void> leave() async {
      if (role.mustTransferBeforeLeaving) {
        await showFamilyConfirmDialog(
          context,
          title: 'Transfer ownership first',
          message:
              'You are the owner of this Safe Circle. Open another active '
              'member and choose Transfer Ownership before leaving.',
          confirmLabel: 'OK',
        );
        return;
      }
      await showRemoveOrLeaveConfirmation(
        context,
        isSelf: true,
        onConfirmed: () async {
          final result = await ref
              .read(familyActionProvider.notifier)
              .leaveFamily(currentGroup, role);
          if (!context.mounted) return;
          switch (result.outcome) {
            case FamilyActionOutcome.done:
              showFamilySnackBar(
                context,
                result.message ?? 'You left ${currentGroup.name}.',
              );
              context.go(RoutePaths.safeCircle);
            case FamilyActionOutcome.sessionExpired:
              showFamilySnackBar(
                context,
                'Your session has expired. Please log in again.',
              );
              context.go(RoutePaths.authMobileNumber);
            case FamilyActionOutcome.invalid:
            case FamilyActionOutcome.failed:
              if (result.message != null) {
                showFamilySnackBar(context, result.message!);
              }
            case FamilyActionOutcome.busy:
              break;
          }
        },
      );
    }

    return AppScaffold(
      title: group.name,
      actions: [
        if (role.mayManage)
          IconButton(
            tooltip: 'Edit Safe Circle',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push(RoutePaths.familyEdit, extra: groupId),
          ),
      ],
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(group.name, style: AppTextStyles.headlineMedium),
                ),
                if (typeLabel != null) AppBadge(label: typeLabel),
              ],
            ),
            if (membersCount != null) ...[
              const SizedBox(height: AppConstants.spacingXs),
              Text(
                // The backend's count, with on-device demo members counted
                // separately so the real number is never inflated.
                '$membersCount member${membersCount == 1 ? '' : 's'}'
                '${demoMembers.isEmpty ? '' : ' + ${demoMembers.length} demo'}',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: AppConstants.spacingLg),

            if (role.mayManage) ...[
              AppButton(
                label: '+ Add Member',
                variant: AppButtonVariant.outlined,
                onPressed: () =>
                    context.push(RoutePaths.familyInvite, extra: groupId),
              ),
              const SizedBox(height: AppConstants.spacingMd),
              _ManageTile(
                icon: Icons.how_to_reg_outlined,
                title: 'Join requests',
                subtitle: 'Approve people who used your Join Code',
                onTap: () =>
                    context.push(RoutePaths.familyJoinRequests, extra: groupId),
              ),
              const SizedBox(height: 12),
              _ManageTile(
                icon: Icons.vpn_key_outlined,
                title: 'Join Code',
                subtitle: 'Share, turn off or replace the code',
                onTap: () =>
                    context.push(RoutePaths.familyJoinCode, extra: groupId),
              ),
              const SizedBox(height: AppConstants.spacingLg),
            ],

            if (missedCheckInUserId case final missedId?) ...[
              _MissedCheckInNotice(familyId: group.id, userId: missedId),
              const SizedBox(height: AppConstants.spacingLg),
            ],

            _MembersSection(familyId: group.id, demoMembers: demoMembers),

            if (demoInvitations.isNotEmpty) ...[
              const SizedBox(height: AppConstants.spacingLg),
              _DemoInvitationsSection(invitations: demoInvitations),
            ],

            const SizedBox(height: AppConstants.spacingXl),
            AppButton(
              label: 'Leave Group',
              variant: AppButtonVariant.destructive,
              isLoading: leaving,
              onPressed: leave,
            ),
            if (role.mustTransferBeforeLeaving) ...[
              const SizedBox(height: AppConstants.spacingSm),
              Text(
                'As the owner, transfer ownership to another member before '
                'leaving.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Names the member who missed a safety check-in, from the members list the
/// server returned. A member who is not (or no longer) in the list gets a
/// generic line; nothing is taken from the notification.
class _MissedCheckInNotice extends ConsumerWidget {
  const _MissedCheckInNotice({required this.familyId, required this.userId});

  final String familyId;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(familyMembersProvider(familyId)).value;
    final member = members?.where((m) => m.userId == userId).firstOrNull;
    final who = member?.displayName ?? 'A member of this Safe Circle';
    return AppNotice(
      icon: Icons.warning_amber_rounded,
      tone: AppCardTone.warning,
      message:
          '$who missed a safety check-in. Try calling them, or check the '
          'map if they share their location.',
    );
  }
}

/// An Owner/Admin entry on the dashboard (Join requests, Join Code).
class _ManageTile extends StatelessWidget {
  const _ManageTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: AppCard(
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          children: [
            AppIconBadge(
              icon: icon,
              background: AppColors.primarySoft,
              foreground: AppColors.primary,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTextStyles.titleMedium),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppTextStyles.bodySmall),
                ],
              ),
            ),
            const ExcludeSemantics(
              child: Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The family's members, fetched for [familyId]. Loading, empty and error
/// are distinct: nothing is listed until the backend has answered.
class _MembersSection extends ConsumerWidget {
  const _MembersSection({required this.familyId, required this.demoMembers});

  final String familyId;

  /// Accepted demo invitations, listed after the backend's members and
  /// marked "Demo".
  final List<DemoInvitation> demoMembers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(familyMembersProvider(familyId));
    final loadedCount = members.hasValue && !members.isLoading
        ? members.requireValue.length + demoMembers.length
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                'Members',
                style: AppTextStyles.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // Counted from the list actually shown below.
            if (loadedCount != null && loadedCount > 0) ...[
              const SizedBox(width: AppConstants.spacingSm),
              AppBadge(label: '$loadedCount'),
            ],
          ],
        ),
        const SizedBox(height: 12),
        members.when(
          // Retry shows the loader again rather than the stale error.
          skipLoadingOnRefresh: false,
          loading: () => Semantics(
            label: 'Loading members',
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: AppConstants.spacingLg),
              child: AppLoader(),
            ),
          ),
          error: (error, _) => AppCard(
            child: AppErrorView(
              message: describeAuthError(
                error,
                fallback: 'Could not load the members. Please try again.',
              ),
              onRetry: () => ref.invalidate(familyMembersProvider(familyId)),
            ),
          ),
          data: (list) => list.isEmpty && demoMembers.isEmpty
              ? const AppCard(
                  padding: EdgeInsets.all(AppConstants.spacingLg),
                  child: AppFeaturePlaceholder(
                    icon: Icons.groups_outlined,
                    title: 'No members yet',
                    message: 'This family has no members to show yet.',
                    badgeLabel: null,
                  ),
                )
              : Column(
                  children: [
                    // Keyed by membership ID — names can repeat.
                    for (final member in list)
                      Padding(
                        key: ValueKey(member.id),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: MemberListTile(
                          member: member,
                          onTap: () => context.push(
                            RoutePaths.familyMemberDetail,
                            extra: MemberDetailArgs(
                              familyId: familyId,
                              member: member,
                            ),
                          ),
                        ),
                      ),
                    for (final invitation in demoMembers)
                      Padding(
                        key: ValueKey(invitation.memberId),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: MemberListTile(
                          member: invitation.toMember(),
                          isDemo: true,
                          onTap: () => context.push(
                            RoutePaths.familyMemberDetail,
                            extra: invitation.toMember(),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Pending/declined DEMO invitations for this family.
///
/// No invitee exists, so the person holding this device plays both sides:
/// "Mark accepted" turns the invitation into a demo member, "Mark declined"
/// shows the declined state, and "Cancel" removes it. Nothing is sent.
class _DemoInvitationsSection extends ConsumerWidget {
  const _DemoInvitationsSection({required this.invitations});

  final List<DemoInvitation> invitations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(demoFamilyProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                'Invitations',
                style: AppTextStyles.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppConstants.spacingSm),
            const DemoBadge(),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Demo invitations on this device — no SMS was sent to these '
          'numbers.',
          style: AppTextStyles.bodySmall,
        ),
        const SizedBox(height: 12),
        for (final invitation in invitations)
          Padding(
            key: ValueKey('demo-invitation-${invitation.id}'),
            padding: const EdgeInsets.only(bottom: 12),
            child: AppCard(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          invitation.displayName,
                          style: AppTextStyles.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppBadge(
                        label: invitation.status.label,
                        color:
                            invitation.status == DemoInvitationStatus.declined
                            ? AppColors.surfaceAlt
                            : AppColors.cream,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      invitation.maskedMobile,
                      ?invitation.relationship,
                      invitation.permission.label,
                    ].join(' · '),
                    style: AppTextStyles.bodySmall,
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      if (invitation.status ==
                          DemoInvitationStatus.pending) ...[
                        TextButton(
                          onPressed: () => controller.setStatus(
                            invitation.id,
                            DemoInvitationStatus.accepted,
                          ),
                          child: const Text('Mark accepted'),
                        ),
                        TextButton(
                          onPressed: () => controller.setStatus(
                            invitation.id,
                            DemoInvitationStatus.declined,
                          ),
                          child: const Text('Mark declined'),
                        ),
                      ] else
                        TextButton(
                          onPressed: () => controller.setStatus(
                            invitation.id,
                            DemoInvitationStatus.pending,
                          ),
                          child: const Text('Invite again'),
                        ),
                      TextButton(
                        onPressed: () => controller.remove(invitation.id),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
