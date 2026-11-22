import 'package:flutter/services.dart';

/// Device facts from the Android host (MainActivity.kt,
/// `com.eyye24.app/device_info`). Every call degrades to "unknown" (null /
/// false) on a platform without the channel, so callers never fail on it.
abstract class DeviceInfo {
  /// 0-100, or null when it cannot be read.
  Future<int?> batteryLevel();

  /// Whether a Google Maps API key was built into the app. The Maps SDK
  /// crashes when a map is created without one.
  Future<bool> hasMapsApiKey();
}

class ChannelDeviceInfo implements DeviceInfo {
  const ChannelDeviceInfo();

  static const _channel = MethodChannel('com.eyye24.app/device_info');

  @override
  Future<int?> batteryLevel() async {
    try {
      final level = await _channel.invokeMethod<int>('batteryLevel');
      return level != null && level >= 0 && level <= 100 ? level : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> hasMapsApiKey() async {
    try {
      return await _channel.invokeMethod<bool>('hasMapsApiKey') ?? false;
    } catch (_) {
      return false;
    }
  }
}
