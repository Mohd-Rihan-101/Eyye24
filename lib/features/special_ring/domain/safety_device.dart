/// Kind of device that can be rung or located.
enum SafetyDeviceType { phone, tablet, watch }

extension SafetyDeviceTypeLabel on SafetyDeviceType {
  String get label => switch (this) {
    SafetyDeviceType.phone => 'Phone',
    SafetyDeviceType.tablet => 'Tablet',
    SafetyDeviceType.watch => 'Watch',
  };
}

/// A device shown on the Special Ring and Lost Phone screens.
///
/// Shaped for the UI only — there is no device API yet, so the fields are
/// what the screens need to render rather than a server contract. When a
/// real endpoint exists, map its response to this class and the screens
/// stay as they are.
class SafetyDevice {
  const SafetyDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.isOnline,
    required this.lastSeen,
    this.batteryPercent,
    this.lastKnownLocation,
  });

  final String id;
  final String name;
  final SafetyDeviceType type;
  final bool isOnline;

  /// Display-ready, e.g. "2 min ago".
  final String lastSeen;
  final int? batteryPercent;
  final String? lastKnownLocation;
}
