import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../notifications/presentation/providers/push_notification_controller.dart';
import '../../../notifications/presentation/providers/push_notification_state.dart';
import '../../data/device_info_channel.dart';
import '../../data/connectivity_signal.dart';
import '../../data/device_location_service.dart';
import '../../data/location_queue_store.dart';
import '../../data/location_remote_data_source.dart';
import '../../data/shared_device_location_service.dart';
import '../../domain/location_tracking_status.dart';
import '../../domain/member_location.dart';
import '../../domain/upload_policy.dart';

/// Dependency wiring for live location (Phase 1). Reuses the authenticated
/// [authApiClientProvider] and the existing device registration — no second
/// client, token store or device id.

/// Whether live location is used ([AppConfig.locationApiEnabled], on by
/// default). Off, the Map tab and Location settings show the demo /
/// placeholder. Overridable in tests.
final locationApiEnabledProvider = Provider<bool>(
  (ref) => AppConfig.locationApiEnabled,
);

/// Shared: every feature that watches positions listens to one GPS stream.
final deviceLocationServiceProvider = Provider<DeviceLocationService>(
  (ref) => SharedDeviceLocationService(const GeolocatorLocationService()),
);

final deviceInfoProvider = Provider<DeviceInfo>(
  (ref) => const ChannelDeviceInfo(),
);

final locationRemoteDataSourceProvider = Provider<LocationRemoteDataSource>(
  (ref) => LocationRemoteDataSourceImpl(ref.watch(authApiClientProvider)),
);

/// The persistent offline queue (Phase 2). Overridable in tests.
final locationQueueStoreProvider = Provider<LocationQueueStore>(
  (ref) => SqfliteLocationQueueStore(),
);

/// Network-change hints that trigger a sync attempt. Overridable in tests.
final connectivitySignalProvider = Provider<ConnectivitySignal>(
  (ref) => PlusConnectivitySignal(),
);

/// Offline-sync tuning. Overridable in tests.
class LocationSyncConfig {
  const LocationSyncConfig({
    this.batchSize = 50,
    this.baseRetryDelay = const Duration(seconds: 5),
    this.maxRetryDelay = const Duration(minutes: 5),
    this.liveEventMaxAge = const Duration(minutes: 2),
  });

  /// Events per `POST /locations/batch`. The backend limit is not
  /// documented; 50 keeps a request small (~6 KB). A 413 halves it.
  final int batchSize;

  /// First retry delay; doubles per consecutive failure, with jitter.
  final Duration baseRetryDelay;
  final Duration maxRetryDelay;

  /// A lone queued event younger than this is sent with the Phase 1
  /// `POST /locations/update` (the live path verified in production);
  /// anything older or more goes through `POST /locations/batch`.
  final Duration liveEventMaxAge;
}

final locationSyncConfigProvider = Provider<LocationSyncConfig>(
  (ref) => const LocationSyncConfig(),
);

/// Jitter source for retry delays. Overridable in tests.
final locationSyncRandomProvider = Provider<Random>((ref) => Random());

final uploadPolicyProvider = Provider<UploadPolicy>(
  (ref) => const UploadPolicy(),
);

/// The time source for upload throttling. Overridable in tests.
final locationClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Ticks every 30 s so relative times ("Last sent 2 min ago") stay true
/// between uploads. Auto-disposed with the last widget watching it.
final locationTickerProvider = StreamProvider.autoDispose<int>(
  (ref) => Stream.periodic(const Duration(seconds: 30), (tick) => tick),
);

/// How long to wait for the first GPS fix after tracking starts before the
/// stream is restarted once (see LocationTrackingController). Overridable in
/// tests.
final firstFixTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 60),
);

/// Whether a position reported by a mock-location app may be uploaded.
/// Only in debug builds (emulator / development); a release build never
/// sends spoofed coordinates.
final allowMockLocationsProvider = Provider<bool>((ref) => kDebugMode);

/// This installation's `device_id` — the same id `POST /devices/register`
/// registered ([installationIdStoreProvider]).
final locationDeviceIdProvider = Provider<Future<String> Function()>((ref) {
  final store = ref.watch(installationIdStoreProvider);
  return () => store.read(platform: defaultTargetPlatform.name.toLowerCase());
});

/// Makes sure this installation is registered with `POST /devices/register`
/// (the backend only accepts uploads from a registered, active device).
/// Uses the existing [PushNotificationController] registration — retried
/// once when it has not succeeded yet. Overridable in tests.
final ensureDeviceRegisteredProvider = Provider<Future<bool> Function()>((ref) {
  return () async {
    bool registered() =>
        ref.read(pushNotificationControllerProvider).tokenSync ==
        DeviceTokenSyncStatus.registered;
    if (registered()) return true;
    await ref
        .read(pushNotificationControllerProvider.notifier)
        .retryTokenSync();
    return registered();
  };
});

/// Whether this build has a Google Maps API key (the SDK crashes creating a
/// map without one).
final mapsApiKeyConfiguredProvider = FutureProvider<bool>(
  (ref) => ref.watch(deviceInfoProvider).hasMapsApiKey(),
);

/// Runs a read; a 401 clears the session exactly as the family list does.
Future<T> _guard<T>(Ref ref, Future<T> Function() read) async {
  try {
    return await read();
  } on UnauthorizedException catch (e) {
    if (e.statusCode == 401) {
      await ref.read(authSessionProvider.notifier).expireSession();
    }
    rethrow;
  }
}

/// `GET /families/{family}/locations`. Auto-disposed and keyed by family;
/// the map refreshes it with `ref.invalidate` (the previous markers stay
/// while it reloads). Never retried automatically.
final familyLocationsProvider = FutureProvider.autoDispose
    .family<List<MemberLocation>, String>(
      (ref, familyId) => _guard(
        ref,
        () => ref
            .watch(locationRemoteDataSourceProvider)
            .fetchFamilyLocations(familyId),
      ),
      retry: (_, _) => null,
    );

/// `GET /locations/me`.
final myLocationProvider = FutureProvider.autoDispose<MemberLocation?>(
  (ref) => _guard(
    ref,
    () => ref.watch(locationRemoteDataSourceProvider).fetchMyLocation(),
  ),
  retry: (_, _) => null,
);

typedef FamilyMemberKey = ({String familyId, String userId});

/// `GET /families/{family}/members/{member}/location`.
final memberLocationProvider = FutureProvider.autoDispose
    .family<MemberLocation?, FamilyMemberKey>(
      (ref, key) => _guard(
        ref,
        () => ref
            .watch(locationRemoteDataSourceProvider)
            .fetchMemberLocation(familyId: key.familyId, userId: key.userId),
      ),
      retry: (_, _) => null,
    );

/// `GET /families/{family}/members/{member}/tracking-status`.
final memberTrackingStatusProvider = FutureProvider.autoDispose
    .family<LocationTrackingStatus, FamilyMemberKey>(
      (ref, key) => _guard(
        ref,
        () => ref
            .watch(locationRemoteDataSourceProvider)
            .fetchMemberTrackingStatus(
              familyId: key.familyId,
              userId: key.userId,
            ),
      ),
      retry: (_, _) => null,
    );
