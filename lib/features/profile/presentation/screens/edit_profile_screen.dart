import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/providers/profile_setup_controller.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../domain/profile_update.dart';
import 'profile_screen.dart';

/// Edit Profile.
///
/// Connected to the real Profile API: it reuses [ProfileSetupController]
/// (the same validation and `POST /profile` → `GET /me` round trip as
/// Create Your Profile), prefilled from the signed-in user. A save is only
/// reported once the backend has confirmed it.
class EditProfileScreen extends ConsumerWidget {
  const EditProfileScreen({super.key});

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    FocusScope.of(context).unfocus();
    final outcome = await ref.read(profileSetupProvider.notifier).submit();
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    switch (outcome) {
      case ProfileSubmitOutcome.success:
        messenger.showSnackBar(
          const SnackBar(content: Text('Profile updated.')),
        );
        context.pop();
      case ProfileSubmitOutcome.sessionExpired:
        messenger.showSnackBar(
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
    final user = ref.watch(authSessionProvider.select((s) => s.user));

    return AppScaffold(
      title: 'Edit Profile',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Semantics(
                button: true,
                label: 'Change profile photo',
                child: InkWell(
                  onTap: state.isSubmitting ? null : controller.pickPhoto,
                  customBorder: const CircleBorder(),
                  child: Stack(
                    children: [
                      if (state.photoPath != null)
                        CircleAvatar(
                          radius: 44,
                          backgroundImage: FileImage(File(state.photoPath!)),
                        )
                      else
                        ProfileAvatar(
                          name: state.trimmedName,
                          photoUrl: user?.profilePhoto,
                          size: 88,
                        ),
                      const Positioned(
                        right: 0,
                        bottom: 0,
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: AppColors.primary,
                          child: Icon(
                            Icons.photo_camera_outlined,
                            size: 16,
                            color: AppColors.textOnPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (state.displayedPhotoError != null) ...[
              const SizedBox(height: 8),
              Text(
                state.displayedPhotoError!,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
              ),
            ],
            const SizedBox(height: 20),
            const AuthFieldLabel('Full Name'),
            TextFormField(
              initialValue: state.name,
              keyboardType: TextInputType.name,
              textCapitalization: TextCapitalization.words,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              decoration: const InputDecoration(
                hintText: 'Enter your full name',
              ),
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
            const SizedBox(height: 14),
            const AuthFieldLabel('Mobile Number'),
            TextFormField(
              key: ValueKey(user?.mobile),
              initialValue: user == null ? '' : maskMobile(user.mobile),
              enabled: false,
            ),
            const SizedBox(height: 10),
            const AppNotice(
              message:
                  'Changing your mobile number needs OTP re-verification, '
                  'which is not available yet.',
            ),
            if (state.submitError != null) ...[
              const SizedBox(height: 16),
              Text(
                state.submitError!,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.error,
                ),
              ),
            ],
            const SizedBox(height: 24),
            AppButton(
              label: 'Save Changes',
              isLoading: state.isSubmitting,
              onPressed: () => _save(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}
