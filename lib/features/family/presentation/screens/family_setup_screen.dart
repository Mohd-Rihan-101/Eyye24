import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../providers/family_controller.dart';
import '../widgets/one_circle_limit.dart';
import '../../../../core/theme/app_colors.dart';

/// Onboarding step after Profile: choose to create or join a family group.
class FamilySetupScreen extends ConsumerWidget {
  const FamilySetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // One Safe Circle per user: Create only when the user is known not to
    // own one. Joining is never limited.
    final canCreate = ref.watch(familyProvider).ownsCircle == false;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return AuthLayout(
      compact: true,
      verticalCenter: true,
      showBack: true,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 16 * (1 - t)),
              child: child,
            ),
          ),
          child: const Column(
            children: [
              _FamilyIllustration(),
              SizedBox(height: 24),
              Text(
                'Create Your Safe Circle',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Connect your family members in one private safety group.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: Color(0xFF626268),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        if (canCreate)
          AuthButton(
            label: 'Create Family',
            onPressed: () => context.push(RoutePaths.familySetupCreate),
          )
        else
          const OneCircleLimitNotice(),
        const SizedBox(height: 14),
        AuthOutlinedButton(
          label: 'Join Family',
          onPressed: () => context.push(RoutePaths.familySetupJoin),
        ),
      ],
    );
  }
}

class _FamilyIllustration extends StatelessWidget {
  const _FamilyIllustration();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Family safety circle',
    child: SizedBox(
      width: 148,
      height: 148,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primarySoft,
            ),
          ),
          Container(
            width: 108,
            height: 108,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: const Color(0xFFFFD3DD)),
            ),
            child: const Icon(
              Icons.groups_rounded,
              size: 60,
              color: AppColors.primary,
            ),
          ),
          Positioned(
            right: 8,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppColors.brandGradient,
              ),
              child: const Icon(
                Icons.shield_outlined,
                size: 18,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
