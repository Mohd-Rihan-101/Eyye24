import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../providers/location_consent_controller.dart';
import '../providers/tracking_mode_controller.dart';
import '../../../../core/theme/app_colors.dart';

String _trackingModeLabel(TrackingMode mode) => switch (mode) {
  TrackingMode.always => 'Always',
  TrackingMode.emergencyOnly => 'Emergency Only',
  TrackingMode.undetermined => 'Not selected',
};

/// Third and final Location Setup screen: explains what location sharing
/// means and requires explicit consent before continuing.
///
/// UI + local/mock state only - agreeing does not request any real Android
/// location permission and nothing is sent to a backend. See
/// [LocationConsentController]. The tracking mode chosen on the previous
/// screen is read from the existing [trackingModeProvider], not duplicated.
class LocationConsentScreen extends ConsumerWidget {
  const LocationConsentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final trackingMode = ref.watch(trackingModeProvider);
    final consent = ref.watch(locationConsentProvider);
    final controller = ref.read(locationConsentProvider.notifier);
    final consented = consent == LocationConsentState.consented;

    return AuthLayout(
      compact: true,
      showBack: true,
      children: [
        _FadeSlideIn(
          reduceMotion: reduceMotion,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Location Sharing',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Stay connected with your Safe Circle while keeping '
                'control of your location.',
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.5,
                  color: Color(0xFF626268),
                ),
              ),
              if (trackingMode != TrackingMode.undetermined) ...[
                const SizedBox(height: 12),
                _TrackingModeBadge(
                  label: 'Tracking mode: ${_trackingModeLabel(trackingMode)}',
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        const _InfoCard(
          icon: Icons.location_on_rounded,
          title: 'Live Location',
          body:
              'Your location can be shared with the people in your Safe '
              'Circle according to your selected tracking mode.',
        ),
        const SizedBox(height: 10),
        const _InfoCard(
          icon: Icons.history_rounded,
          title: 'Last Seen',
          body: 'Your family can see when your location was last updated.',
        ),
        const SizedBox(height: 10),
        const _InfoCard(
          icon: Icons.phone_android_rounded,
          title: 'Device Status',
          body:
              'Relevant device information can be shown to help your '
              'family understand your safety status.',
        ),
        const SizedBox(height: 20),
        _ConsentRow(
          checked: consented,
          onTap: () => controller.setConsented(!consented),
        ),
        const SizedBox(height: 26),
        AuthButton(
          label: 'Continue',
          onPressed: consented
              ? () => context.go(RoutePaths.home)
              : null,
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

class _TrackingModeBadge extends StatelessWidget {
  const _TrackingModeBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.primary,
      ),
    ),
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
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

class _ConsentRow extends StatelessWidget {
  const _ConsentRow({required this.checked, required this.onTap});
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: checked ? AppColors.primarySoft : Colors.white,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: checked ? AppColors.primary : AppColors.borderStrong,
            width: checked ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CheckBox(checked: checked),
            const SizedBox(width: 12),
            Expanded(
              child: Semantics(
                button: true,
                checked: checked,
                label:
                    'I understand and agree to share my location with my '
                    'Safe Circle according to my selected tracking mode.',
                child: const Text(
                  'I understand and agree to share my location with my '
                  'Safe Circle according to my selected tracking mode.',
                  style: TextStyle(fontSize: 13.5, height: 1.4, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CheckBox extends StatelessWidget {
  const _CheckBox({required this.checked});
  final bool checked;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    margin: const EdgeInsets.only(top: 1),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(6),
      color: checked ? AppColors.primary : Colors.white,
      border: Border.all(
        color: checked ? AppColors.primary : AppColors.borderStrong,
        width: 2,
      ),
    ),
    child: checked
        ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
        : null,
  );
}
