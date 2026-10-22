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
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/family_invitation.dart';
import '../../domain/family_join_code.dart';
import '../providers/family_management_providers.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';

/// Join Code → Check → Send Join Request (FAMILY-SAFE-CIRCLE-API-ENDPOINTS
/// APIs 14 and 15). Checking a code only shows the family; sending creates a
/// pending request that an Owner/Admin must approve. Nothing here says the
/// user has joined.
///
/// Shared by onboarding ([RoutePaths.familySetupJoin]) and the Safe Circle
/// tab ([RoutePaths.familyJoin]); [doneLabel] / [onDone] is where each one
/// goes after the request is sent.
class JoinFamilyForm extends ConsumerStatefulWidget {
  const JoinFamilyForm({
    super.key,
    required this.doneLabel,
    required this.onDone,
  });

  final String doneLabel;
  final VoidCallback onDone;

  @override
  ConsumerState<JoinFamilyForm> createState() => _JoinFamilyFormState();
}

class _JoinFamilyFormState extends ConsumerState<JoinFamilyForm> {
  final _codeController = TextEditingController();
  FamilyRelationship? _relationship;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _onCodeChanged(String text) {
    final state = ref.read(joinFamilyProvider);
    if (normalizeJoinCode(text) != state.code || state.error != null) {
      ref.read(joinFamilyProvider.notifier).codeChanged();
    }
  }

  Future<void> _validate() async {
    FocusScope.of(context).unfocus();
    await ref.read(joinFamilyProvider.notifier).validate(_codeController.text);
    _checkSession();
  }

  Future<void> _submit() async {
    await ref.read(joinFamilyProvider.notifier).submit(_relationship);
    _checkSession();
  }

  /// A 401 cleared the session: say so and return to Login.
  void _checkSession() {
    if (!mounted) return;
    if (ref.read(authSessionProvider).user == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Your session has expired. Please log in again.'),
          ),
        );
      context.go(RoutePaths.authMobileNumber);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(joinFamilyProvider);
    final preview = state.preview;
    final submitted = state.step == JoinFamilyStep.submitted;
    final showPreview =
        preview != null &&
        (state.step == JoinFamilyStep.preview ||
            state.step == JoinFamilyStep.submitting ||
            submitted);

    if (submitted) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PreviewCard(preview: preview!),
          const SizedBox(height: AppConstants.spacingLg),
          AppNotice(
            tone: AppCardTone.success,
            icon: Icons.hourglass_top_rounded,
            message:
                '${state.message ?? 'Your join request was sent.'} You will '
                'become a member of ${preview.familyName} once its owner or '
                'an admin approves it.',
          ),
          const SizedBox(height: AppConstants.spacingLg),
          AppButton(label: widget.doneLabel, onPressed: widget.onDone),
          const SizedBox(height: AppConstants.spacingSm),
          AppButton(
            label: 'Use another code',
            variant: AppButtonVariant.text,
            onPressed: () {
              _codeController.clear();
              setState(() => _relationship = null);
              ref.read(joinFamilyProvider.notifier).reset();
            },
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          controller: _codeController,
          label: 'Join Code',
          hintText: 'e.g. EY8KD72P',
          prefixIcon: Icons.vpn_key_outlined,
          enabled: !state.isBusy,
          errorText: state.fieldErrors['join_code'],
          onChanged: _onCodeChanged,
        ),
        const SizedBox(height: AppConstants.spacingMd),
        if (!showPreview)
          AppButton(
            label: 'Check Code',
            isLoading: state.step == JoinFamilyStep.validating,
            onPressed: state.isBusy ? null : _validate,
          ),
        if (showPreview) ...[
          _PreviewCard(preview: preview),
          const SizedBox(height: AppConstants.spacingMd),
          const AppNotice(
            message:
                'Checking a code does not add you to the family. Send a '
                'request — an owner or admin has to approve it.',
          ),
          const SizedBox(height: AppConstants.spacingLg),
          Text('Your relationship', style: AppTextStyles.titleLarge),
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
                    if (state.isBusy) return;
                    setState(() => _relationship = option);
                  },
                ),
            ],
          ),
          if (state.fieldErrors['relationship'] case final error?) ...[
            const SizedBox(height: AppConstants.spacingSm),
            Text(
              error,
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
            ),
          ],
          const SizedBox(height: AppConstants.spacingLg),
          AppButton(
            label: 'Send Join Request',
            isLoading: state.step == JoinFamilyStep.submitting,
            onPressed: state.isBusy ? null : _submit,
          ),
        ],
        if (state.error case final error?) ...[
          const SizedBox(height: AppConstants.spacingMd),
          Text(
            error,
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
          ),
        ],
      ],
    );
  }
}

/// What `POST /families/join-code/validate` returned — only fields the
/// backend sent.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.preview});

  final JoinCodePreview preview;

  @override
  Widget build(BuildContext context) {
    final count = preview.membersCount;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  preview.familyName,
                  style: AppTextStyles.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (preview.typeLabel case final type?) AppBadge(label: type),
            ],
          ),
          if (preview.ownerName != null || count != null) ...[
            const SizedBox(height: 4),
            Text(
              [
                if (preview.ownerName case final owner?) 'Owner: $owner',
                if (count != null) '$count member${count == 1 ? '' : 's'}',
              ].join(' · '),
              style: AppTextStyles.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
