import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../providers/location_permission_controller.dart';
import '../providers/location_providers.dart';
import '../../../../core/theme/app_colors.dart';

/// First Location Setup screen: explains why EYYE24 wants location access.
///
/// Both actions record a local choice (see [LocationPermissionController])
/// and move on to Tracking Mode. With live location on
/// ([locationApiEnabledProvider]), "Allow" also shows the real system
/// location prompt; nothing is shared until the user starts sharing.
class LocationPermissionScreen extends ConsumerWidget {
  const LocationPermissionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final controller = ref.read(locationPermissionProvider.notifier);

    return AuthLayout(
      compact: true,
      showBack: true,
      children: [
        _FadeSlideIn(
          reduceMotion: reduceMotion,
          child: const Column(
            children: [
              _LocationIllustration(),
              SizedBox(height: 24),
              Text(
                'Keep Your Family Connected',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Allow location access so your family can stay connected '
                'and you can use EYYE24 safety features when needed.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.5,
                  color: Color(0xFF626268),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const _BenefitCard(
          icon: Icons.location_on_rounded,
          title: 'Live Location',
          body: 'Share your location with your Safe Circle.',
        ),
        const SizedBox(height: 10),
        const _BenefitCard(
          icon: Icons.shield_outlined,
          title: 'Safety Protection',
          body: "Help your family know you're safe when it matters.",
        ),
        const SizedBox(height: 10),
        const _BenefitCard(
          icon: Icons.warning_amber_rounded,
          title: 'Emergency Support',
          body: 'Your location can be shared during an emergency.',
        ),
        const SizedBox(height: 26),
        AuthButton(
          label: 'Allow Location Access',
          onPressed: () async {
            controller.grant();
            // Live location: this is the in-context moment to ask the
            // system. Asking does not start sharing — that needs its own
            // explicit "Start sharing" consent later.
            if (ref.read(locationApiEnabledProvider)) {
              await ref.read(deviceLocationServiceProvider).requestAccess();
            }
            if (context.mounted) {
              context.push(RoutePaths.locationTrackingMode);
            }
          },
        ),
        const SizedBox(height: 12),
        AuthOutlinedButton(
          label: 'Not Now',
          onPressed: () {
            controller.skip();
            context.push(RoutePaths.locationTrackingMode);
          },
        ),
      ],
    );
  }
}

class _FadeSlideIn extends StatelessWidget {
  const _FadeSlideIn({required this.reduceMotion, required this.child});
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
    duration: const Duration(milliseconds: 380),
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
    ),
    child: child,
  );
}

/// Layered circular icon treatment matching the Family/Safe Circle
/// illustration style - kept within the app's pink/coral system.
class _LocationIllustration extends StatelessWidget {
  const _LocationIllustration();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 108,
    height: 108,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 108,
          height: 108,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFFFE7EC),
          ),
        ),
        Container(
          width: 78,
          height: 78,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: const Color(0xFFFFD3DD)),
          ),
          child: const Icon(
            Icons.my_location_rounded,
            size: 38,
            color: AppColors.primary,
          ),
        ),
        Positioned(
          right: 2,
          bottom: 4,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.brandGradient,
            ),
            child: const Icon(Icons.gps_fixed_rounded, size: 14, color: Colors.white),
          ),
        ),
      ],
    ),
  );
}

class _BenefitCard extends StatelessWidget {
  const _BenefitCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF8F9),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFF3E1E6)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
          ),
          child: Icon(icon, size: 18, color: AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: const TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFF626268)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
