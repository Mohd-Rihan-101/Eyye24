import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../domain/app_notification.dart';
import '../utils/notification_time.dart';

/// Icon and colors for a category, from the semantic palette.
typedef _CategoryStyle = ({IconData icon, Color background, Color foreground});

_CategoryStyle _styleFor(AppNotificationCategory category) {
  return switch (category) {
    AppNotificationCategory.familyInvitation => (
      icon: Icons.group_add_rounded,
      background: AppColors.primaryLight,
      foreground: AppColors.primary,
    ),
    AppNotificationCategory.familyMemberJoined => (
      icon: Icons.how_to_reg_rounded,
      background: AppColors.successSoft,
      foreground: AppColors.success,
    ),
    AppNotificationCategory.sosAlert => (
      icon: Icons.sos_rounded,
      background: AppColors.sosEmergency,
      foreground: AppColors.textOnPrimary,
    ),
    AppNotificationCategory.safetyReminder => (
      icon: Icons.alarm_rounded,
      background: AppColors.warningSoft,
      foreground: AppColors.warning,
    ),
    AppNotificationCategory.general => (
      icon: Icons.notifications_rounded,
      background: AppColors.navySoft,
      foreground: AppColors.navy,
    ),
  };
}

/// One notification row: category icon, title, message, category label and
/// timestamp.
///
/// Unread rows carry a tinted surface, a heavier title and a dot. SOS alerts
/// keep a red outline and an "URGENT" tag whether read or not, so an
/// emergency is never visually demoted to an ordinary update. State is
/// conveyed by more than color, and spoken to screen readers.
class NotificationListItem extends StatelessWidget {
  const NotificationListItem({
    super.key,
    required this.notification,
    this.onTap,
    this.now,
  });

  final AppNotification notification;
  final VoidCallback? onTap;

  /// Reference time for the relative timestamp; defaults to the current time.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final category = notification.category;
    final style = _styleFor(category);
    final urgent = category.isUrgent;
    final unread = !notification.isRead;
    final time = formatNotificationTime(notification.receivedAt, now: now);

    final Color background;
    if (!unread) {
      background = AppColors.surface;
    } else if (urgent) {
      background = AppColors.sosEmergencyBackground;
    } else {
      background = AppColors.primarySoft;
    }
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(
        color: urgent ? AppColors.sosEmergency : AppColors.border,
        width: urgent ? 1.5 : 1,
      ),
    );

    return Semantics(
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      label: [
        if (unread) 'Unread',
        if (urgent) 'Urgent',
        category.label,
        if (notification.title != category.label) notification.title,
        if (notification.message.isNotEmpty) notification.message,
        time,
      ].join('. '),
      child: Material(
        color: background,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIconBadge(
                  icon: style.icon,
                  background: style.background,
                  foreground: style.foreground,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              notification.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.titleMedium.copyWith(
                                fontSize: 15,
                                fontWeight: unread
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (unread) ...[
                            const SizedBox(width: 8),
                            const Padding(
                              padding: EdgeInsets.only(top: 5),
                              child: _UnreadDot(),
                            ),
                          ],
                        ],
                      ),
                      if (notification.message.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          notification.message,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: unread
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (urgent) const _UrgentTag(),
                          Text(
                            '${category.label} · $time',
                            style: AppTextStyles.bodySmall.copyWith(
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UnreadDot extends StatelessWidget {
  const _UnreadDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('notification-unread-dot'),
      width: 10,
      height: 10,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.primary,
      ),
    );
  }
}

class _UrgentTag extends StatelessWidget {
  const _UrgentTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.sosEmergency,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'URGENT',
        style: AppTextStyles.labelSmall.copyWith(
          color: AppColors.textOnPrimary,
        ),
      ),
    );
  }
}
