import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../domain/family_member.dart';
import '../providers/family_management_providers.dart';
import '../utils/family_errors.dart';
import '../utils/family_messages.dart';
import '../widgets/family_dialogs.dart';
import '../widgets/member_list_tile.dart';

/// Pending join requests of one family (`GET /families/{id}/join-requests`,
/// Owner/Admin) with Approve / Reject. Only requests the backend returned
/// are shown; an approved person becomes an active member, so the members
/// list is fetched again too.
class JoinRequestsScreen extends ConsumerWidget {
  const JoinRequestsScreen({super.key, required this.familyId});

  final String? familyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = familyId;
    if (id == null) {
      return const AppScaffold(
        title: 'Join Requests',
        body: AppErrorView(message: 'No Safe Circle was selected.'),
      );
    }
    final requests = ref.watch(joinRequestsProvider(id));

    Future<void> refresh() async {
      ref.invalidate(joinRequestsProvider(id));
      try {
        await ref.read(joinRequestsProvider(id).future);
      } catch (_) {
        // Shown by the error state.
      }
    }

    return AppScaffold(
      title: 'Join Requests',
      body: requests.when(
        skipLoadingOnRefresh: false,
        loading: () => Semantics(
          label: 'Loading join requests',
          child: const AppLoader(),
        ),
        error: (error, _) => AppErrorView(
          message: describeFamilyError(
            error,
            fallback: 'Could not load the join requests. Please try again.',
            statusDefaults: const {
              403: 'Only the owner or an admin can see join requests.',
              404: 'This Safe Circle could not be found.',
            },
          ),
          onRetry: () => ref.invalidate(joinRequestsProvider(id)),
        ),
        data: (list) => RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppConstants.spacingLg),
            children: [
              if (list.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(AppConstants.spacingLg),
                  child: AppFeaturePlaceholder(
                    icon: Icons.how_to_reg_outlined,
                    title: 'No pending requests',
                    message:
                        'When someone sends a request with your Join Code, '
                        'it will appear here for approval.',
                    badgeLabel: null,
                  ),
                )
              else
                for (final request in list)
                  Padding(
                    key: ValueKey('join-request-${request.id}'),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _RequestCard(familyId: id, request: request),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RequestCard extends ConsumerWidget {
  const _RequestCard({required this.familyId, required this.request});

  final String familyId;
  final FamilyMember request;

  Future<void> _respond(
    BuildContext context,
    WidgetRef ref, {
    required bool approve,
  }) async {
    if (!approve) {
      final confirmed = await showFamilyConfirmDialog(
        context,
        title: 'Reject request?',
        message: '${request.displayName} will not join this Safe Circle.',
        confirmLabel: 'Reject',
        destructive: true,
      );
      if (!confirmed) return;
    }
    final result = await ref
        .read(familyActionProvider.notifier)
        .respondToJoinRequest(
          familyId: familyId,
          request: request,
          approve: approve,
        );
    if (!context.mounted) return;
    switch (result.outcome) {
      case FamilyActionOutcome.done:
        showFamilySnackBar(
          context,
          result.message ??
              (approve
                  ? '${request.displayName} is now a member.'
                  : 'Request rejected.'),
        );
      case FamilyActionOutcome.sessionExpired:
        showFamilySnackBar(
          context,
          'Your session has expired. Please log in again.',
        );
        context.go(RoutePaths.authMobileNumber);
      case FamilyActionOutcome.failed:
      case FamilyActionOutcome.invalid:
        if (result.message != null) {
          showFamilySnackBar(context, result.message!);
        }
      case FamilyActionOutcome.busy:
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(
      familyActionProvider.select(
        (s) => s.isBusy(FamilyActionKeys.joinRequest(familyId, request.id)),
      ),
    );
    final details = [
      ?request.relationshipLabel,
      ?request.mobileNumber,
    ].join(' · ');

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MemberAvatar(member: request, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.displayName,
                      style: AppTextStyles.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (details.isNotEmpty)
                      Text(details, style: AppTextStyles.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Reject',
                  variant: AppButtonVariant.outlined,
                  onPressed: busy
                      ? null
                      : () => _respond(context, ref, approve: false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  label: 'Approve',
                  isLoading: busy,
                  onPressed: busy
                      ? null
                      : () => _respond(context, ref, approve: true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
