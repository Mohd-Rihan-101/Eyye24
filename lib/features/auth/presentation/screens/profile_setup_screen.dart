import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../profile/domain/profile_update.dart';
import '../../../subscription/presentation/providers/plan_prompt_controller.dart';
import '../providers/profile_setup_controller.dart';
import '../widgets/auth_layout.dart';
import '../../../../core/theme/app_colors.dart';

/// Create Your Profile - shown after OTP verification for new users.
///
/// Continue validates locally, then saves through the real Profile API
/// (`POST /profile`, multipart) and re-reads the user from `GET /me`. Home
/// is only reached once the backend confirms the profile is complete.
class ProfileSetupScreen extends ConsumerWidget {
  const ProfileSetupScreen({super.key});

  Future<void> _submit(BuildContext context, WidgetRef ref) async {
    FocusScope.of(context).unfocus();
    final outcome = await ref.read(profileSetupProvider.notifier).submit();
    if (!context.mounted) return;
    switch (outcome) {
      case ProfileSubmitOutcome.success:
        // Home with an active plan, otherwise the optional plan prompt.
        // go(), not push(): Profile Setup must not stay on the back stack.
        final route = await ref
            .read(planPromptProvider.notifier)
            .landingRoute();
        if (context.mounted) context.go(route);
      case ProfileSubmitOutcome.sessionExpired:
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Your session has expired. Please log in again.'),
            ),
          );
        context.go(RoutePaths.authMobileNumber);
      case ProfileSubmitOutcome.invalid:
      case ProfileSubmitOutcome.failed:
      case ProfileSubmitOutcome.busy:
        break; // Errors are rendered from state; stay on this screen.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(profileSetupProvider);
    final controller = ref.read(profileSetupProvider.notifier);

    return AuthLayout(
      compact: true,
      children: [
        Center(
          child: _PhotoPicker(
            photoPath: state.photoPath,
            onTap: state.isSubmitting ? null : controller.pickPhoto,
          ),
        ),
        if (state.displayedPhotoError != null) ...[
          const SizedBox(height: 8),
          Center(
            child: Text(
              state.displayedPhotoError!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.error),
            ),
          ),
        ],
        const SizedBox(height: 14),
        const Center(
          child: Text(
            'Create Your Profile',
            textAlign: TextAlign.center,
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
            'Tell us a little about yourself.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(height: 14),
        const AuthFieldLabel('Full Name'),
        TextFormField(
          initialValue: state.name,
          keyboardType: TextInputType.name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.name],
          autovalidateMode: AutovalidateMode.onUserInteraction,
          // No length-limiting formatter: an over-long name is reported,
          // never silently truncated.
          decoration: const InputDecoration(hintText: 'Enter your full name'),
          validator: (value) => validateProfileName((value ?? '').trim()),
          forceErrorText: state.nameError,
          onChanged: controller.updateName,
        ),
        const SizedBox(height: 14),
        const AuthFieldLabel('Age Group'),
        AuthSelectField(
          hint: 'Select Age Group',
          value: state.ageGroup?.label,
          options: [for (final v in ProfileAgeGroup.values) v.label],
          onChanged: (label) =>
              controller.selectAgeGroup(ProfileAgeGroup.fromLabel(label)),
          errorText: state.ageGroupError,
        ),
        const SizedBox(height: 14),
        const AuthFieldLabel('Gender', optional: true),
        AuthSelectField(
          hint: 'Select Gender',
          value: state.gender?.label,
          options: [for (final v in ProfileGender.values) v.label],
          onChanged: (label) =>
              controller.selectGender(ProfileGender.fromLabel(label)),
          errorText: state.genderError,
        ),
        const SizedBox(height: 14),
        const AuthFieldLabel('Relationship'),
        AuthSelectField(
          hint: 'Select Relationship',
          value: state.relationship?.label,
          options: [for (final v in ProfileRelationship.values) v.label],
          onChanged: (label) => controller.selectRelationship(
            ProfileRelationship.fromLabel(label),
          ),
          errorText: state.relationshipError,
        ),
        if (state.submitError != null) ...[
          const SizedBox(height: 16),
          Text(
            state.submitError!,
            style: const TextStyle(color: AppColors.error),
          ),
        ],
        const SizedBox(height: 28),
        AuthButton(
          label: 'Continue',
          loading: state.isSubmitting,
          onPressed: () => _submit(context, ref),
        ),
      ],
    );
  }
}

class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker({required this.photoPath, required this.onTap});
  final String? photoPath;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Add profile photo, optional',
    child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: CircleAvatar(
        radius: 42,
        backgroundColor: AppColors.primarySoft,
        backgroundImage: photoPath == null
            ? null
            : FileImage(File(photoPath!)),
        child: photoPath != null
            ? null
            : const Icon(
                Icons.photo_camera_outlined,
                size: 32,
                color: AppColors.primary,
              ),
      ),
    ),
  );
}
