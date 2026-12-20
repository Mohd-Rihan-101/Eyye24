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
import '../../domain/family_group.dart';
import '../providers/family_controller.dart';
import '../widgets/one_circle_limit.dart';

/// Create Family Group screen (docs/UI_UX_PLAN.md, Flow 4).
///
/// Layout is an implementation PROPOSAL — not a client-approved design.
///
/// Creates the family through the real `POST /families`. Success is only
/// reported once the backend confirms it; on failure the form keeps what was
/// entered so it can be corrected or retried by hand.
class CreateFamilyScreen extends ConsumerStatefulWidget {
  const CreateFamilyScreen({super.key});

  @override
  ConsumerState<CreateFamilyScreen> createState() => _CreateFamilyScreenState();
}

class _CreateFamilyScreenState extends ConsumerState<CreateFamilyScreen> {
  final _nameController = TextEditingController();
  GroupType _selectedType = GroupType.home;
  bool _touched = false;

  @override
  void initState() {
    super.initState();
    // Don't greet a fresh form with an error left over from an earlier visit.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(familyProvider.notifier).clearCreateErrors();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _handleCreate() async {
    FocusScope.of(context).unfocus();
    setState(() => _touched = true);
    final result = await ref
        .read(familyProvider.notifier)
        .createGroup(name: _nameController.text, type: _selectedType);
    if (!mounted) return;

    switch (result.outcome) {
      case CreateFamilyOutcome.created:
        _showMessage('"${result.family!.name}" was created.');
        // Back to the list, which now shows the refreshed backend data.
        context.go(RoutePaths.safeCircle);
      case CreateFamilyOutcome.createdRefreshFailed:
        _showMessage(
          '"${result.family!.name}" was created, but your family list '
          'could not be refreshed.',
        );
        context.go(RoutePaths.safeCircle);
      case CreateFamilyOutcome.sessionExpired:
        _showMessage('Your session has expired. Please log in again.');
        context.go(RoutePaths.authMobileNumber);
      case CreateFamilyOutcome.invalid:
      case CreateFamilyOutcome.failed:
      case CreateFamilyOutcome.busy:
        break; // Errors are rendered from state; stay on this screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(familyProvider);
    final controller = ref.read(familyProvider.notifier);
    final isCreating = state.isCreatingGroup;
    final nameError = _touched && _nameController.text.trim().isEmpty
        ? 'Enter a family/group name'
        : state.createFieldErrors['name'];
    final typeError = state.createFieldErrors['type'];

    return AppScaffold(
      title: 'Create Family Group',
      // One Safe Circle per user: the form only once it is known that the
      // user does not own one (also guards a deep link to this route).
      body: OneCircleCreateGate(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppConstants.spacingLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Name your Safe Circle and choose its type. You can invite '
                'your family once it is created.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppConstants.spacingLg),

              AppTextField(
                controller: _nameController,
                label: 'Family/Group name',
                hintText: 'e.g. My Family',
                errorText: nameError,
                enabled: !isCreating,
                onChanged: (_) {
                  controller.clearCreateErrors();
                  setState(() => _touched = true);
                },
              ),
              const SizedBox(height: AppConstants.spacingLg),

              Text('Group type', style: AppTextStyles.titleLarge),
              const SizedBox(height: AppConstants.spacingSm),
              Wrap(
                spacing: AppConstants.spacingSm,
                runSpacing: AppConstants.spacingSm,
                children: GroupType.values.map((type) {
                  return AppSelectableChip(
                    label: type.label,
                    selected: _selectedType == type,
                    onTap: () {
                      if (isCreating) return;
                      controller.clearCreateErrors();
                      setState(() => _selectedType = type);
                    },
                  );
                }).toList(),
              ),
              if (typeError != null) ...[
                const SizedBox(height: AppConstants.spacingSm),
                Text(
                  typeError,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ],

              if (state.createGroupError != null) ...[
                const SizedBox(height: AppConstants.spacingLg),
                Text(
                  state.createGroupError!,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ],

              const SizedBox(height: AppConstants.spacingXl),
              AppButton(
                label: 'Create Group',
                isLoading: isCreating,
                onPressed: isCreating ? null : _handleCreate,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
