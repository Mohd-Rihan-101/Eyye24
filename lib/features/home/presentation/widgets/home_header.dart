import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Compact dashboard header: small brand mark, time-of-day greeting, a
/// notification bell and a profile entry point.
///
/// Branding is deliberately subtle here (a small logo, not the biggest
/// element) — the prominent logo lives on Splash/Login/OTP.
///
/// The greeting is computed from the device's local time — not fake data.
/// No user name is shown here: the project has no persisted "current user"
/// concept yet (Profile Setup's name only lives in that onboarding
/// screen's own local state), so inventing one would be exactly the kind
/// of fake data this app deliberately avoids.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.onProfileTap,
    required this.onNotificationsTap,
    this.unreadCount = 0,
    this.hasActiveSos = false,
  });

  final VoidCallback onProfileTap;
  final VoidCallback onNotificationsTap;

  /// Unread entries in the Notification Center; shows a badge on the bell
  /// when above zero.
  final int unreadCount;

  /// An unread SOS whose alert the server confirmed is still active: the
  /// bell and badge switch to the emergency colour, and the screen-reader
  /// label says so.
  final bool hasActiveSos;

  /// Never zero while an active SOS is unread (e.g. the unread-count
  /// request failed and the loaded page under-counts).
  int get badgeCount => hasActiveSos && unreadCount == 0 ? 1 : unreadCount;

  static String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Image.asset(
                'assets/images/eyye24_logo.png',
                height: 22,
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
              ),
              const SizedBox(height: 12),
              Text(_greeting(), style: AppTextStyles.headlineMedium),
              const SizedBox(height: 2),
              Text(
                'Stay connected. Stay protected.',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _HeaderButton(
          icon: hasActiveSos
              ? Icons.notification_important_rounded
              : Icons.notifications_none_rounded,
          label: [
            switch (badgeCount) {
              0 => 'Notifications',
              1 => 'Notifications, 1 unread',
              _ => 'Notifications, $badgeCount unread',
            },
            if (hasActiveSos) 'including an active emergency alert',
          ].join(', '),
          onTap: onNotificationsTap,
          badgeCount: badgeCount,
          emergency: hasActiveSos,
        ),
        const SizedBox(width: 8),
        _HeaderButton(
          icon: Icons.person_outline_rounded,
          label: 'Profile',
          onTap: onProfileTap,
        ),
      ],
    );
  }
}

/// Circular outlined header action, optionally with an unread-count badge.
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badgeCount = 0,
    this.emergency = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badgeCount;

  /// An active SOS is waiting: emergency colours for the icon and badge.
  final bool emergency;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: AppColors.surface,
            shape: const CircleBorder(
              side: BorderSide(color: AppColors.border, width: 1.5),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  icon,
                  color: emergency
                      ? AppColors.sosEmergency
                      : AppColors.textPrimary,
                  size: 22,
                ),
              ),
            ),
          ),
          Positioned(
            top: -4,
            right: -4,
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: badgeCount > 0
                    ? (emergency
                          ? KeyedSubtree(
                              key: const ValueKey('notification-sos-badge'),
                              child: _UnreadBadge(
                                count: badgeCount,
                                emergency: true,
                              ),
                            )
                          : _UnreadBadge(count: badgeCount))
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count, this.emergency = false});

  final int count;
  final bool emergency;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('notification-unread-badge'),
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: emergency ? AppColors.sosEmergency : AppColors.primary,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.surface, width: 1.5),
      ),
      child: Text(
        count > 9 ? '9+' : '$count',
        // Fixed size: the badge is decorative (the count is in the button's
        // semantics label) and must not outgrow the button with large text.
        textScaler: TextScaler.noScaling,
        style: AppTextStyles.labelSmall.copyWith(
          color: AppColors.textOnPrimary,
          letterSpacing: 0,
          height: 1,
        ),
      ),
    );
  }
}
