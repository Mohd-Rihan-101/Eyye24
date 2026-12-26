import 'dart:async';
import 'dart:io' show FileSystemException;
import 'dart:math' show Random;

import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/location/data/connectivity_signal.dart';
import 'package:eyye24_app/features/location/data/device_info_channel.dart';
import 'package:eyye24_app/features/location/data/device_location_service.dart';
import 'package:eyye24_app/features/location/data/location_queue_store.dart';
import 'package:eyye24_app/features/location/data/location_remote_data_source.dart';
import 'package:eyye24_app/features/location/data/shared_device_location_service.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/domain/queued_location_event.dart';
import 'package:eyye24_app/features/location/domain/location_sharing_settings.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/domain/location_update.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';

const grantedPrecise = LocationAccess(
  LocationAccessStatus.granted,
  precise: true,
);

/// A scripted device location provider. [emit] pushes a fix into the one
/// active stream; [listenCount] / [activeListeners] expose how the
/// controller subscribed.
class FakeDeviceLocationService implements DeviceLocationService {
  FakeDeviceLocationService({
    this.access = grantedPrecise,
    LocationAccess? afterRequest,
  }) : afterRequest = afterRequest ?? access;

  LocationAccess access;
  LocationAccess afterRequest;
  int requestCount = 0;
  int listenCount = 0;
  int activeListeners = 0;
  int openedAppSettings = 0;
  int openedLocationSettings = 0;
  StreamController<DeviceFix>? _controller;

  @override
  Future<LocationAccess> checkAccess() async => access;

  @override
  Future<LocationAccess> requestAccess() async {
    requestCount++;
    access = afterRequest;
    return access;
  }

  /// The [DeviceLocationService.watchPositions] flag of each listen.
  final List<bool> streamSources = [];

  /// Next listens to fail at once with this (e.g. Play services refusing
  /// the fused provider), one entry per listen.
  final List<Object> failNextListens = [];

  @override
  Stream<DeviceFix> watchPositions({bool useLocationManager = false}) {
    streamSources.add(useLocationManager);
    final failure = failNextListens.isEmpty
        ? null
        : failNextListens.removeAt(0);
    final controller = StreamController<DeviceFix>(
      onListen: () {
        listenCount++;
        activeListeners++;
      },
      onCancel: () => activeListeners--,
    );
    _controller = controller;
    if (failure != null) {
      scheduleMicrotask(() => controller.addError(failure));
    }
    return controller.stream;
  }

  /// What [lastKnownPosition] returns.
  DeviceFix? lastKnown;

  @override
  Future<DeviceFix?> lastKnownPosition() async => lastKnown;

  /// What [currentPosition] returns, unless [currentCompleter] is set (then
  /// it waits for that, e.g. to simulate a slow fix).
  DeviceFix? current;
  Completer<DeviceFix?>? currentCompleter;

  /// The time limit of each [currentPosition] call.
  final List<Duration> currentPositionCalls = [];

  @override
  Future<DeviceFix?> currentPosition({required Duration timeLimit}) {
    currentPositionCalls.add(timeLimit);
    return currentCompleter?.future ?? Future.value(current);
  }

  void emit(DeviceFix fix) => _controller?.add(fix);

  void fail(Object error) => _controller?.addError(error);

  @override
  Future<bool> openAppSettings() async {
    openedAppSettings++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    openedLocationSettings++;
    return true;
  }
}

class FakeDeviceInfo implements DeviceInfo {
  FakeDeviceInfo({this.battery = 85, this.mapsKey = false});

  int? battery;
  bool mapsKey;

  /// When set, battery reads wait for it — a fix "being prepared".
  Completer<void>? batteryGate;

  @override
  Future<int?> batteryLevel() async {
    final gate = batteryGate;
    if (gate != null) await gate.future;
    return battery;
  }

  @override
  Future<bool> hasMapsApiKey() async => mapsKey;
}

/// In-memory backend for the Phase 1 location endpoints.
class FakeLocationRemoteDataSource implements LocationRemoteDataSource {
  FakeLocationRemoteDataSource({
    this.status = const LocationTrackingStatus(
      trackingEnabled: false,
      sharingEnabled: true,
      historyEnabled: false,
    ),
    LocationSharingSettings? sharing,
    Map<String, List<MemberLocation>>? familyLocations,
  }) : sharing =
           sharing ?? const LocationSharingSettings(sharingEnabled: false),
       familyLocations = familyLocations ?? {};

