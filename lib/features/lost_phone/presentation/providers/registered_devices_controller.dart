import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../notifications/domain/registered_device.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';

class RegisteredDevicesState {
  const RegisteredDevicesState({
    this.devices = const [],
    this.thisDeviceId,
    this.isLoading = false,
    this.hasLoaded = false,
    this.error,
  });

  /// In the order the server returned them.
  final List<RegisteredDevice> devices;

  /// [RegisteredDevice.id] of the record that belongs to this installation,
  /// or null when none of [devices] can be matched to it.
  final String? thisDeviceId;

  final bool isLoading;

  /// Whether [devices] came from a successful load (so an empty list means
  /// "no devices", not "not loaded yet").
  final bool hasLoaded;

  final String? error;

  RegisteredDevicesState copyWith({
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return RegisteredDevicesState(
      devices: devices,
      thisDeviceId: thisDeviceId,
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// The signed-in user's registered devices for the Lost Phone screen
/// (`GET /devices`).
///
/// Read-only: nothing here registers, deletes or contacts a device. Without
/// a [deviceListRemoteDataSourceProvider] (the flag is off) it stays empty
/// and loads nothing. The list belongs to the signed-in user and is dropped
/// whenever the user changes.
class RegisteredDevicesController extends Notifier<RegisteredDevicesState> {
  /// Identifies the current [build]; async work started under an older one
  /// must not touch state.
  Object _session = Object();

  /// Bumped by every [load], so only the newest one answers.
  int _request = 0;

  @override
  RegisteredDevicesState build() {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final remote = ref.watch(deviceListRemoteDataSourceProvider);
    final session = _session = Object();
    if (userId == null || remote == null) {
      return const RegisteredDevicesState();
    }
    Future.microtask(() {
      if (ref.mounted && identical(session, _session)) load();
    });
    return const RegisteredDevicesState(isLoading: true);
  }

  /// Loads the list. Also the Retry and pull-to-refresh action.
  Future<void> load() async {
    final remote = ref.read(deviceListRemoteDataSourceProvider);
    final userId = ref.read(authSessionProvider).user?.id;
    if (remote == null || userId == null) return;
    final session = _session;
    final request = ++_request;
    bool superseded() =>
        !ref.mounted || !identical(session, _session) || request != _request;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final devices = await remote.fetchDevices();
      if (superseded()) return;
      final thisDeviceId = await _findThisDevice(userId, devices);
      if (superseded()) return;
      state = RegisteredDevicesState(
        devices: devices,
        thisDeviceId: thisDeviceId,
        hasLoaded: true,
      );
    } catch (e) {
      if (superseded()) return;
      state = state.copyWith(
        isLoading: false,
        error: describeAuthError(
          e,
          fallback: 'Could not load your devices. Please try again.',
        ),
      );
    }
  }

  /// Matches like with like: this installation's id against `device_id`,
  /// then the record id this installation got from `POST /devices/register`
  /// for this user against `id`. The two ids are never compared with each
  /// other. Reads storage only — nothing is generated or written.
  Future<String?> _findThisDevice(
    int userId,
    List<RegisteredDevice> devices,
  ) async {
    String? installationId;
    String? recordId;
    try {
      installationId = await ref
          .read(installationIdStoreProvider)
          .readExisting();
    } catch (_) {
      // Unreadable storage only costs the "This device" label.
    }
    try {
      recordId = (await ref
              .read(deviceRegistrationStoreProvider)
              .read(userId))
          ?.deviceId;
    } catch (_) {}
    if (installationId != null) {
      for (final device in devices) {
        if (device.deviceId == installationId) return device.id;
      }
    }
    if (recordId != null) {
      for (final device in devices) {
        if (device.id == recordId) return device.id;
      }
    }
    return null;
  }
}

final registeredDevicesProvider =
    NotifierProvider<RegisteredDevicesController, RegisteredDevicesState>(
      RegisteredDevicesController.new,
    );
