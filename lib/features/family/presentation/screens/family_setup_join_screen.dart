import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../../../core/theme/app_colors.dart';
import '../widgets/join_family_form.dart';

/// Onboarding "Join Family": check a Join Code and send a join request
/// ([JoinFamilyForm]). The request waits for Owner/Admin approval, so
/// onboarding simply continues to Location Setup.
class FamilySetupJoinScreen extends StatelessWidget {
  const FamilySetupJoinScreen({super.key});

  @override
  Widget build(BuildContext context) => AuthLayout(
    compact: true,
    showBack: true,
    children: [
      const Center(
        child: Text(
          'Join Family',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      const SizedBox(height: 10),
      const Center(
        child: Text(
          'Enter the Join Code shared by a family owner or admin.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, height: 1.5, color: Color(0xFF626268)),
        ),
      ),
      const SizedBox(height: 28),
      JoinFamilyForm(
        doneLabel: 'Continue to Location Setup',
        onDone: () => context.push(RoutePaths.locationPermission),
      ),
    ],
  );
}

/// "Join with a code" from the Safe Circle tab — the same [JoinFamilyForm]
/// in the app's standard scaffold.
class JoinFamilyScreen extends StatelessWidget {
  const JoinFamilyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Join a Safe Circle',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppConstants.spacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Enter the Join Code shared by a family owner or admin.',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppConstants.spacingLg),
            JoinFamilyForm(
              doneLabel: 'Back to Safe Circle',
              onDone: () => context.go(RoutePaths.safeCircle),
            ),
          ],
        ),
      ),
    );
  }
}