  LocationTrackingStatus status;
  LocationSharingSettings sharing;
  Map<String, List<MemberLocation>> familyLocations;
  MemberLocation? myLocation;

  /// Thrown by the next matching call, then cleared.
  Object? statusError;
  Object? patchError;
  Object? uploadError;

  /// When false, PATCH succeeds but the backend keeps tracking off.
  bool acceptPatch = true;

  final List<Map<String, bool?>> statusPatches = [];
  final List<LocationUpdate> uploads = [];
  final List<bool> globalSharingCalls = [];
  final List<(String, bool)> familySharingCalls = [];
  int statusFetches = 0;

  @override
  Future<LocationTrackingStatus> fetchMyStatus() async {
    statusFetches++;
    final error = statusError;
    if (error != null) {
      statusError = null;
      throw error;
    }
    return status;
  }

  @override
  Future<LocationTrackingStatus?> updateMyStatus({
    required bool trackingEnabled,
    required bool? sharingEnabled,
    required bool? historyEnabled,
  }) async {
    statusPatches.add({
      'tracking_enabled': trackingEnabled,
      'sharing_enabled': ?sharingEnabled,
      'history_enabled': ?historyEnabled,
    });
    final error = patchError;
    if (error != null) {
      patchError = null;
      throw error;
    }
    if (acceptPatch) {
      status = LocationTrackingStatus(
        trackingEnabled: trackingEnabled,
        sharingEnabled: sharingEnabled ?? status.sharingEnabled,
        historyEnabled: historyEnabled ?? status.historyEnabled,
      );
    }
    return status;
  }

  /// Events whose `event_uuid` the server refuses as invalid (422).
  final Set<String> invalidEventUuids = {};

  /// Next sends (single or batch) fail with these, in order. A
  /// [LostResponse] means: the server STORED the events, then the
  /// connection dropped before the app got the answer.
  final List<Object> nextSendErrors = [];

  /// Every event the server stored, in arrival order (duplicates kept, to
  /// show what an idempotency-less backend would end up with).
  final List<LocationUpdate> received = [];

  /// Acknowledged `POST /locations/batch` calls, in order.
  final List<List<LocationUpdate>> batches = [];

  /// Every `POST /locations/batch` attempt, including failed ones.
  final List<List<LocationUpdate>> batchAttempts = [];

  /// When set, every send waits for it (a request "in flight").
  Completer<void>? sendGate;

  /// How many sends are in flight right now, and the most ever at once.
  int inFlight = 0;
  int maxInFlight = 0;

  Future<void> _accept(List<LocationUpdate> events) async {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      final gate = sendGate;
      if (gate != null) await gate.future;
      _acceptNow(events);
    } finally {
      inFlight--;
    }
  }

  void _acceptNow(List<LocationUpdate> events) {
    final error = nextSendErrors.isEmpty ? null : nextSendErrors.removeAt(0);
    if (error is LostResponse) {
      received.addAll(events);
      throw const NetworkException('connection dropped');
    }
    if (error != null) throw error;
    if (events.any((e) => invalidEventUuids.contains(e.eventUuid))) {
      throw const ValidationException('The given data was invalid.');
    }
    received.addAll(events);
  }

  @override
  Future<void> uploadLocation(LocationUpdate update) async {
    final error = uploadError;
    if (error != null) {
      uploadError = null;
      throw error;
    }
    await _accept([update]);
    uploads.add(update);
  }

  @override
  Future<void> uploadBatch({
    required String deviceId,
    required List<LocationUpdate> events,
  }) async {
    batchAttempts.add(List.of(events));
    await _accept(events);
    batches.add(List.of(events));
  }

  @override
  Future<MemberLocation?> fetchMyLocation() async => myLocation;

  @override
  Future<LocationSharingSettings> fetchSharing() async => sharing;

  @override
  Future<void> updateGlobalSharing({required bool enabled}) async {
    globalSharingCalls.add(enabled);
    sharing = sharing.copyWith(sharingEnabled: enabled);
  }

  @override
  Future<void> updateFamilySharing({
    required String familyId,
    required bool enabled,
  }) async {
    familySharingCalls.add((familyId, enabled));
    sharing = sharing.copyWith(
      families: {...sharing.families, familyId: enabled},
    );
  }

  int familyLocationFetches = 0;

  @override
  Future<List<MemberLocation>> fetchFamilyLocations(String familyId) async {
    familyLocationFetches++;
    return familyLocations[familyId] ?? const [];
  }

  @override
  Future<MemberLocation?> fetchMemberLocation({
    required String familyId,
    required String userId,
  }) async =>
      familyLocations[familyId]?.where((l) => l.userId == userId).firstOrNull;

  @override
  Future<LocationTrackingStatus> fetchMemberTrackingStatus({
    required String familyId,
    required String userId,
  }) async => const LocationTrackingStatus(trackingEnabled: true);
}

