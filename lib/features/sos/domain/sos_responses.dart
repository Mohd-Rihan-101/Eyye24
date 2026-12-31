import 'sos_alert.dart';

/// One member who acknowledged an SOS, as the server reported it.
class SosResponder {
  const SosResponder({required this.userId, this.name, this.acknowledgedAt});

  final String userId;

  /// The name the server sent, if any. The app prefers the name from the
  /// loaded Safe Circle members and never makes one up.
  final String? name;
  final DateTime? acknowledgedAt;
}

/// Who has acknowledged an SOS, from SOS Details
/// (`GET /families/{f}/sos/{s}`).
///
/// Backend fields (`SosController::show`, FCM-apis.txt API 14;
/// docs/SOS_ACKNOWLEDGEMENT_VISIBILITY.md):
///  * `acknowledgements`: `[{user_id, name, acknowledged_at}]`, newest
///    first, an empty array when nobody has; `name` may be null;
///  * `recipient_count`: how many members the SOS is for.
///
/// Both count only current members, so either can be lower than before when
/// someone leaves the circle: each answer replaces the previous one. An
/// older backend sends neither field.
///
/// A [SosAlert] without a readable `acknowledgements` array has null
/// responses, meaning "not available": the app then never claims that
/// nobody has acknowledged.
class SosResponses {
  const SosResponses({required this.acknowledgements, this.recipientCount});

  /// Newest first; one entry per member.
  final List<SosResponder> acknowledgements;

  /// Only from the server; never estimated from the member list.
  final int? recipientCount;

  int get count => acknowledgements.length;

  bool get isEmpty => acknowledgements.isEmpty;

  /// Reads the expected fields from a SOS Details `data` object. Returns
  /// null (not available) when `acknowledgements` is missing or any part
  /// of it is unreadable: a partly read list could under-count. Never
  /// throws, so these fields can never fail the alert itself.
  static SosResponses? tryParse(Map<String, dynamic> json) {
    final raw = json['acknowledgements'];
    if (raw is! List) return null;
    final byUser = <String, SosResponder>{};
    for (final item in raw) {
      if (item is! Map) return null;
      final userId = _id(item['user_id']);
      if (userId == null) return null;
      final name = item['name'];
      byUser.putIfAbsent(
        userId,
        () => SosResponder(
          userId: userId,
          name: name is String && name.trim().isNotEmpty ? name.trim() : null,
          acknowledgedAt: _time(item['acknowledged_at']),
        ),
      );
    }
    final list = byUser.values.toList()
      ..sort((a, b) {
        final at = a.acknowledgedAt;
        final bt = b.acknowledgedAt;
        if (at == null) return bt == null ? 0 : 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
    return SosResponses(
      acknowledgements: List.unmodifiable(list),
      recipientCount: _count(json['recipient_count']),
    );
  }

  static String? _id(Object? value) {
    try {
      return parseSosId(value, 'user_id');
    } on FormatException {
      return null;
    }
  }

  static DateTime? _time(Object? value) {
    try {
      return parseSosTime(value, 'acknowledged_at');
    } on FormatException {
      return null;
    }
  }

  static int? _count(Object? value) {
    final parsed = value is int
        ? value
        : (value is String ? int.tryParse(value.trim()) : null);
    return parsed != null && parsed >= 0 ? parsed : null;
  }
}

/// "Responses are not available yet" / "Nobody has acknowledged yet" /
/// "2 of 3 members have acknowledged" (only with the server's
/// `recipient_count`) / "2 members have acknowledged".
String sosResponsesSummary(SosResponses? responses) {
  if (responses == null) return 'Responses are not available yet';
  if (responses.isEmpty) return 'Nobody has acknowledged yet';
  final count = responses.count;
  final total = _total(responses);
  if (total != null) {
    return '$count of $total ${total == 1 ? 'member has' : 'members have'} '
        'acknowledged';
  }
  return count == 1
      ? '1 member has acknowledged'
      : '$count members have acknowledged';
}

/// The short form for the Home banner and the Notifications item.
String sosResponsesShort(SosResponses? responses) {
  if (responses == null) return 'Responses not available yet';
  if (responses.isEmpty) return 'No one has acknowledged yet';
  final total = _total(responses);
  return total != null
      ? '${responses.count} of $total acknowledged'
      : '${responses.count} acknowledged';
}

/// The server's recipient count, unless it contradicts the list.
int? _total(SosResponses responses) {
  final total = responses.recipientCount;
  return total != null && total >= responses.count ? total : null;
}
