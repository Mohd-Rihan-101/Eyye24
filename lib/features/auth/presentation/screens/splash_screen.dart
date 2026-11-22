import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/router/route_paths.dart';
import '../../../subscription/presentation/providers/plan_prompt_controller.dart';
import '../providers/auth_session_controller.dart';
import '../providers/auth_session_state.dart';
import '../widgets/auth_layout.dart';
import '../../../../core/theme/app_colors.dart';

const _splashDuration = Duration(milliseconds: 2200);

/// Splash: kicks off session restoration (stored token -> `GET /me`) and
/// navigates once BOTH the restoration result is known AND the minimum
/// splash duration has elapsed - so a fast/cached response doesn't cause a
/// jarring flash, but restoration is never blocked waiting on the timer.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});
  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  Timer? _timer;
  bool _minDurationElapsed = false;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(authSessionProvider.notifier).restore());
    _timer = Timer(_splashDuration, () {
      if (!mounted) return;
      setState(() => _minDurationElapsed = true);
      _maybeNavigate(ref.read(authSessionProvider));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _maybeNavigate(AuthSessionState session) {
    if (_navigated || !_minDurationElapsed) return;
    switch (session.status) {
      case AuthSessionStatus.authenticated:
        _navigated = true;
        if (!session.isProfileComplete) {
          context.go(RoutePaths.authProfileSetup);
          return;
        }
        // Home with an active plan, otherwise the optional plan prompt —
        // decided after this account's subscription check finishes.
        unawaited(
          ref.read(planPromptProvider.notifier).landingRoute().then((route) {
            if (mounted) context.go(route);
          }),
        );
      case AuthSessionStatus.unauthenticated:
        _navigated = true;
        context.go(RoutePaths.authMobileNumber);
      case AuthSessionStatus.unknown:
      case AuthSessionStatus.restoring:
      case AuthSessionStatus.restoreFailed:
        break; // Stay on Splash: still restoring, or awaiting a manual retry.
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthSessionState>(authSessionProvider, (previous, next) {
      if (previous?.status != next.status) _maybeNavigate(next);
    });
    final session = ref.watch(authSessionProvider);
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Scaffold(
      backgroundColor: Colors.white,
      body: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOut,
        builder: (context, t, child) => Opacity(opacity: t, child: child),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, AppColors.primarySoft],
                ),
              ),
            ),
            const Positioned(
              top: -110,
              right: -110,
              child: _Glow(size: 320, color: AppColors.primary),
            ),
            const Positioned(
              bottom: -130,
              left: -130,
              child: _Glow(size: 360, color: AppColors.accentCoral),
            ),
            SafeArea(
              child: Column(
                children: [
                  const Spacer(flex: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 24,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.16),
                          blurRadius: 36,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: const AuthLogo(width: 224, height: 76),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'Your family’s safety circle',
                    style: TextStyle(
                      fontSize: 14,
                      letterSpacing: 0.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const Spacer(flex: 6),
                  if (session.status == AuthSessionStatus.restoreFailed)
                    _RetryPrompt(
                      message: session.error ??
                          'Could not verify your session. Please try again.',
                      onRetry: () =>
                          ref.read(authSessionProvider.notifier).restore(),
                    )
                  else
                    _LoadingBar(animate: !reduceMotion),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
        ),
      ),
    ),
  );
}

class _LoadingBar extends StatelessWidget {
  const _LoadingBar({required this.animate});
  final bool animate;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 120,
    height: 4,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: animate ? 0 : 1, end: 1),
        duration: _splashDuration,
        curve: Curves.easeInOut,
        builder: (context, value, _) => Stack(
          children: [
            Container(color: AppColors.primary.withValues(alpha: 0.14)),
            FractionallySizedBox(
              widthFactor: value,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                ),
                child: SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Shown instead of the loading bar when session restoration fails for a
/// network/server reason - the stored token is preserved, so the user can
/// just retry rather than being forced back to Login.
class _RetryPrompt extends StatelessWidget {
  const _RetryPrompt({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32),
    child: Column(
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 14),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(foregroundColor: AppColors.primary),
          child: const Text('Retry'),
        ),
      ],
    ),
  );
}
