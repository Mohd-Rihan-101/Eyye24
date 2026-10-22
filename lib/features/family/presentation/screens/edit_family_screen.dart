import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../domain/family_group.dart';
import '../providers/family_controller.dart';
import '../providers/family_management_providers.dart';
import '../providers/family_providers.dart';
import '../utils/family_messages.dart';

/// Edit a Safe Circle's name and type (`PATCH /families/{id}`, Owner/Admin).
/// Only changed fields are sent; success is reported once the backend
/// confirms, and the family list is fetched again.
class EditFamilyScreen extends ConsumerWidget {
  const EditFamilyScreen({super.key, required this.familyId});

  final String? familyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = familyId;
    if (id == null) {
      return const AppScaffold(
        title: 'Edit Safe Circle',
        body: AppErrorView(message: 'No Safe Circle was selected.'),
      );
    }
    final listed = ref.watch(familyProvider.select((s) => s.groupById(id)));
    if (listed != null) return _EditFamilyForm(group: listed);

    final detail = ref.watch(familyDetailProvider(id));
    return detail.when(
      loading: () =>
          const AppScaffold(title: 'Edit Safe Circle', body: AppLoader()),
      error: (error, _) => AppScaffold(
        title: 'Edit Safe Circle',
        body: AppErrorView(
          message: describeAuthError(
            error,
            fallback: 'Could not load this Safe Circle. Please try again.',
          ),
          onRetry: () => ref.invalidate(familyDetailProvider(id)),
        ),
      ),
      data: (group) => _EditFamilyForm(group: group),
    );
  }
}

class _EditFamilyForm extends ConsumerStatefulWidget {
  const _EditFamilyForm({required this.group});

  final FamilyGroup group;

  @override
  ConsumerState<_EditFamilyForm> createState() => _EditFamilyFormState();
}

class _EditFamilyFormState extends ConsumerState<_EditFamilyForm> {
  late final _nameController = TextEditingController(text: widget.group.name);
  late GroupType? _type = widget.group.type;
  Map<String, String> _fieldErrors = const {};
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _fieldErrors = const {};
      _error = null;
    });
    final result = await ref
        .read(familyActionProvider.notifier)
        .updateFamily(
          current: widget.group,
          name: _nameController.text,
          type: _type,
        );
    if (!mounted) return;
    switch (result.outcome) {
      case FamilyActionOutcome.done:
        showFamilySnackBar(context, result.message ?? 'Safe Circle updated.');
        context.pop();
      case FamilyActionOutcome.sessionExpired:
        showFamilySnackBar(
          context,
          'Your session has expired. Please log in again.',
        );
        context.go(RoutePaths.authMobileNumber);
      case FamilyActionOutcome.invalid:
      case FamilyActionOutcome.failed:
        setState(() {
          _fieldErrors = result.fieldErrors;
          _error = result.fieldErrors.isEmpty ? result.message : null;
        });
      case FamilyActionOutcome.busy:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final saving = ref.watch(
      familyActionProvider.select(
        (s) => s.isBusy(FamilyActionKeys.update(widget.group.id)),
      ),
    );
    final unknownType = widget.group.type == null
        ? widget.group.typeValue
        : null;

    return AppScaffold(
      title: 'Edit Safe Circle',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppTextField(
              controller: _nameController,
              label: 'Family/Group name',
              enabled: !saving,
              errorText: _fieldErrors['name'],
              onChanged: (_) {
                if (_fieldErrors.isNotEmpty || _error != null) {
                  setState(() {
                    _fieldErrors = const {};
                    _error = null;
                  });
                }
              },
            ),
            const SizedBox(height: AppConstants.spacingLg),
            Text('Group type', style: AppTextStyles.titleLarge),
            if (unknownType != null) ...[
              const SizedBox(height: 4),
              Text(
                'Current type: $unknownType',
                style: AppTextStyles.bodySmall,
              ),
            ],
            const SizedBox(height: AppConstants.spacingSm),
            Wrap(
              spacing: AppConstants.spacingSm,
              runSpacing: AppConstants.spacingSm,
              children: [
                for (final type in GroupType.values)
                  AppSelectableChip(
                    label: type.label,
                    selected: _type == type,
                    onTap: () {
                      if (!saving) setState(() => _type = type);
                    },
                  ),
              ],
            ),
            if (_fieldErrors['type'] case final error?) ...[
              const SizedBox(height: AppConstants.spacingSm),
              Text(
                error,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
              ),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: AppConstants.spacingLg),
              Text(
                error,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
              ),
            ],
            const SizedBox(height: AppConstants.spacingXl),
            AppButton(
              label: 'Save Changes',
              isLoading: saving,
              onPressed: saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
