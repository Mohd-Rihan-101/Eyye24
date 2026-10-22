import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../domain/family_join_code.dart';
import '../providers/family_management_providers.dart';
import '../utils/family_errors.dart';
import '../utils/family_messages.dart';
import '../widgets/family_dialogs.dart';

/// A family's Join Code (Owner/Admin): `GET /families/{id}/join-code`,
/// enable/disable (`PATCH .../join-code`) and regenerate
/// (`POST .../join-code/regenerate`, which invalidates the old code). The
/// code shown is always the one the backend last returned.
class JoinCodeScreen extends ConsumerWidget {
  const JoinCodeScreen({super.key, required this.familyId});

  final String? familyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = familyId;
    if (id == null) {
      return const AppScaffold(
        title: 'Join Code',
        body: AppErrorView(message: 'No Safe Circle was selected.'),
      );
    }
    final code = ref.watch(joinCodeProvider(id));
    return AppScaffold(
      title: 'Join Code',
      body: code.when(
        skipLoadingOnRefresh: false,
        loading: () =>
            Semantics(label: 'Loading Join Code', child: const AppLoader()),
        error: (error, _) => AppErrorView(
          message: describeFamilyError(
            error,
            fallback: 'Could not load the Join Code. Please try again.',
            statusDefaults: const {
              403: 'Only the owner or an admin can see the Join Code.',
              404: 'This Safe Circle could not be found.',
            },
          ),
          onRetry: () => ref.invalidate(joinCodeProvider(id)),
        ),
        data: (info) => _JoinCodeBody(familyId: id, info: info),
      ),
    );
  }
}

class _JoinCodeBody extends ConsumerWidget {
  const _JoinCodeBody({required this.familyId, required this.info});

  final String familyId;
  final JoinCodeInfo info;

  void _report(BuildContext context, FamilyActionResult result, String done) {
    if (!context.mounted) return;
    switch (result.outcome) {
      case FamilyActionOutcome.done:
        showFamilySnackBar(context, result.message ?? done);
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

  Future<void> _regenerate(BuildContext context, WidgetRef ref) async {
    final confirmed = await showFamilyConfirmDialog(
      context,
      title: 'Generate a new code?',
      message:
          'The current code will stop working immediately. Anyone who has '
          'it will need the new code to send a join request.',
      confirmLabel: 'Generate',
      destructive: true,
    );
    if (!confirmed) return;
    final result = await ref
        .read(familyActionProvider.notifier)
        .regenerateJoinCode(familyId);
    if (context.mounted) _report(context, result, 'A new Join Code was issued.');
  }

  Future<void> _setEnabled(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    final result = await ref
        .read(familyActionProvider.notifier)
        .setJoinCodeEnabled(familyId: familyId, enabled: enabled);
    if (context.mounted) {
      _report(
        context,
        result,
        enabled ? 'Join Code enabled.' : 'Join Code disabled.',
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(
      familyActionProvider.select(
        (s) => s.isBusy(FamilyActionKeys.joinCode(familyId)),
      ),
    );
    final code = info.code;
    final enabled = info.enabled;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(joinCodeProvider(familyId));
        try {
          await ref.read(joinCodeProvider(familyId).future);
        } catch (_) {
          // Shown by the error state.
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        children: [
          Text(
            'Share this code with family members. They can check it and send '
            'a join request, which you or an admin must approve.',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppConstants.spacingLg),
          AppCard(
            padding: const EdgeInsets.all(AppConstants.spacingLg),
            child: Column(
              children: [
                SelectableText(
                  code ?? 'Not available',
                  key: const ValueKey('join-code-value'),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.headlineMedium.copyWith(
                    letterSpacing: code == null ? 0 : 4,
                    color: enabled == false
                        ? AppColors.textSecondary
                        : AppColors.textPrimary,
                  ),
                ),
                if (code != null) ...[
                  const SizedBox(height: AppConstants.spacingSm),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: code));
                      if (context.mounted) {
                        showFamilySnackBar(context, 'Join Code copied.');
                      }
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppConstants.spacingMd),
          if (enabled == false) ...[
            const AppNotice(
              tone: AppCardTone.warning,
              message:
                  'This code is disabled. Nobody can send a join request '
                  'with it until you enable it.',
            ),
            const SizedBox(height: AppConstants.spacingMd),
          ],
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Accept join requests'),
              subtitle: Text(
                enabled == null
                    ? 'The server did not report whether the code is on.'
                    : enabled
                    ? 'The code can be used to send join requests.'
                    : 'The code cannot be used right now.',
              ),
              value: enabled ?? false,
              onChanged: busy || enabled == null
                  ? null
                  : (value) => _setEnabled(context, ref, value),
            ),
          ),
          if (enabled == null) ...[
            const SizedBox(height: AppConstants.spacingSm),
            Wrap(
              spacing: AppConstants.spacingSm,
              children: [
                TextButton(
                  onPressed: busy ? null : () => _setEnabled(context, ref, true),
                  child: const Text('Enable'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _setEnabled(context, ref, false),
                  child: const Text('Disable'),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppConstants.spacingLg),
          AppButton(
            label: 'Generate New Code',
            variant: AppButtonVariant.outlined,
            isLoading: busy,
            onPressed: busy ? null : () => _regenerate(context, ref),
          ),
        ],
      ),
    );
  }
}
