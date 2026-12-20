import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../domain/family_group.dart';
import '../providers/family_controller.dart';
import '../providers/family_setup_draft.dart';
import '../widgets/one_circle_limit.dart';
import '../../../../core/theme/app_colors.dart';

/// Onboarding Create Family form: Family Group Name + Group Type.
///
/// A valid submit creates the family through the real `POST /families` and
/// only then moves on to Add Family Members. On failure the form keeps what
/// was entered.
class FamilySetupCreateScreen extends ConsumerWidget {
  const FamilySetupCreateScreen({super.key});

  Future<void> _submit(
    BuildContext context,
    WidgetRef ref,
    FamilySetupDraft draft,
  ) async {
    FocusScope.of(context).unfocus();
    final result = await ref
        .read(familyProvider.notifier)
        .createGroup(name: draft.name, type: draft.type);
    if (!context.mounted) return;
    switch (result.outcome) {
      case CreateFamilyOutcome.created:
      case CreateFamilyOutcome.createdRefreshFailed:
        // Replace, not push: going back must not land on a filled-in form
        // that would create the same family again.
        context.pushReplacement(
          RoutePaths.familySetupMembers,
          extra: result.family?.id,
        );
      case CreateFamilyOutcome.sessionExpired:
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Your session has expired. Please log in again.'),
            ),
          );
        context.go(RoutePaths.authMobileNumber);
      case CreateFamilyOutcome.invalid:
      case CreateFamilyOutcome.failed:
      case CreateFamilyOutcome.busy:
        break; // Errors are rendered from state; stay on this screen.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(familySetupDraftProvider);
    final controller = ref.read(familySetupDraftProvider.notifier);
    final family = ref.watch(familyProvider);
    final familyController = ref.read(familyProvider.notifier);
    final isCreating = family.isCreatingGroup;
    // One Safe Circle per user: the form only once it is known that the
    // user does not own one (also guards a deep link to this route).
    if (!oneCircleFormAllowed(context, family)) {
      return const AuthLayout(
        compact: true,
        showBack: true,
        children: [OneCircleCreateGate(child: SizedBox.shrink())],
      );
    }
    return AuthLayout(
      compact: true,
      showBack: true,
      children: [
        const Center(
          child: Text(
            'Create Family',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Center(
          child: Text(
            'Name your group and choose its type.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: Color(0xFF626268)),
          ),
        ),
        const SizedBox(height: 24),
        const AuthFieldLabel('Family Group Name'),
        TextFormField(
          initialValue: draft.name,
          enabled: !isCreating,
          keyboardType: TextInputType.text,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          inputFormatters: [LengthLimitingTextInputFormatter(50)],
          decoration: const InputDecoration(
            hintText: 'Enter family group name',
          ),
          validator: (value) => (value == null || value.trim().isEmpty)
              ? 'Enter a family group name'
              : null,
          forceErrorText: family.createFieldErrors['name'],
          onChanged: (value) {
            familyController.clearCreateErrors();
            controller.updateName(value);
          },
        ),
        const SizedBox(height: 16),
        const AuthFieldLabel('Group Type'),
        AuthSelectField(
          hint: 'Select Group Type',
          value: draft.type?.label,
          options: GroupType.values.map((t) => t.label).toList(),
          onChanged: (label) {
            if (isCreating) return;
            familyController.clearCreateErrors();
            controller.selectType(
              label == null
                  ? null
                  : GroupType.values.firstWhere((t) => t.label == label),
            );
          },
          validator: (value) => value == null ? 'Select a group type' : null,
          errorText: family.createFieldErrors['type'],
        ),
        if (family.createGroupError != null) ...[
          const SizedBox(height: 16),
          Text(
            family.createGroupError!,
            style: const TextStyle(color: AppColors.error),
          ),
        ],
        const SizedBox(height: 28),
        AuthButton(
          label: 'Create Group',
          loading: isCreating,
          onPressed: draft.isValid ? () => _submit(context, ref, draft) : null,
        ),
      ],
    );
  }
}
