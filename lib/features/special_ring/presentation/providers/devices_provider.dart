import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/safety_device.dart';

/// Devices available to Special Ring and Lost Phone.
///
/// SAMPLE DATA — a fixed local list so the screens are testable before a
/// device API exists. Nothing here is fetched, and no device in this list
/// is real. To connect the backend, replace this provider's body (e.g. with
/// a repository-backed provider); the screens only depend on the
/// `List<SafetyDevice>` it exposes.
final devicesProvider = Provider<List<SafetyDevice>>(
  (ref) => const [
    SafetyDevice(
      id: 'sample-phone-1',
      name: 'My Phone',
      type: SafetyDeviceType.phone,
      isOnline: true,
      lastSeen: 'Just now',
      batteryPercent: 82,
      lastKnownLocation: 'Sector 18, Noida',
    ),
    SafetyDevice(
      id: 'sample-tablet-1',
      name: 'Family Tablet',
      type: SafetyDeviceType.tablet,
      isOnline: true,
      lastSeen: '5 min ago',
      batteryPercent: 46,
      lastKnownLocation: 'Home · Indirapuram, Ghaziabad',
    ),
    SafetyDevice(
      id: 'sample-phone-2',
      name: 'Spare Phone',
      type: SafetyDeviceType.phone,
      isOnline: false,
      lastSeen: 'Yesterday, 9:40 PM',
      batteryPercent: 12,
      lastKnownLocation: 'Connaught Place, New Delhi',
    ),
  ],
);
