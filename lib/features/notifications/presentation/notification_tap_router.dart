import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/router/app_router.dart';
import '../../../core/router/route_paths.dart';
import '../../auth/presentation/providers/auth_session_controller.dart';
import '../../../core/utils/app_logger.dart';
import '../../auth/presentation/providers/auth_session_state.dart';
import '../../sos/presentation/providers/sos_api_providers.dart';
import '../domain/notification_payload.dart';
import 'providers/notification_center_controller.dart';

/// Which tab a tapped notification opens.
///
/// Every target is a screen that loads its own content from the
/// authenticated API; no id from the payload is passed along as if it were
/// trusted. Family invitations and SOS alerts may additionally push a screen
/// on top of the tab — see [resolveNotificationDestination].
String resolveNotificationRoute(NotificationPayload payload) {
  return switch (payload.type) {
    NotificationType.familyInvitation => RoutePaths.safeCircle,
    NotificationType.sosAlert => RoutePaths.home,
    NotificationType.sosAcknowledged => RoutePaths.home,
    NotificationType.unknown => RoutePaths.home,
  };
}

/// Where a tap leads: [route] is opened with `go`; [pushed], when set, is
/// pushed on top of it so Back returns to [route].
typedef NotificationDestination = ({String route, String? pushed});

/// [resolveNotificationRoute], plus:
///  * a family invitation opens Safe Circle with Pending Invitations on top,
///    highlighting `data.invitation_id` when it is a valid id. The screen
///    loads the invitations with the user's token; the id only picks which
///    one to emphasise, and a missing or malformed id opens the list alone;
///  * with the SOS API on ([sosApiEnabled]), an SOS push opens Home with
///    that alert's detail screen on top. A `sos_acknowledged` message
///    (sent to the member who raised it) opens the same alert.
///
/// For SOS, the ids are the backend's own `data.family_id` and `data.sos_id`
/// (`SosController` -> `NotificationService::notify`, sent as strings). They
/// are only a hint: the alert screen loads the alert with the user's token,
/// and the server refuses (`403`/`404`) an alert the user may not see. A
/// missing or malformed id falls back to Home alone; no id is ever made up.
NotificationDestination resolveNotificationDestination(
  NotificationPayload payload, {
  required bool sosApiEnabled,
}) {
  final route = resolveNotificationRoute(payload);
  if (payload.type == NotificationType.familyInvitation) {
    final raw = payload.data['invitation_id'];
    final invitationId = notificationPayloadId(raw);
    if (raw != null && invitationId == null) {
      AppLogger.warning(
        'Family invitation notification with an invalid invitation_id; '
        'opening the invitation list without a highlight.',
      );
    }
    return (
      route: route,
      pushed: RoutePaths.familyInvitationsFor(invitationId),
    );
  }
  final isSos =
      payload.type == NotificationType.sosAlert ||
      payload.type == NotificationType.sosAcknowledged;
  if (!isSos || !sosApiEnabled) {
    return (route: route, pushed: null);
  }
  final familyId = notificationPayloadId(payload.data['family_id']);
  final sosId = notificationPayloadId(payload.data['sos_id']);
  if (familyId == null || sosId == null) {
    AppLogger.warning(
      'SOS notification without a valid family_id/sos_id; opening Home.',
    );
    return (route: route, pushed: null);
  }
  return (route: route, pushed: RoutePaths.sosAlertFor(familyId, sosId));
}

/// A backend database id as sent in a push: a positive decimal integer
/// string (at most 18 digits). Anything else — empty, zero, signs,
/// spaces, letters, paths — is null.
String? notificationPayloadId(String? value) {
  if (value == null) return null;
  return _payloadId.hasMatch(value) ? value : null;
}

final _payloadId = RegExp(r'^[1-9][0-9]{0,17}$');

/// Turns a notification tap into navigation, at a moment when navigating is
/// both allowed and won't be overridden.
///
/// A tap can arrive before the app is ready for it — most importantly when
/// it launches the app from a terminated state, while Splash is still
/// restoring the session. So the tap is held until there is an
/// authenticated, fully onboarded session AND the router has left the
/// `/auth/*` routes, and is dropped if the session turns out to be
/// signed-out, mid-onboarding, or a different user than the message was
/// addressed to.
class NotificationTapRouter {
  NotificationTapRouter(this._ref) {
    final delegate = _ref.read(goRouterProvider).routerDelegate;
    delegate.addListener(_scheduleFlush);
    _ref.onDispose(() => delegate.removeListener(_scheduleFlush));
    _ref.listen<AuthSessionStatus>(
      authSessionProvider.select((s) => s.status),
      (_, _) => _scheduleFlush(),
    );
  }

  final Ref _ref;
  NotificationPayload? _pending;
  bool _flushScheduled = false;

  void handleTap(NotificationPayload payload) {
    _pending = payload;
    _scheduleFlush();
  }

  /// Deferred to a microtask: this is triggered from inside router/provider
  /// notifications, where navigating synchronously is not safe.
  void _scheduleFlush() {
    if (_pending == null || _flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(() {
      _flushScheduled = false;
      _flush();
    });
  }

  void _flush() {
    final pending = _pending;
    if (pending == null) return;

    final session = _ref.read(authSessionProvider);
    switch (session.status) {
      case AuthSessionStatus.unknown:
      case AuthSessionStatus.restoring:
      case AuthSessionStatus.restoreFailed:
        return; // Session not known yet — keep waiting.
      case AuthSessionStatus.unauthenticated:
        _pending = null;
        return;
      case AuthSessionStatus.authenticated:
        break;
    }

    final recipient = pending.recipientUserId;
    final addressedToSomeoneElse =
        recipient != null && recipient != session.user?.id;
    if (!session.isProfileComplete || addressedToSomeoneElse) {
      _pending = null;
      return;
    }

    final router = _ref.read(goRouterProvider);
    final location = router.routerDelegate.currentConfiguration.uri.path;
    if (location.startsWith('/auth/')) return; // Splash/OTP still navigating.

    _pending = null;
    _markInboxRecordRead(pending);
    final destination = resolveNotificationDestination(
      pending,
      sosApiEnabled: _ref.read(sosApiEnabledProvider),
    );
    router.go(destination.route);
    final pushed = destination.pushed;
    if (pushed != null) router.push(pushed);
  }

  /// `data.notification_id` is the backend's inbox record id (sent with SOS
  /// pushes, see `SosController`). Once the session checks above have
  /// passed, that record is marked read, whether or not it is loaded in the
  /// Notification Center. Does nothing while the inbox API is off (the
  /// controller has no remote then). A missing id is normal — not every
  /// push carries one — and a malformed one is ignored.
  void _markInboxRecordRead(NotificationPayload payload) {
    final raw = payload.data['notification_id'];
    if (raw == null) return;
    final id = notificationPayloadId(raw);
    if (id == null) {
      AppLogger.warning(
        'Notification with an invalid notification_id; not marking it read.',
      );
      return;
    }
    unawaited(
      _ref
          .read(notificationCenterProvider.notifier)
          .markReadFromNotificationTap(id),
    );
  }
}

final notificationTapRouterProvider = Provider<NotificationTapRouter>((ref) {
  return NotificationTapRouter(ref);
});
