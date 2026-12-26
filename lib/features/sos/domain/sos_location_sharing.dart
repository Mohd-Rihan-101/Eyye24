/// How long an SOS keeps sharing the sender's location without them opening
/// the alert again.
const sosSharingWindow = Duration(hours: 24);

/// What the sender chose about sharing their location with one of their own
/// SOS alerts, kept on this device. Without one, sharing is on for
/// [sosSharingWindow] from when the SOS was raised.
class SosSharingChoice {
  const SosSharingChoice({
    required this.familyId,
    required this.sosId,
    this.windowStartedAt,
    this.stoppedByUser = false,
  });

  final String familyId;
  final String sosId;

  /// Set when a new window was started after the first one ended.
  final DateTime? windowStartedAt;
  final bool stoppedByUser;

  ({String familyId, String sosId}) get key =>
      (familyId: familyId, sosId: sosId);

  Map<String, dynamic> toJson() => {
    'family_id': familyId,
    'sos_id': sosId,
    if (windowStartedAt case final at?)
      'window_started_at': at.toUtc().toIso8601String(),
    'stopped': stoppedByUser,
  };

  /// Throws [FormatException] for anything missing or malformed.
  factory SosSharingChoice.fromJson(Map<String, dynamic> json) {
    final familyId = json['family_id'];
    final sosId = json['sos_id'];
    final startedAt = json['window_started_at'];
    final stopped = json['stopped'];
    if (familyId is! String ||
        familyId.isEmpty ||
        sosId is! String ||
        sosId.isEmpty ||
        stopped is! bool ||
        (startedAt != null && startedAt is! String)) {
      throw const FormatException('sos_sharing');
    }
    return SosSharingChoice(
      familyId: familyId,
      sosId: sosId,
      windowStartedAt: startedAt == null
          ? null
          : DateTime.parse(startedAt as String).toUtc(),
      stoppedByUser: stopped,
    );
  }
}

/// Whether the sender's location is reaching the Safe Circle for one alert.
enum SosSharingStatus {
  /// Not started: the server has not confirmed the alert is still active,
  /// or the app has to be opened first.
  waiting,

  /// Started; nothing has been accepted by the server yet.
  starting,
  sharing,
  stoppedByUser,

  /// [sosSharingWindow] is over; opening the alert starts a new one.
  windowEnded,
  permissionDenied,
  locationOff,

  /// Location is on, but the phone's location settings refuse updates.
  settingsBlocked,

  /// No connection or a server problem; the next positions are tried.
  cannotSend,

  /// The server does not know this phone.
  deviceNotRegistered,

  /// The server keeps refusing the positions, most likely because the
  /// phone's date and time are wrong.
  checkClock;

  /// This phone is sharing, or trying to: nothing the sender has to turn
  /// on is in the way.
  bool get isRunning => switch (this) {
    starting ||
    sharing ||
    cannotSend ||
    deviceNotRegistered ||
    checkClock => true,
    waiting ||
    stoppedByUser ||
    windowEnded ||
    permissionDenied ||
    locationOff ||
    settingsBlocked => false,
  };
}
