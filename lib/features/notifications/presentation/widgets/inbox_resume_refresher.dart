import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/notification_center_controller.dart';
import '../providers/push_notification_controller.dart';

/// Reloads the notification inbox and unread count, and re-reads the
/// phone's notification settings, when the app returns to
/// the foreground ([NotificationCenterController.refreshOnResume]: server
/// list only, throttled). With the inbox API off this does nothing.
///
/// Mounted once above the router, so it lives for the whole app session.
class InboxResumeRefresher extends ConsumerStatefulWidget {
  const InboxResumeRefresher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<InboxResumeRefresher> createState() =>
      _InboxResumeRefresherState();
}

class _InboxResumeRefresherState extends ConsumerState<InboxResumeRefresher> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.read(notificationCenterProvider.notifier).refreshOnResume();
        // The user may have changed notification settings meanwhile (no
        // prompt, no server call; a no-op before push setup has started).
        ref.read(pushNotificationControllerProvider.notifier).refreshDeliveryHealth();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
