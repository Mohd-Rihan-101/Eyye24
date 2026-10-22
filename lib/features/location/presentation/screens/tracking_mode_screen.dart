import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../providers/tracking_mode_controller.dart';
import '../../../../core/theme/app_colors.dart';

/// Second Location Setup screen: choose Always vs Emergency Only tracking.
///
/// UI + local/mock state only - selecting a mode does not start any real
/// location tracking and nothing is sent to a backend. See
/// [TrackingModeController].
class TrackingModeScreen extends ConsumerWidget {
  const TrackingModeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final mode = ref.watch(trackingModeProvider);
    final controller = ref.read(trackingModeProvider.notifier);

    return AuthLayout(
      compact: true,
      showBack: true,
      children: [
        _FadeSlideIn(
          reduceMotion: reduceMotion,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose Your Tracking Mode',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Choose how EYYE24 should share your location with your '
                'Safe Circle.',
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
        _TrackingOptionCard(
          icon: Icons.my_location_rounded,
          title: 'Always',
          description:
              'Keep your location available to your Safe Circle for '
              'continuous family safety.',
          selected: mode == TrackingMode.always,
          onTap: () => controller.select(TrackingMode.always),
        ),
        const SizedBox(height: 12),
        _TrackingOptionCard(
          icon: Icons.warning_amber_rounded,
          title: 'Emergency Only',
          description:
              'Share your location when an emergency or SOS situation '
              'requires it.',
          selected: mode == TrackingMode.emergencyOnly,
          onTap: () => controller.select(TrackingMode.emergencyOnly),
        ),
        const SizedBox(height: 28),
        AuthButton(
          label: 'Continue',
          onPressed: mode == TrackingMode.undetermined
              ? null
              : () => context.push(RoutePaths.locationConsent),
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

class _TrackingOptionCard extends StatelessWidget {
  const _TrackingOptionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? AppColors.primarySoft : Colors.white,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.borderStrong,
            width: selected ? 1.5 : 1,
          ),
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
              child: Semantics(
                button: true,
                selected: selected,
                label: title,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: Color(0xFF626268),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            _RadioDot(selected: selected),
          ],
        ),
      ),
    ),
  );
}

class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    width: 20,
    height: 20,
    margin: const EdgeInsets.only(top: 2),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? AppColors.primary : AppColors.borderStrong,
        width: 2,
      ),
    ),
    child: selected
        ? Center(
            child: Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary,
              ),
            ),
          )
        : null,
  );
}