/// The server stored the request, but the answer never reached the phone.
class LostResponse {
  const LostResponse();
}

/// In-memory [LocationQueueStore] with the same rules as the SQLite one
/// (unique event_uuid, per-user cap, chronological batches, user/device
/// scoping). [failWrites] simulates a full disk / broken database.
class FakeLocationQueueStore implements LocationQueueStore {
  FakeLocationQueueStore({
    this.maxEvents = LocationQueueStore.maxEventsPerUser,
  });

  final int maxEvents;
  final List<QueuedLocationEvent> rows = [];
  bool failWrites = false;
  int _nextId = 1;

  void _checkWritable() {
    if (failWrites) throw const FileSystemException('No space left on device');
  }

  QueuedLocationEvent _copy(
    QueuedLocationEvent e, {
    int? id,
    QueuedEventState? state,
    int? attempts,
    DateTime? lastAttemptAt,
    String? lastError,
  }) => QueuedLocationEvent(
    id: id ?? e.id,
    userId: e.userId,
    deviceId: e.deviceId,
    eventUuid: e.eventUuid,
    latitude: e.latitude,
    longitude: e.longitude,
    accuracy: e.accuracy,
    speed: e.speed,
    heading: e.heading,
    batteryLevel: e.batteryLevel,
    recordedAt: e.recordedAt,
    createdAt: e.createdAt,
    state: state ?? e.state,
    attempts: attempts ?? e.attempts,
    lastAttemptAt: lastAttemptAt ?? e.lastAttemptAt,
    lastError: lastError ?? e.lastError,
  );

  @override
  Future<EnqueueResult> enqueue(QueuedLocationEvent event) async {
    _checkWritable();
    if (rows.where((r) => r.userId == event.userId).length >= maxEvents) {
      return EnqueueResult.full;
    }
    if (rows.any((r) => r.eventUuid == event.eventUuid)) {
      return EnqueueResult.duplicate;
    }
    rows.add(_copy(event, id: _nextId++));
    return EnqueueResult.stored;
  }

  @override
  Future<List<QueuedLocationEvent>> nextBatch({
    required int userId,
    required String deviceId,
    required int limit,
  }) async {
    final pending =
        rows
            .where(
              (r) =>
                  r.userId == userId &&
                  r.deviceId == deviceId &&
                  r.state == QueuedEventState.pending,
            )
            .toList()
          ..sort((a, b) {
            final byTime = a.recordedAt.compareTo(b.recordedAt);
            return byTime != 0 ? byTime : a.id!.compareTo(b.id!);
          });
    return pending.take(limit).toList();
  }

  @override
  Future<void> deleteAcknowledged(List<int> ids) async {
    _checkWritable();
    rows.removeWhere((r) => ids.contains(r.id));
  }

  void _update(
    List<int> ids,
    QueuedLocationEvent Function(QueuedLocationEvent) change,
  ) {
    for (var i = 0; i < rows.length; i++) {
      if (ids.contains(rows[i].id)) rows[i] = change(rows[i]);
    }
  }

  @override
  Future<void> markAttempt(
    List<int> ids,
    String errorCategory,
    DateTime at,
  ) async {
    _checkWritable();
    _update(
      ids,
      (r) => _copy(
        r,
        attempts: r.attempts + 1,
        lastAttemptAt: at,
        lastError: errorCategory,
      ),
    );
  }

