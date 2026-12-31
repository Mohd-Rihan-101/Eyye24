import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../notifications/domain/app_notification.dart';
import '../../../notifications/domain/notification_payload.dart';
import '../../../notifications/presentation/notification_tap_router.dart';

/// The last "someone acknowledged this SOS" signal. [seq] makes two
/// signals for the same alert distinct.
typedef SosAcknowledgementEvent = ({
  ({String familyId, String sosId}) key,
  int seq,
});

/// Signals that the backend reported an acknowledgement of an SOS, from a
/// `sos_acknowledged` push or inbox record (`SosNotifier`), which names the
/// alert but not the member who acknowledged.
///
/// A signal is only a reason to ask the server again: the open SOS alert
/// screen and the sender's own-SOS check reload SOS Details. Nothing from
/// the push or inbox record is shown as an acknowledgement.
class SosAcknowledgementEvents extends Notifier<SosAcknowledgementEvent?> {
  int _seq = 0;
  final Set<String> _seenInboxIds = {};

  @override
  SosAcknowledgementEvent? build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    _seenInboxIds.clear();
    return null;
  }

  /// A push (already checked for its recipient). Ignored unless it is a
  /// `sos_acknowledged` message with valid ids.
  void report(NotificationPayload payload) {
    if (payload.type != NotificationType.sosAcknowledged) return;
    final familyId = notificationPayloadId(payload.data['family_id']);
    final sosId = notificationPayloadId(payload.data['sos_id']);
    if (familyId == null || sosId == null) return;
    state = (key: (familyId: familyId, sosId: sosId), seq: ++_seq);
  }

  /// The inbox list changed: signals each unread `sos_acknowledged` record
  /// not seen before.
  void reportInbox(List<AppNotification> items) {
    for (final item in items) {
      final payload = item.payload;
      if (item.isRead || payload == null) continue;
      if (payload.type != NotificationType.sosAcknowledged) continue;
      if (!_seenInboxIds.add(item.id)) continue;
      report(payload);
    }
  }
}

final sosAcknowledgementEventsProvider =
    NotifierProvider<SosAcknowledgementEvents, SosAcknowledgementEvent?>(
      SosAcknowledgementEvents.new,
    );
