import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/auth/presentation/providers/logout_hooks.dart';
import 'package:eyye24_app/features/location/data/shared_device_location_service.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_tracking_state.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import 'location_test_doubles.dart';
import 'location_tracking_controller_test.dart' as tracking_cases;

const _serviceDisabled = LocationAccessLostException(
  LocationAccessStatus.serviceDisabled,
);

class _SignedIn extends AuthSessionController {
  @override
  AuthSessionState build() => const AuthSessionState(
    status: AuthSessionStatus.authenticated,
    user: testAuthUserComplete,
    isProfileComplete: true,
  );
}

/// Normal sharing (the real controller) next to [other], a second listener
/// on the same shared stream that stands in for an active SOS.
class _Harness {
  _Harness({
    LocationAccess access = grantedPrecise,
    Duration? firstFixTimeout,
    Duration silentRestartAfter = const Duration(seconds: 30),
  }) : device = FakeDeviceLocationService(access: access) {
    shared = SharedDeviceLocationService(
      device,
      silentRestartAfter: silentRestartAfter,
    );
    other = _OtherListener(shared);
    container = ProviderContainer(
      overrides: [
        ...liveLocationOverrides(
          remote: remote,
          sharedDevice: shared,
          clock: () => now,
          firstFixTimeout: firstFixTimeout,
          queue: queue,
          connectivity: network,
        ),
        authSessionProvider.overrideWith(_SignedIn.new),
        localStoreProvider.overrideWithValue(FakeLocalStore()),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(other.stop);
  }

  final remote = FakeLocationRemoteDataSource();
  final FakeDeviceLocationService device;
  final queue = FakeLocationQueueStore();
  final network = FakeConnectivitySignal();
  late final SharedDeviceLocationService shared;
  late final _OtherListener other;
  late final ProviderContainer container;
  DateTime now = DateTime.utc(2026, 12, 24, 12);
  double _north = 0;

  LocationTrackingController get normal =>
      container.read(locationTrackingControllerProvider.notifier);
  LocationTrackingState get state =>
      container.read(locationTrackingControllerProvider);

  Future<void> start() async {
    normal.start();
    await pumpEventQueue();
  }

  Future<void> startNormal() async {
    await normal.enable();
    await pumpEventQueue();
  }

  /// A fix far and late enough from the last one to be uploaded.
  Future<void> fix() async {
    now = now.add(const Duration(minutes: 1));
    _north += 500;
    device.emit(
      DeviceFix(
        latitude: 28.4089 + _north / 111000,
        longitude: 77.3178,
        accuracy: 8,
        timestamp: now,
      ),
    );
    await pumpEventQueue();
  }
}

class _OtherListener {
  _OtherListener(this._service);

  final SharedDeviceLocationService _service;
  StreamSubscription<DeviceFix>? _subscription;
  final fixes = <DeviceFix>[];
  final errors = <Object>[];

  /// Listen again at once from the error handler, on the fused source.
  bool reconnectAtOnce = false;

  void start() {
    _subscription = _service.watchPositions().listen(
      fixes.add,
      onError: (Object error) {
        errors.add(error);
        unawaited(_subscription?.cancel());
        _subscription = null;
        if (reconnectAtOnce) start();
      },
    );
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('every tracking case, through the shared stream:', () {
    setUpAll(() => shareFakeDeviceStream = true);
    tearDownAll(() => shareFakeDeviceStream = false);

    test('(the shared service really is in place)', () {
      final container = ProviderContainer(
        overrides: liveLocationOverrides(
          remote: FakeLocationRemoteDataSource(),
        ),
      );
      addTearDown(container.dispose);
      expect(
        container.read(deviceLocationServiceProvider),
        isA<SharedDeviceLocationService>(),
      );
    });

    tracking_cases.main();
  });

  group('normal sharing next to a second listener', () {
    test('second one starts and ends: normal is never interrupted', () async {
      final h = _Harness();
      await h.start();
      await h.startNormal();
      await h.fix();
      h.other.start();
      await h.fix();
      await h.other.stop();
      await h.fix();

      expect(h.remote.uploads, hasLength(3));
      expect(h.other.fixes, hasLength(1));
      expect(h.device.listenCount, 1, reason: 'one real stream throughout');
      expect(h.device.activeListeners, 1);
      expect(h.state.isSharingLive, isTrue);
    });

    test('normal on, second one starts, normal off: normal stops uploading '
        'and the second one keeps receiving', () async {
      final h = _Harness();
      await h.start();
      await h.startNormal();
      h.other.start();
      await h.fix();
      await h.normal.disable();
      await h.fix();

      expect(h.remote.uploads, hasLength(1));
      expect(h.queue.rows, isEmpty);
      expect(h.other.fixes, hasLength(2));
      expect(h.state.isRunning, isFalse);
      expect(h.device.listenCount, 1);

      await h.other.stop();
      expect(h.device.activeListeners, 0);
    });

    test('second one first, normal joins, second one ends: normal goes on '
        'on the same real stream', () async {
      final h = _Harness();
      await h.start();
      h.other.start();
      await h.fix();
      await h.startNormal();
      await h.fix();
      await h.other.stop();
      await h.fix();

      expect(h.remote.uploads, hasLength(2));
      expect(h.device.listenCount, 1);
      expect(h.device.activeListeners, 1);
    });

    test('second one first, normal on then off: only normal stops', () async {
      final h = _Harness();
      await h.start();
      h.other.start();
      await h.startNormal();
      await h.fix();
      await h.normal.disable();
      await h.fix();

      expect(h.remote.uploads, hasLength(1));
      expect(h.other.fixes, hasLength(2));
      expect(h.device.activeListeners, 1);
    });

    test('second one alone, normal off: nothing is uploaded by normal '
        'sharing, and the real stream ends with it', () async {
      final h = _Harness();
      await h.start();
      h.other.start();
      await h.fix();
      await h.other.stop();

      expect(h.remote.uploads, isEmpty);
      expect(h.queue.rows, isEmpty);
      expect(h.state.isRunning, isFalse);
      expect(h.device.activeListeners, 0);
    });

    for (final otherFirst in [true, false]) {
      test('fused provider refused, ${otherFirst ? 'second one' : 'normal'} '
          'reconnects first: both end up on one GPS source', () async {
        final h = _Harness();
        h.other.reconnectAtOnce = otherFirst;
        await h.start();
        await h.startNormal();
        h.other.start();

        h.device.fail(_serviceDisabled);
        await pumpEventQueue();
        if (!otherFirst) h.other.start();
        await h.fix();

        expect(h.other.errors, hasLength(1));
        expect(h.device.streamSources.last, isTrue);
        expect(h.device.activeListeners, 1);
        expect(h.state.isSharingLive, isTrue);
        expect(h.state.access.status, LocationAccessStatus.granted);
        expect(h.remote.uploads, hasLength(1));
        expect(h.other.fixes, hasLength(1));
      });
    }

    test('GPS switched off, then on: both are told, and both resume', () async {
      final h = _Harness();
      await h.start();
      await h.startNormal();
      h.other.start();
      h.device.access = const LocationAccess(
        LocationAccessStatus.serviceDisabled,
      );
      h.device.fail(_serviceDisabled);
      await pumpEventQueue();

      expect(h.state.access.status, LocationAccessStatus.serviceDisabled);
      expect(h.state.isPaused, isTrue);
      expect(h.other.errors, hasLength(1));
      expect(h.device.activeListeners, 0);

      h.device.access = grantedPrecise;
      h.normal
        ..onLifecycleChanged(AppLifecycleState.paused)
        ..onLifecycleChanged(AppLifecycleState.resumed);
      await pumpEventQueue();
      h.other.start();
      await h.fix();

      expect(h.state.isSharingLive, isTrue);
      expect(h.remote.uploads, hasLength(1));
      expect(h.other.fixes, hasLength(1));
      expect(h.device.activeListeners, 1);
    });

    test('permission denied: normal sharing does not start and does not '
        'touch the second listener', () async {
      final h = _Harness();
      await h.start();
      h.other.start();
      h.device
        ..access = const LocationAccess(LocationAccessStatus.denied)
        ..afterRequest = const LocationAccess(LocationAccessStatus.denied);

      expect(await h.normal.enable(), TrackingActionResult.permissionDenied);
      expect(h.state.isRunning, isFalse);
      expect(h.device.listenCount, 1);
      expect(h.device.activeListeners, 1);
    });

    test('offline: the real stream stays open for both, and normal sharing '
        'queues then sends as before', () async {
      final h = _Harness();
      await h.start();
      await h.startNormal();
      h.other.start();
      h.remote.nextSendErrors.add(const NetworkException('offline'));
      await h.fix();

      expect(h.queue.rows, hasLength(1));
      expect(h.other.fixes, hasLength(1));
      expect(h.device.activeListeners, 1);

      h.network.set(true);
      await pumpEventQueue();
      expect(h.remote.received, hasLength(1));
      expect(h.queue.rows, isEmpty);
    });

    test('logout stops normal sharing; the real stream closes once the '
        'second listener stops too', () async {
      final h = _Harness();
      await h.start();
      await h.startNormal();
      h.other.start();
      await h.container.read(logoutHooksProvider).runAll();
      await h.fix();

      expect(h.remote.uploads, isEmpty);
      expect(h.queue.rows, isEmpty);
      await h.other.stop();
      expect(h.device.activeListeners, 0);
    });

    test('no first fix: the one restart really reopens the stream although '
        'the second listener holds it', () async {
      final h = _Harness(
        firstFixTimeout: const Duration(milliseconds: 40),
        silentRestartAfter: const Duration(milliseconds: 20),
      );
      await h.start();
      h.other.start();
      await h.startNormal();
      final opened = h.device.listenCount;

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(h.device.listenCount, opened + 1);
      expect(h.device.activeListeners, 1);

      await h.fix();
      expect(h.remote.uploads, hasLength(1));
      expect(h.other.fixes, hasLength(1));
    });
  });
}