  @override
  Future<void> markRejected(List<int> ids, String reason, DateTime at) async {
    _checkWritable();
    _update(
      ids,
      (r) => _copy(
        r,
        state: QueuedEventState.rejected,
        attempts: r.attempts + 1,
        lastAttemptAt: at,
        lastError: reason,
      ),
    );
  }

  @override
  Future<int> pendingCount({
    required int userId,
    required String deviceId,
  }) async => rows
      .where(
        (r) =>
            r.userId == userId &&
            r.deviceId == deviceId &&
            r.state == QueuedEventState.pending,
      )
      .length;

  @override
  Future<int> rejectedCount({required int userId}) async => rows
      .where((r) => r.userId == userId && r.state == QueuedEventState.rejected)
      .length;

  @override
  Future<int> deleteForUser(int userId) async {
    _checkWritable();
    final before = rows.length;
    rows.removeWhere((r) => r.userId == userId);
    return before - rows.length;
  }

  @override
  Future<int> purgeExpiredRejected(DateTime now) async {
    final before = rows.length;
    rows.removeWhere(
      (r) =>
          r.state == QueuedEventState.rejected &&
          r.lastAttemptAt != null &&
          now.difference(r.lastAttemptAt!) >
              LocationQueueStore.rejectedRetention,
    );
    return before - rows.length;
  }
}

/// Scriptable network-change signal.
class FakeConnectivitySignal implements ConnectivitySignal {
  final _controller = StreamController<bool>.broadcast();

  void set(bool online) => _controller.add(online);

  @override
  Stream<bool> get onChanged => _controller.stream;
}

/// A jitter source that always returns [value] (1.0 → no jitter).
class FixedRandom implements Random {
  const FixedRandom([this.value = 1.0]);

  final double value;

  @override
  double nextDouble() => value;

  @override
  bool nextBool() => false;

  @override
  int nextInt(int max) => 0;
}

/// Puts the app's [SharedDeviceLocationService] in front of the fake device
/// in [liveLocationOverrides]. Off by default; set by the test file that
/// runs the tracking cases through it.
bool shareFakeDeviceStream = false;

/// Overrides for live location against fakes: no plugin, channel, HTTP or
/// database.
List<Override> liveLocationOverrides({
  required FakeLocationRemoteDataSource remote,
  FakeDeviceLocationService? device,
  SharedDeviceLocationService? sharedDevice,
  FakeDeviceInfo? info,
  bool deviceRegistered = true,
  DateTime Function()? clock,
  Duration? firstFixTimeout,
  FakeLocationQueueStore? queue,
  FakeConnectivitySignal? connectivity,
  LocationSyncConfig syncConfig = const LocationSyncConfig(),
  bool Function()? isDeviceRegistered,
  Future<String> Function()? deviceId,
}) => [
  locationQueueStoreProvider.overrideWithValue(
    queue ?? FakeLocationQueueStore(),
  ),
  connectivitySignalProvider.overrideWithValue(
    connectivity ?? FakeConnectivitySignal(),
  ),
  locationSyncConfigProvider.overrideWithValue(syncConfig),
  locationSyncRandomProvider.overrideWithValue(const FixedRandom()),
  locationApiEnabledProvider.overrideWithValue(true),
  locationRemoteDataSourceProvider.overrideWithValue(remote),
  deviceLocationServiceProvider.overrideWithValue(
    sharedDevice ??
        (shareFakeDeviceStream
            ? SharedDeviceLocationService(device ?? FakeDeviceLocationService())
            : device ?? FakeDeviceLocationService()),
  ),
  deviceInfoProvider.overrideWithValue(info ?? FakeDeviceInfo()),
  ensureDeviceRegisteredProvider.overrideWithValue(
    () async => isDeviceRegistered?.call() ?? deviceRegistered,
  ),
  locationDeviceIdProvider.overrideWithValue(
    deviceId ?? () async => 'eyye24-android-test',
  ),
  allowMockLocationsProvider.overrideWithValue(false),
  if (clock != null) locationClockProvider.overrideWithValue(clock),
  if (firstFixTimeout != null)
    firstFixTimeoutProvider.overrideWithValue(firstFixTimeout),
];

/// Pins a test to the pre-Phase-1 demo / placeholder behaviour.
final locationApiOff = locationApiEnabledProvider.overrideWithValue(false);
