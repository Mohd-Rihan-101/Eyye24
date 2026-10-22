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
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../domain/family_invitation.dart';
import '../providers/family_invitation_providers.dart';

/// Pending Invitations: the invitations addressed to the signed-in user's
/// verified mobile number (`GET /family-invitations`), with Accept / Reject.
///
/// Opened from Safe Circle, and on top of it when a `family_invitation`
/// notification is tapped. Everything shown comes from the authenticated
/// API; [highlightInvitationId] (from the notification) only picks which
/// card to emphasise — if that invitation isn't in the list, the screen
/// says so rather than showing anything from the notification.
class PendingInvitationsScreen extends ConsumerStatefulWidget {
  const PendingInvitationsScreen({super.key, this.highlightInvitationId});

  final String? highlightInvitationId;

  @override
  ConsumerState<PendingInvitationsScreen> createState() =>
      _PendingInvitationsScreenState();
}

class _PendingInvitationsScreenState
    extends ConsumerState<PendingInvitationsScreen> {
  @override
  void initState() {
    super.initState();
    // Always show the server's current state: a list still alive from a
    // screen being replaced (e.g. a notification tap while this screen was
    // open) is re-fetched — after the first frame, since providers can't be
    // changed during a build. A fresh list fetches on its own.
    if (ref.exists(pendingInvitationsProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(pendingInvitationsProvider);
      });
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(pendingInvitationsProvider);
    try {
      await ref.read(pendingInvitationsProvider.future);
    } catch (_) {
      // Shown by the error state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final invitations = ref.watch(pendingInvitationsProvider);

    return AppScaffold(
      title: 'Invitations',
      body: invitations.when(
        // Retry shows the loader again rather than the stale error.
        skipLoadingOnRefresh: false,
        loading: () =>
            Semantics(label: 'Loading invitations', child: const AppLoader()),
        error: (error, _) => AppErrorView(
          message: describeInvitationError(
            error,
            fallback: 'Could not load your invitations. Please try again.',
          ),
          onRetry: () => ref.invalidate(pendingInvitationsProvider),
        ),
        data: (list) {
          final highlightId = widget.highlightInvitationId;
          final highlighted = highlightId == null
              ? null
              : list.where((i) => i.id == highlightId).firstOrNull;
          final ordered = [
            ?highlighted,
            ...list.where((i) => i != highlighted),
          ];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppConstants.spacingLg),
              children: [
                if (highlightId != null && highlighted == null) ...[
                  const AppNotice(
                    tone: AppCardTone.warning,
                    message:
                        'The invitation from your notification is no longer '
                        'pending. It may have been accepted, rejected, '
                        'cancelled or expired.',
                  ),
                  const SizedBox(height: AppConstants.spacingLg),
                ],
                if (ordered.isEmpty)
                  const AppCard(
                    padding: EdgeInsets.all(AppConstants.spacingLg),
                    child: AppFeaturePlaceholder(
                      icon: Icons.mark_email_unread_outlined,
                      title: 'No pending invitations',
                      message:
                          'When someone invites your mobile number to their '
                          'Safe Circle, it will appear here.',
                      badgeLabel: null,
                    ),
                  )
                else
                  for (final invitation in ordered)
                    Padding(
                      key: ValueKey('invitation-${invitation.id}'),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _InvitationCard(
                        invitation: invitation,
                        highlighted: invitation == highlighted,
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _InvitationCard extends ConsumerWidget {
  const _InvitationCard({required this.invitation, required this.highlighted});

  final FamilyInvitation invitation;
  final bool highlighted;

  String get _familyLabel => invitation.familyName ?? 'this Safe Circle';

  Future<void> _respond(
    BuildContext context,
    WidgetRef ref,
    InvitationAction action,
  ) async {
    final accept = action == InvitationAction.accept;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(accept ? 'Join $_familyLabel?' : 'Reject invitation?'),
        content: Text(
          accept
              ? "You'll become a member of this Safe Circle."
              : "You won't be added to $_familyLabel. This can't be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              accept ? 'Accept' : 'Reject',
              style: accept ? null : const TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(invitationResponseProvider.notifier)
        .respond(invitation.id, action);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    switch (result.outcome) {
      case InvitationResponseOutcome.done:
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              result.message ??
                  (accept
                      ? 'Invitation accepted. You joined $_familyLabel.'
                      : 'Invitation rejected.'),
            ),
          ),
        );
      case InvitationResponseOutcome.sessionExpired:
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Your session has expired. Please log in again.'),
          ),
        );
        context.go(RoutePaths.authMobileNumber);
      case InvitationResponseOutcome.expired:
      case InvitationResponseOutcome.unavailable:
        if (result.message case final message?) {
          messenger.showSnackBar(SnackBar(content: Text(message)));
        }
      case InvitationResponseOutcome.failed:
      case InvitationResponseOutcome.busy:
        break; // Shown on the card.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final response = ref.watch(invitationResponseProvider);
    final inFlight = response.inFlight[invitation.id];
    final error = response.errors[invitation.id];
    final now = DateTime.now();
    final expired = invitation.isExpired(now);
    final canRespond = invitation.canRespond(now);
    final statusLabel = expired ? 'Expired' : invitation.statusLabel;
    final expiresAt = invitation.expiresAt?.toLocal();

    return AppCard(
      tone: highlighted ? AppCardTone.blush : AppCardTone.surface,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (highlighted) ...[
            Text(
              'From your notification',
              style: AppTextStyles.labelSmall.copyWith(
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  invitation.familyName ?? 'Safe Circle invitation',
                  style: AppTextStyles.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (statusLabel != null) ...[
                const SizedBox(width: 8),
                AppBadge(
                  label: statusLabel,
                  color: expired ? AppColors.surfaceAlt : AppColors.cream,
                ),
              ],
            ],
          ),
          if (invitation.inviterName case final inviter?) ...[
            const SizedBox(height: 4),
            Text('Invited by $inviter', style: AppTextStyles.bodySmall),
          ],
          if (invitation.relationshipLabel != null ||
              invitation.permissionLabel != null) ...[
            const SizedBox(height: 4),
            Text(
              [
                if (invitation.relationshipLabel case final r?)
                  'Relationship: $r',
                if (invitation.permissionLabel case final p?) 'Permission: $p',
              ].join(' · '),
              style: AppTextStyles.bodySmall,
            ),
          ],
          if (expiresAt != null) ...[
            const SizedBox(height: 4),
            Text(
              '${expired ? 'Expired' : 'Expires'} ${_formatDate(expiresAt)}',
              style: AppTextStyles.bodySmall.copyWith(
                color: expired ? AppColors.error : AppColors.textSecondary,
              ),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error,
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
            ),
          ],
          if (canRespond) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Reject',
                    variant: AppButtonVariant.outlined,
                    isLoading: inFlight == InvitationAction.reject,
                    onPressed: inFlight == null
                        ? () => _respond(context, ref, InvitationAction.reject)
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    label: 'Accept',
                    isLoading: inFlight == InvitationAction.accept,
                    onPressed: inFlight == null
                        ? () => _respond(context, ref, InvitationAction.accept)
                        : null,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _formatDate(DateTime time) =>
    '${time.day} ${_months[time.month - 1]} ${time.year}';
